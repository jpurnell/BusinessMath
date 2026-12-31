# Design Proposal: A scaled-integer money type (`FixedMoney`)

**Status:** proposal, 2026-12-31. Documents only. Branch `agent/design-money`.
**Related:** `ClosedFormMoneyCore.md` (rates and compounding), `ExactAccumulators.md` (sums at arbitrary exponents),
`TradingAndSettlementModes.md` (where this type sits in settlement mode), `MoneyCoreRoadmap.md`.

Every number is **MEASURED** (file cited) or **ESTIMATE** (basis stated).

---

## 1. Objective

An amount type that holds a whole number of **minor units at a fixed, explicit scale** in a 128-bit signed integer,
with arithmetic that is exact or refuses (never wraps, never rounds silently), and with **every rounding named by an
accounting rule at the call site**. It is the type of ledger amounts, invoices and settlement figures: the inputs and
outputs of the money functions, not the type they compute in.

## 2. Motivation

### 2.1 What `RealDecimal128` does not give a ledger

`RealDecimal128` is a floating-point decimal type. For amounts that is mostly what one wants, with three exceptions:

1. **Silent rounding at 34 digits.** A `Decimal128` sum whose exact value needs a 35th digit rounds, and nothing
   reports it. At cent resolution that happens once a total passes about 1e32 (STRESS.md, "Where 34 digits stop
   resolving cents", MEASURED: "A result's last place exceeds one cent once the result is ≥ 1e32 currency units"). A
   ledger would rather be told.
2. **No fixed scale.** `1.0`, `1.00` and `1.000` are equal and encode differently (cohorts; `TRIG_FAST_PATH.md` 5a and
   `DecimalFastPath.swift:226-236` show how much care the library already spends on this). An invoice amount has
   exactly two places in USD and zero in JPY, by rule, and arithmetic should keep it so.
3. **No rounding policy.** `Decimal128` arithmetic rounds half to even at 34 digits. Accounting rounds at the minor
   unit, by a rule that differs by jurisdiction and purpose (half up for many retail prices, half even for many
   aggregations, down for some tax computations), and the rule is part of the contract, not an implementation detail.

### 2.2 What the stress test says about recurrences (MEASURED, `…/2026-12-29_decimal_measure/STRESS.md`, section 3)

A user who builds a schedule by `balance ← balance + balance·r − payment` in `RealDecimal128` multiplies the payment's
rounding error by `g_n`: the final balance is not zero to the cent in 33 of 908 cases at 1e6 and 813 of 898 at 1e30.
A **ledger schedule** is not that computation: it rounds each period's interest to the minor unit by a stated rule,
carries the balance exactly in minor units, and lets the last payment absorb the residue. In integers that recurrence
is the *definition*, exact by construction, and has no error to amplify. `FixedMoney` makes it the natural thing to
write.

### 2.3 Today

The library has no amount type. `Entity.currency` is an optional ISO 4217 code string
(`Financial Statements/Entity.swift:156-159`), and formatting takes a currency code (`extensionFormatted.swift`).
Amounts are `Double` or `T: Real`.

## 3. Goals and non-goals

**Goals**

- Exact `+`, `−`, negation, multiplication by an integer, comparison, hashing: in minor units, refusing on overflow.
- Exactly **one** rounding whenever a non-integer factor enters (a rate, a ratio, a conversion), by an explicit
  `MoneyRounding` rule.
- Allocation (split by count or by ratios) that sums exactly to the original.
- Conversions to and from `RealDecimal128` and `Double` with stated, non-silent rules.
- Composition with the certified money kernels so that `payment` in `FixedMoney` is the exact payment rounded **once**
  to the minor unit, not rounded to 34 digits and then again to cents (section 7.3).

**Non-goals**

- Conforming to `Real`, `FloatingPoint` or `Numeric`. Money is not closed under division, `exp`, or multiplication by
  money; pretending otherwise is how silent rounding gets in. `FixedMoney` conforms to `AdditiveArithmetic`-like
  semantics only through its own throwing methods (section 5.2).
- Foreign exchange. Converting currencies is a rate times an amount, rounded once; the type supports that operation, but
  rate sourcing and triangulation are out of scope.
- A currency table. ISO 4217 minor units are data with their own maintenance; the type takes the scale explicitly
  (open question 2).

## 4. Proposed architecture

- `BusinessMathKernels/FixedMoney.swift`: `Currency`, `FixedMoney`, `MoneyRounding`, `MoneyError`, integer arithmetic.
  Pure integer code; no DecimalAnnex, so it builds on every supported toolchain.
- `BusinessMathDecimal/FixedMoney+Decimal.swift`: conversions to and from `RealDecimal128`, multiplication by a
  decimal rate, and the `Settlement` namespace of money functions that call the certified kernels (section 7).
- No change to BusinessMath's generic functions.

**Platform note.** Swift's `Int128` needs macOS 15 / iOS 18 and later on Apple platforms; the package's floor is
macOS 14 / iOS 17 (`Package.swift:281-286`). Either `FixedMoney` carries `@available(macOS 15, iOS 18, tvOS 18,
watchOS 11, visionOS 2, *)` (it is used with `RealDecimal128`, which already needs OS 26), or it stores a
`(high: Int64, low: UInt64)` pair of its own. Open question 1.

## 5. API surface

### 5.1 Types

```swift
/// A currency: an ISO 4217 alphabetic code and the number of decimal places of its minor unit.
public struct Currency: Sendable, Hashable, Codable {
	public let code: String
	/// Decimal places of the minor unit: 2 for USD and EUR, 0 for JPY, 3 for KWD. From 0 to 18.
	public let minorUnitDigits: Int
	/// Refuses a code that is not three ASCII capital letters, or digits outside 0...18.
	public init(code: String, minorUnitDigits: Int) throws(MoneyError)
}

/// How an exact value is brought to the nearest representable amount.
public enum MoneyRounding: Sendable, Hashable, Codable, CaseIterable {
	/// Half to even (banker's rounding).
	case halfEven
	/// Half away from zero (commercial rounding).
	case halfAwayFromZero
	/// Half toward zero.
	case halfTowardZero
	/// Toward zero (truncation).
	case towardZero
	/// Away from zero.
	case awayFromZero
	/// Toward +infinity.
	case up
	/// Toward −infinity.
	case down
	/// Refuse any value that is not already exact at the scale.
	case exactOnly
}

public enum MoneyError: Error, Sendable, Equatable {
	case overflow(operation: String)
	case currencyMismatch(Currency, Currency)
	case scaleMismatch(Int, Int)
	case inexact(operation: String)
	case notFinite
	case invalidCurrency(code: String, minorUnitDigits: Int)
	case divisionByZero
	case negativeRatio
}

/// A whole number of units at `10^-scale` of a currency, in a 128-bit signed integer.
///
/// The value is `units × 10^-scale`. `scale` defaults to the currency's minor unit and may be larger
/// (sub-minor accrual, e.g. 6 places for interest accrued on USD). The range at scale 2 is about ±1.7e36 currency units.
public struct FixedMoney: Sendable, Hashable, Codable, Comparable {
	public let currency: Currency
	public let units: Int128
	public let scale: Int

	public init(units: Int128, currency: Currency)
	public init(units: Int128, currency: Currency, scale: Int) throws(MoneyError)
	public static func zero(_ currency: Currency) -> FixedMoney
}
```

`Hashable` and `Equatable` compare `(currency, units, scale)` after bringing both to the larger scale; so `1.0 USD`
at scale 1 and `1.00 USD` at scale 2 are equal and hash equally (the hash is of the value normalised by removing
trailing zero units). `Comparable` across currencies is a programmer error: `<` traps on a mismatch, and
`compare(_:) throws(MoneyError)` is the recoverable form.

### 5.2 Arithmetic

```swift
extension FixedMoney {
	// Exact or refuse.
	public func adding(_ other: FixedMoney) throws(MoneyError) -> FixedMoney
	public func subtracting(_ other: FixedMoney) throws(MoneyError) -> FixedMoney
	public func multiplied(by count: Int) throws(MoneyError) -> FixedMoney
	public var negated: FixedMoney { get }  // cannot overflow except at Int128.min, which init refuses

	/// Operators trap on overflow or mismatch, as Swift's integer operators trap on overflow.
	public static func + (lhs: FixedMoney, rhs: FixedMoney) -> FixedMoney
	public static func - (lhs: FixedMoney, rhs: FixedMoney) -> FixedMoney
	public static prefix func - (operand: FixedMoney) -> FixedMoney

	/// The same value at a larger scale (exact), or at a smaller one by `rule`.
	public func rescaled(to scale: Int, rounding rule: MoneyRounding) throws(MoneyError) -> FixedMoney

	/// Splits into `parts` amounts that differ by at most one unit and sum exactly to `self`.
	/// The extra units go to the first parts (stated, deterministic).
	public func split(into parts: Int) throws(MoneyError) -> [FixedMoney]

	/// Allocates by non-negative whole-number ratios with the largest-remainder method; the parts sum exactly to `self`.
	/// Ties in remainder go to the earlier ratio.
	public func allocated(by ratios: [Int]) throws(MoneyError) -> [FixedMoney]
}

extension Sequence where Element == FixedMoney {
	/// The exact total, or a refusal on overflow or a currency mismatch. Order-independent (integer addition).
	public func total(in currency: Currency) throws(MoneyError) -> FixedMoney
}
```

`+` and `-` exist because ledger code reads badly without them, and they trap rather than wrap: the same contract as
`Int`. The project's no-force-unwrap rule is about recoverable failures; overflow at 1.7e36 currency units is a
programmer error in the way `Int` overflow is, and code that can reach it uses `adding(_:)`.

### 5.3 Conversions (in BusinessMathDecimal)

```swift
@available(anyAppleOS 26.0, *)
extension FixedMoney {
	/// Exact conversion, or `nil` if `value` has more decimal places than `scale` or is out of range or not finite.
	public init?(exactly value: RealDecimal128, currency: Currency, scale: Int? = nil)
	/// One rounding of `value`'s exact decimal value to the scale.
	public init(_ value: RealDecimal128, currency: Currency, scale: Int? = nil, rounding rule: MoneyRounding) throws(MoneyError)
	/// Exact when `|units| < 10^34` (every `FixedMoney` up to about 1e32 currency units at scale 2); `nil` otherwise.
	public var exactDecimal: RealDecimal128? { get }
	/// The value rounded half to even to 34 digits; equal to `exactDecimal` wherever that exists.
	public var decimal: RealDecimal128 { get }

	/// Multiplies by a decimal factor (a rate, a price, an exchange rate) with exactly one rounding.
	/// The product `units × coefficient × 10^exponent` is formed exactly in 256-bit integers, then rounded to `scale`.
	public func multiplied(by factor: RealDecimal128, rounding rule: MoneyRounding) throws(MoneyError) -> FixedMoney
	/// Converts into another currency at `rate`, one rounding, the target's minor unit.
	public func converted(to target: Currency, rate: RealDecimal128, rounding rule: MoneyRounding) throws(MoneyError) -> FixedMoney
}

extension FixedMoney {
	/// One rounding of the **exact binary value** of `value`: `0.1` is 0.1000000000000000055511151231257827…,
	/// so `FixedMoney(1.005, …, rounding: .halfAwayFromZero)` at cents is 1.00, because the double nearest 1.005 is below it.
	public init(exactBinary value: Double, currency: Currency, scale: Int? = nil, rounding rule: MoneyRounding) throws(MoneyError)
	/// One rounding of the shortest decimal string that round-trips `value` (what `print` shows): 1.005 becomes 1.01
	/// under `.halfAwayFromZero`. For data that was decimal before it was a double.
	public init(shortestDecimal value: Double, currency: Currency, scale: Int? = nil, rounding rule: MoneyRounding) throws(MoneyError)
	/// Nearest `Double`: exact for `|units| ≤ 2^53` and a scale whose power of ten keeps it so; approximate otherwise.
	public var approximateDouble: Double { get }
}
```

There is deliberately **no** `init(_ value: Double)` without a rule and without a stated reading of the double: the two
readings differ at exactly the values that matter (1.005), and choosing one silently is the defect this type exists to
prevent.

## 6. Numerical contract

| operation | result |
|---|---|
| `adding`, `subtracting`, `multiplied(by: Int)`, `total` | exact; `MoneyError.overflow` if `|units|` would exceed `Int128.max` |
| `+`, `-` | exact; trap on overflow or currency/scale mismatch |
| `rescaled(to:)` up | exact; overflow refused |
| `rescaled(to:)` down, `multiplied(by: RealDecimal128)`, `converted`, `init(_:rounding:)` | the exact value rounded **once** by the rule; `.exactOnly` throws `inexact` instead of rounding |
| `split`, `allocated` | parts sum exactly to the original; each part within one unit of its exact share (largest remainder) |
| conversions from NaN or ±infinity | `MoneyError.notFinite` |
| `exactDecimal` | exact or `nil`, never rounded |

Range: `Int128` holds `|units| ≤ 1.7014e38`. At scale 2 that is 1.7e36 currency units; at scale 6, 1.7e32; at scale 18,
1.7e20. Every amount `RealDecimal128` resolves to the cent (below about 1e32) fits at scale 2 and up to about 6.

## 7. Composition with the closed-form core

### 7.1 What `FixedMoney` cannot do

It has no rates, no compounding, no powers, no logarithms, no division by an amount. A payment, a present value, a
discount factor or an interest accrual over a fraction of a year is a real number that does not terminate in decimal.
Those are computed in `RealDecimal128` (or in `Double`, in trading mode), and the result is brought to `FixedMoney` by
one rounding.

### 7.2 The double-rounding hazard

The obvious composition is `FixedMoney(payment(pv.decimal, r, n), rounding: .halfEven)`: certify the 34-digit
payment, then round it to cents. That is **two roundings**. When the exact payment lies within half a 34th-digit unit
of a half-cent, the 34-digit rounding can land exactly on the half-cent and the second rounding then goes the way the
first chose, not the way the exact value lies. Example shape: exact `123.4549999999999999999999999999999 7…` rounds to
34 digits as `123.4550000000000000000000000000000`, then half-even to cents gives `123.46`; the exact value rounds to
`123.45`. The chance per result is of order `10^-32` (ESTIMATE: the share of 34-digit values within one 34th-digit unit
of a cent boundary, times one half), negligible in any run, and still a plausible wrong answer when it happens.

### 7.3 The fix: kernels that round to the minor unit directly

Ziv's test (`ZivRounding.swift:1-48`) decides the rounding of a bound-certified value at 34 significant digits. The same
argument decides rounding at any fixed decimal exponent: choose `q = −scale` instead of the exponent that gives 34
digits. With a relative bound of `2^-175` on a value of magnitude 1e6, the undecided window at the cent is about
`1e6 × 2^-175 / 0.01 ≈ 2^-155` of a cent: every result except those within `2^-155` cents of a half-cent boundary is
decided. Those go to the reference path at 100 digits, and only an **exact** tie survives it.

Exact ties at the minor unit are possible: `payment` for integer `n` is a rational number and can be exactly
`x.xx5`. Deciding them needs an exact rational check (the payment is `r·pv·G_n/(E_n)` with `G_n` an exact rational for
a decimal `r` and integer `n`, so the check is big-integer arithmetic of about `34·n` digits: ESTIMATE, cheap enough
for a rare path), or the owner's acceptance that a 100-digit reference that lands on a tie is treated as a tie
(open question 4).

So the `Settlement` namespace calls kernels with a rounding target:

```swift
/// Money functions whose results are amounts, each rounded once from the exact value to the currency's minor unit.
@available(anyAppleOS 26.0, *)
public enum Settlement {
	public static func payment(
		presentValue: FixedMoney, rate: RealDecimal128, periods: Int,
		futureValue: FixedMoney? = nil, timing: KernelAnnuityTiming = .ordinary, rounding rule: MoneyRounding
	) throws(MoneyError) -> FixedMoney

	/// A ledger schedule: each period's interest is `balance × rate` rounded by `interestRounding`; principal is
	/// `payment − interest`; the last payment is whatever clears the balance exactly. All in minor units, so the
	/// recurrence is exact and is the definition (no amplification; STRESS.md section 3 does not apply).
	public static func amortizationSchedule(
		principal: FixedMoney, rate: RealDecimal128, periods: Int,
		paymentRounding: MoneyRounding, interestRounding: MoneyRounding
	) throws(MoneyError) -> [LedgerPeriod]
}

public struct LedgerPeriod: Sendable, Hashable, Codable {
	public let period: Int
	public let openingBalance: FixedMoney
	public let interest: FixedMoney
	public let principal: FixedMoney
	public let payment: FixedMoney
	public let closingBalance: FixedMoney
}
```

The kernel requirement this adds to `MoneyKernels` (`ClosedFormMoneyCore.md`, section 5):

```swift
static func certifiedPayment(
	presentValue: Self, rate: Self, periods: Int, futureValue: Self, timing: KernelAnnuityTiming,
	roundedAtExponent exponent: Int, rule: FloatingPointRoundingRule
) -> Self?
```

`MoneyRounding` cases that `FloatingPointRoundingRule` lacks (`halfTowardZero`) are handled in the integer step after a
certified rounding toward zero at one more digit plus a sticky bit, which the kernel returns as `(value, inexact)`.
Detail for the derivation document.

## 8. `FixedMoney` against simply using `RealDecimal128`

| | `RealDecimal128` | `FixedMoney` |
|---|---|---|
| exact addition | below 34 digits; silent rounding above | always, or a thrown/trapped overflow |
| range at cent resolution | to about 1e32 (MEASURED, STRESS.md) | to about 1.7e36 |
| fixed scale per currency | no (cohorts) | yes |
| rounding rule | half even at 34 digits, implicit | explicit at every rounding |
| rates, compounding, functions | yes (`Real`) | no |
| speed of add | 5.52 ns (MEASURED, README Q1) | ESTIMATE 1 to 2 ns (two 64-bit adds with overflow check; not measured) |
| works in the library's generic functions | yes | no (not `Real`, by design) |
| available | Apple OS 26, Linux with Swift 6.4 | any toolchain (pure integers), Apple OS 15 for `Int128` |

The honest summary: **for computing, `RealDecimal128`; for holding and adding amounts, `FixedMoney`.** A team that only
ever adds cents below 1e32 and never cares about scale or rounding rules gets little from `FixedMoney`; one that
reconciles, allocates or reports to the cent gets a type that cannot drift.

## 9. Which library functions accept it

None of the generic `T: Real` functions, and none should (non-goal). The accepting surface is the new `Settlement`
namespace (7.3): `payment`, `presentValue`, `futureValue`, `interestPayment`, `principalPayment`, `cumulativeInterest`,
`cumulativePrincipal`, `npv` (flows as `FixedMoney`, result rounded once), `bondPrice` (price per 100 face, rounded to
the quote's scale), `amortizationSchedule`. Each takes `FixedMoney` amounts and `RealDecimal128` rates, calls a rounded
kernel, and returns `FixedMoney`. A namespace, not overloads of the global functions, so the type checker's overload
sets do not grow (CLAUDE.md: generic type-check timeouts are the recurring CI failure).

## 10. Failure behaviour

- Overflow: `MoneyError.overflow` (methods) or a trap (operators). Never wraps.
- Currency or scale mismatch: thrown (methods), trapped (operators). Never converted implicitly.
- A rate or factor that is NaN or infinite: `MoneyError.notFinite`.
- `split(into: 0)`, `allocated(by: [])` or all-zero ratios: `MoneyError.divisionByZero`. A negative ratio:
  `MoneyError.negativeRatio`.
- A kernel that declines (outside its domain): the `Settlement` function uses the reference path; it never rounds a value
  it has not certified to the minor unit.

## 11. Test and evidence plan

- **Integer arithmetic:** property tests over SwiftDeterminism-drawn `Int128` units, including `Int128.max − 1`
  boundaries; every overflow case throws (methods) and traps (operators, in an exit test as `NaNDateSafetyTests` does).
- **Allocation:** parts sum exactly to the original for every drawn amount and ratio vector; each part within one unit
  of `amount × ratio / Σratio` computed in exact rationals (Python `fractions`, committed fixture).
- **Conversions:** the 1.005 pair (exactBinary gives 1.00, shortestDecimal gives 1.01 under half away from zero); every
  `MoneyRounding` case against Python `decimal` with the matching rounding constant (`ROUND_HALF_EVEN`, `ROUND_HALF_UP`,
  `ROUND_HALF_DOWN`, `ROUND_DOWN`, `ROUND_UP`, `ROUND_CEILING`, `ROUND_FLOOR`); `.exactOnly` throws on every inexact case.
- **Double rounding:** a constructed case where the exact payment lies within `10^-35` relative of a half-cent (found by
  search over rates in Python at 200 digits), on which `FixedMoney(payment(…), rounding:)` (two roundings) and
  `Settlement.payment` (one) differ, and `Settlement.payment` equals the exact rounding. If no such case can be found
  in the money domain, the test uses a constructed kernel input and says so.
- **Ledger schedule:** closing balance exactly zero for every drawn loan; interest per period equals the rule applied to
  the exact `balance × rate`; total interest equals `Σ payments − principal` exactly. Against a Python ledger
  implementation (oracle, committed, draws nothing).
- **Mutants:** wrap instead of throw on overflow; round half up where half even was asked; give the remainder units to
  the last part; drop the trap on currency mismatch; read a double by its shortest string in `exactBinary`.

## 12. Migration and CHANGELOG impact

Additive: new types and a namespace. CHANGELOG "Added". No existing result changes. DocC article on amounts versus
numbers.

## 13. Estimated gain

Not a speed proposal. ESTIMATE: `FixedMoney` addition 3x to 5x faster than `Decimal128` addition (two 64-bit adds and
an overflow check against 5.52 ns MEASURED); a ledger schedule of 360 periods in `FixedMoney` with one certified
`payment` and 360 integer multiply-and-round steps: tens of µs (ESTIMATE: 360 × (256-bit product plus a division by a
power of ten) at about 50 to 100 ns), against 4.44 ms (MEASURED) for the user loop through `interestPayment` and
`principalPayment` in `RealDecimal128` today. Different quantities, so this is not a like-for-like speedup: the ledger
schedule is a rounded schedule by definition.

## 14. Risks

| risk | effect | mitigation |
|---|---|---|
| Users expect `FixedMoney` to work in `npv<T: Real>` | compile error | by design; the `Settlement` namespace is the route; documented |
| `Int128` availability on Apple OS 14 | cannot use the type there | open question 1 |
| Currency table pressure | requests to add one | explicit scale, data table as an opt-in later |
| Rounded kernels add surface to `MoneyKernels` | more derivation work | the rounding exponent is a parameter of the one existing Ziv step, not a new proof per function |
| Exact-tie detection at the minor unit | an exact tie decided wrongly | exact rational check (7.3) or owner acceptance (open question 4) |

## 15. Alternatives considered

1. **`RealDecimal128` with `quantize` at each step.** No new type; but nothing stops an unquantized value flowing into a
   ledger, and rounding stays implicit. Rejected as the ledger type; it remains the computing type.
2. **`Money<C: CurrencyProtocol>` with a phantom currency type.** Compile-time currency safety; but currencies are data
   (loaded from files, chosen at run time), so most real code would erase the type immediately. Rejected for the
   primary type; a typed wrapper could be added on top later (section 16).
3. **`Int64` minor units.** ±9.2e16 at scale 2; too small for the notionals in the stress test (to 1e30) and for
   sub-minor accrual. Rejected.
4. **Foundation `Decimal`.** 38 digits, but its arithmetic rounds silently and it is not available with the same
   semantics on every platform the package supports. Rejected.

## 16. Adversarial review

**Strongest case for a different approach.** Do nothing new: tell users to hold amounts in `RealDecimal128`, quantize
on output, and use `ExactSum` for totals. One type fewer, no namespace of duplicated functions, no second rounding
API.

**Where this design is most likely wrong.** In assuming that the rounding rule belongs at each call. Real ledgers often
fix one rule per book; passing it everywhere is noise, and noise gets copied wrongly. A `Ledger` context that carries the
rule might be the better shape (open question 3).

**What an experienced critic would say.** "Every finance library grows a Money type, and most of them are thin wrappers
that add friction." It proceeds because this one has three things a wrapper does not: refusal instead of silent
rounding, exactly one rounding from the exact value (7.3, which needs the certified kernels), and an exact ledger
schedule that removes the error amplification the stress test measured.

## 17. Future directions

- A phantom-typed `Money<C>` wrapper for code that knows its currency statically.
- A `Ledger` context that fixes rounding rules per book.
- FX triangulation with a single final rounding.

## 18. Open questions for the owner

1. `Int128` with `@available(macOS 15, …)`, or a private 128-bit pair so the type works on the package's macOS 14 floor?
2. Ship an ISO 4217 minor-unit table, or require the scale explicitly (proposed)?
3. Rounding rule per call (proposed) or per `Ledger` context?
4. Exact ties at the minor unit: exact rational check, or accept the 100-digit reference's verdict?
5. Should `+`/`-` exist at all (trapping), or only the throwing methods?
6. Which rule is the default in documentation examples (none in the API): half even or half away from zero?

## 19. Documentation strategy

Narrative article required: `AmountsAndNumbers.md` (why amounts are not `Real`, the two readings of a `Double`, one
rounding from the exact value, the ledger schedule). API docs on every symbol with the contract table of section 6.

## 20. ADR check

Reviewed ADR-001 to ADR-011: none applies. New ADR if adopted: **"Amounts are scaled integers; rounding is explicit and
happens once from the exact value"**, category api.
