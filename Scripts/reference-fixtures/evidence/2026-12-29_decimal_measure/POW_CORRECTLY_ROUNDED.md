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
2. **Whole `n`, exactly 35 digits.** Write `x = M·10^e` with `M` free of trailing zeros. `M^n` has none either: its last digit is that of `M` to the `n`th power, never 0. So `x^n` is a tie only if `M^n` has exactly 35 digits and ends in 5. For `n < 0`, `1/x` terminates only for `M = 2^i` or `5^j`. In that case `M` is replaced by `5^i` or `2^j`. If the power has 35 digits it is formed exactly in `UInt128` and rounded half to even. With a base of at least 2 that forces `|n| ≤ 116`.
3. **Whole `n`, `|n| ≤ 2^40`: binary powering in Float192.** The derivation is in section 3.
4. **General: `e^(y·ln x)` in Float192.** The derivation is in section 4. A whole `n` that the powering did not decide comes here too, as does a whole `y` past `Int`.
5. **Reference: the same in Wide, 100 digits.** An exact midpoint is recognised (section 5).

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

## 5. The reference and exact midpoints

The reference computes `L` from the `ln(1 + d)` series when `x − 1` is exact and at most `10^-3`; its relative accuracy there is about `10^-99`. Elsewhere `L` comes from `Wide.ln`, with absolute accuracy `10^-97`, which is relative `10^-94` for `|L| > 10^-3`. It then forms `t = y·L` and takes `Wide.exp(t)`. Within the thresholds the result is within about `1.5·10^-90` relative.

**When `x^y` can be a midpoint.** Write `y = a/b` in lowest terms; since `y` is decimal, `b = 2^i 5^j`. Write the midpoint as `c = C·10^g`, with `C` a 35-digit number ending in 5.

- `c^b = x^a`, so every prime's exponent in `x` is a multiple of `b`.
- Write `x = M·10^e` with `M` free of trailing zeros.
- A prime other than 2 or 5 in `M` forces `M ≥ 3^b`, so `b ≤ 71`.
- If instead `M = 2^α` (`α ≤ 112`) or `M = 5^β` (`β ≤ 48`), then `b` divides `v2(x) − v5(x)`, so `b ≤ 112`.
- If `M = 1`, the powers of `x` are powers of ten or irrational, so never midpoints.
- A whole `y` in `Int` range was settled exactly in step 2. A whole `y` past it gives a power of more than 35 digits.

So `exactMidpoint` acts only when two things hold:

- the 100-digit value is within `10^-50` of a 35th-digit unit from a candidate midpoint;
- `b ≤ 120` and `|a| ≤ 15,000`, with at most 4,300 digits.

It then compares `C^b` with `M^|a|` exactly in `Natural`, or tests `C^b M^|a| = 10^s` for a negative `a`. If they are equal, the result is the midpoint rounded half to even.

The residual risk is a non-exact `x^y` within `1.5·10^-90` of a midpoint. It would round by the side the 100 digits fall on, which is the standard every reference function here is held to. No such input was found: section 8 has 0 unresolved cases.

## 6. Encodings

The rules, stated so that the fast and reference paths cannot disagree:

- A result returned in step 1, a square root (`y = 0.5`) and the special cases are encoded as before, bit for bit.
- Every other finite nonzero result carries a 34-digit coefficient, or the smallest exponent if it is subnormal. `ZivRounding` produces that form, and the reference pads to it with `fullCoefficient`.
- A zero produced by underflow in the reference has exponent -6176, as the old rounding left it. The thresholds return the zero of exponent 0, as the old code did.

## 7. Special cases (unchanged, reported)

The special cases are `x` or `y` zero, infinite or NaN. They go through `Double.pow` on stand-ins, as before; that is swift-numerics' `pow`, which returns NaN for any negative base. Against IEEE 754's `pow` this gives:

- `pow(x, 0)` is NaN for a negative `x`, and for `x = ±0`, `±inf` or NaN. IEEE 754 says 1. Meanwhile `pow(x, 0 as Int)` returns 1. The same holds in `Double` with this library's `pow`.
- `pow(-inf, n)` and `pow(-0, y)` follow numerics, not IEEE 754.

The old pow had these results and the new one keeps them bit for bit, so the change list is not entangled with a semantic change. Whether `RealDecimal128` should follow IEEE 754 here is a question for the owner.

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

- W's undecided share is mostly results outside the table of powers of ten (beyond about `10^183`), which go on to G, and exact ties.
- G's largest ratio, 0.4921 at `3.9687e-6^-0.75` (bits 183), is 126u against a derived 245u: 0.51 of the derivation itself, consistent with the exponential's series term dominating.
- Both are under one half of the declared bound.

## 9. Tests and mutants

PENDING

## 10. Timing

PENDING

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
- **Encodings.** These changed only where the old result was not exact by squaring, not a square root and not special. Those results already carried a 34-digit coefficient, so no change is encoding-only: `changed_encoding_only` is 0 in every class.
- **Sign.** 7,508 results change sign; 6,957 of them change sign alone. These are negative bases with an odd whole exponent between 2^63 and 10^34, where the old pow returned the positive value. The count includes 2,270 infinities and zeros, plus the finite results in the ">25" column of `hugeWhole` and in `special`, for example `(-1)^1234567890123456789012345678901233`, which was `+1`.
