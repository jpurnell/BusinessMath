# Large-notional stress test (2026-12-31)

Measurement only; no library change. Library at `26fee7dd`. Run on Starscream (Linux x86_64, Swift 6.4.3).

## How it was made

- `harness/Sources/MoneyStress/main.swift` (public API only) draws instruments from SwiftDeterminism,
  `DeterministicContext.fixed(seed: 20261231)`, labels `stress:tvm`, `stress:flows`, `stress:bonds`, `stress:pow`,
  `stress:portfolio`. Each line holds the exact decimal inputs, the RealDecimal128 result and the Double result
  (Double reads the same numerals to nearest).
  - notionals m × 10^k, m a 3-digit mantissa, k ∈ {6, 9, 12, 15, 18, 24, 30}; 1,000 instruments per notional and family
  - per-period rates log-uniform 1e-7 .. 0.3, 8 significant digits; terms {12, 24, 36, 60, 120, 180, 240, 360, 480, 1200}
    (cumulativeInterest and the schedule only up to 480)
  - cash flows: 5/10/20/60 flows after an initial outlay; bonds: frequency 1/2/4, 1..30 years, 30/360
  - pow: (1 + r)^y with y uniform in 0.001..600 (7 digits), and x^y with x log-uniform 1e-3..1e3, y in −30..60; 7,000 each
  - portfolio: 10,000 payments at notionals 1e9..1e10, summed in each type in draw order
- Inputs: `inputs/stress-20261231.tsv.gz` (112,976 lines; regenerate with `MoneyStress 20261231 1000 <out>`).
- Oracle: `scripts/stress_oracle.py`, mpmath 1.4.1 at 160 digits, from the exact decimal inputs; draws nothing.
  Definitions are in its docstring. The schedule is the one a user builds from the library's `payment`:
  `balance ← balance + balance·r − payment`, n times; its exact final balance is 0.
- Errors in units of the last place of each result (Decimal128 10^(⌊log10|v|⌋−33); Double 2^(e−53)) and in cents
  (bond prices scaled to the drawn face value). "34 digits resolve cents" means the result's last place is at most
  0.01 currency units.
- Results: `stress/stress-summary.csv` (per function and notional: max/mean ulps and cents for both types, count over
  1 ulp, count of ≥ 0.5-cent errors where cents are resolved), `stress/flagged*.txt`, `stress/portfolio-portfolio.txt`.

## Headline: the stop condition is met

**Yes, functions exceed 1 ulp, and cent-level errors appear where 34 digits resolve cents.** Three different causes:

### 1. Ill-conditioned formulas in the money core (an accuracy defect, both types)

- `payment`: `pv·r·g / (g − 1)` with g = (1+r)^n rounded to 34 digits first. When r·n is small, `g − 1` cancels and
  loses log10(1/(r·n)) digits. Max **2.0e6 ulps** (r = 1.5e-7, n = 12: r·n = 1.8e-6, about 6 digits lost; the
  predicted 5.6e5 ulps matches the measured 6.0e5). At notional 1e30 this is **up to 82.76 currency units (8,276
  cents)**, in 220 cases where 34 digits resolve cents. At ≤ 1e24 it stays below 0.01 cent. Double shows the same shape
  (max 6.6e6 ulps).
- `interestPayment` / `principalPayment` (and so `cumulativeInterest`, which sums them):
  the balance is `pv·g_{k−1} − pmt·(g_{k−1} − 1)/r`, the difference of two numbers of size pv·g. When g is large
  the result loses all of its digits. Example: notional 1e6, r = 0.3, n = 480 (g = 4.9e54) — the interest error is
  **3e14 currency units** on a 1e6 loan. Cent-level errors start at every notional once g is large enough:
  g ≳ 6e33 at 1e6, ≳ 2e27 at 1e9..1e12, ≳ 5e19 at 1e15, ≳ 5e13 at 1e18, ≳ 3e11 at 1e24, ≳ 23 at 1e30
  (`stress/flagged-by-notional.txt`). Over 1 ulp in 88–94% of all cases (max ~1e34 ulps where the exact interest
  is small). A stable form exists: balance = pv·(g_n − g_{k−1})/(g_n − 1) (no cancellation for any g).
- In a realistic band (per-period rate ≤ 1%, n ≤ 480, notional ≤ 1e15) none of these reaches a cent:
  payment 2.0e6 ulps / 5e-12 cents; interestPayment 1.3e7 ulps / 4e-17 cents; cumulativeInterest 9.1e5 ulps /
  8e-15 cents. Double in the same band: payment 1.8e7 cents, interestPayment 18 cents, futureValue 1.7e6 cents.

### 2. pow and wholePower: 1–5 ulps

- `pow(1+r, y)`, real y: max **1.198 ulps**, mean 0.27; `pow(x, y)`: max **1.292 ulps**, mean 0.31 (inside the
  documented 2-ulp ceiling; Stage B makes it correctly rounded). Double: 532 and 204 ulps.
- `futureValue` / `presentValue` (wholePower, integer n): max **5.15 ulps**, mean ~1.0. A correctly rounded g
  times pv would be ≤ 1.5 ulps, so wholePower itself is ~4 ulps at large n. Cent-level only at large results:
  2.77 cents at 1e12 (r = 3.7%, n = 1200, FV ~ 1e31), 1.59 at 1e24, 1.72 at 1e30.
- `bondPrice` (21+ pow calls and a sum): max 21.7 ulps, mean 1.2–1.3, over 1 ulp in ~45%. Cent-level only at face
  1e30: **max 3.36 cents**, 10 cases over both 1 cent and 1 ulp. Double: 8.5 cents already at face 1e12.
- `npv` max 46.6 ulps (a sum after an outlay; cancellation), 0.63 cents at 1e30. `irr`: rate error up to 1.5e4 ulps
  (the solver's tolerance, not rounding), npv-at-irr residual ≤ 1.8 cents at 1e30 and 6e-5 cents at 1e24.
  `mirr`: max 4.5e4 ulps (result near 0, `x^(1/n) − 1` cancels). `bondDuration`: max 42 ulps.

### 3. The user's schedule recurrence (not a library function; a type limit for any finite precision)

The recurrence multiplies the payment's rounding error by g_n. The final balance is not zero to the cent in:
33 of 908 cases at 1e6 (max 9.0e6 currency units, g ≥ 1.5e27), 35 at 1e9, 64 at 1e12, 58 at 1e15, 70 at 1e18,
108 at 1e24, 813 of 898 at 1e30. With r ≤ 1%, n ≤ 480 and notional ≤ 1e15 the final balance is within 7e-11 cents
of zero (Double: up to 5.1e8 cents). Part of this is cause 1 (the payment's own error at small r·n, amplified).

## Where 34 digits stop resolving cents

A result's last place exceeds one cent once the result is ≥ 1e32 currency units. In this test that is only reached by
futureValue/presentValue with large g and by the 1e30 notional with growth; at 1e30 the last place of a 1e30 result is
1e-3 units (0.1 cent), so a 1e30 notional still resolves cents but with only a 10x margin: every 10 ulps is a cent.
That is a type limit, not a defect. Results flagged "does not resolve cents" are excluded from the counts above.

## Portfolio: errors cancel for decimal; Double's is bias plus noise

10,000 payments, 1e9..1e10 notionals; true aggregate 3,462,051,024,377.7638443688…

| | per-instrument |errors| summed | error of the exact sum of results | error of the sum computed in the type |
|---|---|---|---|
| RealDecimal128 | 5.6e-16 cents | 1.8e-17 cents | 1.5e-17 cents |
| Double | 2,421.6 cents | 41.15 cents | 40.27 cents |

Decimal: the aggregate error is 3% of the no-cancellation bound, and summing in RealDecimal128 adds 2.9e-18 cents.
Double: 41 cents of aggregate error, 1.7% of the bound; the summation itself adds 0.88 cents.
