# Design Proposal: Exact accumulators for sums of amounts

**Status:** proposal, 2026-12-31. Documents only. Branch `agent/design-money`.
**Related:** `ClosedFormMoneyCore.md` (shares its `BusinessMathKernels` module), `TradingAndSettlementModes.md`
(reconciliation sums), `MoneyCoreRoadmap.md`.

Every number is **MEASURED** (file cited) or **ESTIMATE** (basis stated).

---

## 1. Objective

Provide a sum of many values that is **exact until one final rounding**, and therefore:

1. **order-independent**: the same multiset of addends gives the same result, bit for bit, in any order and under any
   partition into parallel partial sums;
2. **correctly rounded**: the result is the exact sum rounded once (half to even unless another rule is asked for);
3. **total**: it has a defined result for every input, including NaN, infinities, signed zeros and sums beyond the
   type's range, and never a plausible wrong one.

For `RealDecimal128` and `Double`. Generic code reaches it through the same seam as the money kernels.

## 2. Motivation

### 2.1 Measured (`Scripts/reference-fixtures/evidence/2026-12-29_decimal_measure/STRESS.md`, "Portfolio"; `stress/portfolio-portfolio.txt`)

10,000 payments at notionals 1e9 to 1e10, summed in draw order:

| type | error of the exact sum of the type's results | error of the sum computed in the type | what the summation itself added |
|---|---|---|---|
| RealDecimal128 | 1.8e-17 cents | 1.5e-17 cents | **−2.9e-18 cents** |
| Double | 41.15 cents | 40.27 cents | **−0.885 cents** |

So, honestly:

- **For decimal, accuracy is not the motivation.** The summation's own error is 2.9e-18 cents on a 3.46e12 total. A
  decimal sum of amounts with cent resolution and totals below about 1e32 rounds **nothing** at all: every partial sum
  fits in 34 digits and the sum is already exact and order-independent. Rounding enters only when addends carry many
  digits (the 34-digit results of `payment`, as here) or when totals pass about 1e32.
- **For decimal, the motivation is determinism.** Where rounding does enter, a sequential sum depends on order. A
  parallel reduction (`TaskGroup`, per-core partial sums) then gives a total that depends on the thread count and the
  scheduling, which a settlement system cannot accept even at 1e-18 cents: two runs of the same book must produce the
  same bits.
- **For `Double`, accuracy is a motivation:** the summation itself added 0.885 cents over 10,000 terms, on top of the
  per-instrument errors. And the same determinism argument applies with more force.

### 2.2 Today

- 251 occurrences of `reduce(… , +)` with a zero seed in `Sources/BusinessMath` (MEASURED by `grep`, 2026-12-31; a
  lower bound, since loops that sum are not counted), of which 32 in the DocC catalogue and 29 in `Statistics`.
- `kahanSum` (`Statistics/Descriptors/KahanSum.swift`) is the one stable summation, used at 3 call sites (`grep`). Its
  documentation claims it "prevents overflow" and that `kahanSum(Array(repeating: 1e308, count: 100))` is finite. **By a
  Python transcription of its loop (same IEEE binary64 semantics; not the Swift function itself) that input returns
  NaN**, and the naive sum returns `inf`. Kahan summation compensates rounding; it does nothing for overflow, and its
  compensation term turns the overflow into NaN. This is a documentation defect (open question 6) and an argument for
  a sum whose behaviour at the range edge is specified.
- Money loops that sum in the library: `cumulativeInterest`, `cumulativePrincipal` (`Payment.swift:305-395`), `npv`,
  `npvExcel`, `profitabilityIndex`, `discountedPaybackPeriod` (`NPV.swift`), `mirr`'s two sums (`IRR.swift:300-315`),
  bond price's coupon sum (`ExcelBondFunctions.swift`). `ClosedFormMoneyCore.md` replaces several of these by closed
  forms in decimal; the accumulator is for the ones that remain and for users' own totals.

## 3. Goals and non-goals

**Goals**

- `ExactSum<T>` for `T` in {`Double`, `RealDecimal128`}: add, merge, read the correctly rounded value.
- Order-independence and partition-independence as a **tested** property, bit for bit including the encoding (cohort)
  of a decimal result.
- Exact products as addends (`add(product:_:)`), so a dot product of amounts and weights is exact before its one
  rounding.
- `Sendable` value type; merge is exact, so a parallel reduction is deterministic.

**Non-goals**

- Exactness of a quantity whose **terms** are already rounded. `npv` adds `c_t·v^t` where `v^t` is itself inexact; an
  exact sum of rounded terms is not the exact `npv`. That is `ClosedFormMoneyCore.md`'s job.
- Replacing existing summations in the library. Doing so changes `Double` bits; it is an opt-in policy question
  (`MoneyRecurrencesAndCaching.md`, section 5, applies the same rule).
- A generic exact sum for arbitrary `Real` types. A third type gets no `ExactSum` unless it conforms; there is no silent
  fallback to a compensated sum under the name "exact".

## 4. Proposed architecture

- `BusinessMathKernels` (the module proposed in `ClosedFormMoneyCore.md`, section 7): the protocols
  `ExactlySummable` and `ExactAccumulating`, and the public `ExactSum<T>` wrapper.
- `BusinessMath/Statistics/Descriptors/ExactSumDouble.swift`: `Double`'s accumulator.
  (Alternatively in `BusinessMathKernels` itself, so it has no BusinessMath dependency: open question 1.)
- `BusinessMathDecimal/ExactSumDecimal128.swift`: `RealDecimal128`'s accumulator and conformance.
- `BusinessMath` convenience: `Sequence.exactSum()` where `Element: ExactlySummable`.

## 5. API surface

```swift
// Module BusinessMathKernels.

/// What an exact accumulator holds besides finite values.
public enum ExactSumState: Sendable, Equatable {
	/// Only finite values (or nothing) have been added.
	case finite
	/// At least one +infinity, no -infinity, no NaN.
	case positiveInfinity
	/// At least one -infinity, no +infinity, no NaN.
	case negativeInfinity
	/// A NaN was added, or both infinities were.
	case nan
}

/// An accumulator that holds the exact sum of everything added to it.
public protocol ExactAccumulating: Sendable {
	associatedtype Value: Real
	init()
	/// Adds `x` exactly.
	mutating func add(_ x: Value)
	/// Adds the exact product `a·b` (not its rounding).
	mutating func add(product a: Value, _ b: Value)
	/// Adds everything `other` holds, exactly. Commutative and associative.
	mutating func merge(_ other: Self)
	/// The exact sum rounded once by `rule`; ±infinity if the rounded sum is beyond the type's range
	/// (the IEEE 754 result of that rounding), NaN for `.nan`.
	func value(rounded rule: FloatingPointRoundingRule) -> Value
	var state: ExactSumState { get }
	/// The number of values and products added, including those of merged accumulators.
	var count: Int { get }
}

/// A number type with an exact accumulator.
public protocol ExactlySummable: Real {
	associatedtype ExactAccumulator: ExactAccumulating where ExactAccumulator.Value == Self
}

/// The exact sum of many values, rounded once when read.
public struct ExactSum<T: ExactlySummable>: Sendable {
	public init()
	public init<S: Sequence>(_ values: S) where S.Element == T
	public mutating func add(_ x: T)
	public mutating func add(product a: T, _ b: T)
	public mutating func merge(_ other: ExactSum<T>)
	/// Rounded half to even.
	public var value: T { get }
	public func value(rounded rule: FloatingPointRoundingRule) -> T
	public var state: ExactSumState { get }
	public var count: Int { get }
}

/// Errors of the throwing read, for callers who want a refusal rather than an infinity.
public enum ExactSumError: Error, Sendable, Equatable {
	case notANumber(count: Int)
	case infinite(sign: FloatingPointSign)
	case beyondRange(sign: FloatingPointSign)
}

extension ExactSum {
	/// The rounded value, or a thrown refusal for NaN, an infinite addend, or a sum beyond the type's range.
	public func checkedValue(rounded rule: FloatingPointRoundingRule = .toNearestOrEven) throws(ExactSumError) -> T
}

// Module BusinessMath.
extension Sequence where Element: ExactlySummable {
	/// The exact sum, rounded once (half to even). Independent of order.
	public func exactSum() -> Element
}
```

`Double: ExactlySummable` and `RealDecimal128: ExactlySummable` are declared where each accumulator lives.

**MCP schema.** A `sum_exact` tool is a candidate; not proposed here (no current MCP tool sums a user's list as its main
job). Open question 7.

## 6. Representation and algorithms

### 6.1 Decimal: a coefficient bucket per decimal exponent

A finite `Decimal128` is `±c × 10^e` with `c < 10^34 < 2^113` and `e` in `[−6176, 6111]`.

- **State:** a dense array of signed 256-bit integers `bucket[e − e_low]` over the window `[e_low, e_high]` of exponents
  seen so far, grown on demand at either end. Each add is `bucket[e] += ±c`: one 256-bit addition, no multiplication,
  no division, no carry between buckets.
- **Headroom:** a bucket holds at most `2^255`; each addend is below `2^113`, so a bucket overflows only after `2^142`
  additions to the same exponent. Unreachable; the count is still checked (`count` is an `Int`, and `add` traps on its
  overflow by Swift's checked arithmetic, at `2^63` additions).
- **Products:** `a·b` has a coefficient below `10^68 < 2^226` at exponent `e_a + e_b`, which may lie outside the
  type's exponent range; the window is an `Int` range, so it does not care. Headroom for products: `2^29` products into
  one bucket before a 256-bit overflow is possible. **That is reachable** (5.4e8 products at one exponent), so product
  buckets use 320-bit integers, or the bucket carries a product counter and spills (open question 2). ESTIMATE: 320
  bits gives `2^93` products.
- **Reading the value:** `S = Σ bucket[i]·10^i` evaluated by Horner from the top in a big integer at the lowest
  exponent, then rounded once to 34 digits by `rule`. Cost grows with the window: a window of 40 exponents is a
  few hundred digits of big-integer work; the worst case (the type's whole range, 12,288 exponents) is a 12,400-digit
  integer, about 5 KB, and milliseconds (ESTIMATE).
- **Memory:** 32 bytes per exponent in the window. A money book with cents and totals to 1e15 spans about 20 to 40
  exponents: about 1 KB. Worst case 393 KB. **Open question 2** asks whether to cap the window and refuse beyond it.
- **Encoding of the result.** IEEE 754 decimal addition prefers the smaller exponent of its operands when the result is
  exact. The accumulator uses `e_low` (the smallest exponent added, a commutative quantity) as the preferred exponent
  when the exact sum fits in 34 digits at that exponent, and otherwise the 34-digit rounding. Claim to test: **whenever
  every partial sum of a sequential `Decimal128` sum is exact, `ExactSum` returns the same bits as that sequential
  sum.** Where the sequential sum rounds, `ExactSum` returns the correctly rounded value, which the sequential sum may
  not.
- **Zeros:** an exact zero sum is `+0` at the preferred exponent, except when every addend was `−0` (IEEE 754, round to
  nearest), which gives `−0`. Under `.down` an exact zero sum of nonzero addends is `−0`, as IEEE specifies; the
  accumulator follows the rule passed to `value(rounded:)`.

ESTIMATE of cost per add: unpacking the coefficient and exponent (DecimalAnnex `significandBitPattern`,
`exponentBitPattern`, already used by `ZivRounding.parts`; their cost is not measured) plus one bounds check and one
256-bit add: 5 to 10 ns, against a `Decimal128` add of 5.52 ns (MEASURED, README Q1). Basis: four 64-bit adds with
carries and an array access; no division.

### 6.2 Double: a small superaccumulator

Binary64 values are `±m × 2^e`, `m < 2^53`, `e` in `[−1074, 971]`. The established design is Radford Neal's "small
superaccumulator" (Neal 2015, *Fast exact summation using small and large superaccumulators*, arXiv:1505.05571): 67
signed 64-bit chunks of 32 bits each, with deferred carry propagation, and a correctly rounded result. Cost in that paper
is a small multiple of naive summation; **not measured here**, and the port must be timed before any claim is made.
Python's `math.fsum` (Shewchuk's expansions) is an independent oracle for testing, and exact rational arithmetic
(`fractions.Fraction`) is a second.

Products in `Double`: the exact product is `hi + lo` by a fused multiply-add (`lo = fma(a, b, −hi)`), both added
exactly. On arm64 the library uses the fused product; on x86_64 it uses Dekker splitting
(`doubleWordArithmetic.swift`, README Q1 notes). Both are exact for finite non-overflowing products; the owner decision
"no libc call may decide a result" (`project_correctly_rounded_fma_software`) means the product split must not rely on a
libm `fma` that could differ by platform. Dekker splitting is pure arithmetic and is the portable choice.

### 6.3 Order and partition independence

Every addition into the state is exact integer arithmetic, so the state after a multiset of additions is the same in
any order (the window may be grown in a different sequence, but its contents are the same integers), and `merge` adds
integer arrays. The rounding happens once, at `value(rounded:)`, as a function of the exact integer. So both properties
hold by construction, and the tests check them anyway (section 10), because "by construction" has been wrong before.

### 6.4 Parallel reduction

```swift
func total(of amounts: [RealDecimal128], chunks: Int) async -> RealDecimal128 {
	await withTaskGroup(of: ExactSum<RealDecimal128>.self) { group in
		let size: Int = Swift.max(1, (amounts.count + chunks - 1) / chunks)
		for start in stride(from: 0, to: amounts.count, by: size) {
			let slice = amounts[start..<Swift.min(start + size, amounts.count)]
			group.addTask { ExactSum(slice) }
		}
		var whole = ExactSum<RealDecimal128>()
		for await part in group { whole.merge(part) }
		return whole.value
	}
}
```

The result is bit-identical for every value of `chunks` and every completion order. `ExactSum` is a value type with no
reference state (`[Int256]`-like storage is copy-on-write and not shared between tasks), so it is `Sendable` without
`@unchecked`.

## 7. Numerical contract

| property | `RealDecimal128` | `Double` |
|---|---|---|
| sum held exactly | yes, any count below `2^63`, any exponents | yes, any count below `2^63` |
| products held exactly | yes, subject to the headroom of 6.1 | yes, finite products that do not overflow |
| result | the exact sum rounded once by `rule` | the same |
| order and partition independent | yes, including the encoding | yes |
| equal to sequential sum | bit-identical whenever every sequential partial sum is exact | whenever every partial sum is exact |
| NaN in, or both infinities | `.nan` state; `value` is NaN; `checkedValue` throws `notANumber` | same |
| one kind of infinity | that infinity; `checkedValue` throws `infinite` | same |
| finite addends, sum beyond range | ±infinity (the IEEE rounding of that sum); `checkedValue` throws `beyondRange` | same |
| an overflowing product `a·b` of finite values | held exactly (decimal: the window is unbounded) | **held exactly** by splitting: `a·b` is outside `Double`'s range but its parts are scaled; open question 3 |

## 8. Module boundary, ABI and source compatibility

- New public types only; no existing signature changes. `kahanSum` stays; its documentation is corrected (open question 6).
- Lives in `BusinessMathKernels` with the money kernels, so BusinessMathDecimal still does not depend on BusinessMath.
- Generic library code that wants an exact sum for "whatever `T` is" uses the run-time seam
  (`T.self as? any ExactlySummable.Type`, out of line) and falls back to its **current** summation, unchanged, for any
  other type. That keeps `Double` bit-identical unless a function is deliberately switched (section 9).
- `Sequence.exactSum()` is a new extension method; no existing `exactSum` exists (`grep`, 2026-12-31), so no overload
  conflict.

## 9. Migration and CHANGELOG impact

Phase 1 is additive: `ExactSum`, `exactSum()`, the conformances. CHANGELOG "Added". No result changes.

Phase 2, **only with the owner's decision** per function: switch library loops (`cumulativeInterest` in `Double`,
`profitabilityIndex`, `mirr`'s sums, portfolio aggregation types) to the accumulator. Each switch changes `Double` bits
where the old sum rounded; it goes through the same audit as `MoneyRecurrencesAndCaching.md`, section 5 (a change table,
an oracle, a separate branch off `main`).

## 10. Test and evidence plan

- **Oracles:** Python `fractions.Fraction` (exact) and `decimal` with a context of 20,000 digits for decimal sums;
  `math.fsum` and `Fraction` for `Double`. Inputs drawn by SwiftDeterminism and committed (`feedback_no_unreproducible_measurement`).
- **Properties (each asserts bits, not tolerance):**
  - permutation: 1,000 seeded permutations of each fixture give one bit pattern;
  - partition: every chunk count from 1 to 64 and random merge orders give the same bits;
  - sequential identity: on fixtures where every partial sum is exact (cents, totals < 1e30), `ExactSum` equals the
    sequential `Decimal128` sum **in bitPattern**, cohort included;
  - correct rounding: equals the oracle's rounding under each of the five `FloatingPointRoundingRule` cases that
    Decimal128 supports.
- **Adversarial fixtures** (each must be able to fail; `feedback_fixture_cannot_fail`):
  - `[1e34, 1, −1e34]` in decimal and `[1e16, 1, −1e16]` in `Double`: naive gives 0, exact gives 1;
  - the STRESS.md portfolio (10,000 payments) against its committed exact sum (`portfolio-portfolio.txt`:
    3462051024377.76384436883449175530253279804658 for the exact sum of exact payments; the accumulator must reproduce
    the exact sum **of the type's results**, 3462051024377.7638443688344917554837894978…, rounded once to
    `3462051024377.763844368834491755484`. The sequential in-type sum recorded there is
    `3462051024377.763844368834491755455`, 29 units in the last place away, so this fixture can fail);
  - window extremes: the smallest subnormal and the largest finite value in one sum;
  - signed zeros, NaN payloads, both infinities, overflow to infinity and back down (`[max, max, −max]`: exact gives
    `max`, a sequential sum gives infinity).
- **Mutants:** drop the carry in the 256-bit add; use the first exponent instead of the smallest as preferred exponent
  (sequential-identity test must fail); round twice (once per merge); return `+0` for an all-`−0` sum.
- **Speed:** ns per add for 10^6 decimal amounts with cents (window of about 20) and for 34-digit payment results,
  against a plain `Decimal128` loop and `kahanSum`, on Starscream under the load gate. **No figure is claimed before this
  is run.**

## 11. Estimated gain

Not a speed proposal. ESTIMATE: an exact decimal sum costs 1x to 2x a naive `Decimal128` sum per addend (6.1); an exact
`Double` sum a small multiple of a naive one (literature figure, not measured). The gain is determinism (bit-identical
totals under any partition) and, for `Double`, the summation's own error (0.885 cents per 10,000 payments at 1e9 to
1e10, MEASURED above) going to at most half an ulp of the total.

## 12. Risks

| risk | effect | mitigation |
|---|---|---|
| 256-bit arithmetic cost higher than estimated | slower totals | measure before claiming; 192-bit buckets for sums without products (`2^79` additions of headroom) |
| Window memory on pathological inputs | 393 KB per accumulator | cap and refuse (open question 2) |
| DecimalAnnex unpacking API changes before 1.0 | accumulator breaks | the same accessors `ZivRounding.parts` uses; one place to fix |
| Users expect `ExactSum` for their own `Real` type | compile error | intended: no silent compensated fallback |
| Product headroom misjudged | wrong sum | 320-bit product buckets; a test that adds `2^30` products into one bucket in a long-running test target |

## 13. Alternatives considered

1. **Kahan / Neumaier compensated summation.** Cheap, accurate in practice, **order-dependent** and not exact; does not
   handle overflow (2.2). Rejected for the determinism goal; still the right tool for statistics where determinism is not
   required.
2. **Pairwise summation.** Error `O(log n)` but order-dependent. Rejected.
3. **A dense Kulisch accumulator over the whole decimal range** (base-10^18 limbs, 648 of them). Fixed 5 KB, no window
   management, but each add must multiply the coefficient by `10^(e mod 18)` and divide by `10^18` to spread it, and
   128-bit division is slow in software. Rejected in favour of exponent buckets, which need no multiplication at add
   time.
4. **Sum in `Wide` (100 digits).** Not exact (rounds at 100 digits) and 60 ns per add (MEASURED, `Wide` add/sub,
   README Q2 internal table, before the limb work). Rejected.
5. **Scaled-integer money (`ScaledIntegerMoney.md`).** Sums of `FixedMoney` in `Int128` minor units are exact and
   order-independent for free, with checked overflow. For amounts that are already at a fixed scale this is simpler
   and faster than `ExactSum`; `ExactSum` is for values with arbitrary exponents (rates times amounts, 34-digit results).
   They complement each other.

## 14. Adversarial review

**Strongest case for a different approach.** For decimal money at cent resolution the sequential sum is already exact
below about 1e32, so `ExactSum<RealDecimal128>` solves a problem most users never have; `FixedMoney` makes the common
case exact for free, and the uncommon case (34-digit intermediate results) is better fixed by rounding results to the
currency's minor unit before summing, which is what a ledger does anyway.

**Where this design is most likely wrong.** The window-of-buckets representation assumes a narrow exponent span; a
dataset that mixes rates (1e-8) and notionals (1e15) as products spans few exponents, but one that adds raw 34-digit
results across magnitudes could approach the worst case. And the cost of unpacking a `Decimal128` is assumed, not
measured.

**What an experienced critic would say.** "Exact summation in decimal is a determinism feature dressed as an accuracy
feature." Agreed, and the proposal now says so (2.1). It proceeds because determinism under parallel reduction is a
settlement requirement that nothing in the library meets today, and because the `Double` accumulator does improve
accuracy measurably.

## 15. Future directions

- An exact dot product API (`exactDot(_:_:)`) on top of `add(product:)`.
- Streaming integration: `ExactSum` as the reducer of the `Streaming` module's aggregates.
- A `Float192`-based fast path for reading the value when the window is narrow.

## 16. Open questions for the owner

1. Where does `Double`'s accumulator live: `BusinessMathKernels` (no BusinessMath dependency, usable by other packages)
   or `BusinessMath`?
2. Cap the decimal window (and throw `beyondRange`-like refusal) or let it grow to 393 KB?
3. An overflowing `Double` product: hold it exactly (more state) or refuse (`checkedValue` throws)?
4. Should `ExactSum` take a rounding rule at construction (a ledger's rule fixed once) or only at read time, as proposed?
5. Is `value` returning ±infinity on a beyond-range sum acceptable, given `checkedValue` exists, or should `value`
   itself be throwing?
6. `kahanSum`'s documentation claims overflow protection it does not have (2.2). Correct the documentation now, on its
   own, as a fix? (A one-line Swift test would confirm the Python transcription first.)
7. Is an MCP `sum_exact` tool wanted?

## 17. Documentation strategy

Narrative article: `ExactTotals.md` (when sums are already exact in decimal, when they are not, parallel reduction).
API docs on every public symbol, with the contract table of section 7.

## 18. ADR check

Reviewed ADR-001 to ADR-011: none applies. New ADR if adopted: **"Totals that must be deterministic use an exact
accumulator; compensated sums are for statistics"**, category architecture.
