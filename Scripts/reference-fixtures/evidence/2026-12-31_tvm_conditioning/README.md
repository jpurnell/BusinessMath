# Time-value formulas without cancellation (2026-12-31)

Branch `fix/stable-tvm-formulas`, cut from `main` at `45a6ae7d`. The defect was measured by the large-notional stress
test (`agent/decimal-speed-wip`, `evidence/2026-12-29_decimal_measure/STRESS.md`, cause 1): `payment` lost
`log10(1/(r·n))` digits to `(1+r)^n − 1`, the loan balance behind `interestPayment` was the difference of two numbers
of size `pv·(1+r)^j`, and `mirr` lost digits to `x^(1/n) − 1`.

## Files

| Path | What |
|---|---|
| `../../generate_tvm_conditioning.py` | Fixture generator: draws through `decimal-sweep draws 20261231`, exact values from mpmath 1.4.1 at 120 digits, the proven bound per case. Draws nothing itself. |
| `Tests/BusinessMathTests/Fixtures/tvmConditioning.json` | 690 cases (6 per function and class, plus every 100th stress instrument), each with exact value and bound for `RealDecimal128` and `Double`. |
| `Tests/.../TVM Tests/TVMConditioningTests.swift` | Asserts every case within its bound, both types; plus the zero-coupon and same-class literal cases. |
| `inputs/stress-tvm.tsv` | The 7,000 TVM instruments of the 2026-12-31 stress test (`stress-20261231.tsv.gz`, rows `payment`; gzip-decompressed sha256 of the source file `8b4005a8…7216`). |
| `inputs/measure-inputs.tsv.gz` | The measurement set: all 7,000 stress instruments as payment, interest, principal and (n ≤ 480) cumulative interest, plus 100 draws per function and input class. 34,323 cases. |
| `harness/` | `TVMMeasure`: evaluates every measurement case in both types against a tree given by `BM_TREE`. |
| `scripts/measure_oracle.py` | Errors in ulps, old against new, from mpmath; draws nothing. |
| `raw/` | Logs and exit codes of every run cited here. |
| `results/` | The measurement tables. |

## Error bounds

`u` is the unit roundoff (`Double` 2^-53; `RealDecimal128` 5·10^-34; one ulp is at most 2u in either). The elementary
functions' bounds, in units of u: `Double` `log1p`, `expm1`, `log`, `pow` 2 each (one ulp); `RealDecimal128` `log1p` 2,
`expm1` 1, `log` 1, `pow` **10** (5 ulps: the 2026-12-31 stress test measured `wholePower` at about 4 ulps, above the
documented 2, so the measured figure is used; see open questions). Every bound below is in `generate_tvm_conditioning.py`
(`derived`, `bound`) and is what the test asserts, plus half an ulp of the reference.

Primitives (`Compounding.swift`), with `λ = log1p(r)` and `x = m·λ`:

| Quantity | Form | Bound (relative) | Double | Decimal |
|---|---|---|---|---|
| `x` | `T(m)·log1p(r)` | log1p + 1 | 3u | 3u |
| `E⁻ = (1+r)^m − 1`, `x ≤ 0` | `expm1(x)`; the factor `x·e^x/(e^x−1)` is ≤ 1 | x + expm1 | 5u | 4u |
| `(1+r)^m − 1`, `0 < x`, power < 2 | `expm1(x)`; factor ≤ 2 ln 2 < 1.39 | 1.39·x + expm1 | 6.2u | 5.2u |
| `P = (1+r)^m` | `pow(fl(1+r), m)·(1 + e/fl(1+r))^m`, `e` the exact rounding error of `1+r` (Sterbenz in every radix) | pow + 2 | 4u | 12u |
| `(1+r)^m − 1`, power ≥ 2 | `P − 1`, amplification ≤ 2 | 2P + 1 | 9u | 25u |
| `1 − (1+r)^−m`, `r > 0` | `−expm1(−x)` | E⁻ | 5u | 4u |

Level annuity (`LevelAnnuity`), `r > 0`, `d_m = (1+r)^−m`, `D_m = 1 − d_m`; for `−1 < r < 0` the same with `g_m = (1+r)^m`
and `E_m = g_m − 1` (README of `LevelAnnuity` in `Compounding.swift` has both sets of forms):

| Function | Form | Bound | Double K | Decimal K |
|---|---|---|---|---|
| payment | `r·(pv − fv·d_n)/D_n` | `K·u·r(|pv| + |fv·d_n|)/D_n` | 13 (+2 due) | 20 (+2) |
| interestPayment | `r·[pv·D_m + fv·d_m·D_j]/D_n`, `m = n − j` | `K·u·r(|pv·D_m| + |fv·d_m·D_j|)/D_n` | 19 (+2) | 25 (+2) |
| principalPayment | `r·(pv − fv)·d_m/D_n` | `K·u·|value|` | 13 (+2) | 20 (+2) |
| cumulative* | pairwise sum of the above | Σ term bounds + (⌈log2 N⌉ + 1)·u·Σ(|term| + bound) | | |
| futureValueAnnuity | `pmt·((1+r)^n − 1)/r` | `K·u·|value|` | 13 (+2) | 29 (+2) |
| presentValueAnnuity | `pmt·(1 − (1+r)^−n)/r` | `K·u·|value|` | 13 (+2) | 29 (+2) |
| mirr | power-corrected factors, pairwise sums, `expm1(log(ratio)/n)` in (1/2, 2) | `u·[(2(P+1) + ⌈log2 N₊⌉ + ⌈log2 N₋⌉ + 1)·(1+v)/n + own]` | | |
| equivalentRate, cagr, zero-coupon YTM | `rootMinusOne` | `u·[(1+v)/n + own]`, own = 6.2|v| (3.8 decimal) in the band, `(|ln(1+v)| + pow)(1+v) + |v|` outside, `|v|` at n = 1 | | |
| nominalRate | `powerMinusOne(1/k)`, × k | `(max(1.39(log1p+2)+expm1, 2(P+|x|)+1, E⁻+1) + 1)·u·|v|` | | |
| effectiveRate | `powerMinusOne(k)` at `r = nom/k` | `(κ + E + 1)·u·|v|`, κ the sensitivity to the rounding of `nom/k` | | |
| periodsToGrow | `log(fv/pv)/log1p(r)` | `u·|v|·(1/|ln ratio| + log + log1p + 1)` | | |
| numberOfPeriods | `log1p(−(pv+fv)/(pv+k))/log1p(r)`, `k = pmt(1+r·type)/r` | `u·|v|·(φ(3κ+3) + 2·log1p + 1)`, κ = |k|/|pv+k|, φ = |q/((1+q)log1p q)| | | |
| annuityResidual | `pv·P + pmt·adj·E/r + fv` | `(max(P+1, E+4) + 2)·u·Σ|legs|` | | |

Each "scale" is the sum of the magnitudes of the terms the form adds, computed exactly by the oracle. Where a payment or
balance is small because `pv` and `fv` nearly cancel, that is the problem's own sensitivity: the inputs themselves,
perturbed by one rounding, move the answer by that much.

## Sweep of the class

Searched `Sources/BusinessMath` for `pow(` / `.pow(` / `exp(` / `log(` next to `− 1` or `1 −`, `factor − 1`, `growth − 1`,
annuity and compounding factors, rate solvers and conversions, balance code (`grep` patterns in the commit message of
the sweep; distribution and statistics files excluded: no rate compounding there). Verdicts at `45a6ae7d`:

| Site (at 45a6ae7d) | Expression | Verdict |
|---|---|---|
| `TVM/Payment.swift:94-98` `payment` | `(pv·r·g − fv·r)/(g − 1)` | **defect, fixed** (LevelAnnuity) |
| `TVM/Payment.swift:241-254` `interestPayment` | `pv·g_j − pmt·(g_j − 1)/r` | **defect, fixed** (balance closed form) |
| `TVM/Payment.swift:162-185` `principalPayment` | `payment − interestPayment` | **defect, fixed** (`r(pv−fv)g_{k−1}/(g_n−1)`) |
| `TVM/Payment.swift` `cumulativeInterest`, `cumulativePrincipal` | sums of the above, left to right | **defect (inherited), fixed**; now pairwise |
| `TVM/FutureValue.swift:183-185` `futureValueAnnuity` | `(g − 1)/r` | **defect, fixed** |
| `TVM/PresentValue.swift:194-196` `presentValueAnnuity` | `(1 − g^−n)/r` | **defect, fixed** |
| `TVM/IRR.swift:332` `mirr` | `x^(1/n) − 1`; factors `pow(1 + r, t)` | **defect, fixed** (`rootMinusOne`, corrected power) |
| `TVM/SolvingTheAnnuity.swift:51-52` `annuityResidual` (→ `periodicRate`) | `(g − 1)/r` | **defect, fixed** |
| `TVM/SolvingTheAnnuity.swift:116-122` `numberOfPeriods` | `log((k−fv)/(pv+k))/log(1+r)` | **defect, fixed** (`log1p` twice) |
| `TVM/SolvingTheAnnuity.swift:296` `periodsToGrow` | `/log(1 + r)` | **defect (Double), fixed** |
| `TVM/SolvingTheAnnuity.swift:319` `nominalRate` | `(1+e)^(1/k) − 1` | **defect, fixed** |
| `Valuation/Debt/ExcelBondFunctions.swift:286` `effectiveRate` | `(1 + n/k)^k − 1` | **defect, fixed** |
| `Valuation/Debt/ExcelBondFunctions.swift:321` `equivalentRate` | `x^(1/n) − 1` | **defect, fixed** |
| `Time Series/Growth/GrowthRate.swift:187` `cagr` | `x^(1/y) − 1` | **defect, fixed** |
| `Valuation/Debt/BondPricing.swift:649` `ZeroCouponBond.yieldToMaturity` | `x^(1/t) − 1` | **defect, fixed** |
| `Financial Statements/DebtInstrument.swift:262` `effectiveAnnualRate` (Double) | `pow(1 + r/n, n) − 1` | **defect, fixed** (calls `effectiveRate`) |
| `Financial Statements/LeaseAccounting.swift:838` `leasePaymentsPV` (Double) | `(1 − pow(1+r, −n))/r` | **defect, fixed** (calls `presentValueAnnuity`) |
| `Valuation/CreditDerivatives/HazardRateModel.swift:78` `ConstantHazardRate.defaultProbability` | `1 − exp(−λt)` | **defect, fixed** |
| `Valuation/Debt/CreditSpreadModel.swift:196-208` `creditSpread` | `−log(1 − EL·T)` | **defect, fixed** (`log1p`) |
| `Valuation/Debt/RecoveryModel.swift:288-289` `impliedRecoveryRate` | `1 − exp(−sT)` | **defect, fixed** |
| `Valuation/CreditDerivatives/HazardRateModel.swift:183` `TimeVaryingHazardRate.defaultProbability` | `1 − exp(−∫λ)` | **defect, NOT fixed** (no oracle test written; owner decision) |
| `Valuation/CreditDerivatives/CreditTermStructure.swift:75` `defaultProbability` | `1 − exp(−∫λ)` | **defect, NOT fixed** (same) |
| `Valuation/Debt/CreditSpreadModel.swift:443-445` `CreditCurve.cumulativeDefaultProbability` | `1 − exp(−λT)` | **defect, NOT fixed** (same) |
| `Time Series/Growth/TrendModel.swift:716, 737` `ExponentialTrend.growthRate`, `summary` | `exp(b) − 1` | **defect, NOT fixed** (same; needs a fit to test) |
| `Financial Statements/DebtInstrument.swift:340-342` `calculateLevelPayment` (Double, private) | `r·g/(g − 1)` | **defect, NOT fixed** (feeds the schedule recurrence; same) |
| `Fluent API/Templates/RealEstateModel.swift:456-457` mortgage payment (Double, private) | `r·g/(g − 1)` | **defect, NOT fixed** (same) |
| `TVM/FutureValue.swift:49`, `TVM/PresentValue.swift:75`, `TVM/NPV.swift:87,126,244,312,471`, `TVM/XNPV.swift:124,329`, `Valuation/Debt/BondPricing.swift:301,418,503,511,630,689,918,963,998,1005`, `ExcelBondFunctions.swift:89-94,218`, `Equity/*` discount factors, `CustomerLifetimeValue.swift:195,210,363`, `Fluent API` growth projections | `pow(1 + r, t)` multiplied or divided, no subtraction | **benign for cancellation.** A different defect remains in `Double`: `1 + r` is rounded before the power, a relative error up to `t·u` (360 ulp at t = 360). Not this class; not fixed (open question). |
| `DebtInstrument.swift:175-236`, `LeaseAccounting.swift:423-425`, `RealEstateModel.swift:228-230,343-345` | schedule recurrences `balance ← balance + balance·r − pmt` | **different class** (error growth in a recurrence, STRESS.md cause 3); not fixed |
| `Valuation/Debt/NelsonSiegel.swift:137` | `−expm1(−τ/λ)/(τ/λ)` | already stable |
| `Options/BinomialTree.swift`, `BlackScholes.swift`, `MertonModel.swift`, `CDSPricing.swift`, `DiscountCurve.swift`, `CallableBond.swift` | `exp(±r·t)` as factors | benign (no subtraction from one) |
| `Fluent API/ScenarioBuilder.swift:331,348` | `factor − 1` of a user-given factor | benign (input, one rounding) |
| `Depreciation.swift:165` | `pow(retained, period − 1)` | benign |

RESULTS_PLACEHOLDER
