# Decimal readiness: switching number types without refactoring

**Status:** in force · **Written:** 2026-12-07 · **Adoption recorded:** 2026-12-08 · **Owner:** BusinessMath

BusinessMath is generic over swift-numerics' `Real`, so any type that conforms should work
without changes to the package. That includes our own IEEEDecimal, or an official decimal type
if Apple or the Swift project ships one. This document records what "should" rests on, how it
is checked, and what happens if two implementations ever conflict.

## What a type must provide

`Real` is `FloatingPoint & RealFunctions & AlgebraicField`.

| Requirement | Where it comes from | Expectation for an official decimal type |
|---|---|---|
| `FloatingPoint`, `AlgebraicField` | the standard library | very likely conforms (Foundation's `Decimal` does **not**, so it cannot be used) |
| `RealFunctions` (exp, log, pow, erf, gamma…) | swift-numerics | probably not: an adapter has to supply it |
| `Sendable`, `Codable` | some APIs (vectors, drivers) | likely |

## Assumptions the type system does not check

Each of these is covered by `Tests/BusinessMathTests/Support/DecimalReadinessTests.swift`.
That file runs one battery, `check(_:)`, against `Double`, `NotBinary` (radix 2, not
`BinaryFloatingPoint`), and `DecimalLayoutProbe` (radix 10) in four printing styles.

1. **Reading a value as `Double`.** Reports, error payloads and the Double analytics read a
   value through `approximateDouble(of:)`. It used to parse `description` and return NaN when
   that failed, so a type printing `Decimal64(1.5)` silently became NaN. A type printing six
   digits silently lost the rest. It now cross-checks the parse against a reading built from
   the value's own digits, and uses the digits when the two disagree.
2. **Layout.** `exponent`, `significand`, `ulp` and `T(sign:exponent:significand:)` count
   powers of the type's radix. Code that wrote a power of two that way got a power of ten from
   a decimal type. Wrong answers came from four places: the rank-sum probability ratio (1/3 read
   as 0.0667), the Bessel K rescaling logarithm (K₁₅₀(1) off by 100%), the bisection step bounds
   used by the TVM, bond and inverse-gamma solvers (630 steps where about 2,093 are needed), and
   the exact critical-value counts. The tolerances of five special functions and the concordance
   clamp, written as 2⁻⁵⁰, 2⁻⁵² and 2⁻¹⁰⁰, became powers of ten too. The probe found no wrong
   value from those, because the loops still settle, but they now mean what they say.
   `powerOfTwo`, `scaledByPowerOfTwo`, `logOfRadix` and `bitsPerDigit` in
   `Extensions/radixSafe.swift` are the replacements, and reduce to the old code for binary types.
3. **Double summaries.** `DriverProjection` used to leave out its `Double` statistics for any
   non-binary type, so switching the number type emptied them without a word. They now exist
   for every `Real`.

`DecimalLayoutProbe` does its arithmetic in `Double`, so it shows layout and printing faults
but not decimal rounding. Accuracy in a real decimal type still has to be measured on that type.

### Checking a new type

Add one test to `DecimalReadinessTests`:

```
@Test("NewType passes")
func newType() throws {
    let problems: [String] = try Self.check(NewType.self)
    #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
}
```

`check(_:)` runs every assumption and returns all the problems it finds, so one failure lists
everything that type breaks. If it passes, the package's assumptions hold for that type. Then
measure its accuracy separately.

## If two implementations conflict

Measured 2026-12-07 with Swift 6.4.3, using three packages: one owns the protocol, one owns the
type, and an adapter adds the conformance. The experiment is in this session's scratchpad and
is not committed.

| Situation | Build | What runs |
|---|---|---|
| Only the adapter conforms the type (`@retroactive`) | clean | adapter |
| The owner later adds the same conformance; callers are generic | **clean** (the adapter's warning appears once, on the build that recompiles it, and is never seen again because the build is cached) | **owner's, silently** |
| As above, with a direct non-generic call | error: ambiguous use | n/a |

That warning ("conformance … was already stated in the type's module") belongs to no
diagnostic group, so it cannot be promoted to an error by itself. Promoting every warning
does not help either, because SwiftPM drops that setting for a package used as a dependency.
A retroactive conformance therefore swaps implementations without anyone seeing it, and
BusinessMath calls everything generically.

### The rule: wrap, never conform retroactively

An adapter for someone else's decimal type wraps it in a struct we own and conforms the
wrapper to `Real`:

```
public struct OfficialDecimal64: Real { public var raw: Swift.Decimal64 … }
```

This cannot clash, because nobody else can conform our wrapper. It also makes the official
conformance detectable: `(Swift.Decimal64.self as Any.Type) is any Real.Type` is false until
upstream adds the conformance and true from then on. The experiment confirmed both values.

The adapter's test suite carries:

```
@Test("The official type has no Real conformance of its own yet")
func officialConformanceAbsent() {
    let conforms = (Swift.Decimal64.self as Any.Type) is any Real.Type
    #expect(!conforms, "Upstream now conforms Decimal64 to Real: switch to it and retire the wrapper.")
}
```

When that test fails, we defer to the official implementation:
1. Run `DecimalReadinessTests.check(Swift.Decimal64.self)`.
2. Compare its accuracy with ours.
3. Move callers to the raw type.
4. Retire the wrapper.

The failure is the signal; nothing switches quietly.

IEEEDecimal's own types are not affected: it owns `Decimal64`, so its conformance is not
retroactive. The rule applies only to adapting a type we do not own.

## Adoption: `RealDecimal128` (2026-12-08)

The type adopted is `Decimal128` from xwu/DecimalAnnex 0.4.2, wrapped as `RealDecimal128` in the
`BusinessMathDecimal` target. What this document predicted, and what happened:

| Prediction | Outcome |
|---|---|
| `FloatingPoint`: very likely conforms | It does. |
| `RealFunctions`: an adapter has to supply it | True, and it was most of the work. DecimalAnnex has `sqrt` and nothing else. |
| `Sendable`, `Codable`: likely | Both. It encodes as its decimal text. |
| The battery passes, then accuracy is measured separately | The battery passed with one fault, and the fault was in the battery. |
| "Expect special functions and iterative solvers' stopping rules to show up first" (handoff) | Neither did. `irr` converges to 5 units in the 34th digit. The special functions agree with `Double` to 1e-12, which is all the battery asks; they are computed in `Double`. |

### Three things the plan did not anticipate

1. **The dependency cannot be unconditional.** DecimalAnnex declares `swift-tools-version: 6.4`. A toolchain
   refuses to resolve a dependency whose manifest is newer than itself, even one no target uses, so adding it
   plainly would have broken the macOS CI job (Swift 6.3.3) before compiling anything. The manifest gates the
   dependency, target and product on `#if compiler(>=6.4)`. One manifest, so nothing to keep in step.
   `traits: []` disables DecimalAnnex's literal macro; with it on, swift-syntax would rise from 600 to 604 for
   every client. Measured: with the trait off the resolved swift-syntax stays 600.0.1.
2. **It needs Apple OS 26.** Every declaration is `@available(anyAppleOS 26.0, *)`. BusinessMath declares
   macOS 14, so `RealDecimal128` carries the same annotation and so does every test that touches it.
3. **The type's range is wider than `Double`'s.** The probe is `Double`-backed, so it shares `Double`'s range
   and could not show this. The battery's step-bound check read `T.greatestFiniteMagnitude` through
   `approximateDouble(of:)`, and 9.99e6144 reads as infinity. It now counts from exponents in the type's own
   radix, which gives the same figure for `Double`. `approximateDouble(of:)` is documented to return infinity
   or zero outside `Double`'s range, and any caller that divides by or takes a logarithm of its result for an
   extreme value is exposed to the same thing. That has not been swept.

### How the functions are computed

`Decimal128` holds 34 digits and there is no wider type to carry guard digits. The first version did the
series in `Decimal128` itself and measured 5 to 10 units in the last place for `exp` and `log`, 423 for `pow`
and 4,248 for a whole-number power, because an error in `log x` is multiplied by the exponent. The version
committed does the inner work in fixed point on the standard library's `UInt128` with 38 digits after the
point (`Fixed38`), whose full-width multiply and divide are exact, and rounds to 34 digits once.

Largest error over 15,000 random arguments against mpmath at 90 digits, in units in the last place:

| Functions | Largest error |
|---|---|
| `exp`, `expMinusOne`, `exp10`, `sinh`, `cosh` | 0.50 to 0.55 |
| `log`, `log(onePlus:)`, `log2` | 0.60 to 0.70 |
| `log10` | 0.99 |
| `pow`, whole-number `pow`, `root`, `tanh` | 1.23 to 1.29 |
| `acosh`, `atanh`, `asinh` | 2.6 to 4.2 |
| `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`, `erf`, `erfc`, `gamma`, `logGamma` | 10^17 to 10^18: computed in `Double` |

A whole-number power uses repeated squaring while every step is exact, which the decimal package reports
through its status flags, and the logarithm otherwise. So `1.03^10` is exact and `1.0025^360` is the
correctly rounded value. Repeated squaring alone doubles its first rounding error at every later squaring:
over the sweep's whole-number powers it was up to 4,248 units off.

The committed fixture (`Fixtures/decimalFunctions.json`, from
`Scripts/reference-fixtures/generate_decimal_functions.py`) holds 1,055 cases placed where the implementation
changes method, plus the worst argument the sweep found for each function. The test's ceilings are the errors
measured on that fixture, and a second test fails if a ceiling is looser than what is measured.

### What is not done

- **The `Double`-routed functions.** A result from them is converted with `Decimal128(shortest:)`, so it prints
  at most 17 digits and cannot be mistaken for a 34-digit value by reading it. It can still be mistaken by
  using it. `erf` and `gamma` matter most, because the distributions are built on them.
- **Those functions also have `Double`'s range, not the type's.** `gamma(200)` is about 3.9e372, which
  `RealDecimal128` holds and `Double` does not, so it returns infinity. `erfc(30)` returns zero for a value
  near 1e-393. `logGamma` overflows past 1e305. The functions now computed in decimal had the same defect in
  their first version (`exp(4206.9)` and `log(1.54e4764)` returned infinity), which the fixture caught.
- **Not correctly rounded.** IEEE 754 recommends correct rounding for these functions; 1 unit in the last
  place is not that. IEEEDecimal's requirement of full conformance is not met by this module.
- **Accuracy elsewhere in the package** (statistics, simulation, optimisation, solvers other than `irr`) is
  unmeasured in decimal.

