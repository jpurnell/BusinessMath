# Proposal: a decimal power hook for the time-value loops (written only; nothing built)

Stage C(i), item 2, 2026-12-31. A public API change needs the owner's approval, so this records the design and the
measurements it rests on, and nothing is implemented.

## Where things stand after Stage B

- **C(i) item 1 has no target left.** `DoubleWordArithmetic<T>()` used to be built per call in the money paths, at about
  86 ns. Its only construction there was `wholePowerInTwoWords`, and Stage B removed that function.
  - `grep DoubleWordArithmetic` over `Sources/BusinessMath/Time Series` and `Valuation` finds nothing. Every remaining user
    is a special function or a distribution.
  - So `npv`, `irr`, `mirr`, `interestPayment` and `cumulativeInterest` construct no two-word arithmetic at all. Building it
    once per call would change no code path.
- **What a decimal money call pays now.** Each `(1 + r)^k` is one call of `RealDecimal128.pow(x, n)`, which is correctly
  rounded. PowBench, s10, 3 alternated runs at load ≤ 2, ns per call (section 10 of POW_CORRECTLY_ROUNDED.md):

  | call | ns |
  |---|---|
  | `pow.tvmWhole` (one power) | 156 |
  | `npv`, 20 flows | 4,031 (about 20 powers plus the divisions) |
  | `interestPayment` | 525 |
  | `payment` | 277 |

- `npv`, `irr` (through `npv` and its derivative) and the schedules take one power per period. Each power is computed from
  scratch, and each pays the special-case tests, the exact-squaring prefilter, the exact-tie test and the Float192
  conversion.

## The hook

`BusinessMath` and `BusinessMathDecimal` do not depend on each other; both depend only on swift-numerics. So `BusinessMath`'s
generic code can reach a decimal-specific fast path only through a protocol it defines and `RealDecimal128` conforms to. That
conformance would need `BusinessMathDecimal` to import `BusinessMath`, which is a new module dependency. The alternative is a
small shared module both import.

Proposed shape (illustrative):

```swift
/// A type that can give the successive whole powers of a base, each correctly rounded, faster than one power at a time.
public protocol SuccessivePowers: Real {
    /// base^1 ... base^count (or their reciprocals), each the type's correctly rounded power.
    static func successivePowers(of base: Self, count: Int, reciprocal: Bool) -> [Self]
}
```

The generic loops would test `T.self as? any SuccessivePowers.Type` once per call, not once per period.

`RealDecimal128`'s implementation would keep one Float192 running product `ĝ_k = ĝ_{k−1} ⊗ x̂`:

- Its error after `k` multiplies is at most `(3k)u` relative, by the binary-powering bound of section 3 with
  `|n| − 1 = k − 1` factors.
- Each `ĝ_k` is rounded by `ZivRounding` with that bound.
- Anything undecided falls back to `RealDecimal128.pow(x, k)`, which is correctly rounded, exact results and ties
  included. That keeps the owner's requirement: no fallback that cannot decide exact results.
- The `exactWholeRounding` and exact-squaring outcomes must stay bit-identical. Every `k` whose power is exact by squaring,
  or has at most 35 digits, would also take `pow(x, k)`. That is cheap to detect once per base: the base's stripped
  coefficient `M` with `M^k < 10^35`.

**Expected effect (an estimate, not a measurement).**
- A Float192 multiply and a decision is about 30–40 ns against 156 ns per power. That suggests `npv(20)` near 1.5 µs against
  4.0 µs, and the 360-period schedule loops 3–4× faster.
- `Double` is untouched: it does not conform, and its loops keep `Double.pow` bit for bit.

**What it changes.**
- A new public protocol, and a new dependency edge `BusinessMathDecimal → BusinessMath` (or a new shared module).
- No result changes: every power is the correctly rounded value, and the encodings are the same, because exact cases defer
  to `pow`.
- The gates would be:
  - bit identity of every power against `pow(x, k)` on fresh draws, for k up to 1,200;
  - an error-against-bound check of the running product, against mpmath;
  - mutants;
  - a MoneyDiff over `npv`, `irr`, `mirr` and the schedules, in both types, against the tree before.

**Interaction with the stable-formula branch.** `fix/stable-tvm-formulas` rewrites the payment, interest, principal,
cumulative and mirr formulas in `Payment.swift` and `IRR.swift`. The hook would be consumed in those loops, so it should land
after that branch, or be wired in there. Nothing here touches those files.

## Decision needed

Whether to add the public protocol and the module edge, or whether the current 156 ns per power is good enough for 3.0.0.
