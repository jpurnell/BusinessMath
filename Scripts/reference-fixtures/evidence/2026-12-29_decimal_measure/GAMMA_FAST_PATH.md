# The Float192 fast path of gamma: derivation (2026-12-29, step 3)

This is the derivation behind `DecimalFastPath.gammaEstimate` (`Sources/BusinessMathDecimal/DecimalFastPath.swift`),
which `DecimalMath.gamma` consults (`DecimalMath+Special.swift`). It is written for review.

**What is claimed.** It is the same claim as for the trigonometric path (TRIG_FAST_PATH.md, opening section): a
result is returned only where a proved bound fixes its rounding, and otherwise the `Wide` path answers as before.
The required gates are the same as in TRIG_FAST_PATH.md §7: the error-to-bound ratio against mpmath, below 1 (and
below 0.5), the bound fixture in the suite, and bit identity with the tree before.

## 1. Where the fast path is tried, and where it is not

`DecimalMath.gamma(x)` is unchanged in every branch but one:

- NaN, infinities and zeros are answered first.
- A negative argument takes the reflection formula, as before. **It has no fast path.**
- If `x ≥ 2200` (`!wide.isBelow(2200)`), the result is infinity, as before.
- A whole number below 200 (`isWhole(x), wide.isBelow(200)`) is the exact factorial, as before. It has no fast path,
  because the factorial's `Wide` value is an exact short number and its encoding would differ (TRIG_FAST_PATH.md
  §5a).
- **Everything else**, the branch `gammaPositive` answers, first consults `DecimalFastPath.value(.gamma, x)`.

`gammaEstimate` re-checks that branch with the same predicates (`DecimalMath.gammaTakesShiftedPath`: the same `Wide`
and the same `isBelow`), so it is never used anywhere else, whoever calls it. It returns `nil`, and `Wide` answers,
in any of these cases:

- `ZivRounding.float(x)` fails: a decimal exponent outside ±150.
- `Float192Math.logGamma` returns `nil`: `x̂` outside `[2^-400, 2^96)` (`Float192Functions.swift:189-213`), or its
  internal series and logarithm decline.
- `logGamma` returns any bound other than the two it is documented to return: absolute `2^-178` below 48, and
  relative `2^-186` from 48. **This is a code check: an unexpected bound makes the fast path decline.**
- The decimal shift `p` exceeds 6,200 in magnitude, which happens only where `Γ` overflows anyway.
- The reduced argument `R̂` fails `|R̂| < 2`, or `Float192Math.exponential` returns `nil`.
- `ZivRounding` does not decide.

## 2. Method

1. `x̂ = float(x)` (`2u`). `(L̂, β_L) = Float192Math.logGamma(x̂)`. Its bound includes the error of `x̂`
   (`Float192Functions.swift:189-212`: "for a positive `x̂` within `2u` (relative) of the argument `x`").
2. `p = round(L̂·0.4342944819032518)` in `Double`. Any whole number serves: step 3 checks `|R̂| < 2`.
3. `R̂ = L̂ − signedMultiple(ln 10, p)`. This is ``Float192Math.signedMultiple``: the table's `ln 10`, within `u/2`,
   times `|p|` (rounded) and negated if `p < 0`.
4. `v = Float192Math.exponential(R̂)`: relative error at most `(164 + 1.04|k|)u` for the given argument, with
   `|k| ≤ 1.45|R̂| + 1` (`Float192Functions.swift:51-76`). `|R̂| < 2` gives `|k| ≤ 3`, so at most `167.2u`.
5. The estimate is `v` with `decimalShift = p`, so the claimed value is `v·10^p`. The power of ten is exact, because
   `ZivRounding.decide` adds `p` to the decimal exponent (`ZivRounding.swift:143-217`).

## 3. Error

Write `L = log Γ(x)` (exact, at the true `x`), `R* = L − p·ln 10`, so `Γ(x) = e^(R*)·10^p`.

- `|L̂ − L| ≤ Δ_L`, where `Δ_L = 2^-178` below 48, and `Δ_L ≤ 2^-186·|L|` from 48. Bound.relative is relative to the
  exact value (`ZivRounding.swift:60-72`).
- `|signedMultiple − p·ln 10| ≤ (u/2 + u + u²/2)·|p|·ln 10 ≤ 1.5001u·|p|·ln 10`, and `|p|·ln 10 ≤ |L̂| + 2 ≤ |L| + 2.01`.
- The subtraction rounds by `u·|R̂|/(1 − u) < 2.0001u`.

So:

    D := |R̂ − R*| ≤ Δ_L + 1.5001u·(|L| + 2.01) + 2.0001u.

The value is `v = e^(R̂)·(1 + η)` with `|η| ≤ 167.2u`, so `v·10^p / Γ(x) = e^(R̂ − R*)·(1 + η)`. Its relative error is

    ≤ e^D·(1 + 167.2u) − 1 ≤ D + D² + 167.2u + 167.2u·D·e^D,

where the last two terms of second order are below `10^-50` here.

**Below 48** (`Δ_L = 2^-178 = 8192u`). `x̂ ≥ 2^-400`, so `|L| ≤ 400·ln 2 + 0.6 < 278` (`log Γ(x) < −ln x` near zero, and
`log Γ(48) = ln 47! < 137`):

    D ≤ 8192u + 1.5001u·280.01 + 2.0001u ≤ 8614.1u,    total ≤ 8614.1u + 167.2u + (tiny) < 8782u < 16384u = 2^-177.

Declared: `.relative(bits: 177)`.

**From 48** (`Δ_L ≤ 2^-186·|L|`). The branch admits only `wide.isBelow(2200)`, a comparison of `Wide.approximation` (a
`Double`) with 2200. So `x < 2200·(1 + 2^-50)`, and `|L| ≤ log Γ(2200·(1 + 2^-50)) < 14,734`: mpmath gives
14,728.7387 for `log Γ(2200)`.

    Δ_L ≤ 14,734/32·u = 460.5u,   D ≤ 460.5u + 1.5001u·14,736.01 + 2.0001u ≤ 22,568u,
    total ≤ 22,568u + 167.2u < 22,736u < 32,768u = 2^-176.

Declared: `.relative(bits: 176)`.

**Both bounds are well inside what Ziv's test needs.** `γ ≥ 176` gives an undecided share near the minimum,
`3/2^64` (ESTIMATE). The test rejects arguments near 1 and 2 only when `Γ` itself is near a rounding boundary.
`logGamma` alone always declines there, because its result is tiny against an absolute bound. Its exponential does
not: an absolute `2^-178` in `L` is a relative `2^-178` in `Γ`.

## 4. Ties, exact values and encoding

- **Ties.** `ZivRounding.decide` never accepts an exact tie, so no assumption about `Γ` is needed. (The
  transcendence of `Γ` at a general rational is not known.)
- **An exactly representable value.** Γ at a non-whole `x`, or at a whole number of 200 or more (whose `(x−1)!`
  has over 300 significant digits and a nonzero last digit, so it can be neither representable nor a tie), would be
  accepted with its 34-digit coefficient. `Wide`'s 100-digit approximation rounds to the same 34-digit coefficient:
  the `Wide` value has at least 34 digits, so `decimal128()` returns a 34-digit coefficient.
- **Encoding.** On this branch the `Wide` result is always `value.decimal128()` of a value computed through
  `Wide.exp` and products, never an exact short number. So a decided result has the same encoding as the reference's.
  The exact short numbers are the factorials below 200, which never reach the fast path.
- **Overflow.** Near `x ≈ 2124.55`, where `Γ` passes the largest Decimal128, `decide` refuses an exponent above the
  highest (`ZivRounding.swift:212`). Then `Wide` returns its infinity or its largest value as before.

## 5. Checks (each a gate; results in section 6)

1. Bit identity against the previous tree (`d2b8a6b1`'s successor without gamma, tree s4), on fresh arguments: the
   DecimalDiff classes `moderate`, `all`, `short` and `tiny` for `gamma`, and a gamma-specific constructed list
   (`inputs/gamma_hard_arguments.txt`). The list covers whole numbers from 1 to 2200, half-integers, values beside
   1, 2 and 48 at ±1 to ±2 ulp, powers of ten and the overflow edge.
2. The error-to-bound ratio against mpmath (`check_fast_path.py --only gamma`). It must be below 1, and below 0.5.
3. The gamma rows of the two fixtures, the touched suites, and the full suite at the end of step 4 (not run for this
   step, as instructed).
