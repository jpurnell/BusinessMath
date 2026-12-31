# Stage B: `pow` and `wholePower` correctly rounded (2026-12-31)

The owner's decisions (2026-12-31): `pow` is to be correctly rounded, and so is `wholePower`, the whole-exponent power the
time-value functions use. The payment, interest and cumulative-interest formulas are not touched (a separate branch).

Code: `Sources/BusinessMathDecimal/DecimalPower.swift` (new); `RealDecimal128.pow` (both overloads) now call it;
`Sources/BusinessMath/Time Series/TVM/wholePower.swift` now takes the type's whole-exponent power for a decimal type.
`DecimalMath.pow` and `powerOfPositive` are unchanged and still used by `root`.

## 1. What was wrong

Measured 2026-12-31 against the correctly rounded value (section 8, 247,054 cases), the old `pow`:

- was not correctly rounded in 32,280 of them. The worst errors were 22 units in the last place where `|y ln x|` is large (`0.9999999855251^(9.35e11)`, about 10^-5880), 9 at powers of two and ten past the range of squaring, 5 at the overflow edge, and 4 in general use. The documented bound was 2;
- rounded exact ties by its 38-digit estimate, so about half of them went the wrong way (304 of 628 whole ties, 1,246 of 2,395 fractional ties);
- gave a **positive** result for a negative base and an odd whole exponent too large for `Int`, between 2^63 and 10^34. The code assumed every such exponent is even, which is true only past 10^34. That is 6,753 cases in the `hugeWhole` class, some of them overflows (`inf` for `-inf`) and underflows (`+0` for `-0`).

`wholePower` was correctly rounded at every measured case up to `|n| = 1,024`. That rested on measurement, not proof. Past 1,024 it took the old `pow`, which was up to 2.2 units off (259 of 3,187 at `n` of 1,025 to 5,000).

The stress test's 5 units for `futureValue`/`presentValue` (STRESS.md) is **not** an error of the power. It is `pv · g` with `g` correctly rounded: the relative half-unit of `g` near 1.0 becomes five units of a product whose coefficient is near 9.99. The same holds for `presentValue`'s quotient. The earlier report called it a wholePower error; that was wrong.

## 2. The algorithm

For finite nonzero `x` and `y` (the special cases are the old code's, unchanged; see section 7):

1. **Whole `n`, exact by squaring.** If the coefficient of `x` without its trailing zeros, raised to `|n|`, is below 10^34, the old repeated squaring runs. If it reports exact, its result is returned with its encoding: `1.05^2` is `1.1025`, `10^-400` is `1E-400`. The cases `n ∈ {0, 1, 2, -1}` and non-finite or zero `x` also take the old code. Each of those is at most one correctly rounded operation.
2. **Whole `n`, rounded from the exact power** (`exactWholeRounding`; corrected 2026-12-31 after review, see section 13). Write `x = M·10^e` with `M` free of trailing zeros. `M^n` has none either: its last digit is that of `M` to the `n`th power, never 0. For `n < 0`, `1/x` terminates only for `M = 2^i` or `5^j`, and `M` is replaced by `5^i` or `2^j`. So the exact value is `P·10^s`, with `P` free of trailing zeros.
   - decimal128 rounds it at the quantum `Q = max(d + s − 34, −6176)`, where `d` is the number of digits of `P`.
   - The dropped digits number `Q − s`, and their value is `P mod 10^(Q − s)`. That is exactly half a unit only when one digit is dropped and it is a 5. With two or more dropped digits ending in a nonzero digit, the value cannot be `50…0`.
   - One dropped digit means `Q = s + 1`. Either `d = 35` (a normal result, rounded at its 35th digit), or `s = −6177` with `d ≤ 35` (a **subnormal** result, rounded at 10^-6176).
   - Both cases have `P < 10^35`. Every such `P` that must be rounded is formed exactly in `UInt128` and rounded half to even at `Q`, subnormal ones included. With a base of at least 2 that forces `|n| ≤ 116`.
   - **The first version handled only `d = 35`, and so mis-rounded subnormal ties.** The review found 2,488 wrong `pow(x, y)` and 1,519 wrong `pow(x, n)` among 5,025 constructed ones.
3. **Whole `n`, `|n| ≤ 2^40`: binary powering in Float192.** The derivation is in section 3.
4. **General: `e^(y·ln x)` in Float192.** The derivation is in section 4. A whole `n` that the powering did not decide comes here too, as does a whole `y` past `Int`.
5. **Reference: the same in Wide, 100 digits.** Near a midpoint, at the position decimal128 actually rounds at, the side is settled exactly whenever the numbers involved are small enough (section 5).

A decided result is the correctly rounded one wherever its bound holds (`ZivRounding`). Overflow and underflow:

- `|y| ≥ 10^50` gives `inf` or `0`, since `|y ln x| > 10^15`.
- `|y| < 10^-50` gives 1 to 34 digits.
- `t̂/ln 10` above 6,200 gives `inf`; below -6,300 it gives `0`. These are the old thresholds, applied to an estimate accurate to `2^-70`.
- Between those, the Wide reference rounds at the decimal128 range (`decimal128()`), subnormals included.

## 3. Bound of the powering estimate (`wholePowerEstimate`)

Let `u = 2^-191`. The conversion `x̂ = |x|(1 + ε)` has `|ε| < 2u`. Each multiply returns `exact·(1 − δ)` with `0 ≤ δ < u`.

In right-to-left binary powering, the rounding of the `i`th square appears in the result to the power `Σ_{set j ≥ i} 2^(j−i) ≤ ⌊|n|/2^i⌋`. Over all the squares that sums to `|n| − popcount(|n|)`. The accumulating products add `popcount(|n|) − 1`, since the first factor is taken rather than multiplied by one.

The result is therefore `|x|^|n| (1 + ε)^|n| Π(1 − δ_k)`, with at most `|n| − 1` factors. Its relative error is below `(3|n| − 1)u(1 + 2^-140)` for `|n| ≤ 2^40`. A negative `n` adds the reciprocal's `2^-188 = 8u`.

The declared bound is relative `2^-(190 − L)`, where `L` is the bit length of `3|n| + 8`. That is one bit beyond the next power of two. Binary exponents stay below `2^55`.

## 4. Bound of the general estimate (`powerLogarithm`, `powerEstimate`)

**The logarithm, relative, in units of `u`.** This is `logarithmEstimate`'s derivation restated relative to `|L|`. Write `x = m·10^E`.

- `E = 0` and `|m − 1| ≤ 2^-8` exact: the bound is `4.58`, stated as `4.62`.
- Otherwise the absolute error is `10.01`, plus `3.4540|E|` when `E ≠ 0`. That absolute part is divided by `|L̂|`. The sum's own rounding adds 1. The whole is multiplied by 1.001 to cover the `Double` arithmetic of the bound.

**The product `t̂ = ŷ ⊗ L̂`.** `ŷ` is within `2u` and the product rounds within `u`, so `|t̂ − yL| ≤ |t̂|(λ + 3)u(1 + 2^-99)`.

**The exponential.** The reduction is `exponentialEstimate`'s:

- `|p| ln 10 ≤ |t̂| + 2`.
- The multiple of ln 10 adds `1.5002u(|t̂| + 2)`.
- The subtraction adds `2u`.
- `exponential` with `|k| ≤ 3` adds `167.12u`.

The total is `u(|t̂|(λ + 4.5002) + 172.13)`. It is raised by 1.001 and one unit, then declared as the next power of two, `2^-(190 − ⌊log2⌋)`.

For `|t̂|` below 1 this is `2^-183`. At the overflow edge (`|t̂| ≈ 14,150`, `λ ≈ 2.5`) it is about `2^-174`.

### 4a. How close the measured error comes (re-read after review)

The first gate drew 231,145 G estimates and measured at most 0.4921 of the declared bound. The review searched adversarially over 1,073,163 estimates and found **0.5473 of the declared bound**, at `x = 1860945654516660727353030628790245E2113`, `y = 203839205630557861902625165896E-32` (`|t| = 10.07`, 140.1u). 334 of its estimates are at or above 0.5 and none at or above 1. Against the derived figure before rounding up (the `units` above), the maximum is 0.6884, at `|t| = 0.0025` (119.3u of about 173u). This stage's own SwiftDeterminism draws are in section 8. "Every estimate under 0.5" was a property of a sample, and it is withdrawn.

The derivation was re-read term by term for slack:

- At small `|t|` the bound is dominated by the exponential's `167.12u`. That figure is itself `164u` of series and squarings plus `1.04u|k|`.
- A measured 119u is 0.71 of it. Six squarings double a relative error each time, so the series' `1.54u` reaches `98.6u` when every rounding falls the same way. Rounding toward zero makes every rounding fall the same way, and the measured figure shows it does.
- The derivation is therefore **not** loose by a factor of two anywhere. No term can be cut, and the declaration stays as it is.

Why a ratio between 0.5 and 1 of the declared bound is acceptable:

- The declaration is the derived bound rounded up to the next power of two. The ratio to the declared bound is therefore between half and all of the ratio to the derived bound, and 0.55 of the declared is at most 0.69 of the derived.
- The proof needs only that the error is under the derived bound, which holds with 31% to spare at the worst point found.
- The standing rule (below 0.5, or re-read) is kept as a trigger to re-read, which was done. The tests now flag anything past **three quarters** of the declared bound.
- The bound fixture deliberately holds estimates past half their bound. A declaration one bit tighter than the derived bound then fails on measured error, not only on the pinned declaration (section 9).

W's declaration carries one bit beyond the next power of two, so its measured 0.338 of the declared bound is 0.72 of the derived one. A W declaration one bit tighter is still sound, so no measurement can or should reject it. Two bits tighter is not, and the fixture's W rows past a quarter of the bound reject it.

## 5. The reference and exact midpoints

The reference computes `L` from the `ln(1 + d)` series when `x − 1` is exact and at most `10^-3`; its relative accuracy there is about `10^-99`. Elsewhere `L` comes from `Wide.ln`, with absolute accuracy `10^-97`, which is relative `10^-94` for `|L| > 10^-3`. It then forms `t = y·L` and takes `Wide.exp(t)`. Within the thresholds the result is within about `1.5·10^-90` relative.

**Where the side is settled exactly** (`midpointResolved`, corrected 2026-12-31). decimal128 rounds the value at its quantum `Q`. That is `exponent + max(count − 34, 0)` of the 100-digit value, raised to −6176 for a subnormal result: the 35th digit of a normal result, or 10^-6176 for a subnormal one. The first version looked only at the 35th digit, which is the wrong position below 10^-6143.

If the value lies within `10^-50` of a unit of `Q` from the midpoint `(10k + 5)·10^(Q−1)`, the sign of `x^y − midpoint` is computed exactly. With `y = a/b` in lowest terms, it is the sign of `x^a − midpoint^b`, or of `1 − midpoint^b · x^|a|` for `a < 0`, formed in `Natural`. It is used whenever both sides have at most 20,000 digits; a whole `y` is the case `b = 1`. The result is `k` or `k + 1`, ties to even. This settles not only exact midpoints but every value that close to one, whatever the 100 digits say.

**Every exact midpoint is within those sizes.** Write `y = a/b` in lowest terms; since `y` is decimal, `b = 2^i 5^j`. Write the midpoint as `c`, whose coefficient `10k + 5` has at most 35 digits at any position, normal or subnormal.

- `c^b = x^a`, so every prime's exponent in `x` is a multiple of `b`.
- Write `x = M·10^e` with `M` free of trailing zeros.
- A prime other than 2 or 5 in `M` forces `M ≥ 3^b`, so `b ≤ 71`.
- If instead `M = 2^α` (`α ≤ 112`) or `M = 5^β` (`β ≤ 48`), then `b` divides `v2(x) − v5(x)`, so `b ≤ 112`.
- If `M = 1`, the powers of `x` are powers of ten (whose last nonzero digit is 1, never a midpoint) or irrational.
- So `b ≤ 112`, and `c^b` has at most `112 × 35 = 3,920` digits. `M^|a|` equals it up to powers of ten, since neither ends in 0. Both are within 20,000.
- Whole exponents with a midpoint in `Int` range are settled in step 2. With the guard added after `d90d959a` that holds without exception: before it, step 2 trapped for a coefficient `2^k`, `56 ≤ k ≤ 112`, with `n ≤ −2` (section 14). Those powers have 36 digits or more and are never midpoints, so step 2 now returns `nil` for them as the derivation requires.

**What is not proved** (gap 3 of the review). There are two parts:

1. The 100-digit accuracy (`1.5·10^-90`) is taken from the stated accuracies of `Wide.ln`, `Wide.exp` and the `ln(1 + d)` series. It is not derived here, and the other reference functions rely on the same statements. The `10^-50` window is 40 orders wider than that accuracy.
2. A value within `10^-50` of a midpoint whose exact comparison exceeds 20,000 digits is rounded by the side the 100 digits fall on. Such a value has a whole `|y|·digits(x)` above 20,000, or a fractional `y` with `b > 120` (and then it cannot be a midpoint) or a large `a`.

That side is right if the stated accuracy holds; it is not proved. No such input has been seen in 247,054 + 524,000 cases (section 13). The public documentation and the CHANGELOG state this caveat.

## 6. Encodings

The rules, stated so that the fast and reference paths cannot disagree:

- A result returned in step 1, a square root (`y = 0.5`) and the special cases are encoded as before, bit for bit.
- Every other finite nonzero result carries a 34-digit coefficient, or the smallest exponent if it is subnormal. `ZivRounding` produces that form, and the reference pads to it with `fullCoefficient`.
- **Zeros.** A zero from rounding (the reference, or `exactWholeRounding`) has exponent −6176. A zero from a threshold (`t̂/ln 10 < −6,300`) has exponent 0, as the old `pow`'s thresholds did. The old code reached a zero by a third route, the `|n| ≤ 2` squaring, so its zero for `n = −2` had exponent −6176 where the new threshold gives 0. The review found one such encoding-only change: `x = 1000000000000000000000000000000573E3393`, `y = −2`. Section 11's statement that no change is encoding-only was false for zeros.

## 7. Special cases

**Until 2026-12-31** the special cases (`x` or `y` zero, infinite or NaN) went through swift-numerics' `Double.pow` on stand-ins. That function returns NaN for every negative base, so `pow(−2, 0)`, `pow(0, 0)`, `pow(−inf, 3)` and `pow(−1, inf)` were all NaN, and `pow(x, 0 as Int)` was 1. The owner approved IEEE semantics on 2026-12-31. They are now IEEE 754's; see section 16.

## 8. Gates

Results: `results-pow/` (copied from Starscream `results/pow3`), made by `scripts/stageB_check.sh s10 s9 pow3`
(s10 = this change, s9 = the library before it). Python computes; it draws nothing.

**Inputs.** 247,054 of them:
- 7,054 enumerated by `pow_cases.py`:
  - 628 whole ties
  - 2,395 fractional ties
  - 31 exact 35-digit powers
  - 36 exact fractional powers
  - 3,508 powers of 2, 10, 0.1 and 0.5 through the range edges
  - 162 small exponents and negative bases
  - 114 overflow and subnormal edges
  - 180 special cases
- 240,000 drawn by SwiftDeterminism (seed 20261231, label `pow:<class>`, 30,000 per class):
  - `tvmWhole`: `1 + r`, `n` up to ±1,200
  - `tvmReal`: `1 + r` with a real `y` up to 600
  - `general`: `x` from 1e-6 to 1e6, `|y|` to 60, 1 to 34 digits each
  - `nearOne`: `1 ± m·10^-k` with `|y|` near `10^k`
  - `extreme`: any `x`, with `y` aimed at `y ln x` in [-14,700, 14,400], a third at each range edge
  - `wholeAll`: any 1 to 34 digits, `n` to ±400
  - `hugeWhole`: whole `y` past `Int`, odd and even, negative bases near one
  - `fraction`: `y` with a short fraction (0.5, 0.25, 0.2, 0.125, ...)

**Bit identity against the correctly rounded value** (`pow_oracle.py check`). The oracle rounds exact rationals for a whole `|n| ≤ 1500`. Otherwise it uses mpmath at 160 digits (raised to 420 near a midpoint) with an exact midpoint test.
- 247,054 of 247,054 have the correctly rounded value.
- 0 break the encoding rule of section 6.
- 0 are unresolved.
- `pow(x, n as Int)` equals `pow(x, y)` at every whole `y` in `Int` range outside the special cases.
- The 180 special cases are the old results, bit for bit.

**Error against the declared bound** (`pow_oracle.py ratio`, mpmath at 200 digits, `x^y` itself, so +80 digits and more):

| estimate | estimates | decided | max error / bound | at or above 0.5 |
|---|---|---|---|---|
| W (powering) | 66,346 | 36,293 | 0.3366 | 0 |
| G (e^(y ln x)) | 231,145 | 210,967 | 0.4921 | 0 |
| G, adversarial draws (section 13) | 600,000 | | 0.5478 | 81 |
| W, adversarial draws (section 13) | 150,000 | | 0.3375 | 0 |

- W's undecided share is mostly results outside the table of powers of ten (beyond about `10^183`), which go on to G, and exact ties.
- G's largest ratio, 0.4921 at `3.9687e-6^-0.75` (bits 183), is 126u against a derived 245u: 0.51 of the derivation itself, consistent with the exponential's series term dominating.
- On these drawn classes both are under one half of the declared bound. Adversarial draws and the review exceed half for G (section 4a): that figure was a sample, not a bound.

## 9. Tests and mutants

New tests are in `Tests/BusinessMathTests/Support/DecimalPowerTests.swift`, with the fixture `Fixtures/decimalPow.json` (new; 400 bound rows and 97 bit-pinned rows from `generate_pow_fixtures.py`). Changed tests:

- `RealDecimal128FunctionTests`: the ceilings are now `pow` 0 (was 2, over 170 cases) and `wholePower` 0 (was 1, over 128 cases). 87 `pow` and 40 `wholePower` rows were inserted into `decimalFunctions.json`, insertion only (`git diff` shows no removed line).
- `WholePowerTests`: "100 to 400 results differ from the type's own power" became "0 differ", because both are now correctly rounded.

On s10, the targeted suites pass: 47 tests in 7 suites, `raw/test-s10-pow.log`.

Mutants (`scripts/stageB_mutants.sh`). Each is applied alone to a copy of s10; the diffs and logs are in `raw/mutant-*`. Every one turned its test red:

| mutant | change | tests that failed |
|---|---|---|
| tieRounding | 35-digit tie rounds half up | whole ties; the function ceilings (and their tightness test) |
| midpointOff | `exactMidpoint` never recognises a midpoint | fractional ties |
| wholeBound | powering declares 12 bits more | whole-exponent estimates within bound |
| generalBound | e^(y ln x) declares 12 bits more | general estimates within bound |
| sign | the sign of a negative base to a huge odd exponent dropped | negative base to an odd exponent past Int |
| squaring | step 1 (exact squaring) disabled | exact-squaring encoding; edges |
| underflowThreshold | the −6,300 underflow threshold moved to −6,100 | edges |
| wholePowerNextUp | `wholePower` returns the next value up | WholePowerTests (moved == 0, correctly rounded, and the rest) |

## 10. Timing

`harness/Sources/PowBench` (public API) on Starscream, s9 (before) against s10 (this change). Three runs per tree, alternated, each started at load1 ≤ 2 with no build running (`scripts/stageB_time.sh`; loads in `raw/powbench-*.log`, 1.71 to 2.95 after). Each run is 7 reps of at least 20 ms per row. The table shows the median of the run medians, in ns per call, with the spread of the three run medians in brackets.

| row | before (s9) | after (s10) | speed-up |
|---|---|---|---|
| pow.tvmWhole, `(1+r)^n` as Int, n to 1,200 | 1,610 [1,607–1,641] | 156 [154–158] | 10.3x |
| pow.tvmWholeReal, the same through `pow(x, y)` | 1,622 [1,618–1,652] | 168 [164–168] | 9.7x |
| pow.tvmReal, `(1+r)^y`, real y | 1,564 [1,559–1,588] | 558 [555–564] | 2.8x |
| pow.general | 2,028 [1,988–2,032] | 536 [531–546] | 3.8x |
| futureValue | 2,003 [1,981–2,028] | 201 [200–212] | 10.0x |
| presentValue | 2,016 [1,991–2,050] | 210 [210–212] | 9.6x |
| payment | 2,076 [2,067–2,105] | 277 [276–289] | 7.5x |
| interestPayment | 4,169 [4,150–4,171] | 525 [524–539] | 7.9x |
| npv, 20 flows | 21,823 [21,586–22,045] | 4,031 [4,018–4,060] | 5.4x |
| bondPrice, 4 bonds of 5–30 years | 75,349 [74,073–76,549] | 30,857 [30,272–31,376] | 2.4x |

Correct rounding costs nothing here: the old paths were slower, both the 38-digit fixed-point `pow` and the two-word powering (12 two-word multiplies of about 9 decimal operations each for `n = 360`). Every difference is far outside the spread. The checksums differ between trees only because a faster row runs more calls in its 20 ms.

## 11. Changes from the old results (the list)

Every input where the new result differs from the old one is in `results-pow/changes.tsv` (class, x, y, old, new, and the old result's error in units of the correctly rounded value's last place). By class:

| class | results changed | old off by 1 unit | 2 | 3-5 | 6-25 | >25 | other changes |
|---|---|---|---|---|---|---|---|
| edges | 4 | 1 | 0 | 3 | 0 | 0 |  |
| exactFraction | 1 | 1 | 0 | 0 | 0 | 0 |  |
| exactWhole35 | 6 | 6 | 0 | 0 | 0 | 0 |  |
| extreme | 2565 | 2565 | 0 | 0 | 0 | 0 |  |
| fraction | 5138 | 5137 | 1 | 0 | 0 | 0 |  |
| general | 4065 | 4062 | 2 | 1 | 0 | 0 |  |
| hugeWhole | 9023 | 1383 | 71 | 51 | 19 | 5229 | sign (negative base, odd whole exponent past Int): 2270 |
| nearOne | 3665 | 3303 | 215 | 101 | 46 | 0 |  |
| powersTwoTen | 261 | 230 | 8 | 18 | 5 | 0 |  |
| small | 6 | 6 | 0 | 0 | 0 | 0 |  |
| small-ieee | 0 | 0 | 0 | 0 | 0 | 0 | special (unchanged, differs from IEEE 754): 9 |
| special | 9 | 0 | 0 | 0 | 0 | 3 | sign (negative base, odd whole exponent past Int): 6 |
| special-ieee | 0 | 0 | 0 | 0 | 0 | 0 | special (unchanged, differs from IEEE 754): 37 |
| tieFraction | 1246 | 1246 | 0 | 0 | 0 | 0 |  |
| tieWhole | 304 | 304 | 0 | 0 | 0 | 0 |  |
| tvmReal | 507 | 507 | 0 | 0 | 0 | 0 |  |
| tvmWhole | 599 | 599 | 0 | 0 | 0 | 0 |  |
| wholeAll | 4881 | 4881 | 0 | 0 | 0 | 0 |  |
| wholeAll-ieee | 0 | 0 | 0 | 0 | 0 | 0 | special (unchanged, differs from IEEE 754): 8 |

In all, 32,280 results change value. The `-ieee` rows are not changes: they are special cases where old and new agree, and both differ from IEEE 754 (section 7).

- **Value changes.** Every one is a case where the old result was not the correctly rounded one. Where the old was correctly rounded the new result has the same value.
- **Encodings.** In this sweep no change was encoding-only (`changed_encoding_only` is 0 in every class). That does not hold in general for zeros: the review found one (section 6, zeros).
- **Sign.** 7,508 results change sign; 6,957 of them change sign alone. These are negative bases with an odd whole exponent between 2^63 and 10^34, where the old pow returned the positive value. The count includes 2,270 infinities and zeros, plus the finite results in the ">25" column of `hugeWhole` and in `special`, for example `(-1)^1234567890123456789012345678901233`, which was `+1`.

## 12. Full suite and the stress test after Stage B

**Toolchain.** Starscream's Swift moved from 6.4.3 to 6.4.4 on 2026-12-31, during this stage. Every Stage B gate build (PowPublic, PowEstimates, PowBench on s9 and s10) and the s10 suite used 6.4.4. The s9 full suite of 2026-12-30 and the s9 MoneyStress build used 6.4.3.

**Full suite on s10** (`raw/suite-s10.log`): 10,317 tests, exit 1. Six tests failed, none from this change:

- *Long maturity bond (30 years)*: already failing on s9 (`asOf` defaults to `Date()`).
- *Calendar.dateComponents(from:) answers rather than traps*, *Calendar.dateComponents(from:to:) answers rather than traps* (and their 7-case variants), and *ANonFiniteTimeInterval_ClampsToAJulianDate_RatherThanFailing*: the same five fail on **s9** with 6.4.4 (`raw/test-s9-phase4.log`). Foundation's handling of a NaN date changed with the toolchain ("Known issue was not recorded", `nanYear == Int.max`).
- *RealDecimal128: the folded bit patterns of the inverses are those recorded before the change*: it exceeded its 1,200-second limit while the whole suite ran in parallel. Run alone on s10 it passes in 1,091 s (`raw/test-s10-hoisted.log`), so the decimal inverse folds are unchanged.

**Stress test at the same seed and inputs** (20261231; `stress-after-B/compare.txt` and `stress-after-B/powers-summary.csv`):

| function | max ulps, before → after | cases over 1 ulp, before → after |
|---|---|---|
| pow(1+r, y), 7,000 | 1.198 → 0.4999 | 22 → 0 |
| pow(x, y), 7,000 | 1.292 → 0.4999 | 55 → 0 |
| (1+r)^n as futureValue(1, r, n), 20,000, n to 5,000 | 2.218 → 0.5 | 16 → 0 |
| RealDecimal128.pow(1+r, n), 20,000 | 2.218 → 0.5 | 47 → 0 |
| futureValue / presentValue, every notional | unchanged maxima (4.4–5.2) | 335–375 per notional, a few fewer |
| bondPrice | 12.68 → 12.68 at 1e12; 7.23 → 6.56 at 1e30 | about the same (426–482 per notional) |
| npv, irr, payment, interestPayment | unchanged | unchanged |

**Why the money functions barely move.** Their errors were never the power's:

- `futureValue` is `pv × g` and `presentValue` is `fv / g`, each rounded again. A correctly rounded `g` near 1.0 carries a relative half unit, which becomes up to five units of a result whose coefficient is near 9.99. `presentValue(1, r, n)` is up to 5.45 units after as before. A correctly rounded present value would need `fv × g⁻¹` with `g⁻¹ = wholePower(1+r, −n)`, a formula change that also moves `Double` bits, so it is not made here.
- `payment` and `interestPayment` are limited by the cancellations reported in STRESS.md, which this branch does not touch.
- `npv` uses `n ≤ 60`, where the two-word power was already correctly rounded.
- `bondPrice` is a sum of 21 or more terms.

**Portfolio**: unchanged to 1e-21 cents. RealDecimal128 is 1.8e-17 cents off the true aggregate. Double is still 41 cents off.

## 13. The independent review and its fixes (2026-12-31)

The review was run in `/Users/jpurnell/agent-work/review-pow`, branch `review`, commits 98f433e3 and 48a649d0. It used its own harness, generators and oracle, on seeds other than 20261231. Its verdict was **incorrect**, because of gap 1. Every gap and what was done:

**1. Subnormal exact ties were mis-rounded (HIGH).**
- The first version found ties only at the 35th digit. A tie whose last digit 5 sits at 10^-6177 reached the reference and was rounded by the side the 100 digits fell on.
- The review counted 2,488 wrong `pow(x, y)` and 1,519 wrong `pow(x, n)` among its 5,025 constructed subnormal ties. The old code had been right on 2,388 of those, so this was a regression. Sections 2 and 5 claimed ties exist only at 35 digits, which is false below 10^-6143.
- **Fixed.** `exactWholeRounding` now rounds every whole power with at most 35 digits (without trailing zeros) at decimal128's own quantum, subnormal included. Section 2 shows that every tie of a whole power is of that kind.
- **Fixed.** `midpointResolved` now looks for a midpoint at the reference value's actual rounding position, and settles the side by exact comparison, not only equality. Section 5 shows every exact midpoint is within its sizes.
- Fresh counts on s11:
  - The review's own 5,025 subnormal ties (its `gen.py` 7319001, `subTie*` classes) are **all correct**, by my oracle and by the review's (run with its exact-arithmetic limit raised from 4,000 to 20,000 digits; at 4,000 it reports every one of these as unresolved). New differs from old in 191 of them, and every one is a case where the old result was wrong. Files are in `results-review/`.
  - The enumerated cases now include 904 whole, 306 fractional and 17 reciprocal subnormal ties and 18 exact subnormal powers. All are correct.

**2. The G ratio was a sample (MEDIUM).**
- The review measured 0.5473 of the declared bound and 0.6884 of the derived bound.
- My own adversarial SwiftDeterminism draws (`PowPublic draw adversarialG`, 600,000, seed 20261231) gave a maximum of 0.5478, with 81 at or above 0.5 and none at or above 0.75. `adversarialW` (150,000) gave 0.3375 for W.
- The derivation was re-read for slack (section 4a). None can be removed, and the declaration stands. The tests assert "not past three quarters", in place of "not past half", and require that the fixture holds rows past half (G) and past a quarter (W).

**3. The 100-digit fallback (LOW-MEDIUM).**
- The near-midpoint case is now settled exactly whenever the numbers have at most 20,000 digits.
- The remaining assumption is stated in section 5, in the public documentation of both `pow` overloads, and in the CHANGELOG. It is the 100-digit accuracy taken from Wide's stated accuracies, used only beyond those sizes.

**4. Zeros (LOW).** The claim was corrected (sections 6 and 11, CHANGELOG). The code is unchanged: threshold zeros have exponent 0 and rounding zeros −6176.

**5. Toolchain (LOW).** The CHANGELOG now says Swift 6.4.4, which every Stage B gate build used.

**6. The ratio gate against tightened declarations (LOW).**
- The bound tests now judge the measured error against the bound **the estimate itself declares**. A tightened declaration therefore fails on error, separately from the pinned-declaration test.
- The fixture's G rows include the 80 adversarial estimates at or above 0.5 of their bound (among them the review's worst point), and its W rows include the 30 closest to their bound. Mutants on s11, in `raw/rmutant-*`:

| mutant | result |
|---|---|
| G declared 1 bit tighter | **80 estimates beyond their declared bound**, plus the pin |
| W declared 2 bits tighter | **151 beyond**, plus the pin |
| W declared 1 bit tighter | fails only on the pin. It is still a sound bound, because W's declaration carries one bit beyond the next power of two (section 4a). |

**7. GammaParts (LOW).** It called the removed `wholePowerInTwoWords`. It now calls `wholePower`, and it builds against s11 (`raw/build-s11-GammaParts.exit` = 0).

**Subnormal mutants:**
- Both the whole-power and the reference fix reverted to the 35th digit: 31 wrong, and the test fails.
- The reference position alone reverted: 5 wrong (the fractional ties), and the test fails.
- The whole-power fix alone reverted: the test passes, because the reference's exact comparison now settles those ties as well. The two are redundant for whole exponents, and only the pair is caught.

**Gate on s11** (`results-pow/`, regenerated): 248,299 cases (the 247,054 plus 1,245 new enumerated subnormal cases), all correctly rounded, with 0 encoding breaks and 0 unresolved. Bound ratios on the same inputs: G at most 0.4921, W at most 0.3366.

**Full suite on s11** (`raw/suite-s11-failures.txt`): 10,319 tests. The only failures are the five Calendar and NaN-date tests, which fail on s9 too under Swift 6.4.4, and *Long maturity bond (30 years)*, which was already failing. The decimal inverse fold test passed within the suite this time.

## 14. The trap, its guard, and every overflow in `DecimalPower.swift` (2026-12-31, re-review)

**The trap.** The re-review (review clone, commit b4e2894f) found that `pow` traps with an arithmetic overflow for 1,368 of its inputs. All of them have a coefficient that, without its trailing zeros, is `2^k` with `56 ≤ k ≤ 112`, raised to a whole `n ≤ −2`. Both overloads trap, and so do the decimal time-value functions through `wholePower`. Two examples:

- `pow(72057594037927936, −2)`, where the old code returned `1.925929944387235853055977942584927E-34`;
- `pow(5.192296858534827628530496329220096, −2)`.

The cause is in step 2: for `1/x = 5^k × 10^-k`, the code built `5^k` by repeated multiplication in `UInt128` before checking any size, and `5^56 > 2^128`. The trap has been there since Stage B's first commit (`exactThirtyFiveDigits`).

**The guard and its derivation.** With `x = 2^twos × 10^e` (or `5^fives × 10^e`), `1/x = b' × 10^-(e+k)` with `b' = 5^twos` (or `2^fives`). The exact power for `n ≤ −1` is `P = b'^|n|`.

- By section 2, step 2 has work only when `P < 10^35`. Any other whole power has 36 or more significant digits and is neither a tie nor exact in 34.
- `P ≥ b'`, so `b' ≥ 10^35` means there is nothing to do, and `nil` is the derived answer, not a refusal.
- `5^twos < 10^35` exactly when `twos ≤ 50`, since `5^50 = 8.88·10^34` and `5^51 = 4.44·10^35`. `2^fives < 10^35` for every possible `fives`, because a coefficient below `10^34` holds at most `5^48`.
- Including `|n|`, `P < 10^35` exactly when `twos·|n| ≤ 50` or `fives·|n| ≤ 116`.
- The code now forms `b'` as `boundedPower(2, k − twos, below: 10^35) × boundedPower(5, k − fives, below: 10^35)`. One factor is 1, so the product cannot overflow. `boundedPower` multiplies with `multipliedReportingOverflow` and stops at the bound, and a `nil` from either factor returns `nil`. Then `boundedPower(b', |n|, below: 10^35)` applies the `|n|` condition the same way.

**Every arithmetic operation in the file.** Each was checked; ✓ marks it proved safe as written.

| where | operation | why it cannot trap |
|---|---|---|
| `wholePowerEstimate` | `3·UInt64(|n|) + 8` | `|n| ≤ 2^40` is checked first ✓ |
| | `190 − (64 − lzc)` | between 126 and 190 ✓ |
| | Float192 exponents in the powering | `ZivRounding.float` accepts decimal exponents in [−150, 150] only, so `|x| ∈ (10^-150, 10^184)` and its binary exponent is within ±612. Times `|n| ≤ 2^40` that stays below `2^50` ✓ |
| | `decimalExponentEstimate` in `ZivRounding.decide`, `(e − 1)·1233` | `|e| < 2^50` gives a product below `2^61` ✓ |
| `powerLogarithm` | `parts.exponent.magnitude ≤ 6,300` checked; `signedMultiple(ln10, E)` | `UInt64(|E|)` ✓ |
| `powerEstimate` | `Int(exactly:)` of a rounded Double | optional ✓ |
| | `190 − Int(units.exponent)` | `units < 2^100` is checked ✓ |
| | `signedMultiple(ln10, p)` | `|t̂| < 15,000` gives `|p| ≤ 6,515` ✓ |
| `powCorrectlyRounded(x, y)` | `Int(exactly: y)` | optional ✓ |
| `isOddWhole` | division loop | at most 6,176 steps, no growth ✓ |
| `powCorrectlyRounded(x, n)` | `n.magnitude & 1`; negation of a Decimal128 | ✓ (`Int.min.magnitude` is a valid `UInt`) |
| | `Decimal128(n)` for `n = Int.min` | exercised by the census with `n = Int.min` and `Int.min + 1`: no trap ✓ |
| | `DecimalMath.wholePower` (unchanged) | Decimal128 arithmetic never traps; `n.magnitude` ✓ |
| `boundedPower` | every product | `multipliedReportingOverflow`, stopping at the limit ✓ |
| `exactWholeRounding` | stripping zeros: `shift += 1` | at most 34 steps ✓ |
| | reciprocal base | **the trap; now guarded as derived above** |
| | `−shift − k` | `|shift| ≤ 6,145`, `k ≤ 112` ✓ |
| | `Int(n.magnitude)` | runs only after `boundedPower(base ≥ 2, |n|) < 10^35`, so `|n| ≤ 116`. `n = Int.min` returns `nil` inside `boundedPower` first ✓ |
| | `shift·|n|` | ≤ 6,257 × 116 ✓ |
| | `unit *= 10` | at most 35 times, `10^35 < 2^117` ✓ |
| | `kept += 1` | ≤ `10^34` ✓ |
| | `UInt(place + 6176)` | `place ∈ [−6176, 6111]` is checked ✓ |
| `powerOfPositive(correctlyRounded:)` | Double comparisons | ✓ |
| `powerReference` | Wide arithmetic, unbounded `Int` exponents of order 10^4 | `Wide.exp` returns `nil` beyond about `10^8` ✓ |
| `fullCoefficient` | `coefficient *= 10` while `< 10^33`; `place −= 1` while `> −6176` | ✓ |
| `midpointResolved` | `value.exponent + max(count − 34, 0)`, clamped to ≥ −6176; `UInt(place + 6176)` after checking `≤ 6111` | ✓ |
| `powerVersusMidpoint` | whole `y`: `a *= 10` only for an exponent ≤ 4 | `< 10^38` ✓ |
| | fractional: `b *= 2` or `5` | returns as soon as `b > 120` ✓ |
| | `Int(a)` | after `a ≤ 20,000` is checked ✓ |
| | `power·baseDigits`, `b·digits(c)`, `g·b`, `e·power` | all below `1.3·10^8` ✓ |
| `compareScaled` | the digits each side would have after alignment | checked `≤ 45,000` before shifting ✓ |

**The census** (`harness/Sources/PowCensus`, `scripts/census.sh`).
- SwiftDeterminism seed 20261231, label `census`. The classes are:
  - coefficients `2^a 5^b 10^c` over the whole exponent range;
  - `2^k` and `5^k` alone for every `k`;
  - random coefficients over the whole range;
  - subnormal-range and overflow-range bases;
  - bases near one;
  - negative bases.
- Exponents include `Int.min`, `Int.max`, `Int.min + 1`, `Int.max − 1`, random 64-bit values, `±2^41`, whole values past `Int`, fractions `a/10^k` (`k` up to 40, so `b` up to `10^40`) with `a` up to 34 digits, smooth fractions, tiny (to `10^-6176`) and huge (to `10^6111`).
- Each input runs both overloads, and, for `0 < n ≤ 10^6`, `futureValue` and `presentValueAnnuity` with `1 + r = x`. `presentValueAnnuity` is the time-value path that takes `wholePower(1 + r, −n)`.
- A process that dies is recorded with its input and the run resumes.

Results are in section 15.

## 15. The census, and the fix's gates

| build | inputs | traps |
|---|---|---|
| s11 (before the guard), release, 240,000 drawn | 228,269 completed | **11,731** |
| s12 (the guard), release | 2,400,000 | **0** |
| s12, debug (`swift build -c debug`) | 2,400,000 | **0** |

- The s11 count is the 11,731 inputs that trapped, not an input range; a trap restarts the process at the next index, and the lines file holds the rest. Every one of the 11,731 has a coefficient `2^k`, `56 ≤ k ≤ 112`, met with a negative whole exponent. Some reached it as `presentValueAnnuity`'s `wholePower(1 + r, −n)` for a positive `y`.
- Traps record status 132 (SIGILL, Swift's overflow trap). The files are `results-census/*/traps.txt` and `summary.txt`.
- The census covers both `pow` overloads, `futureValue` and `presentValueAnnuity`, and so `wholePower` with both signs of exponent.

**Tests and fixtures.** 122 `reciprocalNoTrap` rows were inserted into `decimalPow.json`; their values come from the oracle (`generate_pow_fixtures.py traps`). They include both of the re-review's examples, plus a grid of `k` from 56 to 112, `n` in {−2, −3, −7, −29} and exponents from −2000 to 100. The new tests are:

- `DecimalPowerTests.reciprocalPowersOfTwoDoNotTrap`;
- `WholePowerTests.decimalNegativePowerOfTwoToTheK`, which runs `wholePower(2^60, −3)` against mpmath's value and `presentValueAnnuity` with `1 + r = 2^60`.

The targeted suites on s12 pass (26 tests, `raw/test-s12-summary.txt`). The mutant that restores the old `UInt128` loop makes the test runner die with signal 4 (SIGILL, the trap) (`raw/tmutant-guard*`).

**Gate after the guard** (s12 = `ffb76401`; `results-pow/` regenerated from `results/pow5`). The gate covered 248,299 cases and found:
- every result correctly rounded;
- 0 encoding breaks, 0 unresolved and 0 special-case changes;
- bound ratios of at most 0.4921 (G) and 0.3366 (W).

This is the figure the CHANGELOG cites for this branch. The review's 545,923 cases ran on `d90d959a`, before the guard.

## 16. IEEE 754 special cases (owner's decision, 2026-12-31)

**The rule** (`DecimalMath.ieeeSpecialPower`). It follows IEEE 754-2019 §9.2.1, the same table as C99 Annex F `pow`, which libm implements. "Odd integer" is read from the coefficient (`isOddWhole`), so a 34-digit odd `y` counts, which a `Double` stand-in could not do. The rules apply in this order:

1. `y = ±0`: the result is 1 for every `x`, NaN included.
2. `x = +1`: 1 for every `y`, NaN included.
3. `x` or `y` NaN: NaN.
4. `x = ±0`, `y < 0`: `±inf` with the sign of `x` if `y` is an odd integer, else `+inf`. This includes `y = −inf`.
5. `x = ±0`, `y > 0`: `±0` with the sign of `x` if `y` is an odd integer, else `+0`. This includes `y = +inf`.
6. `y = ±inf`, `x` finite and nonzero: 1 for `x = −1`; `+inf` when `|x| > 1` with `y = +inf`, or `|x| < 1` with `y = −inf`; otherwise `+0`.
7. `x = +inf`: `+0` for `y < 0`, `+inf` for `y > 0`.
8. `x = −inf`: the same as `pow(−0, −y)`. That is `−0` for a negative odd integer and `+0` for any other `y < 0`; `−inf` for a positive odd integer and `+inf` for any other `y > 0`.

**Encodings and the overloads.** Each result is `Decimal128(shortest:)` of the matching `Double` (1, ±0, ±inf, NaN), as the special results were before. `pow(x, n as Int)` sends `n = 0`, non-finite `x` and zero `x` to the same rule with `y = Decimal128(n)`, so the two overloads agree bit for bit on every whole value. `n = 1, 2, −1` with a finite nonzero `x` keep the one correctly rounded operation they had.

**The table and its check.** `Fixtures/decimalPowSpecials.json` has 228 cases: 17 special or ±1 bases against 24 special exponents, among them 34-digit odd and even exponents, `Int.max` and `Int.min`. Its expected values come from `pow_oracle.ieee_special`, which was written from the standard's text and shares no code with the library (`generate_pow_fixtures.py specials`).

`PowPublic specials` compares each case with Glibc's `pow` on `Double` stand-ins, wherever the stand-in is exact. That is for comparison only: no library path calls the C library. The result is in `results-specials/`.

**Gates** (s13 = s12 + the rule):

- **Red first.** On s12, the code before the rule, the new test failed with 119 wrong (`raw/test-specials-red-*`). The first failures were `pow(0, 0) = NaN` and `pow(0, 0 as Int) = 1 ≠ pow(0, 0.0)`.
- **Green.** On s13 the targeted suites pass, 27 tests (`raw/test-s13-summary.txt`).
- **Against Glibc's `pow`.** Of the 228 cases, 167 have exact `Double` stand-ins. libm agrees with every one of them, the decimal result is IEEE's in all 228, and the two overloads agree on every whole value (`results-specials/summary.txt`, table in `table.tsv`).
- **One mutant per rule.** All eleven turn the test red (`raw/imutant-*`). The wrong-case count for each:

| mutant | wrong |
|---|---|
| y = 0 | 11 |
| x = +1 | 2 |
| NaN | 14 |
| zero base, y < 0 | 6 |
| zero base, y > 0 | 8 |
| x = −1, y = ±inf | 2 |
| \|x\| against ±inf | 16 |
| +inf base | 8 |
| −inf base, y < 0 | 3 |
| −inf base, y > 0 | 4 |
| Int overload sent back to squaring | 18 |

- **The 248,299-case gate** (`results-pow/`, from `results/pow6`). Every case is correct, and every special is IEEE's. 63 special results changed from the old code (listed in `changes.tsv`): 54 were NaN and are now 1, ±0 or ±inf, and 9 are the sign fix for odd exponents past `Int`. Bound ratios are unchanged (G 0.4921, W 0.3366).
- **Trap census on s13, release:** 0 traps in 2,400,000 (`results-census/census-s13-release`).
- **Full suite on s13** (`raw/suite-s13-failures.txt`): 10,322 tests. The only failures are the same six as before: five Calendar and NaN-date tests that fail on s9 under Swift 6.4.4, and the long-maturity bond test, which was already failing.
