# Design Proposal: Batch APIs, recurrences and caching in the money core

**Status:** proposal, 2026-12-31. Documents only. Branch `agent/design-money`.
**Related:** `ClosedFormMoneyCore.md` (the stable forms and the decimal kernels), `ExactAccumulators.md`,
`ScaledIntegerMoney.md` (the ledger schedule), `MoneyCoreRoadmap.md`.

Every number is **MEASURED** (file cited) or **ESTIMATE** (basis stated).

---

## 1. Objective

Remove the repeated work in the money core (a power per period, a payment per period, a two-word arithmetic per call, a
shape constant per call) **without changing any result the owner has not decided to change**. To make that possible,
sort every candidate change into one of three classes and give each class its own rule:

- **A. Bit-identical refactors** (caching, hoisting, batch APIs that compute the same per-period expression): ship on
  proof of bit identity.
- **B. Decimal-only certified changes** (recurrences inside a certified `Float192` kernel): ship under
  `ClosedFormMoneyCore.md`'s audit; the results are the correctly rounded values whatever the internal route.
- **C. Changes that move `Double` bits** (stable forms, recurrences, Horner's rule, exact sums): **owner decision**, on a
  separate branch from `main`, with a change table.

## 2. Motivation

### 2.1 Repeated work (MEASURED, `Scripts/reference-fixtures/evidence/2026-12-29_decimal_measure/README.md`, Q2 and Q6)

| where | what is repeated | cost |
|---|---|---|
| `npv`, `npvExcel`, `calculateNPVDerivative`, `profitabilityIndex`, `discountedPaybackPeriod`, `mirr` | `wholePower(1 + r, t)` per period, each building a new `DoubleWordArithmetic` in decimal | about 53 decimal operations a flow; npv(20) 22.4 µs decimal, 166.5 ns `Double` |
| `interestPayment`, `principalPayment` | recompute `payment`, and so `(1 + r)^n`, every call | `interestPayment` 3,496 ns decimal |
| a 360-period schedule built from `interestPayment` + `principalPayment` | 720 library calls, 222,006 decimal operations | 4.44 ms decimal, 68.5 µs `Double` |
| `cumulativeInterest(a…b)` | one `interestPayment` per period | 3 ranges: 619 µs decimal, 16.2 µs `Double` |
| `DoubleWordArithmetic<T>()` | a cast, a lock and a dictionary lookup per construction (`doubleWordArithmetic.swift:84`, `:754`) | 86 ns each; 20 per npv(20) call: 1.7 µs, 7.7% of npv, 3.5% of payment |
| `bondPrice` | `T.pow` per coupon | 21 calls, about 1.9 µs each in decimal: the whole 36.25 µs |
| incomplete gamma `P(a, x)` | `GammaStepTermShape` per call, which depends only on `a` | 71% of P(2.5, 1.667) in decimal (119.3 of 168.3 µs), 59% in `stirlingRemainderWord` |

`DoubleWordArithmetic<T>()` appears at 23 call sites in `Sources/BusinessMath` (MEASURED by `grep`, 2026-12-31).

### 2.2 The hand-built schedule amplifies the payment's error (MEASURED, `…/2026-12-29_decimal_measure/STRESS.md`, section 3)

A user who writes `balance ← balance + balance·r − payment` for `n` periods turns the payment's rounding error `δP`
into a final-balance error of `δP·E_n/r` (with `E_n = (1 + r)^n − 1`), and each period's own rounding is multiplied by
the growth still to come. Measured: the final balance is not zero to the cent in 33 of 908 cases at notional 1e6
(max 9.0e6 currency units, `g ≥ 1.5e27`), 64 at 1e12, 813 of 898 at 1e30. Part of it is the payment's own cancellation
error (`ClosedFormMoneyCore.md`, 2.1), amplified. Inside a realistic band (`r ≤ 1%`, `n ≤ 480`, notional ≤ 1e15) the
decimal final balance is within 7e-11 cents of zero; `Double`'s is up to 5.1e8 cents.

The library has the same recurrence: `DebtInstrument.schedule()` (`Financial Statements/DebtInstrument.swift:172-183`)
runs `currentBalance −= levelPayment − currentBalance·periodicRate` in `Double` with its own `pow`-based level payment
(`:332-341`). It is `Double`-only; the stress test did not run it, but its arithmetic is the user loop's.

## 3. Goals and non-goals

**Goals**

1. A schedule API that computes `payment` once and each period's figures from a stable expression, so no error is
   amplified by the growth still to come.
2. Hoisted and cached invariants, bit-identical.
3. A measured table, per function, of what each class-C change does to `Double` bits and error, so the owner decides
   from numbers.

**Non-goals**

- Changing `Double` results in this proposal's class A or B work.
- `DebtInstrument` (Double-only struct). Its schedule should use the new API eventually; that is a class-C change for
  `Double` and goes with the stable-form decision.

## 4. Class A: bit-identical refactors

### 4.1 `DoubleWordArithmetic` built once per call

Hoist the construction out of loops and pass it down: `wholePowerInTwoWords(_:_:arithmetic:)` gains an `arithmetic`
parameter; `npv` and its siblings build one before the loop. The value is the same struct (`TwoWordConstantCache`
returns the derived constants bit for bit, `doubleWordArithmetic.swift:74-80`), so every result is bit-identical.
ESTIMATE: npv(20) in decimal saves the 1.7 µs above (7.7%). After `ClosedFormMoneyCore.md` the decimal money path no
longer reaches `wholePowerInTwoWords`, so the main beneficiaries become the special functions (23 sites) and any other
non-binary `Real` type.

### 4.2 The incomplete-gamma shape constant

`GammaStepTermShape<T>(a, arithmetic:)` (`incompleteFunctionStepTerms.swift:55-95`) depends only on `a`. The inverse
already takes a `preparedShape` (`inverseRegularizedLowerIncompleteGamma.swift:267`). Proposed:

- `DistributionGamma<T>` (and the chi-squared, Erlang and Poisson types that evaluate `P` at a fixed shape) build the
  shape once at `init` when `T.radix != 2` (decimal) and pass it to every `cdf` call. A value stored in an immutable
  struct: no global state, `Sendable` as it stands.
- No global cache. A per-type, per-shape cache would be mutable global state with a lock (the `TwoWordConstantCache`
  pattern), unbounded unless given an eviction rule, and its hit rate depends on the caller. Rejected for now.

Bit-identical by construction (the same function of `a`), checked by the sweep. ESTIMATE: repeated-shape `P` in decimal
saves the measured 71%; one-off calls (`regularizedLowerIncompleteGamma(a:x:)` directly) save nothing.

For `Double`, the half-integer shapes take a table (`incompleteFunctionStepTerms.swift:44`); whether general `Double`
shapes spend comparable time on the constant is **not measured** and must be before claiming a `Double` gain.

### 4.3 Other invariants (listed, not designed here)

- The 2/π constant parsed from a `String` on every `Wide` reduction (`WideTrigonometry.swift:159`; a reduction measured
  2.2 µs as a unit, README Q3). Bit-identical. Belongs with the special-function work.
- `interestPayment` and `principalPayment` each recompute `payment`: the batch API (section 6) removes this for schedules;
  the single-period functions keep their signatures.

## 5. Class C: changes that move `Double` bits

### 5.1 Measured effect on `Double` (MEASURED, `Scripts/reference-fixtures/evidence/2026-12-31_money_recurrences/README.md`)

The library's `Double` code transcribed into Python, checked against the library's own recorded results (6,998, 6,992
and 7,000 of 7,000 bit-identical for payment, interestPayment and npv), then each variant evaluated on the 7,000 stress
inputs per function against mpmath at 120 digits. Errors in units in the last place of the exact value:

| function | variant | max ulps | mean ulps | results whose bits change | worse than today |
|---|---|---|---|---|---|
| payment | today | 6.574e6 | 1.379e5 | | |
| payment | stable (`expm1`/`log1p`) | 3.391 | 0.598 | 5,729 of 7,000 (82%) | 241 cases, by at most 1.49 ulps |
| interestPayment | today | 2.791e136 | 3.993e132 | | |
| interestPayment | stable balance | 288.9 | 4.30 | 6,719 of 7,000 (96%) | 408 cases; 9 by more than 50 ulps (max 235) |
| npv | today | 91.1 | 1.548 | | |
| npv | Horner in `v` | 89.1 | 0.992 | 4,584 of 7,000 (65%) | 716 cases, by at most 40 ulps |
| npv | factor recurrence | 92.1 | 1.554 | 451 of 7,000 (6.4%) | 243 cases, by at most 9 ulps |

Reading:

- **The stable forms are defect fixes.** They take `payment` from millions of ulps to under 3.4, and `interestPayment`
  from "every digit lost" to under 300. The residual in `interestPayment` is `log1p`'s last-bit error times `L`, and the
  input rounding of `r` (which today's form suffers equally). A two-word `ℓ` (the library has two-word arithmetic) is
  the measurement to make next; it would likely bring the residual near the input-conditioning floor (ESTIMATE, not
  measured).
- **Horner's rule and the factor recurrence are not accuracy fixes for `Double`** at these horizons: Horner improves the
  mean and worsens 716 cases; the recurrence is a wash. Their only argument in `Double` is speed, and `Double` npv(20)
  is already 166.5 ns (MEASURED, README Q2). ESTIMATE of the saving: up to about 100 ns per call (20 libm `pow` calls at
  roughly 5 to 9 ns each, against `Double` `pow` 9.25 ns MEASURED, replaced by multiplies). Not worth moving 65% of the
  bits.
- Horizons beyond 60 flows were not measured. A recurrence's error grows with `t`; at 360 periods it will be larger
  (ESTIMATE: worst case `t·u` per factor, so up to about 360 ulps per term).

### 5.2 Per-function table of what must still be measured

| function | change | measured here? | must measure |
|---|---|---|---|
| `payment`, `interestPayment`, `principalPayment` | stable forms | yes (above) | two-word `ℓ`; `fv ≠ 0`; annuity due |
| `presentValueAnnuity`, `futureValueAnnuity` | stable forms | no | all |
| `cumulativeInterest`, `cumulativePrincipal` | closed forms of `ClosedFormMoneyCore.md` 6.3 | no | all; the absolute-bound cancellation of `cumulativeInterest` in `Double` |
| `npv` family | Horner / recurrence | yes, ≤ 60 flows | 360 and 1,200 flows |
| `bondPrice` | one `pow` for `v^f`, recurrence or closed form for the rest | no | all; note `Double` `bondPrice` is 6.3 µs MEASURED while 21 `Double` `pow` calls are about 0.2 µs (ESTIMATE from 9.25 ns each), so the `Double` time is elsewhere (the date arithmetic, not measured) and the `Double` speed gain is small |
| `mirr` | `expm1(log(ratio)/n)` instead of `pow(ratio, 1/n) − 1` | no | all; STRESS.md: decimal max 4.5e4 ulps, `Double` 7,220 |
| `DebtInstrument.schedule()` | the batch API | no | all |

### 5.3 Policy options for the owner

| option | what | for | against |
|---|---|---|---|
| C1. Opt-in only | new functions or a `method:` parameter; existing functions bit-identical forever | no one's results move | the existing functions keep returning millions-of-ulps payments in `Double`, which the fail-silent rule calls plausible-but-wrong |
| C2. Replace in place | every class-C change on a branch off `main`, one change table, one release note | one algorithm per function | moves bits for speed-only changes that do not improve accuracy (5.1) |
| **C3. Split by purpose (recommended)** | **accuracy fixes replace in place** (stable forms for payment, interest/principal, annuities, cumulative sums, mirr); **speed-only changes that move `Double` bits are not made in `Double`** (Horner and recurrences stay decimal-internal, class B) | fixes the defects the stress test found; never trades `Double` accuracy for speed silently | 82 to 96% of `Double` payment and interest results change their last bits; Excel parity must be re-checked |

Under C3 the stable-form change for `Double` is its own branch from `main` (`fix/money-stable-forms`), with:

1. the change table over the stress inputs and every money fixture (`project/plans/double_money_changes.tsv`): old bits,
   new bits, exact value, both errors;
2. a gate: no new result worse than the old by more than the measured worst (1.49 ulps for payment; 235 for
   interestPayment, unless the two-word `ℓ` closes it), and every catastrophic case (old error over 1e3 ulps) fixed;
3. the Excel parity tests (`FormulaTVMFunctionTests`, `FinancialReferenceValidationTests`, `TVMReferenceTests`) re-run;
   where Excel's own `Double` formula is the cancelling one, the library now differs from Excel, which the
   documentation says;
4. a CHANGELOG entry under "Changed" naming the functions, the share of results that move, and that the movement is
   toward the exact value.

## 6. The batch schedule API

```swift
/// One period of an amortization schedule.
public struct AmortizationPeriod<T: Real & Sendable>: Sendable, Equatable {
	public let period: Int
	public let openingBalance: T
	public let interest: T
	public let principal: T
	public let payment: T
	public let closingBalance: T
}

/// The full schedule of a level-payment loan, every figure from a stable closed form.
///
/// `payment` is computed once. Each period's balance is `B_j = (pv·G_j·E_{n−j} + fv·E_j)/E_n`
/// (`ClosedFormMoneyCore.md`, 6.3), so the error of period `j` does not depend on the periods before it and is not
/// multiplied by the growth to come. Interest is `r·B_{j−1}` and principal `B_{j−1} − B_j`, the library's definitions.
@_specialize(exported: true, where T == Double)
public func amortizationSchedule<T: Real & Sendable>(
	presentValue: T,
	rate: T,
	periods: Int,
	futureValue: T = T.zero,
	type: AnnuityType = .ordinary
) -> [AmortizationPeriod<T>]
```

- In `Double` (class C under C3, since it introduces the stable form): one `log1p`, and per period two `exp`/`expm1` at
  6.28 ns each (MEASURED, `Double` exp, README Q2) plus a handful of arithmetic: ESTIMATE 15 to 30 ns a period, 6 to
  11 µs for 360, against 68.5 µs MEASURED for the 720-call loop.
- In decimal, through a batch kernel (class B): `G_j` by the recurrence `G_j = G_{j−1}·(1 + r)` and `E_m` by the
  backward recurrence `E_{m+1} = (1 + r)·E_m + r` (no cancellation for `r > 0`), both in `Float192`. Each recurrence adds
  at most about `u` relative per step, so after `2^20` steps the bound is still about `2^-171` (ESTIMATE): ample for
  Ziv, which certifies every figure individually. ESTIMATE 0.1 to 0.2 ms for 360 periods (three certified figures a
  period at roughly 100 to 200 ns each), against 4.44 ms MEASURED.
- **Consistency:** under a certified kernel each figure is correctly rounded on its own, so `interest + principal`
  need not equal `payment` in the last digit. A period's `closingBalance` and the next period's `openingBalance` are the
  same exact quantity rounded once, so they are equal. The sum identity is not guaranteed in the
  last ulp; a ledger that needs it uses `Settlement.amortizationSchedule` in `FixedMoney` (`ScaledIntegerMoney.md` 7.3),
  where the identity is exact by construction. The DocC says this.
- **For `.due`:** the same identities with the library's due adjustments (`Payment.swift:221-268`).

`cumulativeInterest` and `cumulativePrincipal` take their closed forms from `ClosedFormMoneyCore.md` and no longer loop.

## 7. Numerical contract

| change | class | `Double` result | decimal result |
|---|---|---|---|
| `DoubleWordArithmetic` hoist | A | bit-identical | bit-identical |
| gamma shape at `init` | A | bit-identical | bit-identical |
| `amortizationSchedule` (new) | C (Double), B (decimal) | per figure within the stable form's measured error (payment ≤ 3.4 ulps, interest ≤ 289 ulps on the stress inputs; to be re-measured for the schedule) | each figure correctly rounded |
| stable forms in existing functions | C | moves (5.1) | correctly rounded (`ClosedFormMoneyCore.md`) |
| Horner / recurrence in `npv` | B only | unchanged | correctly rounded |

## 8. Failure, NaN and overflow

Unchanged by class A. The schedule API: `periods <= 0` returns an empty array (not a plausible schedule); a NaN input
gives NaN figures in every period (propagated, as today's functions do); a growth that overflows gives infinite figures
from the period where it does, not a clamped number; in decimal the kernel declines and the reference path answers.

## 9. Test and evidence plan

- **Class A:** the full `Double` and decimal bit sweeps over every money and special function touched, before and
  after; a single changed bit fails the change. Mutant: pass a `DoubleWordArithmetic` derived with a perturbed constant
  (the sweep must catch it).
- **Schedule API:** closing balance of the last period equals `fv` within the stated bound; every figure against mpmath
  at 120 digits on the stress inputs (and the 360- and 1,200-period horizons the stress test lacks); interest and
  principal against the existing single-period functions (which after C3 use the same stable form, so they must agree
  bit for bit; before C3 they differ, and the test records how much).
- **Class C (owner branch):** the change table of 5.3, the Excel parity re-run, the measured gate.
- **Mutants:** use the forward recurrence for `E` (cancellation for small `n − j`, must fail); drop the `fv·E_j` term;
  swap `G_j` and `E_{n−j}` (asymmetric fixture required).

## 10. Migration and CHANGELOG

- Class A: "Changed (performance)", no result changes.
- `amortizationSchedule`: "Added".
- Class C under C3: "Changed", per function, with the share of moved results and their direction.

## 11. Estimated gain (all ESTIMATE unless marked)

| change | basis | gain |
|---|---|---|
| hoist `DoubleWordArithmetic` | 86 ns × 20 per npv (MEASURED) | 7.7% of decimal npv; nothing after `ClosedFormMoneyCore.md` takes npv off this path |
| gamma shape at `init` | 71% of P (MEASURED) | about 3.4x for repeated-shape decimal `P` |
| schedule API, decimal | 3 certified figures × 360 at 100 to 200 ns | 4.44 ms to 0.1 to 0.2 ms (20x to 40x) |
| schedule API, `Double` | 2 libm calls per period at 6.28 ns (MEASURED) | 68.5 µs to 6 to 11 µs (6x to 11x) |
| `cumulativeInterest` closed form | 3 exponentials instead of a loop | decimal 206 µs per range to about 1 µs; `Double` 5.4 µs per range to about 50 ns |

## 12. Risks

| risk | mitigation |
|---|---|
| A "bit-identical" refactor is not (a constant derived differently on a first call race) | the sweep; `TwoWordConstantCache` already derives the same value on both racing threads |
| Owner chooses C1 and the defects stay in `Double` | state plainly in the CHANGELOG and DocC that `Double` `payment` can be millions of ulps off when `r·n` is small |
| Schedule figures not summing in the last ulp surprises users | documented; `FixedMoney` ledger schedule for those who need the identity |
| Excel parity tests fail under C3 | expected where Excel cancels; each such case documented with the exact value |

## 13. Alternatives considered

1. **Recurrences everywhere, in both types.** Fast, and in `Double` measured no better (npv) or adds error growing with
   the horizon. Rejected for `Double`; kept inside certified decimal kernels where `Float192`'s headroom absorbs it.
2. **A global memo cache for shape constants and powers.** Rejected: mutable global state, unbounded, caller-dependent.
3. **Leave the schedule to users.** Rejected: STRESS.md shows what users' recurrences do.

## 14. Adversarial review

**Strongest case for a different approach.** Make no `Double` change at all (C1): `Double` is the trading mode, its users
accept rounding, and a library that moves 82% of payment bits in a minor release will break more downstream snapshot
tests than it fixes real problems; the catastrophic cases need `r·n < 1e-4`, which no real loan has.

**Where this design is most likely wrong.** The claim that the stable forms are uniformly better in `Double`: they are
much better in the bad cases and up to 235 ulps worse in a few benign ones, and the two-word `ℓ` that would fix that is
not measured. Also, the schedule API's decimal estimate assumes Ziv per figure costs 100 to 200 ns, extrapolated from
`exp`'s fixed cost.

**What an experienced critic would say.** "A 1e-7 per-period rate over 12 periods is not a loan." True for loans; not for
overnight-rate accruals, daily compounding with small spreads, or the `r → 0` limit any solver passes through. The
stable form is the textbook-correct formula, and the library's fail-silent rule does not exempt inputs that are merely
unusual.

## 15. Future directions

- A two-word `ℓ` for `Double` stable forms.
- Batch `npv` over many rates (one flow vector, a rate grid) for yield curves and IRR brackets.
- Moving `DebtInstrument` onto the schedule API and generic `T`.

## 16. Open questions for the owner

1. **Policy: C1, C2 or C3?** (Recommended C3: fix accuracy defects in place, never trade `Double` accuracy for speed.)
2. Should the `Double` stable-form branch wait for the two-word `ℓ` measurement, or ship the plain form (payment ≤ 3.4
   ulps, interest ≤ 289 ulps measured) first?
3. `amortizationSchedule`: new public API in 3.0.0, or after?
4. Precompute the gamma shape in distribution `init` for decimal only (proposed), or for all types (needs a `Double`
   measurement)?
5. `DebtInstrument.schedule()`: move it to the new API as part of the stable-form branch, or leave the `Double` struct
   alone until it becomes generic?

## 17. Documentation strategy

API docs for `amortizationSchedule` and `AmortizationPeriod`, with the consistency note of section 6. The narrative
article of `ClosedFormMoneyCore.md` gains a section on schedules and why a hand-built recurrence amplifies error.

## 18. ADR check

Reviewed ADR-001 to ADR-011: none applies. New ADR if C3 is adopted: **"Accuracy fixes may change `Double` bits;
speed changes may not"**, category performance.
