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

Primitives (`Compounding.swift`), with `λ = log(1 + r)` (`log` of the base when it is exact, else `log1p(r)`) and `x = m·λ`:

| Quantity | Form | Bound (relative) | Double | Decimal |
|---|---|---|---|---|
| `x` | `T(m)·log1p(r)` | log1p + 1 | 3u | 3u |
| `E⁻ = (1+r)^m − 1`, `x ≤ 0` | `expm1(x)` while the power is above 1/2 (the factor `x·e^x/(e^x−1)` is ≤ 1); `P − 1` from 1/2 down | max(x + expm1, P + 1) | 5u | 13u |
| `(1+r)^m − 1`, `0 < x`, power < 2 | `expm1(x)`; factor ≤ 2 ln 2 < 1.39 | 1.39·x + expm1 | 6.2u | 5.2u |
| `P = (1+r)^m` | `pow(fl(1+r), m)·(1 + e/fl(1+r))^m`, `e` the exact rounding error of `1+r` (Sterbenz in every radix) | pow + 2 | 4u | 12u |
| `(1+r)^m − 1`, power ≥ 2 | `P − 1`, amplification ≤ 2 | 2P + 1 | 9u | 25u |
| `1 − (1+r)^−m`, `r > 0` | `−E⁻` at `−m` | E⁻ | 5u | 13u |

Level annuity (`LevelAnnuity`), `r > 0`, `d_m = (1+r)^−m`, `D_m = 1 − d_m`; for `−1 < r < 0` the same with `g_m = (1+r)^m`
and `E_m = g_m − 1` (README of `LevelAnnuity` in `Compounding.swift` has both sets of forms):

| Function | Form | Bound | Double K | Decimal K |
|---|---|---|---|---|
| payment | `r·(pv − fv·d_n)/D_n` | `K·u·r(|pv| + |fv·d_n|)/D_n` | 13 (+2 due) | 29 (+2) |
| interestPayment | `r·[pv·D_m + fv·d_m·D_j]/D_n`, `m = n − j` | `K·u·r(|pv·D_m| + |fv·d_m·D_j|)/D_n` | 19 (+2) | 43 (+2) |
| principalPayment | `r·(pv − fv)·d_m/D_n` | `K·u·|value|` | 13 (+2) | 29 (+2) |
| cumulative* | pairwise sum of the above | Σ term bounds + (⌈log2 N⌉ + 1)·u·Σ(|term| + bound) | | |
| futureValueAnnuity | `pmt·((1+r)^n − 1)/r` | `K·u·|value|` | 11 (+2) | 27 (+2) |
| presentValueAnnuity | `pmt·(1 − (1+r)^−n)/r` | `K·u·|value|` | 11 (+2) | 27 (+2) |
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
| `Stochastic/OrnsteinUhlenbeck.swift:109` `step`, `:143` `variance(at:)` (found by the review) | `1 − exp(−2κdt)` | **defect, fixed** (`−expm1`), literal test |
| `Stochastic/HullWhiteProcess.swift:119` `step` (review) | `1 − exp(−2a·dt)` | **defect, fixed**, literal test |
| `Stochastic/AutoregressiveOne.swift:131` `step` (review), `:164` `stationaryVariance` (found while fixing it) | `1 − pow(φ², dt)`, `1 − φ²` | **defect, fixed** (`−expm1(2dt·log|φ|)`, `(1−|φ|)(1+|φ|)`), literal tests |
| `Stochastic/OrnsteinUhlenbeck.swift:108`, `HullWhiteProcess.swift:118` mean part | `μ·(1 − e^(−κdt))` | benign: an absolute error of `u·|μ|` in a term of that size, no amplification |
| `Stochastic/HestonProcess.swift:380` | `(1 − exp(−κτ))/(κτ)` | **defect, NOT fixed** (inside a pricing integral; needs an oracle of the price; owner decision) |
| `Stochastic/JumpDiffusion.swift:149` | `exp(m + s²/2) − 1` | benign in effect: `k` enters the drift as `λ·k`, an absolute error of `λ·u`, not amplified |

## Measurements

**This section is the first round, at `0568436e` (its tables are in `results/0568436e/`).** The final tables, at
`52906891` on the 35,733 inputs of `inputs/measure-inputs-v2.tsv.gz` (the first 34,323 unchanged), are `results/tvm-*.csv`
and `results/gates/`; see "Review follow-up" below.

`TVMMeasure` built against `45a6ae7d` (old) and `0568436e` (new), release, on Starscream (Linux x86_64, Swift 6.4.4 —
swiftly had moved it from 6.4.3), over the 34,323 cases of `inputs/measure-inputs.tsv.gz`; errors by
`scripts/measure_oracle.py` (mpmath 1.4.1, 120 digits) in ulps of the exact value. Raw results:
`results/results-old-45a6ae7d.tsv.gz`, `results/results-new-0568436e.tsv.gz`. Tables: `results/tvm-summary.csv`
(per function, input class and type), `results/tvm-band.csv`, `results/tvm-worse.txt` (every case worse by more than one
ulp), `results/tvm-bound.txt` (**0 new results outside the proven bound**). `results/f8b69b17/` and `results/b52f63ec/`
are the two earlier rounds; each change between them is in the commit log.

### Realistic band (0 < r ≤ 1% per period, n ≤ 480, |pv|, |fv| ≤ 1e15)

| Function | Type | Cases | Old max | Old mean | New max | New mean | New worse by >1 ulp (max excess) |
|---|---|---|---|---|---|---|---|
| annuityResidual | binary | 199 | 7.551e+20 | 2.55e+19 | 2.832e+14 | 3.635e+12 | 0 (0) |
| annuityResidual | decimal | 200 | 5.24e+33 | 2.62e+31 | 5.24e+33 | 2.62e+31 | 2 (1e+13) |
| cumulativeInterest | binary | 2142 | 9.288e+07 | 1.433e+05 | 5.486 | 0.572 | 4 (1.374) |
| cumulativeInterest | decimal | 2142 | 3.364e+08 | 3.36e+05 | 6.108 | 0.7317 | 4 (2) |
| cumulativePrincipal | binary | 200 | 2.275e+08 | 1.255e+07 | 2.291 | 0.6646 | 0 (0) |
| cumulativePrincipal | decimal | 200 | 7.088e+07 | 9.87e+05 | 4.503 | 0.6883 | 0 (0) |
| futureValueAnnuity | binary | 200 | 2.362e+08 | 7.292e+06 | 2.942 | 0.6858 | 0 (0) |
| futureValueAnnuity | decimal | 200 | 2.599e+07 | 7.409e+05 | 6.774 | 0.8746 | 0 (0) |
| interestPayment | binary | 2139 | 2.954e+07 | 1.421e+05 | 3.16 | 0.6482 | 2 (1.374) |
| interestPayment | decimal | 2139 | 1.206e+09 | 7.514e+05 | 7.961 | 0.977 | 10 (7.922) |
| payment | binary | 2142 | 5.847e+08 | 1.522e+06 | 4.707 | 0.5579 | 1 (1.031) |
| payment | decimal | 2142 | 6.589e+07 | 1.303e+05 | 7.157 | 0.6002 | 7 (3.064) |
| presentValueAnnuity | binary | 200 | 2.366e+08 | 7.304e+06 | 2.133 | 0.6951 | 0 (0) |
| presentValueAnnuity | decimal | 200 | 2.348e+06 | 6.904e+04 | 5.167 | 0.7351 | 1 (2.694) |
| principalPayment | binary | 2142 | 4.276e+08 | 1.331e+06 | 3.275 | 0.6467 | 0 (0) |
| principalPayment | decimal | 2142 | 1.368e+08 | 1.689e+05 | 8.7 | 0.7218 | 9 (4.765) |

### The 2026-12-31 stress instruments (7,000; fv = 0, ordinary)

| Function | Type | Cases | Old max | Old mean | New max | New mean | New worse by >1 ulp (max excess) |
|---|---|---|---|---|---|---|---|
| cumulativeInterest | binary | 6325 | 5.726e+52 | 2.323e+50 | 2.553 | 0.5241 | 15 (1.678) |
| cumulativeInterest | decimal | 6325 | 4.338e+52 | 8.964e+49 | 6.108 | 0.653 | 15 (2.891) |
| interestPayment | binary | 7000 | 2.791e+136 | 3.993e+132 | 3.386 | 0.608 | 28 (2.41) |
| interestPayment | decimal | 7000 | 3e+136 | 4.462e+132 | 11.59 | 0.8155 | 29 (7.922) |
| payment | binary | 7000 | 6.574e+06 | 1.379e+05 | 3.086 | 0.4983 | 7 (2.076) |
| payment | decimal | 7000 | 2.031e+06 | 7403 | 7.175 | 0.5038 | 13 (3.205) |
| principalPayment | binary | 7000 | 5.67e+136 | 2.596e+134 | 3.838 | 0.6323 | 2 (1.513) |
| principalPayment | decimal | 7000 | 3e+137 | 4.369e+134 | 9.671 | 0.6944 | 21 (4.765) |

### All cases

| Function | Type | Cases | Old max | Old mean | New max | New mean | New worse by >1 ulp (max excess) |
|---|---|---|---|---|---|---|---|
| annuityResidual | binary | 573 | 7.551e+20 | 8.86e+18 | 7.903e+16 | 1.683e+15 | 20 (2.457e+16) |
| annuityResidual | decimal | 581 | inf | inf | inf | inf | 7 (2e+14) |
| cagr | binary | 183 | 8.958e+15 | 9.128e+14 | 4.811e+15 | 1.271e+14 | 2 (3.248e+10) |
| cagr | decimal | 200 | 3.382e+19 | 2.943e+17 | 4.224e+17 | 4.802e+15 | 2 (1.102e+11) |
| cumulativeInterest | binary | 6889 | 8.505e+263 | 1.235e+260 | 5.486 | 0.5286 | 20 (1.705) |
| cumulativeInterest | decimal | 6908 | inf | inf | 7.622 | 0.6477 | 18 (3) |
| cumulativePrincipal | binary | 579 | 1.285e+287 | 2.221e+284 | 2.766 | 0.6095 | 3 (1.342) |
| cumulativePrincipal | decimal | 600 | inf | inf | 4.503 | 0.6127 | 6 (3) |
| effectiveRate | binary | 398 | 2.125e+13 | 1.34e+11 | 5.26 | 0.5758 | 0 (0) |
| effectiveRate | decimal | 398 | 3.545e+13 | 2.564e+11 | 15.26 | 0.8684 | 1 (1) |
| equivalentRate | binary | 184 | 8.792e+15 | 1.262e+15 | 3.706e+15 | 9.865e+13 | 1 (5.089e+04) |
| equivalentRate | decimal | 200 | 3.931e+19 | 8.018e+17 | 4.918e+17 | 3.844e+15 | 1 (2.278e+09) |
| futureValueAnnuity | binary | 580 | 2.362e+08 | 2.515e+06 | 2.942 | 0.583 | 0 (0) |
| futureValueAnnuity | decimal | 600 | 2.599e+07 | 2.47e+05 | 6.774 | 0.7625 | 1 (2) |
| interestPayment | binary | 7557 | 1.27e+269 | 1.681e+265 | 3.386 | 0.6069 | 30 (2.559) |
| interestPayment | decimal | 7577 | inf | inf | 18.8 | 0.8123 | 34 (7.922) |
| mirr | binary | 200 | 6.628e+07 | 1.674e+06 | 2.421e+06 | 1.102e+05 | 11 (9.695e+05) |
| mirr | decimal | 200 | 2.722e+08 | 3.161e+06 | 8.218e+06 | 1.802e+05 | 10 (9.649e+04) |
| nominalRate | binary | 400 | 4.36e+13 | 2.661e+11 | 2.485 | 0.5493 | 6 (2.027) |
| nominalRate | decimal | 400 | 3.458e+13 | 3.158e+11 | 4.378 | 0.6781 | 2 (2.911) |
| numberOfPeriods | binary | 288 | 1.482e+11 | 4.16e+09 | 1.482e+11 | 4.152e+09 | 7 (29.03) |
| numberOfPeriods | decimal | 288 | 7.381e+10 | 1.956e+09 | 7.381e+10 | 1.955e+09 | 0 (0) |
| payment | binary | 7568 | 5.847e+08 | 5.073e+05 | 4.707 | 0.5033 | 11 (2.076) |
| payment | decimal | 7600 | 6.589e+07 | 4.09e+04 | 7.175 | 0.5045 | 17 (3.205) |
| periodsToGrow | binary | 400 | 4.636e+08 | 6.923e+06 | 1.928 | 0.473 | 1 (1.126) |
| periodsToGrow | decimal | 400 | 5.527 | 0.5761 | 5.527 | 0.5761 | 0 (0) |
| presentValueAnnuity | binary | 587 | 2.366e+08 | 2.49e+06 | 2.245 | 0.5672 | 0 (0) |
| presentValueAnnuity | decimal | 600 | 2.348e+06 | 2.453e+04 | 7.036 | 0.7874 | 1 (2.694) |
| principalPayment | binary | 7579 | 1.215e+293 | 1.603e+289 | 3.838 | 0.6296 | 5 (1.573) |
| principalPayment | decimal | 7600 | inf | inf | 9.671 | 0.6937 | 25 (4.765) |

(`annuityResidual` is a sum that cancels to near zero by construction; ulps of a residual near zero say nothing, and
its proven bound is relative to the size of its legs. `numberOfPeriods` and `mirr` are dominated by the inherent
sensitivity of the problem to the rounding of their inputs' combinations; see the bounds.)

### Where the new code is worse

**Per input class (max or mean over a class), one place:** `payment`, `deepNegativeRate` (−0.95 < r ≤ −0.5), `Double`:
max 1.572 → 1.808 ulps, mean 0.5325 → 0.4686. There `1 + r` is exact and nothing cancels in either form; the difference
is the order of roundings.

**Per input, 242 of 68,646 type-results are worse than the old code by more than one ulp** (`results/tvm-worse.txt`).
Apart from `annuityResidual`, `mirr`, `cagr`/`equivalentRate`/`numberOfPeriods` (whose ulps are dominated by inherent
sensitivity, both old and new within the bound), they are `RealDecimal128` `interestPayment`, `principalPayment`,
`payment` and their sums by up to 7.9 ulps (about 2.8u relative; the decimal ulp is as small as u/5), and `Double` by up to
2.4 ulps. Cause: for a short decimal rate and a modest term `pow(1 + r, m)` is **exact** (repeated squaring), so the old
formulas were exact wherever they did not cancel, while the new forms carry the rounding of `log(1 + r)`, `m·λ` and
`expMinusOne` (a few u, inside the proven bound). The worst case: `interestPayment` k = 2, n = 120, r = 0.92039403%,
pv = 6.32e12: old 0.039 ulps, new 7.961 ulps. This is reported, not fixed: see the open questions in the report.

### Results that change, for the CHANGELOG

Every function's results change in the last digits for most inputs (the "results changed" column). By class:

| Function | Class | Type | Cases | Results changed | Largest change (ulps) | Old max | New max |
|---|---|---|---|---|---|---|---|
| annuityResidual | deepNegativeRate | binary | 94 | 0 | 0 | 1.14e+16 | 1.14e+16 |
| annuityResidual | deepNegativeRate | decimal | 95 | 0 | 0 | 1e+212 | 1e+212 |
| annuityResidual | largeGrowth | binary | 99 | 36 | 2.882e+17 | 2.8e+17 | 7.903e+16 |
| annuityResidual | largeGrowth | decimal | 97 | 0 | 0 | 1e+202 | 1e+202 |
| annuityResidual | largeRate | binary | 84 | 5 | 3.603e+16 | 6.463e+16 | 6.463e+16 |
| annuityResidual | largeRate | decimal | 91 | 0 | 0 | inf | inf |
| annuityResidual | negativeRate | binary | 97 | 85 | 7.068e+17 | 7.068e+17 | 7.344e+15 |
| annuityResidual | negativeRate | decimal | 98 | 35 | 6e+15 | 2e+56 | 2e+56 |
| annuityResidual | realistic | binary | 100 | 99 | 1.308e+17 | 1.308e+17 | 1.159e+14 |
| annuityResidual | realistic | decimal | 100 | 76 | 6.7e+15 | 6.695e+15 | 8.704e+13 |
| annuityResidual | smallRateTimesTerm | binary | 99 | 99 | 7.551e+20 | 7.551e+20 | 2.832e+14 |
| annuityResidual | smallRateTimesTerm | decimal | 100 | 97 | 6.074e+19 | 5.24e+33 | 5.24e+33 |
| cagr | nearOne | binary | 83 | 83 | 1.022e+16 | 8.958e+15 | 4.811e+15 |
| cagr | nearOne | decimal | 100 | 100 | 3.424e+19 | 3.382e+19 | 4.224e+17 |
| cagr | ordinary | binary | 100 | 78 | 930.5 | 941.4 | 10.91 |
| cagr | ordinary | decimal | 100 | 73 | 386 | 381.6 | 4.545 |
| cumulativeInterest | deepNegativeRate | binary | 92 | 43 | 16.11 | 17.18 | 2.068 |
| cumulativeInterest | deepNegativeRate | decimal | 93 | 41 | 16 | 14.5 | 2.847 |
| cumulativeInterest | largeGrowth | binary | 100 | 99 | 4.796e+130 | 4.796e+130 | 1.564 |
| cumulativeInterest | largeGrowth | decimal | 100 | 99 | 4.928e+130 | 4.928e+130 | 1.979 |
| cumulativeInterest | largeRate | binary | 80 | 73 | 8.505e+263 | 8.505e+263 | 1.833 |
| cumulativeInterest | largeRate | decimal | 98 | 90 | inf | inf | 2.322 |
| cumulativeInterest | negativeRate | binary | 92 | 81 | 4733 | 4733 | 1.743 |
| cumulativeInterest | negativeRate | decimal | 92 | 69 | 588 | 587.2 | 7.622 |
| cumulativeInterest | realistic | binary | 100 | 98 | 1.04e+04 | 1.041e+04 | 5.486 |
| cumulativeInterest | realistic | decimal | 100 | 90 | 2.288e+04 | 2.288e+04 | 4.454 |
| cumulativeInterest | smallRateTimesTerm | binary | 100 | 98 | 9.288e+07 | 9.288e+07 | 2.327 |
| cumulativeInterest | smallRateTimesTerm | decimal | 100 | 97 | 3.364e+08 | 3.364e+08 | 3.578 |
| cumulativeInterest | stress | binary | 6325 | 6163 | 5.726e+52 | 5.726e+52 | 2.553 |
| cumulativeInterest | stress | decimal | 6325 | 6153 | 4.338e+52 | 4.338e+52 | 6.108 |
| cumulativePrincipal | deepNegativeRate | binary | 97 | 68 | 5.344e+283 | 5.344e+283 | 2.766 |
| cumulativePrincipal | deepNegativeRate | decimal | 100 | 68 | 9.4e+282 | 9.4e+282 | 3.037 |
| cumulativePrincipal | largeGrowth | binary | 100 | 100 | 3.759e+141 | 3.759e+141 | 2.528 |
| cumulativePrincipal | largeGrowth | decimal | 100 | 100 | 4.863e+140 | 4.863e+140 | 1.868 |
| cumulativePrincipal | largeRate | binary | 82 | 79 | 1.285e+287 | 1.285e+287 | 1.885 |
| cumulativePrincipal | largeRate | decimal | 100 | 93 | inf | inf | 2.99 |
| cumulativePrincipal | negativeRate | binary | 100 | 98 | 6.284e+15 | 6.284e+15 | 2.519 |
| cumulativePrincipal | negativeRate | decimal | 100 | 73 | 1.506e+33 | 1.506e+33 | 3.375 |
| cumulativePrincipal | realistic | binary | 100 | 99 | 2.822e+04 | 2.822e+04 | 2.291 |
| cumulativePrincipal | realistic | decimal | 100 | 92 | 1.049e+04 | 1.049e+04 | 4.406 |
| cumulativePrincipal | smallRateTimesTerm | binary | 100 | 100 | 2.275e+08 | 2.275e+08 | 2.157 |
| cumulativePrincipal | smallRateTimesTerm | decimal | 100 | 99 | 7.088e+07 | 7.088e+07 | 4.503 |
| effectiveRate | large | binary | 100 | 52 | 322.3 | 319.8 | 5.26 |
| effectiveRate | large | decimal | 100 | 43 | 1177 | 1184 | 15.26 |
| effectiveRate | negative | binary | 98 | 96 | 5.998e+12 | 5.998e+12 | 1.455 |
| effectiveRate | negative | decimal | 98 | 73 | 9.995e+12 | 9.995e+12 | 3.102 |
| effectiveRate | ordinary | binary | 100 | 94 | 1.116e+05 | 1.116e+05 | 1.719 |
| effectiveRate | ordinary | decimal | 100 | 78 | 1.513e+05 | 1.513e+05 | 5.077 |
| effectiveRate | small | binary | 100 | 100 | 2.125e+13 | 2.125e+13 | 1.68 |
| effectiveRate | small | decimal | 100 | 90 | 3.545e+13 | 3.545e+13 | 4.036 |
| equivalentRate | nearOne | binary | 84 | 84 | 1.02e+16 | 8.792e+15 | 3.706e+15 |
| equivalentRate | nearOne | decimal | 100 | 100 | 3.933e+19 | 3.931e+19 | 4.918e+17 |
| equivalentRate | ordinary | binary | 100 | 95 | 1636 | 1630 | 5.731 |
| equivalentRate | ordinary | decimal | 100 | 94 | 4152 | 4145 | 6.653 |
| futureValueAnnuity | deepNegativeRate | binary | 100 | 0 | 0 | 1.698 | 1.698 |
| futureValueAnnuity | deepNegativeRate | decimal | 100 | 0 | 0 | 3.46 | 3.46 |
| futureValueAnnuity | largeGrowth | binary | 98 | 79 | 710.1 | 710.8 | 2.776 |
| futureValueAnnuity | largeGrowth | decimal | 100 | 0 | 0 | 5.237 | 5.237 |
| futureValueAnnuity | largeRate | binary | 82 | 22 | 230 | 230.7 | 1.966 |
| futureValueAnnuity | largeRate | decimal | 100 | 0 | 0 | 4.546 | 4.546 |
| futureValueAnnuity | negativeRate | binary | 100 | 76 | 1.95e+05 | 1.95e+05 | 1.924 |
| futureValueAnnuity | negativeRate | decimal | 100 | 39 | 1.064e+04 | 1.064e+04 | 5.562 |
| futureValueAnnuity | realistic | binary | 100 | 100 | 6.503e+04 | 6.503e+04 | 2.942 |
| futureValueAnnuity | realistic | decimal | 100 | 78 | 1448 | 1448 | 6.774 |
| futureValueAnnuity | smallRateTimesTerm | binary | 100 | 100 | 2.362e+08 | 2.362e+08 | 1.766 |
| futureValueAnnuity | smallRateTimesTerm | decimal | 100 | 99 | 2.599e+07 | 2.599e+07 | 3.908 |
| interestPayment | deepNegativeRate | binary | 91 | 20 | 2.621 | 2.395 | 1.464 |
| interestPayment | deepNegativeRate | decimal | 92 | 25 | 6 | 6.091 | 2.804 |
| interestPayment | largeGrowth | binary | 98 | 92 | 1.27e+269 | 1.27e+269 | 2.517 |
| interestPayment | largeGrowth | decimal | 100 | 91 | 4.971e+255 | 4.971e+255 | 2.991 |
| interestPayment | largeRate | binary | 76 | 63 | 9.025e+208 | 9.025e+208 | 1.783 |
| interestPayment | largeRate | decimal | 93 | 76 | inf | inf | 2.32 |
| interestPayment | negativeRate | binary | 95 | 79 | 3.806e+04 | 3.806e+04 | 3.043 |
| interestPayment | negativeRate | decimal | 95 | 61 | 2992 | 2991 | 18.8 |
| interestPayment | realistic | binary | 99 | 96 | 4120 | 4118 | 2.584 |
| interestPayment | realistic | decimal | 99 | 93 | 3.264e+04 | 3.263e+04 | 6.675 |
| interestPayment | smallRateTimesTerm | binary | 98 | 97 | 2.954e+07 | 2.954e+07 | 2.602 |
| interestPayment | smallRateTimesTerm | decimal | 98 | 96 | 1.206e+09 | 1.206e+09 | 5.949 |
| interestPayment | stress | binary | 7000 | 6606 | 2.791e+136 | 2.791e+136 | 3.386 |
| interestPayment | stress | decimal | 7000 | 6384 | 3e+136 | 3e+136 | 11.59 |
| mirr | nearZero | binary | 100 | 100 | 6.597e+07 | 6.628e+07 | 2.421e+06 |
| mirr | nearZero | decimal | 100 | 100 | 2.64e+08 | 2.722e+08 | 8.218e+06 |
| mirr | ordinary | binary | 100 | 65 | 275.8 | 292.2 | 16.45 |
| mirr | ordinary | decimal | 100 | 66 | 192 | 195.3 | 4.383 |
| nominalRate | large | binary | 100 | 59 | 202.7 | 203.6 | 2.485 |
| nominalRate | large | decimal | 100 | 67 | 1113 | 1111 | 3.456 |
| nominalRate | negative | binary | 100 | 97 | 2.323e+13 | 2.323e+13 | 2.012 |
| nominalRate | negative | decimal | 100 | 65 | 1.738e+13 | 1.738e+13 | 4.259 |
| nominalRate | ordinary | binary | 100 | 89 | 4.583e+04 | 4.583e+04 | 2.058 |
| nominalRate | ordinary | decimal | 100 | 76 | 1.582e+05 | 1.582e+05 | 4.378 |
| nominalRate | small | binary | 100 | 100 | 4.36e+13 | 4.36e+13 | 1.893 |
| nominalRate | small | decimal | 100 | 82 | 3.458e+13 | 3.458e+13 | 4.155 |
| numberOfPeriods | largeGrowth | binary | 44 | 35 | 47.15 | 1.482e+11 | 1.482e+11 |
| numberOfPeriods | largeGrowth | decimal | 44 | 1 | 1 | 7.381e+10 | 7.381e+10 |
| numberOfPeriods | largeRate | binary | 44 | 4 | 0.9007 | 4.952e+10 | 4.952e+10 |
| numberOfPeriods | largeRate | decimal | 44 | 0 | 0 | 1.738e+10 | 1.738e+10 |
| numberOfPeriods | realistic | binary | 100 | 100 | 6.448e+04 | 6.448e+04 | 6.186 |
| numberOfPeriods | realistic | decimal | 100 | 82 | 3261 | 3259 | 3.379 |
| numberOfPeriods | smallRateTimesTerm | binary | 100 | 100 | 3.762e+08 | 3.762e+08 | 1.986 |
| numberOfPeriods | smallRateTimesTerm | decimal | 100 | 100 | 8.457e+07 | 8.457e+07 | 3.37 |
| payment | deepNegativeRate | binary | 90 | 26 | 1.801 | 1.572 | 1.808 |
| payment | deepNegativeRate | decimal | 100 | 9 | 4 | 5.646 | 3.97 |
| payment | largeGrowth | binary | 97 | 19 | 265 | 264.5 | 1.834 |
| payment | largeGrowth | decimal | 100 | 30 | 3 | 2.942 | 2.291 |
| payment | largeRate | binary | 84 | 19 | 4.362 | 4.072 | 1.298 |
| payment | largeRate | decimal | 100 | 26 | 3 | 2.606 | 2.356 |
| payment | negativeRate | binary | 97 | 77 | 1.179e+05 | 1.179e+05 | 2.729 |
| payment | negativeRate | decimal | 100 | 42 | 2010 | 2010 | 4.744 |
| payment | realistic | binary | 100 | 99 | 3.166e+04 | 3.166e+04 | 4.707 |
| payment | realistic | decimal | 100 | 89 | 6898 | 6899 | 2.593 |
| payment | smallRateTimesTerm | binary | 100 | 100 | 5.847e+08 | 5.847e+08 | 3.104 |
| payment | smallRateTimesTerm | decimal | 100 | 100 | 6.589e+07 | 6.589e+07 | 7.157 |
| payment | stress | binary | 7000 | 5677 | 6.574e+06 | 6.574e+06 | 3.086 |
| payment | stress | decimal | 7000 | 5186 | 2.031e+06 | 2.031e+06 | 7.175 |
| periodsToGrow | largeGrowth | binary | 100 | 74 | 37.16 | 37.01 | 1.546 |
| periodsToGrow | largeGrowth | decimal | 100 | 0 | 0 | 3.613 | 3.613 |
| periodsToGrow | largeRate | binary | 100 | 6 | 1.689 | 2.13 | 1.892 |
| periodsToGrow | largeRate | decimal | 100 | 0 | 0 | 5.527 | 5.527 |
| periodsToGrow | realistic | binary | 100 | 99 | 3.766e+04 | 3.766e+04 | 1.928 |
| periodsToGrow | realistic | decimal | 100 | 0 | 0 | 3.155 | 3.155 |
| periodsToGrow | smallRateTimesTerm | binary | 100 | 100 | 4.636e+08 | 4.636e+08 | 1.348 |
| periodsToGrow | smallRateTimesTerm | decimal | 100 | 0 | 0 | 3.566 | 3.566 |
| presentValueAnnuity | deepNegativeRate | binary | 89 | 0 | 0 | 1.59 | 1.59 |
| presentValueAnnuity | deepNegativeRate | decimal | 100 | 0 | 0 | 4.151 | 4.151 |
| presentValueAnnuity | largeGrowth | binary | 100 | 6 | 5 | 5.349 | 2.082 |
| presentValueAnnuity | largeGrowth | decimal | 100 | 0 | 0 | 3.018 | 3.018 |
| presentValueAnnuity | largeRate | binary | 100 | 2 | 2.097 | 2.245 | 2.245 |
| presentValueAnnuity | largeRate | decimal | 100 | 0 | 0 | 7.036 | 7.036 |
| presentValueAnnuity | negativeRate | binary | 98 | 85 | 1.942e+05 | 1.942e+05 | 2.062 |
| presentValueAnnuity | negativeRate | decimal | 100 | 61 | 2.857e+05 | 2.857e+05 | 6.315 |
| presentValueAnnuity | realistic | binary | 100 | 100 | 6.441e+04 | 6.441e+04 | 1.879 |
| presentValueAnnuity | realistic | decimal | 100 | 53 | 506 | 508.8 | 5.167 |
| presentValueAnnuity | smallRateTimesTerm | binary | 100 | 100 | 2.366e+08 | 2.366e+08 | 2.133 |
| presentValueAnnuity | smallRateTimesTerm | decimal | 100 | 100 | 2.348e+06 | 2.348e+06 | 3.334 |
| principalPayment | deepNegativeRate | binary | 98 | 58 | 5.415e+126 | 5.415e+126 | 1.639 |
| principalPayment | deepNegativeRate | decimal | 100 | 58 | inf | inf | 3.812 |
| principalPayment | largeGrowth | binary | 98 | 98 | 3.492e+280 | 3.492e+280 | 2.396 |
| principalPayment | largeGrowth | decimal | 100 | 100 | inf | inf | 3.055 |
| principalPayment | largeRate | binary | 83 | 79 | 1.215e+293 | 1.215e+293 | 1.692 |
| principalPayment | largeRate | decimal | 100 | 91 | inf | inf | 4.036 |
| principalPayment | negativeRate | binary | 100 | 95 | 3.291e+63 | 3.291e+63 | 2.422 |
| principalPayment | negativeRate | decimal | 100 | 71 | 2e+64 | 2e+64 | 3.829 |
| principalPayment | realistic | binary | 100 | 100 | 3.437e+04 | 3.437e+04 | 2.384 |
| principalPayment | realistic | decimal | 100 | 97 | 1.566e+04 | 1.566e+04 | 8.7 |
| principalPayment | smallRateTimesTerm | binary | 100 | 100 | 4.276e+08 | 4.276e+08 | 2.417 |
| principalPayment | smallRateTimesTerm | decimal | 100 | 100 | 1.368e+08 | 1.368e+08 | 5.119 |
| principalPayment | stress | binary | 7000 | 6982 | 5.67e+136 | 5.67e+136 | 3.838 |
| principalPayment | stress | decimal | 7000 | 6771 | 3e+137 | 3e+137 | 9.671 |

## Red, then green

- `raw/red-b817d217.log` (exit 1): the fixture tests on the old code. **Double: all 15 functions over the bound. RealDecimal128:
  13 of 15** (`mirr` and `periodsToGrow` pass on the old decimal code: `periodsToGrow`'s defect is the rounding of `1 + r`,
  which a short decimal rate does not have, and `mirr`'s decimal error is dominated by the rounding of its two sums, which
  the old final subtraction added to by less than the bound allows). First failure, `payment` (Double), the stress
  instrument pv = 7.87e6, r = 1.5236037e-7, n = 36: got 218617.2730714094, exact 218617.27308478465866…, error 1.34e-5
  against a bound of 3.3e-10.
- `raw/red-347152a2.log` (exit 1): the literal cases on the old code. Double: all five same-class sites fail; one of the
  two zero-coupon prices. RealDecimal128: two of three same-class sites (`defaultProbability` passes: `3e-9 × 2.5` and
  `exp` are exact enough in decimal), both zero-coupon prices.
- `raw/green-73063c7d.log` (exit 1): the first fix; two `numberOfPeriods` Double cases threw. Both had `(3κ+3)u ≥ 1`
  (κ = |pmt/r|/|pv + pmt/r| = 2.4e16): the rounding of `pmt/r` can carry `pv + pmt/r` through zero, so whether a term exists
  is undecidable in `Double` and throwing is a correct answer. The generator now drops such cases (inputs unchanged).
- `raw/green-be39fd69.log` (exit 0).
- `raw/full-313d8d6a.log` (exit 1): found the decimal PV annuity 1 ulp off where the old one was correctly rounded
  (`RealDecimal128FinanceTests` "Annuity values"), the lease NaN regression and the `PaymentTests` literals (see the commit
  `f8b69b17`). Then `check1` (427 tests in the 19 affected suites) passed at `f8b69b17`.

- `raw/full-0568436e.log` (exit 1): the full suite, 10,231 tests, 4 issues, none in this change: "Long maturity bond (30
  years)" (date-dependent, fixed in PR #48), and three Foundation tests ("ANonFiniteTimeInterval_ClampsToAJulianDate",
  "Calendar.dateComponents(from:) / (from:to:) answers rather than traps"), which fail identically on `main`'s sources
  (`raw/baseline-foundation-45a6ae7d.log`, exit 1): Starscream's toolchain is now Swift 6.4.4, and the tests encode 6.4.2's
  Foundation.

## Mutation proof

`mutations/mutate.py BATCH`, run against `f8b69b17`, `swift test --filter TVMConditioning` (logs `raw/mutation-*.log`):

| Batch | Fault (the old form, restored in one place) | Tests that fail |
|---|---|---|
| A | payment by the textbook formula; `rootMinusOne` without the band; `periodsToGrow` by `log(1 + r)`; hazard, spread, recovery by `1 − exp` / `log(1 − x)` | payment (both types), cagr, equivalentRate (both), mirr (Double), periodsToGrow (Double), zero-coupon (both), same-class sites (both: defaultProbability, creditSpread, impliedRecoveryRate) |
| B | balance by `pv·g − PMT(g − 1)/r`; `powerMinusOne` as power − 1 always; NPER by `log` of the ratio | 11 functions in both types, incl. numberOfPeriods (both), and the lease / EAR sites |
| G | the balance fault of B alone | interestPayment, cumulativeInterest (both types) |
| C | principal as payment − interest | principalPayment, cumulativePrincipal (both types) |
| D | `1 − (1+r)^−m` as one minus the power | payment, interest, principal, both sums, presentValueAnnuity (both types), lease |
| E | no correction for the rounding of `1 + r` (`--filter TVMConditioning|PaymentTests`) | Double: annuityResidual, cumulativePrincipal, effectiveRate, futureValueAnnuity, interest, payment, presentValueAnnuity, principal; decimal effectiveRate; PaymentTests mortgage |
| F | pairwise sums as left-to-right sums | **none: survives.** The test cannot tell the two summations apart on this fixture; the pairwise sum is justified by its bound only. |

Batch E ran at `f8b69b17`; `mutate.py` now targets the correction's later spelling (`b52f63ec`), the same fault, not rerun.

## Review follow-up (2026-12-31, after the independent review at 56ebd079)

The review (`/Users/jpurnell/agent-work/review-stable-tvm/review/`) found eight gaps. What was done, with the derivation
and the measurement for each. Final head of this round: see the commit log; measured tree `52906891`.

**1. NPER at negative rates and terms.** `log1p(q)`, `q = −(pv+fv)/(pv+k)`, cancels inside `1 + q` when `G = (1+r)^n`
is small. Now `log(G)`, `G = (k−fv)/(pv+k)`, for `G ≤ 1/2`, and `log1p(q)` above: the logarithm's relative error is
then `ε_G/|ln G| ≤ ε_G/ln 2` and `φ·ε_q` with `φ = |q/((1+q)log1p q)| ≤ 1.45` respectively, so the bound (`bound2`,
`nper_bound2`) carries the problem's sensitivities `κ1 = |k|/|pv+k|`, `κ2 = (|k|+|fv|)/|k−fv|` and no more than
`1/ln 2` of the formula's own. An overflowing `pmt/r` returns the linear term `−(pv+fv)/pmt` only when `|r·n| ≤ u/4`, and
throws otherwise (it returned 0 at `r = 5e-324`). The review's examples (`nperExtreme`, measured at `52906891`): `r = 1e300`
−1.00333…, as on `main` (`930308d6` threw); `r = 5e-324` exactly 5 in both types (`main` NaN, `930308d6` 0); the
`r = −0.037746778` case 1999.99999999999999570779… in RealDecimal128, the same digits as `main` (`930308d6` gave 2006.08),
and 1999.9999999999998 in `Double` (`main` 1999.9999999999982, exact 1999.99999999999999570…). The drawn negative-rate and negative-term NPER classes are dominated by the inherent sensitivity of a
payment rounded to 12 digits (max 3.5e10 ulps in both old and new; 4 Double and 2 Double results worse than old by more
than an ulp, decimal none).

**2. Bullet loans (`fv ≈ pv`).** The claim "the only cancellation left is a payment near zero" was false and is
corrected in `Compounding.swift`. `PMT = r·(pv − fv·d)/D` (F1) cancels when `fv·d ≈ pv`; `F2 = r·pv + r·(pv − fv)·d/D`
(the same value) does not, `pv − fv` being exact. Bounds, in `|r|·u`: `C1 = K·(|pv|+|fv|d)/D`,
`C2 = 2|pv| + (K+1)|pv−fv|d/D`, `K = P + E⁻ + 4` (mirrored for `r < 0` with `g` and `1/|E|`). F2 is taken where F1's
numerator cancels (its terms exceed twice their difference) and `C2 < C1`; otherwise F1. (A first version took F2
whenever `C2 < C1`; it moved every `fv = 0` payment onto F2 and made RealDecimal128 up to 7.7 ulps worse than the
previous head where `pow` is exact: `results/gates/`, commit `52906891`.) Bullet classes, max ulps old → new:
payment `bulletTinyRate` Double 8.3e7 → 1.53, decimal 1.3e7 → 6.86; `bullet` 7,607 → 1.44 / 803 → 3.37;
`bulletNegativeRate` 5.7e4 → 1.99 / 1.9e4 → 1.72; principal and cumulative interest likewise (`results/gates/old-va-summary.csv`).

**3. The early-balance form.** `B2 = pv − (pv − fv)·X`, `X = (g_j − 1)/(g_n − 1)`, beside the closed form B1; bounds in u:
`C1 = K·(|pv·D_m| + |fv·d_m·D_j|)/D_n`, `C2 = |pv| + (K+1)|pv−fv|·X`, `K = P + 2E⁻ + 4` (interest adds one rounding:
`K + 1` = 19/20 for `Double`, 43/44 for decimal, the review's 20/44 for B2). Taken by the smaller bound. Measured on the
same corpus (`results/gates/`): with the gate (`va`) against without (`vb`), `va` is worse in 182 results and `vb` in
1,484; against the previous head (`0568436e`) `va` is worse in 176 and better in 1,348; worse-than-old falls from 242 to
190. Kept. Its mutant (J) is killed by the review's three early-balance instruments (`earlyBalance`).

**4. Pairwise sums.** Whole-life cases (`wholeLife`: n = 30,000 and 3,600) kill mutant F (left-to-right): cumulative
interest Double max 1.03e4 (old) → 0.87 ulps; cumulative principal 1.66e5 → 0.86.

**5. Exact-base `log(1 + r)`** removed: the review's R3 survived 30 decimal cases written to need it, so it was neither
required by the bound nor visible. Consequence: `periodsToGrow`, RealDecimal128, `largeRate` class mean 0.7425 → 0.749 ulps
(max unchanged, 5.527), as in the first measurement.

**6. Underflow.** The bounds hold while every intermediate power `(1+r)^−m` is a normal number. One measured result is
outside its bound, for that reason: `principalPayment`, Double, r = 2.3949727, n = 1200, k = 619, due, whose factor
`(1+r)^−582 ≈ 1e-309` is subnormal (10.95 times the bound; the old code returned NaN there). Stated in `Compounding.swift`.

**7. Edge inputs** (`edgeInputs` test): MIRR at an infinite finance rate is √1.1 − 1 again (the stable power made
`∞^0` NaN and threw; the correction is now suppressed for an infinite rate); EFFECT with unlimited compounding is
`e^n − 1`, the limit (was 0 for every nominal rate; 0 still gives 0); `rootMinusOne` keeps the old expression for a
non-finite input or a negative ratio, so RRI's `∞^0` stays 0 and CAGR to a negative value over one year stays NaN (it
had become −1.05). CAGR over an infinite span is NaN by its own guard, before and after. The review's edge grid
(`review/data/edge-diff.txt`) lists the other transitions; all are from NaN, ±∞ or an underflowed 0 to the correct
finite value (e.g. a payment at `r = 5e-324`, a principal of exactly 0 where pv = fv), or are these four.

**8. Stochastic sites**: fixed and tested where the test is direct (table above); Heston left, JumpDiffusion and the mean
parts benign.

## Owner decisions (2026-12-31, evening)

- **Rates at or below −100% keep the textbook formulas**: unchanged, and now pinned (`TVMDomainTests`). What the
  textbook code returns there differs by type, on `main` as here: in `Double`, `pow` of a negative base is NaN
  (swift-numerics takes the real power), so below −100% every function is NaN, and at exactly −100% (base 0) it returns
  numbers; in `RealDecimal128` `pow` takes a whole exponent by repeated multiplication and returns the exact rational
  textbook values. The first version of the pin expected the rational values in `Double` too and failed on both trees
  (`raw/green-39b1fef3-domain-first.log`); the behaviour is unchanged. Whether `Double` should match `RealDecimal128`
  here is an owner question. Mutation P lets these rates into the stable forms. **Superseded the same evening:** the
  owner chose textbook values in both types; see "Below −100%" below.
- **No term, period or range that does not exist returns a plausible 0** (commit `0b97f365`, red `e6d5adb3`): NaN, the
  module's convention for a non-throwing function's unanswerable argument (`cagr`, `npv`). Payment `periods ≤ 0`;
  interest/principal `period ≤ 0` or `totalPeriods ≤ 0`; cumulative ranges outside `1...n` or backwards; annuities of a
  negative term or a NaN payment. Kept: a period beyond the term is 0 (no payment falls there; its existing test), an
  annuity of zero payments is 0. Tests whose expectations changed: PaymentTests (three period-zero tests),
  TVMReferenceTests (`payment(periods: 0)`). Callers: `FormulaEvaluator` PMT/IPMT/PPMT.
  Not changed, for the owner: `futureValue`/`presentValue` with a negative term return their input unchanged (the
  formula is defined there), and `leasePaymentsPV` at a negative term keeps the textbook value.
- **`kahanSum`** (commit `6a03e1f9`, red `fef82eff`): the documentation's overflow claim was false and the documented
  example returned NaN; an overflowing sum is now ±∞ and the documentation describes what the function does.

## Counts with Double results read exactly (re-review gap 5)

Until this point every count read a `Double` result from its shortest round-trip numeral as a decimal, up to half an
ulp from the `Double` itself. `measure_oracle.py` now reads it exactly (`results/exact/`), and the review's corpus was
re-scored with the review's corrected `oracle_review.py` (`results/review-corpus/exact-*`). Corrected figures, which
supersede the ones quoted elsewhere in this file:

| Measure | Read as a numeral | Read exactly |
|---|---|---|
| This corpus (35,733 cases), worse than `main` by more than an ulp | 190 | **150** |
| The review's corpus (161,372 cases), worse than `main` by more than an ulp | 3,068 | **2,749** (the review measured 2,746 on macOS) |
| Out of bound, this corpus | 1 (underflow) | 1 (underflow) |
| Out of the review's bound | 26 (underflow) | 26 (underflow) |
| Classes worse than `main` (max or mean) | payment `deepNegativeRate` Double 1.572 → 1.808 max; `earlyBalance` decimal; `periodsToGrow` largeRate decimal | payment `deepNegativeRate` Double max 1.509 → 1.607 (mean 0.495 → 0.425); `earlyBalance` decimal 3.34 → 7.66 max; `periodsToGrow` largeRate decimal mean 0.7425 → 0.749 |

## Final verification (sources of `79e6a268`, identical at the final head)

- Full suite on Starscream (`raw/full-79e6a268.log`, exit 1): 10,241 tests, 4 issues, all baseline — "Long maturity
  bond (30 years)" (PR #48) and the three Foundation tests that fail identically on `main`'s sources under Swift 6.4.4.
- Affected suites at `39b1fef3`: 480 tests, exit 0 (`raw/green-39b1fef3-affected.log`).
- Mutants at `39b1fef3`, each killed: I (payment gate), O (stochastic, all five sites), P (rates ≤ −100% into the
  stable forms: the RealDecimal128 pin), Q (no term back to 0), R (kahanSum's overflow back to NaN).
- Red for the owner's decisions at `fef82eff` (`raw/red-fef82eff.log`): the no-term, cumulative-range, annuity-term and
  kahanSum overflow tests fail on the old code.

## The review's corpus, rerun on the final code

The review's own scripts, cases (161,372, both types) and harness, both trees built on Starscream, `main` against
`39b1fef3` (`results/review-corpus/`): worse than `main` by more than an ulp in 3,068 of 269,370 type-results (4,906 at
`930308d6`); NPER finite → throw 0 in each type (68 and 33 at `930308d6`); 26 results over the review's single-form bound,
every one with an exact value of at most 1.1e-296 (underflow, as before). The largest "worse" counts are
`periodsToGrow` in `Double` (733) and `mirr`, whose errors there are dominated by the input ratio's rounding
(`fv/pv` within 1e-13 of one: 1e9 ulps old and new, both inside `u/|ln ratio|`). The edge grid's transitions are in
`results/review-corpus/edge-diff-final.txt`.

## The rule for arguments a function cannot answer (re-review of ac8b50e6, gap 2)

The owner's principle (2026-12-31): return the textbook result wherever it can be represented; return NaN (non-throwing
APIs) only where the question has no meaningful answer. The table is the rule as implemented.

| Function | Argument | Result | Why |
|---|---|---|---|
| `payment` | `periods ≤ 0` | NaN | no term, no payment (owner decision, 2026-12-31) |
| `interestPayment`, `principalPayment` | `period ≤ 0`, or `totalPeriods ≤ 0` | NaN | the period does not exist |
| `interestPayment`, `principalPayment` | `period > totalPeriods` | 0 | a loan that is paid off carries no balance, so no interest and no principal fall there (existing test) |
| `interestPayment` | annuity due, `period == 1` | 0 | genuine: paid before any interest accrues |
| `cumulativeInterest`, `cumulativePrincipal` | `endPeriod == startPeriod − 1`, inside `0...totalPeriods` | 0 | the empty sum (gap 1; businessMathMCP's loan tool relies on it) |
| `cumulativeInterest`, `cumulativePrincipal` | any other range outside `1...totalPeriods`, or `totalPeriods ≤ 0` | NaN | no such range |
| `futureValueAnnuity`, `presentValueAnnuity` | `periods < 0`, or `payment` NaN | NaN | no such annuity / no value |
| `futureValueAnnuity`, `presentValueAnnuity` | `periods == 0`, or `payment == 0` | 0 | genuine: an annuity of no (or zero) payments |
| `futureValue`, `presentValue` | `periods == 0` | the input, unchanged | textbook: `(1 + r)^0 = 1` |
| `futureValue`, `presentValue` | `periods < 0` | `pv·(1 + r)^n`, `fv·(1 + r)^|n|` | textbook: the formula holds for every whole `n`; a negative term moves the amount the other way in time (the value `|n|` periods earlier, or of an amount due `|n|` periods ago). Was the input unchanged. |
| `leasePaymentsPV` | `periods ≤ 0` | the textbook expression (0 at 0) | existing behaviour |
| payment, the portions, cumulative sums, both annuities, `futureValue`, `presentValue`, `mirr` | rate at or below −100%, whole terms | the textbook value in both types (`(1 + r)^n` as a product of `n` factors) | owner decision 2026-12-31; `Double` was NaN below −100% |
| `numberOfPeriods`, `periodicRate`, `effectiveRate` (non-whole exponent), `nominalRate`, `periodsToGrow` | rate at or below −100% | NaN or throw, as before | no real textbook value: a logarithm of a non-positive base, or a fractional power of a negative one |
| `numberOfPeriods`, `periodicRate`, `periodsToGrow`, `nominalRate`, `effectiveRate`, `equivalentRate`, `mirr` | out of domain | throw `BusinessMathError` | these already throw |
| `cagr` | `years` or `beginningValue` not positive and finite | NaN | existing |

Callers whose results change where an argument is invalid (now NaN where they had 0), for the owner to check:
- `FormulaEvaluator` `PMT`, `IPMT`, `PPMT`; a NaN then flows through `MIN`, `MAX`, `IF` and comparisons, where every
  comparison with NaN is false (so an `IF(PMT(...) > 0, …)` takes its else branch).
- businessMathMCP (`39bbf22`, read only): `DebtTools.swift:479, 496, 513` (`payment`); `TVMTools.swift:321, 401, 478`
  (`payment`, both annuities); `LeaseAndCovenantTools.swift:101, 392`; `LoanPaymentAnalysisTools.swift:149–896`
  (`payment`, both portions, both cumulative functions; `:886`'s `cumulativePrincipal(1, start − 1)` at `start = 1` is
  the empty range, 0 again after gap 1). Whether each validates its inputs before the call was not checked.

## Below −100% (re-review gap 4, owner answer)

The owner asked for textbook results wherever representable: `Double` now takes `(1 + r)^n` for whole `n` as the
whole-number power, as `RealDecimal128` did, so both return the exact textbook values (`TVMDomainTests`, expected values
from exact rational arithmetic). No `Double` bit moves for rates above −100% (`textbookGrowth` calls `pow` exactly as
before there). The re-review had recommended NaN below −100%; the owner chose the textbook values.

## The bound's domain (re-review gap 6)

The cumulative functions' bound (and every bound above) covers rates above −100%. At `r = −1` exactly they evaluate the
textbook formula, outside that domain; the re-review measured `cumulativeInterest` there at 2.7 times the bound.

## Re-review of ac8b50e6 and the owner's answers (2026-12-31, night)

- **Gap 1, empty range**: `cumulativeInterest`/`cumulativePrincipal(start, start − 1)` inside the term is 0 (`dc4e755d`;
  red `raw/red-61b81033.log`; mutant S killed).
- **Gaps 2 and 4, the owner's principle**: see the rule table above. Textbook values below −100% in `Double` through the
  whole-number power (`9c0821b9`; red `raw/red-cd159588.log`; mutant U killed); `futureValue`/`presentValue` with a
  negative term return the textbook value (mutant V killed). Derivation for the negative term: `FV = PV·(1 + r)^n` and
  `PV = FV·(1 + r)^−n` hold for every whole `n`, the factor being a product of `|n|` factors or their reciprocal, so a
  negative `n` asks for the same amount moved the other way in time; that is a meaningful textbook value, not a question
  without an answer. Rates above −100% keep every `Double` bit (`textbookGrowth` takes `pow` unchanged there).
- **Gap 3, sums that overflow**: `kahanSum` returns a representable total when a partial sum overflows (scaled by
  `ulpOfOne`, an exact power of the radix); `mean` of finite values is finite (one rounding, by the quotient's exact
  remainder and Kahan's compensation: `d6ac0222`, after `raw/green-618d48eb.log` showed `mean([1.7e308 × 3])` one ulp
  low); `sumOfSquaredAvgDiff` follows. Red `raw/red-61b81033.log`; mutant T killed. **Bit identity**: `SumIdentity`
  (this harness), 300,000 arrays from SwiftDeterminism seed 20261231 in three classes, `kahanSum`, `mean` and
  `sumOfSquaredAvgDiff` in both types, `ac8b50e6` against `d6ac0222` (`results/exact/sum-identity-ac8b50e6-vs-d6ac0222.txt`):
  every result of the `ordinary` (1e±30) and `wide` (1e±300, decimal 1e±6000) classes bit-identical (1,200,000 of
  1,200,000); in `nearMax` the changed results are exactly those the old code returned as infinite (`kahanSum` 3,695 Double
  and 24,984 decimal, `mean` 91,345 and 66,821, `sumOfSquaredAvgDiff` 99 and 0); **0 changed from a finite old result,
  0 outside Kahan's bound against the exact rational value**.
- **Gap 5**: counts re-read exactly (table above).
- **Gap 6**: the bound's domain stated.
- **The test-quality checker** rejected exact `==` in `KahanSumTests`: every exact comparison added on this branch is now
  `isEqual(to:)` with the claim stated (a deliberate IEEE comparison against an exactly representable value).
- **Merge**: `origin/main` at `94ef1531` merged (`6a65bfef`), CHANGELOG keeping both sides; `ZeroCouponBond`'s initializer
  now throws, so the two zero-coupon tests call it with `try`.
- **Green at `d6ac0222`**: 1,049 tests in 194 affected suites, exit 0 (`raw/green-d6ac0222.log`), including the merged
  bond suites and the statistics callers of `kahanSum`.

## Open questions

See the branch report: the per-input decimal regressions above, `pow`'s decimal bound, rates at or below −100%, periods ≤ 0 returning 0, the `Double` rounding of `1 + r` in the discounting functions not touched here, and the same-class sites listed as not fixed.

