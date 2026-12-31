# Design Proposal: Trading mode and settlement mode

**Status:** proposal, 2026-12-31. Documents only. Branch `agent/design-money`.
**Related:** `ClosedFormMoneyCore.md`, `ExactAccumulators.md`, `ScaledIntegerMoney.md`, `MoneyRecurrencesAndCaching.md`,
`MoneyCoreRoadmap.md`.

Every number is **MEASURED** (file cited) or **ESTIMATE** (basis stated).

---

## 1. Objective

The library is generic over `T: Real`, so a caller already has two modes by choosing a type: `Double` is fast and
approximate (**trading mode**: pricing, scenarios, optimisation, risk), `RealDecimal128` is slow and certified
(**settlement mode**: what is paid, booked and reported). This proposal designs the **boundary** between them:

1. explicit conversion points with stated rounding rules;
2. a reconciliation facility that recomputes in settlement mode (on a sample or on everything settled) and compares
   with the trading result under a derived tolerance, returning a `Result` and reporting breaches;
3. type-level prevention of `Double` amounts flowing silently into settlement functions;
4. a statement of what "both modes run the same algorithm" can and cannot mean after the other four proposals;
5. per function class, a tolerance that can be defended from measurement;
6. an honest list of what none of this guarantees.

## 2. Motivation (MEASURED)

### 2.1 How far the modes are apart today (`…/2026-12-29_decimal_measure/stress/stress-summary.csv`, STRESS.md)

Maximum error of each type's result against mpmath at 160 digits, in units in the last place of that result, over
1,000 instruments per notional and seven notionals:

| function | RealDecimal128 max ulps | Double max ulps |
|---|---|---|
| futureValue / presentValue | 5.154 / 5.116 | 1,181 / 1,129 |
| payment | 2.031e6 | 6.574e6 |
| interestPayment | 9.844e33 | 8.919e15 |
| npv | 46.63 | 91.02 |
| bondPrice | 21.73 | 77.26 |
| irr (rate) | 1.495e4 | 1,264 |
| mirr | 4.512e4 | 7,220 |
| pow(1 + r, y) / pow(x, y) | 1.198 / 1.292 | 532.5 / 204.3 |

And the aggregate: **10,000 payments at notionals 1e9 to 1e10, summed in each type in draw order: decimal 1.5e-17
cents from the true aggregate, `Double` 40.27 cents** (`stress/portfolio-portfolio.txt`). The `Double` per-instrument
errors summed to 2,421.6 cents in absolute value; they mostly cancelled.

Two lessons. In the realistic band the modes differ in cents only through `Double`; and today **both** modes share
formula defects (the payment and balance cancellation), so a reconciliation run today would compare two wrong answers in
the catastrophic cases and could pass them.

### 2.2 How fast the modes are apart today (`…/2026-12-29_decimal_measure/summary/functions.csv`)

Decimal over `Double`: payment 182x, interestPayment 210x, npv(20) 134x, irr 10.9x, a 360-period schedule 65x,
bondPrice 5.7x (MEASURED). `ClosedFormMoneyCore.md` estimates payment at 0.55 to 0.75 µs and npv(20) at 0.8 to 1.5 µs
(ESTIMATE), roughly 40x to 55x and 5x to 9x `Double`. Settlement mode will remain markedly slower, which is why it is a
mode and not a default.

### 2.3 Where the boundary leaks today

- `RealDecimal128(shortest:)` (`RealDecimal128.swift:64`) is the only `Double` to decimal conversion, and it is
  explicit. Good.
- `RealDecimal128.doubleValue` (`:69-74`) is the only way back; it parses the decimal string, which Swift rounds
  correctly. Good.
- Library types that are still `Double`-only, so a settlement pipeline that touches them drops to `Double` without a
  type error at the boundary but with a conversion somewhere in user code: `DebtInstrument` (principal, rate and
  schedule are `Double`, `Financial Statements/DebtInstrument.swift:43-46`), and statistics, sampling, forecasting,
  formatting and the randomised optimisers, which still require `BinaryFloatingPoint` (`project/master_plan.md:79`).
- Generic user code can be instantiated in either type, so the same function name means either mode, chosen by
  inference. A literal-heavy call site (`payment(presentValue: 250000, rate: 0.005, periods: 360)`) infers `Double`.

## 3. Goals and non-goals

**Goals:** the six items of section 1.

**Non-goals**

- Making `Double` certified. `MoneyRecurrencesAndCaching.md` (C3) fixes `Double`'s formula defects; it remains binary
  floating point.
- Real-time alerting infrastructure. The facility returns values and reports; wiring them to a pager is the caller's.
- Settlement for the `Double`-only areas listed in 2.3. They are listed as outside settlement mode until made generic.

## 4. Proposed architecture

- `BusinessMathDecimal/Settlement/`: the `Settlement` namespace (`ScaledIntegerMoney.md`, section 7.3), the
  reconciliation types below, and the unavailable `Double` overloads (section 6). In BusinessMathDecimal because they
  need `RealDecimal128` and the certified kernels; they need nothing from BusinessMath except through the kernel seam.
- `BusinessMath`: no change, except `DualModeComputation` (section 7.2), which lives in `BusinessMathKernels` so user
  models written against BusinessMath can adopt it.

## 5. Conversion points and their rules

| from | to | API | rule |
|---|---|---|---|
| decimal text (a file, a database) | settlement | `RealDecimal128(_:)` (`LosslessStringConvertible`), `FixedMoney` from decimal | exact, or `nil` |
| decimal text | trading | `Double(_:)` | correctly rounded by Swift's parser |
| `Double` | settlement number | `RealDecimal128(shortest:)` | the shortest round-tripping decimal (at most 17 digits) |
| `Double` | settlement amount | `FixedMoney(exactBinary:…rounding:)` or `FixedMoney(shortestDecimal:…rounding:)` | one named reading, one named rounding (`ScaledIntegerMoney.md`, 5.3) |
| settlement | trading | `RealDecimal128.doubleValue`, `FixedMoney.approximateDouble` | correctly rounded to nearest; lossy beyond 17 digits |
| settlement result | settlement amount | `Settlement.*` functions with a rounding rule | exactly one rounding from the exact value |

**Rule of the boundary:** settlement inputs come from decimal text or from settlement values. A `Double` enters
settlement only through one of the two named `FixedMoney` initialisers or `RealDecimal128(shortest:)`, each of which
appears in code review as a deliberate act. The recommendation for systems of record is to keep the original decimal
text of every input and convert from that, never from a `Double` that was parsed from it.

## 6. Type-level prevention

Swift already prevents mixing within one call: `payment(presentValue: someDouble, rate: someDecimal, …)` does not
type-check. The leak is a `Double` value converted to decimal somewhere earlier, or a settlement computation instantiated
at `Double` by inference. Three layers:

1. **Settlement entry points take settlement types only.** `Settlement.payment(presentValue: FixedMoney, rate:
   RealDecimal128, …)` and its siblings. `Double` is not a parameter type anywhere in the namespace.
2. **Unavailable overloads that teach.** For each settlement function, an overload with `Double` in the amount and rate
   positions, marked unavailable, so the compiler error names the fix:

   ```swift
   @available(anyAppleOS 26.0, *)
   extension Settlement {
   	@available(*, unavailable, message: "Settlement takes FixedMoney amounts and RealDecimal128 rates. Convert a Double with FixedMoney(exactBinary:currency:rounding:) or FixedMoney(shortestDecimal:currency:rounding:), or keep the original decimal text.")
   	public static func payment(
   		presentValue: Double, rate: Double, periods: Int, rounding rule: MoneyRounding
   	) -> FixedMoney { fatalError("unavailable") }
   }
   ```

   These live inside a namespace, so the global overload sets the type checker searches do not grow. (The body is never
   compiled into a call; `fatalError` in an unavailable declaration is the standard idiom. If the quality gate flags it,
   the overloads are dropped and layer 1 alone remains.)
3. **An optional quality-gate rule** for code bases that mark settlement modules: no `RealDecimal128(shortest:)`, no
   `.doubleValue`, no `Double` stored properties in types that conform to a marker protocol `SettlementRecord`. This is
   a checker in quality-gate-swift, not library code; it is a suggestion to the owner (open question 5).

A phantom "provenance" wrapper (`FromTrading<T>`) that taints every value derived from a `Double` was considered and is
rejected in section 13.

## 7. Reconciliation

### 7.1 What is compared

For one instrument: the trading result (`Double`, from the generic functions) and the settlement result (decimal, from
the certified kernels), on the **same decimal inputs**, with `Double` reading them correctly rounded. The decimal result
is the correctly rounded exact value (after `ClosedFormMoneyCore.md`), so the comparison measures the trading result's
error, not a difference between two approximations.

### 7.2 API

```swift
// Module BusinessMathKernels.

/// A computation written once, run in either mode.
///
/// Because `evaluate` is generic, both modes run the same Swift source; which algorithm each `T` takes below the
/// library's public functions is section 8's subject.
public protocol DualModeComputation: Sendable {
	/// A name for reports.
	var name: String { get }
	/// The class whose derived tolerance applies.
	var functionClass: MoneyFunctionClass { get }
	func evaluate<T: Real & Sendable>(_ inputs: DualModeInputs, as type: T.Type) throws -> T
}

/// Named decimal inputs, handed to each mode in its own type.
public struct DualModeInputs: Sendable {
	/// Inputs as decimal text, exactly as recorded.
	public init(_ decimalText: [String: String]) throws(DualModeError)
	/// The input in `T`: exact for the settlement type, correctly rounded for `Double`.
	public func value<T: Real & Sendable>(_ name: String, as type: T.Type) throws(DualModeError) -> T
	/// The stable identity used for sampling decisions.
	public var identity: String { get }
}

public enum DualModeError: Error, Sendable, Equatable {
	case missingInput(String)
	case notDecimal(String)
	/// The type is neither `Double` nor a settlement type this module knows.
	case unsupportedType(String)
}

public enum MoneyFunctionClass: String, Sendable, CaseIterable, Codable {
	/// pv, fv, annuity values: products and quotients of growth factors.
	case growth
	/// payment.
	case payment
	/// interest, principal, balances, cumulative sums.
	case balance
	/// npv, npvExcel and any sum of discounted terms.
	case discountedSum
	/// bond price.
	case bondPrice
	/// irr, yield: roots of a solver.
	case root
	/// a total of many amounts.
	case total
}

// Module BusinessMathDecimal.

/// When a trading result disagrees with its settlement recomputation by more than is defensible.
public struct ReconciliationTolerance: Sendable, Equatable, Codable {
	/// Allowed error in units of `2^-52` of the exact value, times the condition factor below.
	public var ulps: Double
	/// Multiply `ulps` by the class's condition number (1 if `false`).
	public var conditionScaled: Bool
	/// An optional business tolerance in currency units (a policy, not numerics): breach also if exceeded.
	public var currencyUnits: RealDecimal128?
	/// The tolerance derived from the committed measurement for `functionClass` (section 9).
	public static func derived(for functionClass: MoneyFunctionClass) -> ReconciliationTolerance
}

/// Which instruments are recomputed.
public enum ReconciliationSampling: Sendable, Equatable {
	case all
	/// A deterministic fraction: an instrument is chosen when a keyed hash of its `identity` and `key` falls below
	/// `fraction`. Order-independent and reproducible: the same book and key choose the same instruments.
	case fraction(Double, key: UInt64)
}

public struct ReconciliationBreach: Error, Sendable, Equatable {
	public let computation: String
	public let identity: String
	public let trading: Double
	public let settlement: RealDecimal128
	/// `|trading − settlement|`, exactly (the `Double` converted exactly to decimal first).
	public let difference: RealDecimal128
	public let allowed: RealDecimal128
	public let functionClass: MoneyFunctionClass
}

public struct Reconciled: Sendable, Equatable {
	public let trading: Double
	public let settlement: RealDecimal128
	/// `difference / allowed`: below 1 passes. Reported so drift is visible before it breaches.
	public let ratio: Double
}

public struct ReconciliationReport: Sendable, Equatable {
	public let checked: Int
	public let skippedBySampling: Int
	public let breaches: [ReconciliationBreach]
	/// The largest `ratio` seen, and where.
	public let worstRatio: Double
	public let worstIdentity: String?
	/// Errors thrown by either mode (a refusal in one mode and a value in the other is itself reported here).
	public let failures: [String: String]
}

@available(anyAppleOS 26.0, *)
public struct Reconciler: Sendable {
	public init(sampling: ReconciliationSampling, tolerance: ((MoneyFunctionClass) -> ReconciliationTolerance)? = nil)
	/// Runs one instrument in both modes. `.success` when within tolerance (or not sampled: `nil` settlement).
	public func reconcile<C: DualModeComputation>(_ computation: C, _ inputs: DualModeInputs)
		-> Result<Reconciled?, ReconciliationBreach>
	/// Runs a book. Deterministic: the same book, key and library give the same report, bit for bit, in any order.
	public func reconcile<C: DualModeComputation>(_ computation: C, book: [DualModeInputs]) async -> ReconciliationReport
}
```

The book-level call uses a `TaskGroup` over chunks and `ExactSum`-style order-independent aggregation of its counts and
worst ratio (a max is order-independent already). Breach details contain amounts; any logging the caller adds should
mark them `.private` (the project's logger privacy rule).

### 7.3 A refusal in one mode

If one mode throws and the other returns a value (for example `irr` converges in decimal and not in `Double`), that is
reported in `failures`, never treated as agreement. If both throw the same `BusinessMathError` case, that is agreement.

## 8. "Both modes run the same algorithm": what can be promised

After `ClosedFormMoneyCore.md`, decimal results come from certified kernels and `Double` results from the generic
formulas. They are **not** the same sequence of operations. What can be promised, and tested:

1. **The same definition.** Each public money function defines one mathematical quantity of its inputs (formula, timing
   convention, day count, edge cases). Both modes compute that quantity: decimal correctly rounded, `Double`
   approximately. This is the promise that matters for reconciliation, and it is what section 9's tolerances measure
   against.
2. **The same edge behaviour.** For every function, one table of edge cases (rate exactly zero, `periods <= 0`, NaN and
   infinite inputs, `rate <= −1`, annuity due period 1, empty cash flows, same-sign flows) whose outcome (value, NaN,
   throw and which error case) is asserted **identically** for both types by one parameterised test. A difference is a
   defect in one mode. Today this would catch, for instance, any branch taken on `T.radix`.
3. **The same formula family**, if the owner adopts option C3 of `MoneyRecurrencesAndCaching.md`: `Double` uses the same
   stable forms the kernels certify, so the two differ only by rounding. Under C1 they would differ in conditioning, and
   reconciliation would (correctly) breach in the cancellation regions.
4. **The same source for user models**: `DualModeComputation.evaluate` is generic, so a user's model is one function.

What cannot be promised: that the operation sequences match, that `Double` results are reproducible across platforms
(the money transcription measured 2 of 7,000 payment and 8 of 7,000 interest results differing in the last bit between
macOS libm and glibc, `…/2026-12-31_money_recurrences/README.md`; ESTIMATE that the same holds in the library itself,
since the transcription matched the library bit for bit elsewhere), or that a model which calls a `Double`-only API
runs in settlement mode at all.

## 9. Defensible tolerances per class

Method (`development-guidelines/rules/correct_answers.md`, section 2): measure the worst case on the committed inputs,
set the bar at a stated multiple above it, write the table into the code as provenance, never trim a bar to pass.

The tolerance compares the trading result with the exact value, so it is `Double`'s error budget. Two parts: the input
rounding (a `Double` rate is off by up to `2^-53` relative, and the result's sensitivity to the rate is the condition
number `κ`) and the algorithm's own error. Hence the condition-scaled form `allowed = ulps · κ · 2^-52 · |exact|`, with
`κ` per class:

| class | condition number `κ` (input rounding of the rate) | measured worst, `Double` (source) | proposed `ulps` (3x headroom) |
|---|---|---|---|
| growth (pv, fv) | `1 + n·r/(1 + r)` | 1,181 ulps (STRESS, futureValue, unscaled) | to be fitted: worst of `error/κ` on the stress inputs, times 3 |
| payment | `1 + n·r/(1 + r)·g/(g − 1)` | **today: 6.574e6 ulps; stable form: 3.391 ulps** (`…/2026-12-31_money_recurrences`, ulps of the exact value) | after C3: fitted as above. **Before C3, no tolerance is defensible**: the formula's own error is unbounded as `r·n → 0` |
| balance (interest, principal, cumulative) | `1 + n·r/(1 + r)` (dominant) | today 8.919e15; stable 288.9 | after C3 only |
| discounted sum (npv) | `Σ|c_t|v^t / |npv|` (cancellation), plus `Σ t·|c_t|v^t / |npv|` for the rate | 91.02 ulps (STRESS) | fitted on `error/κ`; absolute form, since `npv` near zero has no useful relative bound |
| bond price | as growth, with the coupon count | 77.26 ulps (STRESS) | fitted |
| root (irr, yield) | none: the solver's tolerance dominates | 1,264 ulps (STRESS); the default convergence tolerance is `sqrt(ulpOfOne)` relative to `max(|rate|, 1)`, about 1.5e-8 (`IRR.swift:132`) | `allowed = 3 · sqrt(ulpOfOne) · max(|rate|, 1)` in rate units, or the caller's own tolerance |
| total (sum of `N` results) | `Σ|x_i| / |Σx_i|` | 40.27 cents on 3.46e12 over 10,000 terms (STRESS portfolio), against a no-cancellation bound of 2,421.6 cents | `allowed = ulps_component · Σ|x_i| · 2^-52 + N · 2^-53 · Σ|x_i|`: per-instrument budget plus the summation's own `N·u` |

The fitted constants do not exist yet; producing them is the first task of this proposal's implementation (section 10).
**The one tolerance that can be stated today** is the root class, because it is the solver's own documented tolerance,
not a rounding budget.

A business tolerance (for example half a cent per instrument) is a separate, optional check (`currencyUnits`). It is
policy: the numerics say what `Double` can do; the business says what it will accept.

## 10. Test and evidence plan

- **Fitting the tolerances:** run the trading functions on the committed stress inputs (and a 360/1,200-period extension),
  compute `error/κ` per class against the existing oracle, take the worst, multiply by 3, commit the table and the
  script. A second seed (a new SwiftDeterminism draw, committed) must not breach the fitted bars; if it does, the bar was
  fitted on too few inputs and is re-fitted on both, never trimmed.
- **Edge-behaviour parity test** (section 8, item 2): one parameterised test over every money function and both types.
- **Reconciler:** breaches detected on planted errors (a `DualModeComputation` that adds one ulp times `2·ulps·κ` to the
  `Double` result must breach; one that adds half of the allowed amount must not); determinism of the book report under
  shuffles and chunk counts; sampling reproducible for a key and independent of book order.
- **Type-level prevention:** a compile-failure test (a test target or a script that compiles a snippet and expects the
  unavailable-overload diagnostic text).
- **Mutants:** compare against the `Double` result converted with `shortest` instead of exactly (the difference must be
  exact); compute `κ` without the `g/(g − 1)` factor (payment near `r·n → 0` must then breach under the fitted bar);
  treat a one-sided throw as agreement.

## 11. Migration and CHANGELOG

Additive: "Added" for the reconciliation types, the `Settlement` namespace and the unavailable overloads. No result
changes. A DocC article (section 15).

## 12. What this does NOT guarantee

- **A passing reconciliation does not mean both results are right.** Both modes compute the same definition; if the
  definition is wrong (a wrong day count, a wrong annuity-due convention, the `interestPayment` defect for `.due` that
  `Payment.swift:216-220` records was fixed in both types at once), they agree on the wrong answer. "Test and code wrong
  together" applies to modes too.
- **Sampling misses thin regions.** The catastrophic regions are narrow (payment's needs `r·n` of order 1e-4 or less).
  A 1% sample of a book with one such instrument misses it 99 times in 100. Use `.all` for anything settled.
- **Certification is of the inputs as given.** If a rate was computed in `Double` (`0.05/12`) and then converted, the
  settlement result is the correctly rounded value for that rounded rate, not for the contract's rate. Keep decimal text.
- **Range.** `RealDecimal128` stops resolving cents at about 1e32 (STRESS.md); `FixedMoney` at about 1.7e36 at scale 2.
  Beyond, settlement mode cannot represent the cent.
- **Coverage.** Functions without a certified kernel (`xirr`, day-count fractions, every `Double`-only type in 2.3)
  run their generic code in decimal (often to a few ulps, not certified) or not at all.
- **`Double` reproducibility.** Trading results may differ in the last bit between platforms (section 8). Reconciliation
  absorbs this; bit-for-bit trading replay across machines is not promised.
- **Speed.** Settlement mode is tens of times slower than trading mode even after the kernels (ESTIMATE, 2.2).
- **The tolerances are measured, not proved.** A future input outside the fitted set can breach a correct `Double`
  computation. That is the intended failure: it is reported, not hidden.

## 13. Alternatives considered

1. **A runtime mode flag** (`BusinessMath.mode = .settlement`). Global mutable state, invisible at call sites, and the
   type already says which mode a value is in. Rejected.
2. **A provenance wrapper** (`FromTrading<T>`) on every value derived from `Double`. Strong, but every arithmetic
   operator, every collection and every generic function would need to handle it; the cost falls on every user for a
   leak that named conversions already make visible. Rejected; layer 3 of section 6 (a quality-gate rule) gives most of
   the benefit at no API cost.
3. **Reconcile against a `Double` re-run of the same code at higher precision** (double-double). Cheaper than decimal,
   but it certifies nothing about decimal rounding, which is what settlement means. Rejected.
4. **No tolerances: report every difference.** Every `Double` result differs; the report would be all noise. Rejected.

## 14. Adversarial review

**Strongest case for a different approach.** Skip reconciliation entirely: compute everything that is settled in
settlement mode, and nothing else needs reconciling. Trading-mode figures are estimates by definition; comparing them
with settled figures adds a monitoring system whose only alarms (until C3) would be the known formula defects.

**Where this design is most likely wrong.** The condition-number tolerances assume the dominant `Double` error is the
input rounding of the rate amplified by `κ`; for the balance class at large `L` the stable form's residual is
`log1p`'s error times `L`, which has the same shape, but the `npv` class's κ may be the wrong model when cancellation and
rate sensitivity combine. The fit will show it.

**What an experienced critic would say.** "Reconciliation is useful exactly where trading and settlement are computed by
different systems; inside one library it mostly tests the library against itself." Partly true. It proceeds because the
two modes are different algorithms after the kernels, because the stress test showed `Double` 40 cents off on a
portfolio, and because users do build trading models in `Double` and settle elsewhere; a facility that says by how much
they differ, with a defensible bar, is what turns "roughly the same" into a number.

## 15. Documentation strategy

Narrative article required: `TradingAndSettlement.md`: choosing a mode, converting at the boundary, reconciling, the
tolerance table and its provenance, and section 12 verbatim.

## 16. Open questions for the owner

1. Is the boundary to be enforced by types only (layers 1 and 2) or also by a quality-gate rule (layer 3)?
2. Default sampling for `Reconciler`: none (callers must choose), `.all`, or a fraction?
3. Should reconciliation wait for C3 (`MoneyRecurrencesAndCaching.md`)? Before it, payment and balance classes have no
   defensible tolerance, and the facility would mostly report the known defect.
4. `DebtInstrument` and the other `Double`-only types: in scope for settlement mode in 3.x, or documented as trading
   only?
5. Is an MCP tool for reconciliation wanted (inputs as decimal text, a function name, both results and the ratio back)?
6. The unavailable overloads use `fatalError` in an unavailable body; acceptable under the coding rules, or drop layer 2?

## 17. ADR check

Reviewed ADR-001 to ADR-011: none applies. New ADR if adopted: **"Mode is the type; the boundary is explicit conversion;
reconciliation compares against the certified value with condition-scaled, measured tolerances"**, category api.
