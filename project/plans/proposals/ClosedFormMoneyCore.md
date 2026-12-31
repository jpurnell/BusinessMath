# Design Proposal: A closed-form, correctly rounded money core for `RealDecimal128`

**Status:** proposal, 2026-12-31. Documents only; no source has changed. Written on `agent/design-money` (branched from
`agent/decimal-speed-wip` at `db3b76c5`).
**Companion proposals:** `ExactAccumulators.md`, `ScaledIntegerMoney.md`, `MoneyRecurrencesAndCaching.md`,
`TradingAndSettlementModes.md`; the order of work is in `MoneyCoreRoadmap.md`.

Every number below is labelled. **MEASURED** cites the file it came from. **ESTIMATE** states its basis and is not a
result.

---

## 1. Objective

Compute `payment`, `presentValue`, `futureValue`, `presentValueAnnuity`, `futureValueAnnuity`, `interestPayment`,
`principalPayment`, `cumulativeInterest`, `cumulativePrincipal`, `npv`, `npvExcel` and `bondPrice` in `RealDecimal128`
as **one numerically stable `Float192` expression with a single Ziv-certified rounding to 34 digits**, so that each
returns the correctly rounded value of the exact function of its decimal inputs, or (where no bound can certify it) the
value of a 100-digit reference computed by the same stable formula.

The central change is the formula, not only the precision. The stress test found that the closed forms the library
uses today are ill-conditioned in decimal and in `Double` alike; higher working precision applied to the same formulas
would postpone the loss but not remove it. This proposal is built on the stable forms:

- growth minus one as `E(m) = expm1(m · log1p(r))`, never `(1 + r)^m − 1` formed from a rounded power;
- the balance after `k` payments as `pv · g_k · E(n − k) / E(n)` (plus a balloon term), never as the difference of two
  numbers of size `pv · g`.

**Master plan reference:** the 3.0.0 gate ("3.0.0 waits for speed; no deadline", owner 2026-12-21; "Financial math: no
shortcuts", owner 2026-12-21: perfect or refuse) and item 2 of "Q6. Money core" in
`Scripts/reference-fixtures/evidence/2026-12-29_decimal_measure/README.md`.

## 2. Motivation and measured evidence

### 2.1 Accuracy: the formulas, not the type (MEASURED, `…/2026-12-29_decimal_measure/STRESS.md`, `stress/stress-summary.csv`)

The large-notional stress test (library at `26fee7dd`, Starscream, 112,976 instruments, mpmath 1.4.1 at 160 digits from
the exact decimal inputs) found three causes of error above one unit in the last place (ulp):

| function | decimal max ulps | Double max ulps | cause |
|---|---|---|---|
| `payment` | 2.031e6 (notional 1e9) | 6.574e6 | `g − 1` cancels when `r·n` is small: `r = 1.5e-7, n = 12` loses about 6 digits |
| `interestPayment` | up to 9.844e33 | up to 8.919e15 | balance `pv·g_{k−1} − pmt·(g_{k−1} − 1)/r` is a difference of two numbers of size `pv·g` |
| `principalPayment` | up to 4.925e52 (relative to a small exact value) | 2.428e16 | as above |
| `cumulativeInterest` | up to 9.918e33 | 1.347e16 | sums the above |
| `futureValue` / `presentValue` | 5.154 / 5.116 | 1,181 / 1,129 | `wholePower` about 4 ulps at large `n` |
| `bondPrice` | 21.73 | 77.26 | 21+ calls of `pow` and a sum |
| `npv` | 46.63 | 91.02 | a sum after an outlay; cancellation |
| `mirr` | 4.512e4 | 7,220 | `x^(1/n) − 1` cancels near 0 |

In currency (same file): `payment` reaches **8,276 cents at a 1e30 notional** (261 instruments at or above half a cent
where 34 digits resolve cents); `interestPayment` loses every digit once `g` is large (3e14 currency units of error on a
1e6 loan at `r = 0.3, n = 480`). In a realistic band (rate ≤ 1% a period, `n` ≤ 480, notional ≤ 1e15) no decimal
function reaches a cent, but every one of these exceeds one ulp, and today's tests describe the mortgage payment as "the
correctly rounded value" (`Tests/BusinessMathTests/Support/RealDecimal128FinanceTests.swift:29`) because the fixture
point is benign.

The annuity functions were not in the stress test. By reading (`PresentValue.swift:196-198`, `FutureValue.swift:185-187`)
they form `1 − (1 + r)^-n` and `(1 + r)^n − 1` from a rounded power, the same cancellation as `payment`. **Not
measured.**

### 2.2 Speed (MEASURED, `…/2026-12-29_decimal_measure/README.md`, Q2, and `summary/functions.csv`)

| function | Double ns | decimal ns | ratio |
|---|---|---|---|
| `payment(250000, .005, 360)` | 13.52 | 2,464 | 182x |
| `interestPayment` | 16.7 | 3,496 | 210x |
| `npv`, 20 flows | 166.5 | 22,384 | 134x |
| `irr` (4 sets) | 13,723 | 150,201 | 10.9x |
| `amortizationSchedule360` (720 library calls) | 68,534 | 4,440,737 | 65x |
| `cumulativeInterest` (3 ranges) | 16,219 | 619,224 | 38x |
| `bondPrice` | 6,321 | 36,250 | 5.7x |

Payment's decomposition (same file, Q5): type floor 18.5x, two-word design 6.85x (ESTIMATE split), dispatch 1.40x,
excess about 1.09x. The two-word squaring is close to minimal **as an algorithm in Decimal128 arithmetic**; the remaining
lever is to leave Decimal128 arithmetic for `Float192` (multiply 5.59 ns, add 8.94 ns, MEASURED, `raw/itime-3,4.csv`)
against two-word decimal (multiply 129.2 ns specialized, 163.5 generic).

### 2.3 What callers do today

Nothing: there is no workaround short of writing their own stable formula. A caller who builds the schedule from
`payment` by the recurrence `balance ← balance·(1 + r) − payment` inherits the payment's error times `g_n`
(STRESS.md, section 3); that is the subject of `MoneyRecurrencesAndCaching.md`.

## 3. Goals and non-goals

**Goals**

1. For every function in section 1, in `RealDecimal128`, with finite inputs in the fast domain (section 6.1): the
   returned value is the **correctly rounded** (round half to even, 34 digits) value of the exact real function of the
   decimal inputs as given. Proved by a derived bound and Ziv's test, per result.
2. Outside the fast domain, or where the bound does not decide: a 100-digit `Wide` reference using the **same stable
   formula**, rounded once. Its contract is "correctly rounded in every case of the committed sweeps", the status the
   existing `Wide` references (`exp`, `log`, `gamma`, trigonometric) have today.
3. No `Double` result changes. The fast path is behind `T.radix != 2`, out of line, as `wholePowerInTwoWords` is.
4. Results that are exactly representable keep today's encoding (cohort), not just today's value (section 6.4).
5. A derivation document per kernel in the style of `TRIG_FAST_PATH.md`, reviewed before code is trusted.

**Non-goals**

- Changing `Double`'s formulas. The same stable forms would cure `Double`'s cancellation too, but that changes `Double`
  bits and is the owner decision in `MoneyRecurrencesAndCaching.md`, section 5, on a separate branch from `main`.
- `irr` correctly rounded. Phase 2 (section 6.7) sketches a certified root; it is not part of phase 1.
- `xnpv`/`xirr`, day-count fractions, `bondYield`, `DebtInstrument` (Double-only). Listed in section 14.
- `pow(x, y)` correctly rounded: another agent is doing it (evidence pending, see section 10). `bondPrice` here does
  **not** depend on it: it takes its fractional power from the same `log1p` and `exp` kernels.

## 4. Proposed architecture

**New files (BusinessMathDecimal)**

- `Sources/BusinessMathDecimal/Money/Float192Money.swift`: the kernels. `Float192Math.exponentialMinusOneSmall(_:)` (new:
  `v·Q(v)` for `|v| < 2^-7`, Fixed191 coefficients `1/(j+1)!`), `Float192Money.logOnePlusRate(_:)`,
  `Float192Money.growth(_:)` (returns `G = g` and `E = g − 1` without cancellation), and one estimate per function.
- `Sources/BusinessMathDecimal/Money/MoneyReference.swift`: the 100-digit `Wide` reference per function, same formula.
- `Sources/BusinessMathDecimal/Money/RealDecimal128+MoneyKernels.swift`: the conformance to the seam protocol (section 7).
- `Scripts/reference-fixtures/evidence/<date>_money_fast_path/MONEY_FAST_PATH.md`: the derivation.

**New module** (option S1, section 7): `BusinessMathKernels`, one file, the protocol `MoneyKernels`. It depends on
swift-numerics only.

**Modified files (BusinessMath)**: `Payment.swift`, `PresentValue.swift`, `FutureValue.swift`, `NPV.swift`,
`ExcelBondFunctions.swift`: each gains, at its top, `if T.radix != 2, let v = moneyKernel…(…) { return v }`, where the
helper is `@inline(never)` in a separate file `Time Series/TVM/moneyKernelSeam.swift`.

**Not modified:** `wholePower.swift` and every generic code path. They remain what `Double` runs, and what any third
decimal type without kernels runs.

## 5. API surface

No public function changes signature. The only new public surface is the seam protocol, which callers do not use
directly:

```swift
// Module BusinessMathKernels (new). Depends on Numerics only.
import Numerics

/// Timing of an annuity's payments, mirrored from `BusinessMath.AnnuityType` because this module cannot see it.
public enum KernelAnnuityTiming: Sendable, Equatable {
	case ordinary
	case due
}

/// A number type that can compute the library's money functions as single certified expressions.
///
/// Every requirement returns the correctly rounded value of the exact function of its arguments as given, or `nil`
/// when it cannot certify one (outside its domain, or undecided). A `nil` is never an error: the library then takes
/// its own path. A conforming type must never return a value it has not certified.
public protocol MoneyKernels: Real {
	static func certifiedPayment(
		presentValue: Self, rate: Self, periods: Int, futureValue: Self, timing: KernelAnnuityTiming
	) -> Self?
	static func certifiedPresentValue(futureValue: Self, rate: Self, periods: Int) -> Self?
	static func certifiedFutureValue(presentValue: Self, rate: Self, periods: Int) -> Self?
	static func certifiedAnnuityPresentValue(
		payment: Self, rate: Self, periods: Int, timing: KernelAnnuityTiming
	) -> Self?
	static func certifiedAnnuityFutureValue(
		payment: Self, rate: Self, periods: Int, timing: KernelAnnuityTiming
	) -> Self?
	/// Interest in period `period` (1-based) of `totalPeriods`.
	static func certifiedInterestPayment(
		rate: Self, period: Int, totalPeriods: Int, presentValue: Self, futureValue: Self, timing: KernelAnnuityTiming
	) -> Self?
	/// Sum of interest over `startPeriod...endPeriod`.
	static func certifiedCumulativeInterest(
		rate: Self, startPeriod: Int, endPeriod: Int, totalPeriods: Int,
		presentValue: Self, futureValue: Self, timing: KernelAnnuityTiming
	) -> Self?
	/// Sum of principal over `startPeriod...endPeriod`.
	static func certifiedCumulativePrincipal(
		rate: Self, startPeriod: Int, endPeriod: Int, totalPeriods: Int,
		presentValue: Self, futureValue: Self, timing: KernelAnnuityTiming
	) -> Self?
	/// `Σ c_t (1 + r)^-(t + offset)`; `offset` is 0 for `npv`, 1 for `npvExcel`.
	static func certifiedDiscountedSum(rate: Self, cashFlows: [Self], offset: Int) -> Self?
	/// Excel PRICE given the coupon count `remaining`, the unexpired fraction `f` and the accrued fraction `a`
	/// as `CouponPeriod` computes them (the day count is not the kernel's business).
	static func certifiedBondPrice(
		periodicCoupon: Self, periodicYield: Self, redemption: Self,
		remaining: Int, unexpiredFraction: Self, accruedFraction: Self
	) -> Self?
}
```

`principalPayment` is `payment − interestPayment` today; with the kernel it is a requirement of its own only if the
derivation shows the subtraction can cancel badly (it can, late in a short loan): **open question 3** decides whether it
gets `certifiedPrincipalPayment` or is formed from the stable balance difference (section 6.3).

In BusinessMath, every public signature stays. Example of the shape:

```swift
@_specialize(exported: true, where T == Double)
public func payment<T: Real>(
	presentValue: T, rate: T, periods: Int, futureValue: T = T.zero, type: AnnuityType = .ordinary
) -> T {
	guard periods > 0 else { return T.zero }
	if rate == T.zero { return (presentValue - futureValue) / T(periods) }
	if T.radix != 2, let certified = kernelPayment(presentValue, rate, periods, futureValue, type) {
		return certified
	}
	// … today's generic body, unchanged …
}

/// Out of line so a binary type's specialized body never names the seam's metadata (see section 7.3).
@inline(never)
func kernelPayment<T: Real>(_ pv: T, _ r: T, _ n: Int, _ fv: T, _ type: AnnuityType) -> T? {
	guard let kernels = T.self as? any MoneyKernels.Type else { return nil }
	return openPayment(kernels, pv, r, n, fv, type)
}

func openPayment<K: MoneyKernels, T: Real>(
	_ kernels: K.Type, _ pv: T, _ r: T, _ n: Int, _ fv: T, _ type: AnnuityType
) -> T? {
	guard let p = pv as? K, let q = r as? K, let f = fv as? K else { return nil }
	let timing: KernelAnnuityTiming = type == .due ? .due : .ordinary
	guard let out = K.certifiedPayment(presentValue: p, rate: q, periods: n, futureValue: f, timing: timing) else {
		return nil
	}
	return out as? T
}
```

**MCP schema:** none. No tool's input or output shape changes; the MCP server's decimal tools (if any expose
`RealDecimal128`) return different last digits only where they were wrong (section 9).

## 6. Numerical contract and derivation outline

Write `u = 2^-191` (the `Float192` rounding unit; every operation is its exact result rounded toward zero,
`Float192.swift:14-35`). The outline below names every error source; the derivation document carries the constants,
each rounded up, and is reviewed before the code. Constants marked ESTIMATE here are arithmetic on the published
kernel bounds, not yet a proof.

### 6.1 Domain of the fast path

The kernel returns `nil` (and the library takes the reference path, section 6.6) unless:

1. Every decimal input is finite, and each nonzero one has a decimal exponent inside the table of powers of ten
   (`ZivRounding.float`, exponents −150 to 150).
2. `rate` is nonzero and `−1/2 < rate < 2^10`. Below −1/2, `1 + r` cancels in `Float192` relative to `r`'s
   conversion error; such per-period rates are outside any money use I can name, and the reference path still answers.
3. `1 ≤ n ≤ 2^20` (periods), and `|n·log1p(r)| < 2^14`, which keeps `exponential` (domain `|v| < 2^15`,
   `Float192Functions.swift:77-79`) away from its edge and the result below about `e^16384`. Anything larger overflows
   `Decimal128` (largest finite about `10^6145 ≈ e^14150`) or is decided by the reference path.

### 6.2 The growth pair `(G, E)` for `m` periods

`ℓ = log1p(r)`, `L = m·ℓ`, `G = e^L = (1 + r)^m`, `E = e^L − 1 = G − 1`.

1. **Conversion.** `r̂ = r(1 + δ)`, `|δ| ≤ 2u` (`ZivRounding.swift:108-125`).
2. **`ℓ`.**
   - `|r| ≤ 2^-7.9`: `ℓ̂ = logOnePlusSmall(r̂)`, relative `2.57u` against `log1p(r̂)` (`Float192Functions.swift:94-103`).
     The slope of `log1p` in relative terms is `r/((1 + r)·log1p(r)) ≤ 1.01` here, so the conversion adds `2.02u`.
     **ε_ℓ ≤ 4.6u.**
   - otherwise: `m̂ = 1 + r̂` (one rounding, `u` relative to `1 + r̂`; the conversion error `2u·|r|/(1 + r)` relative,
     at most `2u` for `r > 0` and `4u` for `r > −1/2`), then `logarithm(m̂)` with absolute `(3 + 2.5|k|)u`
     (`Float192Functions.swift:105-127`), `|k| ≤ 10` in the domain. With `|ℓ| ≥ log1p(2^-7.9) ≥ 0.00417` the relative
     error is at most `(5 + 28)u / 0.00417`. **ε_ℓ ≤ 2^-178.0** (ESTIMATE, before the constants are tightened; the
     bound is weakest just above the switch and improves as `|ℓ|` grows).
3. **`L`.** `multiplied(bySmall: m)`: one rounding. **ε_L ≤ ε_ℓ + u.**
4. **`E` and `G`.**
   - `|L̂| < 2^-7`: `Ê = exponentialMinusOneSmall(L̂)` (new kernel; ESTIMATE relative `2.6u`, by the same argument as
     `logOnePlusSmall`: a positive-coefficient series in `|v| < 2^-7`, summed by `Fixed191.series` within `1.52u`,
     times `v`). Then `Ĝ = 1 + Ê`, one rounding, no cancellation (`E > −2^-7`).
   - otherwise: `Ĝ = exponential(L̂)`, relative `(164 + 1.04|k|)u` with `|k| ≤ 1.45|L| + 1`. `Ê = Ĝ − 1`; with
     `|L| ≥ 2^-7` the subtraction amplifies `Ĝ`'s relative error by `G/|G − 1| ≤ 129` and rounds once.
   - Propagation of `ε_L`: relative error in `G` is `|L|·ε_L`; in `E` it is `κ(L)·ε_L` with
     `κ(L) = L·e^L/(e^L − 1)`, at most `1 + L` for `L ≥ 0` and at most 1 for `L < 0`.
   - **ε_G ≤ |L|·ε_L + 2^-182.6·(1 + |L|)**, **ε_E ≤ (1 + |L|)·ε_L + 129·2^-182.6·(1 + |L|)** (ESTIMATE). For a
     30-year mortgage at 0.5% a month, `L = 360·log1p(0.005) = 1.7958`: ε_E about `2^-175.7`.

There is no subtraction of nearly equal quantities anywhere in 6.2: `E` is either a series in `L` or `G − 1` with
`G ≥ e^{2^-7}`.

### 6.3 Each function as a stable expression

Writing `G_m, E_m` for the pair at `m` periods (each costs one `ℓ`, computed once per call, and one exponential), and
`τ = 1` (ordinary) or `G_1 = 1 + r` (due):

| function | stable form | cancellation left | bound kind |
|---|---|---|---|
| `futureValue` | `pv·G_n` | none | relative |
| `presentValue` | `fv / G_n` (as `fv·exp(−L)`) | none | relative |
| `futureValueAnnuity` | `pmt·τ·E_n / r` | none | relative |
| `presentValueAnnuity` | `pmt·τ·E_n / (r·G_n)` | none (`1 − G^-n = E_n/G_n`) | relative |
| `payment`, `fv = 0` | `pv·r·G_n / (τ·E_n)` | none | relative |
| `payment`, general | `r·(pv·G_n − fv) / (τ·E_n)` | `pv·G_n − fv` (the problem's own: a balloon close to the grown loan) | absolute |
| balance after `j` payments, ordinary | `B_j = (pv·G_j·E_{n−j} + fv·E_j) / E_n` | none when `pv` and `fv` have the same sign | relative, else absolute |
| `interestPayment(k)` | `r·B_{k−1}` (due: the library's own adjustments, section 6.3a) | as `B` | as `B` |
| `cumulativePrincipal(a…b)` | `(pv − fv)·G_{a−1}·E_{b−a+1} / E_n` (ordinary, derived below) | `pv − fv` only | relative, else absolute |
| `cumulativeInterest(a…b)` | `(b − a + 1)·PMT − cumulativePrincipal(a…b)` | yes: interest small against payments (late periods) | absolute |
| `npv`, `npvExcel` | Horner in `v = exp(−ℓ)`: `Σ c_t v^{t+offset}` | yes: the problem's own (an outlay against inflows) | absolute, `≤ γ·Σ|c_t|v^t` |
| `bondPrice` | `v^f·[C·(1 + y)·(−expm1(−N·ℓ))/y + R·v^{N−1}] − C·a` | `− C·a` (accrued; small) | absolute |

The balance identity. With `PMT = r(pv·G_n − fv)/E_n` (ordinary; `Payment.swift:97-99`) and the library's balance
`B_j = pv·G_j − PMT·E_j/r` (`Payment.swift:248-256`):

- `B_j = [pv·(G_j·E_n − G_n·E_j) + fv·E_j] / E_n`.
- `G_j·E_n − G_n·E_j = G_j(G_n − 1) − G_n(G_j − 1) = G_n − G_j = G_j·(G_{n−j} − 1) = G_j·E_{n−j}`.
- So **`B_j = (pv·G_j·E_{n−j} + fv·E_j) / E_n`**. Check: `B_0 = pv`, `B_n = fv`.

The form `pv·(g_n − g_{k−1})/(g_n − 1)` named in STRESS.md is the `fv = 0` case with the subtraction still written;
`G_j·E_{n−j}` is the same quantity without it. The library's principal in period `k` is `PMT − r·B_{k−1} = B_{k−1} − B_k`,
so `cumulativePrincipal(a…b) = B_{a−1} − B_b`. By the same identity
`G_{a−1}E_{n−a+1} − G_bE_{n−b} = G_b − G_{a−1} = G_{a−1}E_{b−a+1}` and `E_{a−1} − E_b = −G_{a−1}E_{b−a+1}`, so
**`cumulativePrincipal(a…b) = (pv − fv)·G_{a−1}·E_{b−a+1} / E_n`**. Both identities are checked against the library's
definition in exact rational arithmetic before any code (section 10).

**6.3a Annuity due.** `interestPayment` for `.due` returns 0 at period 1 and otherwise multiplies the ordinary-form
balance terms by `(1 + r)` and divides the interest by `(1 + r)` (`Payment.swift:221-268`). The kernel reproduces those
definitions exactly as functions of the inputs (the multiplication and division become exact factors `G_1` in the
expression), so the defined quantity does not change, only its rounding.

**Every relative bound** composes as: input conversions (`2u` each), the growth pair (6.2), and one rounding per
`Float192` operation (`u` each; `8u` for `reciprocal`, `Float192.swift:416`). ESTIMATE for `payment` with `fv = 0` at
the mortgage point: about `2^-175`. **Every absolute bound** is a relative bound on each term times the sum of the
magnitudes of the terms; Ziv's absolute form (`ZivRounding.swift:73-80`) then widens the window by itself as
cancellation shrinks the result, and sends the result to the reference path when too few digits survive.

### 6.4 Ties, exact values and encoding

- **Ties:** `ZivRounding.decide` never accepts an exact tie; it goes to the reference path, which rounds half to even.
- **Exact results.** Decimal results are exact more often than binary ones: `futureValue(100, 0.03, 2) = 106.09`.
  Ziv accepts an exact value (fraction zero) and returns it with a **34-digit coefficient**,
  `106.0900000000000000000000000000000`. Today's path returns whatever cohort Decimal128's arithmetic gave, which may
  be `106.09`. The two are equal (`isEqual`) but encode and print differently. Rule: **try the exact path first** where
  one exists (`DecimalMath.wholePower(_:_:exact:)` for `G_n`, then the product with the inexact flag checked); if every
  step is exact, return that, which is today's value and today's encoding. Only inexact results come from the fast path,
  and an inexact result has 34 significant digits in every cohort, so there is only one encoding. This mirrors the
  gamma rule (`DecimalFastPath.swift:232-236`, declining coefficients that end in zero).
- **What must be measured:** that today's path returns, on exact cases, the cohort the exact-first rule reproduces.
  The test is bit equality (`bitPattern`), not `isEqual`, on every exact case of `WholePowerTests`' fixture and the
  stress inputs.

### 6.5 The acceptance test

`ZivRounding.decide` as it stands (`ZivRounding.swift:143-217`): with `b ≤ 113` and bound `2^-γ`, the undecided share is
about `(2R + 1)/2^64`, `R = 2^{b + 64 − γ} + 1`. At `γ = 175`: `2^-61`, 4e-19, per result (ESTIMATE, from the
formula at `ZivRounding.swift:46-48`). Cancellation lowers the effective `γ` and raises the share; that is intended.

### 6.6 The fallback: a stable reference, not today's path

The task as briefed suggested falling back to "the current exact two-word/decimal path". **That path is not exact**:
it is the formula that STRESS.md measures at up to 2.0e6 ulps for `payment` and losing every digit for the balance.
Falling back to it would return the defective value in precisely the cases Ziv declines because of cancellation. So
the fallback is `MoneyReference`: the same stable expression in `Wide` (100 digits; `Wide.ln`, `Wide.exp`, and
`DecimalFastPath.logOnePlusSeries` for small `r`), rounded once. Its cost is `Wide`'s: ESTIMATE 50 to 300 µs (two to
four `Wide` transcendental calls at 44 to 126 µs each for the 100-digit functions measured in README Q2, less after the
`Wide` limb work). At a decline rate of order 1e-18 to 1e-12 per call outside cancellation, the cost does not show; in
cancellation-heavy inputs (balloon ≈ grown loan) it does, and that is the price of the right answer.

If the owner prefers, the old two-word path can remain as the fallback **for `Double`-parity investigation only**,
behind an internal flag, never as a production answer.

### 6.7 Phase 2: `irr` as a certified root (sketch only)

Newton in `Float192` on the Horner form, with `f` and `f'` in one pass; then evaluate the sign of the exact `npv` at the
two decimal neighbours of the candidate, each with its absolute bound. If both signs are certified and differ, the
correctly rounded root is one of the two neighbours (the one whose `|npv|` interval is smaller, decided again by the
bound, or the reference). Otherwise fall back to today's iteration. This would replace "within 5 units in the 34th
digit" (`RealDecimal128FinanceTests.swift:68`) with "correctly rounded where certified". Not designed further here.

## 7. The module seam

BusinessMath cannot import BusinessMathDecimal, and BusinessMathDecimal deliberately does not depend on BusinessMath
("the type is a number", `Package.swift:206-207`). The seam must let generic `T: Real` code reach a decimal-specific
kernel.

### 7.1 Options

| option | how | for | against |
|---|---|---|---|
| **S1. Protocol in a tiny shared module, run-time lookup** | `BusinessMathKernels` holds `MoneyKernels`; BusinessMathDecimal conforms; BusinessMath tests `T.self as? any MoneyKernels.Type` out of line | no new overloads; BusinessMathDecimal still does not depend on BusinessMath; any future decimal type can conform; generic callers get the kernel too | a run-time cost per call (MEASURED order of magnitude 80 ns, 7.2); one more module and product |
| S2. S1 plus constrained overloads `payment<T: Real & MoneyKernels>` | concrete callers resolve statically to the kernel | zero cast cost for concrete callers | doubles every overload set: CLAUDE.md records generic type-check timeouts as the recurring CI failure, and more overloads give the solver more to explore; two code paths per function to keep identical |
| S3. BusinessMathDecimal depends on BusinessMath | conform to a BusinessMath protocol | no new module | reverses a recorded decision; makes the number type carry the whole library |
| S4. Bridge module with concrete overloads only | `payment(presentValue: RealDecimal128, …)` | simple | generic callers (`func model<T: Real>`) silently take the other algorithm: the same call, two answers. Rejected (section 13) |
| S5. Move Float192 and Ziv into BusinessMath, read decimal digits generically | `T.significand`, `T.exponent` | no seam | no exact generic integer extraction from `Real`; moves the decimal machinery into the core; still needs a way to build the result |

**Recommended: S1**, with the hot path kept out of line (7.3), and S2 held in reserve for `payment`, `presentValue` and
`futureValue` only if the measured seam cost on `RealDecimal128` exceeds 15% of the kernel.

### 7.2 What the seam costs (MEASURED on stand-in types, `Scripts/reference-fixtures/evidence/2026-12-31_money_seam/README.md`)

Unspecialized generic caller, Starscream, Swift 6.4.3, three runs:

| path | added ns per call |
|---|---|
| decimal-like type, kernel taken (metatype cast, two value casts, result cast) | +79 to +83 |
| decimal-like type without kernels (failed cast) | +35 to +38 |
| binary-like type, leaving at `radix != 2` with the seam in the same body | +17.4 to +17.7 |

The last row is not `Double`'s cost: `Double` runs a specialized body where the radix test folds away. It shows that the
seam's code must not sit in the specialized body's own frame, which is the rule `wholePower.swift:35-38` already
records (50 ns measured there). **RealDecimal128's own cast cost is not measured** (open question 6 asks for that
measurement before choosing between S1 and S2).

### 7.3 ABI and source compatibility

- **Source:** no public signature changes; no new overloads under S1. `AnnuityType` is mirrored, not moved.
- **Products:** one new library product (`BusinessMathKernels`) that BusinessMath and BusinessMathDecimal both depend on;
  clients see it as a transitive dependency. It builds on every toolchain the package supports (no DecimalAnnex).
- **ABI:** the package is not built with library evolution; nothing changes for binary frameworks. If it ever is, adding
  requirements to `MoneyKernels` is ABI-breaking unless each has a default `nil` in an extension (the proposal gives
  every requirement such a default, so a conformer that predates a new function simply does not accelerate it).
- **Availability:** `RealDecimal128` is `@available(anyAppleOS 26.0, *)` (`RealDecimal128.swift:27`); its conformance
  inherits that, and the cast simply fails where the type cannot exist.

## 8. Failure, NaN and overflow behaviour

The kernel never invents a value; it returns `nil` and the library's existing behaviour stands, except where that
behaviour is the defect (6.6).

| input | today | with this proposal |
|---|---|---|
| any NaN | NaN propagates through the formula | kernel declines (`ZivRounding.float` returns `nil`); same NaN as today |
| ±infinity | formula result (inf or NaN) | kernel declines; same as today |
| `rate == 0` | exact branch before any power | unchanged (handled before the seam) |
| `periods <= 0` | `payment` returns 0 | unchanged here; **flagged** as a plausible-but-wrong value under the fail-silent rule (open question 5) |
| `rate <= -1` | `wholePower` of a base `<= 0`; value depends on `T.pow` | kernel declines; unchanged |
| `-1 < rate <= -1/2` | two-word path | reference path (stable) |
| result above `Decimal128`'s range | `Decimal128` arithmetic gives ±infinity | reference path; ±infinity, as `Decimal128` overflow rounds |
| result below the smallest subnormal | 0 or a subnormal | reference path; the correctly rounded subnormal or signed zero |
| undecided by Ziv | n/a | reference path, same formula, 100 digits |

## 9. Which results change, and how that is audited

- **`Double`: none.** Enforced by the existing `Double` bit sweep over the money functions, which must be bit-identical
  before and after (the fast path is unreachable for radix 2).
- **`RealDecimal128`:** every result where today's value is not the correctly rounded value of the defined function. By
  the stress test that is: `payment` 62 to 66% of cases over 1 ulp at each notional; `interestPayment`/`principalPayment`
  88 to 94%; `futureValue`/`presentValue` 34 to 37%; `npv` 36 to 41%; `bondPrice` 43 to 48% (MEASURED, column
  `dec_over_1ulp` of `stress/stress-summary.csv`, 1,000 cases per row). Results already correctly rounded keep their
  value; exact results keep their encoding (6.4).
- **Audit file:** `project/plans/money_fast_path_changes.tsv`, as `project/plans/decimal_fast_path_changes.tsv` was for
  `exp` and `log`: one row per changed result over the committed stress inputs and every money fixture, with the old
  value, the new value, the mpmath value at 160 digits and its correct rounding. **The gate: every new value equals the
  oracle's correct rounding; every old value that differs from the new one was wrong.** A single row where the new value
  is not the oracle's is a wrong bound and stops the work.
- **Users who stored decimal results** will see last-digit changes; CHANGELOG states which functions, the measured
  share of changed results, and that every change moved to the correctly rounded value.

## 10. Test and evidence plan

**Oracles.** `Scripts/reference-fixtures/evidence/2026-12-29_decimal_measure/scripts/stress_oracle.py` (mpmath 1.4.1,
160 digits, exact decimal inputs, draws nothing) extended with the annuities and `cumulativePrincipal`. Inputs come from
SwiftDeterminism (`MoneyStress`, seed 20261231), committed. A second, independent oracle for the balance identity:
exact rational arithmetic in Python `fractions` for `n ≤ 60` (powers of a decimal rate are exact rationals), so the
stable form is checked against a definition that shares no algebra with it.

**Pending evidence from the parallel agent.** The large-notional stress evidence is in (`STRESS.md`, `db3b76c5`). The
correctly rounded `pow` work ("Stage B" in STRESS.md, section 2) is **pending**; its evidence folder is not yet named.
This proposal does not depend on it.

**Checks, each a gate:**

1. **Ratio gate** (as `check_fast_path.py` does for `exp`, `log`, `erf`): over at least 200,000 arguments per function,
   the observed error of the unrounded `Float192` estimate against mpmath, divided by the declared bound, is below 1 at
   every argument; the worst ratio is reported. A ratio near 1 means the bound is tight; above 1 is a wrong bound.
2. **Correct rounding:** every fast result equals the oracle's correct rounding; every reference result too.
3. **Forced fallback:** with `widenedBy` (the existing parameter, `DecimalFastPath.swift:211`) set high enough that the
   fast path declines everywhere, every result still equals the oracle's: the reference path is tested on all inputs,
   not only on the rare declined ones.
4. **Decline rate:** measured per function and per region (benign, cancellation), compared with the ESTIMATE of 6.5.
5. **Bit identity, `Double`:** the full `Double` money sweep, bit for bit, before and after.
6. **Encoding identity on exact results** (6.4): `bitPattern` equality with today on every exact case.
7. **Mutants** (each must turn at least one test red, run against the unfixed code first per
   `feedback_tolerance_that_cannot_fail`):
   - declare a bound 8 bits tighter than derived (the ratio gate must fail);
   - replace `exponentialMinusOneSmall` by `exponential − 1` (cancellation at small `L`; correct rounding must fail at
     `r·n ≈ 1e-6`);
   - use `r` instead of `log1p(r)` for `ℓ` (fails everywhere);
   - swap `G_j` and `G_{n−j}` in the balance (fails off the midpoint; the fixture must include `j ≠ n/2`, see
     `feedback_symmetric_fixtures_hide_swaps`);
   - drop the `τ` factor for `.due`;
   - return the fast value when Ziv declines (the forced-fallback check must catch it).
8. **Speed:** decimal-bench rows `payment.r005n360`, `npv20`, `interestPayment`, `cumulativeInterest`, `bondPrice`
   re-timed on Starscream under the load gate of `…/2026-12-29_decimal_measure/scripts/run.sh`.

**Validation traces (golden path):** `payment(250000, 0.005, 360)` against mpmath's correct rounding (the existing test,
kept); `payment(1e9, 1.5e-7, 12)` (the stress case that is 6e5 ulps wrong today) against the oracle; the balance of a
`n = 480, r = 0.3, pv = 1e6` loan at `k = 240` (3e14 units wrong today).

## 11. Estimated gain

| function | today, decimal (MEASURED, README Q2) | with the kernel (ESTIMATE) | basis of the estimate |
|---|---|---|---|
| `payment` | 2,464 ns | 0.55 to 0.75 µs (3.3x to 4.5x) | `log1p` series about 26 Fixed191 multiply-adds at 6.25 ns = 160 ns; one exponential (series 125 ns + 7 multiplies 39 ns); a reciprocal 72.5 ns; about 6 Float192 operations 50 ns; conversion in and Ziv out about 120 ns (exp's measured fixed cost, README Q5); seam about 80 ns (7.2) |
| `interestPayment` | 3,496 ns | 0.7 to 1.0 µs | as payment plus a second exponential |
| `cumulativeInterest` (one range) | 206 µs (619,224 / 3) | about 1 µs (200x) | closed form: three exponentials instead of a loop of `interestPayment` calls |
| user's 360-period schedule via `interestPayment` + `principalPayment` | 4.44 ms | 0.5 to 0.7 ms (6x to 9x) | 720 calls at 0.7 to 1.0 µs; the real gain comes from a schedule API (`MoneyRecurrencesAndCaching.md`) |
| `npv`, 20 flows | 22.4 µs | 0.8 to 1.5 µs (15x to 28x) | 20 conversions about 10 ns each, 20 Horner steps at 14.5 ns, one `log1p` and one exponential, Ziv; plus an array cast of `[T]` to `[K]` whose cost is **unknown** and may be O(n) |
| `bondPrice` | 36.25 µs | 0.8 to 1.2 µs (30x to 45x) | closed form: `log1p`, three exponentials, two reciprocals, Ziv |

None of these has been built. The derivation document and a first kernel (`payment`) are the cheapest way to replace
the estimates with measurements.

## 12. Risks

| risk | likelihood | effect | mitigation |
|---|---|---|---|
| A bound is wrong (too tight) | low with review, not zero | a wrong last digit, certified | ratio gate, forced-fallback check, the mutant that tightens a bound, independent review as for trig and gamma |
| The balance identity is derived wrong | low | every balance-based result wrong | exact-rational oracle for `n ≤ 60` before any code; asymmetric fixtures |
| Seam cost on RealDecimal128 above estimate | medium | gain on payment halves | measure first (open question 6); S2 for three functions |
| Exact-first rule misses a cohort case | medium | printed output changes (`106.09` vs 34 digits) | bit-pattern test on every exact case |
| Reference path slow in cancellation-heavy portfolios | medium | latency spikes | measure the decline rate on the stress inputs; publish it |
| Users rely on old last digits | certain for some | test diffs downstream | CHANGELOG with the audit file |
| Divergence from `Double`'s algorithm | certain | `Double` and decimal now compute the same quantity differently | stated in `TradingAndSettlementModes.md`; the defined function, not the operation sequence, is what is shared |

## 13. Alternatives considered

1. **Keep two-word Decimal128 arithmetic, change only the formulas.** Fixes the conditioning (the larger defect) at
   roughly today's speed; results within a few ulps, not correctly rounded. A real option if the owner values
   simplicity over the last ulp; it is also exactly what `Double` would get under `MoneyRecurrencesAndCaching.md`,
   section 5. Rejected as the decimal design because the owner's rule is "perfect or refuse" and the Float192 machinery
   already exists.
2. **Float192 power only** (README Q6 item 2): `(1 + r)^n` correctly rounded, the rest in Decimal128. Faster than today,
   but leaves the cancellation in `g − 1` and the balance: a correctly rounded `g` makes `payment`'s 2e6-ulp case no
   better. Rejected.
3. **Concrete overloads in a bridge module (S4).** Rejected: generic callers silently get the other algorithm.
4. **`Wide` for everything.** Correct, and 50 to 300 µs a call (ESTIMATE). Rejected as the main path; kept as the
   fallback.

## 14. Adversarial review

**Strongest case for a different approach.** The defect that matters to money is the conditioning, and alternative 1
fixes it for both types with no new module, no seam, no derivation documents, and no last-digit churn beyond what the
fix itself causes. The correctly rounded last digit of a 34-digit payment is worth nothing to anyone settling in cents.

**Where this design is most likely wrong.** (a) The assumption that a seam lookup is cheap enough: if
`RealDecimal128`'s casts cost several times the stand-in's, the speed half of the case weakens. (b) The assumption that
"correctly rounded value of the function of the inputs as given" is what a settlement user wants: a user who passes
`0.05/12` passes an already rounded rate, and the certified result is certified for that rounded rate, not for the
contract's. (c) `npv`'s array cast.

**What an experienced critic would say.** "You are certifying the 34th digit of numbers whose inputs are rounded to 8."
Proceeding anyway because: the stress test shows that the current formulas are not merely imprecise in the 34th digit
but wrong by thousands of currency units in reachable cases; the stable forms are the fix, and once the work is done in
`Float192` the certification costs little extra (one Ziv test) and gives a contract that can be tested exactly, where
"a few ulps" cannot.

## 15. Future directions

- `irr` as a certified root (6.7); `xnpv`/`xirr` with day-count fractions as inputs.
- `MoneyKernels` for a future `Decimal64` wrapper.
- `Double` kernels with a `Float192`-like double-double certification, if the owner ever wants correctly rounded
  `Double` money functions (`project_cross_platform_double_reproducibility`).

## 16. Open questions for the owner

1. **Fallback:** confirm that the fallback is the stable 100-digit reference (6.6), and that the two-word path stops
   being a production answer for decimal.
2. **Seam:** S1 (run-time lookup, one tiny new module) or S2 (S1 plus constrained overloads)? Is a new module and product
   acceptable at all?
3. **`principalPayment`:** its own certified kernel, or `payment − interestPayment` from certified parts (few ulps, and
   cancellation late in a loan)?
4. **Domain:** are per-period rates in `(−1, −1/2]` worth a fast path, or is the reference path enough there?
5. **`periods <= 0` returning 0** in `payment`, `principalPayment`, `interestPayment`: keep, or treat as a fail-silent
   violation (NaN or a throwing variant)? Out of this proposal's scope, but the kernel work will touch those lines.
6. **Measurement before design freeze:** may an agent time the seam with `RealDecimal128` on Starscream (a small build
   of the real package, load ≤ 2)?
7. **`npv` semantics in decimal:** today it is a sum of individually rounded terms; this makes it the correctly rounded
   exact sum. Any user who reconciles against a spreadsheet's term-by-term sum will see differences in the last digits.
   Acceptable?

## 17. Documentation strategy

Narrative article required (combines several APIs, needs theory): `CertifiedMoneyFunctions.md` in the DocC catalogue,
explaining the stable forms, what "correctly rounded" means for a function of rounded inputs, and the fallback. Each
public function's DocC gains a "Precision" section stating the decimal contract.

## 18. ADR check

- [x] Reviewed `project/decisions/architecture_decisions.md` (ADR-001 to ADR-011): none covers decimal or module seams.
- New ADR required: **ADR-012, "Decimal money kernels reach generic code through a run-time protocol seam"**, category
  architecture. Key decision: generic `T: Real` functions consult `MoneyKernels` behind `T.radix != 2` and out of line;
  kernels certify or decline, never approximate.
