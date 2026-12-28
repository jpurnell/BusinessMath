# Two-word division: what it does now, the candidates, and the bound of the one proposed

Written 2026-12-28, before the measurement in `RESULT.txt` was taken. Readable without the code; the code it describes is
`Sources/BusinessMath/Statistics/SpecialFunctions/doubleWordArithmetic.swift`.

## Notation and standing assumptions

- The working type is IEEE 754 binary64 (`Double`), rounding to nearest, ties to even. `RN(·)` is that rounding. `u = 2^-53`.
  For any real `a` in the normal range, `RN(a) = a (1 + ε)` with `|ε| <= u`.
- A *two-word number* is a pair `(h, l)` of `Double`s standing for `h + l`. It is *normalized* when `h = RN(h + l)`, which
  gives `|l| <= ulp(h) / 2 <= u |h|`.
- `Fast2Sum(a, b)` for `|a| >= |b|` returns `s = RN(a + b)` and `t = a + b - s` exactly (Dekker). `2Sum` does the same with no
  condition (Knuth). `2Prod(a, b)` returns `p = RN(a b)` and `e = a b - p` exactly; the library forms it by Veltkamp's
  splitting and Dekker's product, which is exact when no intermediate overflows or is subnormal.
- **Range assumption (A).** The leading words `xh` and `yh` and the quotient `xh / yh` are, in magnitude, between `2^-900`
  and `2^900`. Then nothing below overflows or is subnormal: Veltkamp's splitting multiplies `yh` and `t1` by `2^27 + 1`
  (below `2^928`); the only products formed are `yh t1`, which is within `1 ± u` of `xh`, and `yl t1`, which is at most `u`
  of it; the partial products of Dekker's product and its error term are multiples of `2^-106` of `|yh t1|`, so at least
  `2^-1006` where they are not zero; and every sum is of numbers at least `u²|xh| >= 2^-1006`. The functions that call the
  divide keep their numbers within `2^±64` of one by carrying the exponent apart (`ScaledWord`, `normalized`) or check `2^±960`
  explicitly (`DoubleDiscrete`), so (A) holds at their calls with wide margin. The empirical check goes out to leading
  exponents of ±890.
- The divisor is not zero, and nothing is a NaN or an infinity.

## 1. The divide as it is

```
divide(x, y):                       x = (xh, xl), y = (yh, yl), both normalized
  q1 = RN(xh / yh)
  r1 = x - y*q1                     y*q1 by the two-word-times-word product; the difference by the accurate two-word sum
  q2 = RN(r1.h / yh)
  r2 = r1 - y*q2                    the same two operations again
  q3 = RN(r2.h / yh)
  return (Fast2Sum(q1, q2)) + q3    a two-word number plus a word
```

Three quotient digits: one first approximation and two corrections, the second of which contributes a digit of size `u²` of the
quotient. It is the "accurate" division of the QD library. Its cost is 3 divisions, 2 two-word-times-word products (22
floating-point operations each with Dekker's product), 2 accurate two-word additions (20 each), a `Fast2Sum` (3) and a
two-word-plus-word (10): **100 operations, 3 of them divisions.**

**Its proved bound: none.** The doc comment says "to about twice the working precision". No derivation exists in the code, the
tests or the documents. The proofs that sit on top of it (below) say "`ε²` each" of the two-word operations without a constant.

**Who relies on it** (every call of `divide(DoubleWord, DoubleWord)`, directly or through `divide(ScaledWord, ScaledWord)` and
`reciprocal`):

| Caller | Use | What it needs of the divide |
|---|---|---|
| `incompleteGammaOverStepTerm` (series) | `term = term · x / (a + n)`, once a term | the sum right to well under `u`; the doc's proof of the one-word tail budgets "`ε²` each" for two-word operations inside a 4% allowance of `S ε / 128` |
| `incompleteGammaOverStepTerm` (Lentz), `gammaContinuedFractionMixed` | one divide a level | the fraction right to `ε^(3/2)`; the mixed form's proof treats two-word levels as exact against a one-word budget of `ε / 256` |
| `continuedFractionBetaWords`, `continuedFractionBetaMixed` | two or three divides a level | as above; the certificate's budget is in units of `ε`, the two-word levels are "exact to `ε²`" |
| `incompleteGammaStepTermScaled`, `incompleteBetaStepTermScaled`, `GammaStepTermShape` | a handful of divides a call, and one per lift step (at most 5, or up to 40 in Stirling's shift) | the term right to "a few units in the last place" of one word |
| `poissonMixtureOfChiSquared`, `poissonMixtureOfBeta`, the non-central t's walks | two to four divides a step, thousands of steps | each term a product of the one before: a relative error `e` a step is `n e` after `n` steps, to stay under `u / 100` |
| `nonCentralTLeftTail` integrand and constants | a few a node | one-word accuracy of each node |
| `binomialProbabilityScaled`, `hypergeometric` (general path), `betaArgumentWords`, `primaryAndComplement`, `affineBetaArguments`, `distributionMyerson` | one to three a call | a two-word argument right to a few `u²` |
| `wholePowerInTwoWords` | `reciprocal` once, for a negative exponent, **decimal only** | not affected: the change below is for binary types |

`DoubleDiscrete` does not call it (it uses the one-word-divisor form and tabulated reciprocals).

## 2. Cost in a representative call

Counted, not timed (the Mac was at a load above 200). One term of the gamma series is a two-word product (24 operations), this
divide (100), an accurate two-word sum (20) and a comparison: 146 operations, **68% of them the divide**, and 3 of its 4
slow operations (divisions). The sampled profile of the benchmark's `gammaP.series` row (shares only) has the divide at 38% of
the samples inclusive, the series loop's own inlined arithmetic at 46%. In the non-central chi-squared row the divide is 46%
inclusive.

## 3. Candidates

**B — two quotient digits (proposed).**

```
divideByTwoDigits(x, y):
  t1 = RN(xh / yh)
  (rh, rl) = y * t1                 two-word times word:  (ch, c1) = 2Prod(yh, t1); c2 = RN(yl t1); c3 = RN(c1 + c2);
                                                          (rh, rl) = Fast2Sum(ch, c3)
  p  = RN(xh - rh)
  d  = RN(xl - rl)
  δ  = RN(p + d)
  t2 = RN(δ / yh)
  return Fast2Sum(t1, t2)
```

30 operations, 2 of them divisions. This is Algorithm 17 (`DWDivDW2`) of Joldes, Muller and Popescu, "Tight and rigorous error
bounds for basic building blocks of double-word arithmetic", ACM TOMS 44(2), 2017, with their Algorithm 8 for the product where
they use Algorithm 7; their theorem for it is `15u² + 56u³`. The bound below is derived here for these exact steps and does not
rest on theirs.

**A — the divisor's second word is zero.** Then `c2 = 0`, the product is exact, and B is the one-word-divisor division the
library already has (their Algorithm 15, proved `3u²`). It is B with fewer operations wasted, not a different algorithm, so it
is not proposed separately; B's bound covers it.

**C — reciprocal by a Newton step (their Algorithm 18), `9.8u²`.** Rejected: it needs a fused multiply-add for its bound, and
the library forms exact products in a binary type by Dekker's product, not by `fma`.

### Derivation of B's bound

Inputs covered: normalized two-word `x` and `y`, `y != 0`, under assumption (A). Take `x != 0` (for `x = 0` every step is an
exact zero).

Write `x = xh (1 + μ)`, `y = yh (1 + ν)` with `|μ|, |ν| <= u`.

**Step 1, the first digit.** `t1 = (xh / yh)(1 + ε1)`, `|ε1| <= u`. Then

`y t1 = yh (1 + ν) (xh / yh)(1 + ε1) = xh (1 + ν)(1 + ε1)`,

and the true remainder is `ρ := x - y t1 = xh [(1 + μ) - (1 + ν)(1 + ε1)] = xh (μ - ν - ε1 - ν ε1)`, so

**(1)** `|ρ| <= (3u + u²) |xh|`.

**Step 2, the product.** Let `P = yh t1`. `2Prod` gives `ch + c1 = P` exactly with `|c1| <= u |ch|` and `|ch| <= (1 + u)|P|`.
`|yl t1| <= u |P|`, so `c2 = yl t1 + e2` with `|e2| <= u · u |P| = u² |P|`. `|c1 + c2| <= u (1 + u)|P| + (u + u²)|P| =
(2u + 2u²)|P|`, so `c3 = c1 + c2 + e3` with `|e3| <= (2u² + 2u³)|P|`. `|c3| < |ch|`, so `Fast2Sum` is exact: `r := rh + rl =
ch + c3 = P + yl t1 + e2 + e3 = y t1 + e2 + e3`. Since `|y t1| >= (1 - u)|P|`,

**(2)** `r = y t1 (1 + ε2)`, `|ε2| <= (3u² + 2u³) / (1 - u) <= 3u² + 6u³`,

and, with `|y t1| <= (1 + u)² |xh|`, `|r - y t1| <= (3u² + 6u³)(1 + u)² |xh| <= (3u² + 13u³)|xh|`.

**Step 3, the remainder.** `|r| <= (1 + u)² (1 + 3u² + 6u³)|xh|` and `|r| >= (1 - u)² (1 - 3u² - 6u³)|xh|`, and `rh = RN(r)`,
so `rh / xh` lies within `1 ± 4u`. In particular `xh / 2 <= rh <= 2 xh` (same sign), so by Sterbenz's lemma

**(3a)** `p = xh - rh` exactly.

`|rl| <= u |rh| <= u (1 + 4u)|xh|` and `|xl| <= u |xh|`, so `|xl - rl| <= (2u + 4u²)|xh|` and

**(3b)** `d = xl - rl + e_d`, `|e_d| <= u (2u + 4u²)|xh| = (2u² + 4u³)|xh|`.

`p + (xl - rl) = x - r = ρ - (r - y t1)`, so `|p + d| <= |ρ| + |r - y t1| + |e_d| <= (3u + u² + 3u² + 13u³ + 2u² + 4u³)|xh| =
(3u + 6u² + 17u³)|xh|`, and

**(3c)** `δ = p + d + e_δ`, `|e_δ| <= (3u² + 6u³ + 17u⁴)|xh|`.

Together `δ = ρ + E` with `E = -(r - y t1) + e_d + e_δ`,

**(3)** `|E| <= (3u² + 13u³ + 2u² + 4u³ + 3u² + 6u³ + 17u⁴)|xh| <= (8u² + 24u³)|xh|`.

**Step 4, the second digit.** `t2 = (δ / yh)(1 + ε5)`, `|ε5| <= u`. The exact quotient is `q = x / y`, and `q - t1 = ρ / y`.
So

`q - (t1 + t2) = ρ / y - (ρ + E)(1 + ε5) / yh = ρ (1/y - 1/yh) - ρ ε5 / yh - E (1 + ε5) / yh`.

- `1/y - 1/yh = -yl / (y yh)`, and `|yl / y| <= u / (1 - u)`, so `|ρ (1/y - 1/yh)| <= (3u + u²)(u / (1 - u)) |xh / yh| <=
  (3u² + 7u³)|xh / yh|`.
- `|ρ ε5 / yh| <= (3u² + u³)|xh / yh|`.
- `|E (1 + ε5) / yh| <= (8u² + 24u³)(1 + u)|xh / yh| <= (8u² + 33u³)|xh / yh|`.

**(4)** `|q - (t1 + t2)| <= (14u² + 41u³)|xh / yh| <= (14u² + 42u³)|xh / yh|`.

`|q| = |xh / yh| (1 + μ) / (1 + ν) >= |xh / yh| (1 - u) / (1 + u) >= (1 - 2u)|xh / yh|`, so the relative error is at most
`(14u² + 42u³) / (1 - 2u) <= 14u² + 71u³`.

**Step 5, the last sum.** From (1) and (3), `|δ| <= (3u + 9u²)|xh|`, so `|t2| <= (3u + 9u²)(1 + u)|xh / yh| <= 4u |t1|`:
`Fast2Sum(t1, t2)` is exact, and its result is normalized.

> **Bound.** For normalized two-word `x`, `y` in binary64 under (A), `divideByTwoDigits(x, y) = (x / y)(1 + η)` with
> **`|η| <= 14u² + 71u³`**, which is under **`14.01 · 2^-106`** (`2^-102.19`).

For a divisor whose second word is zero the same steps give `ε2 = 0` and no `yl` term: `|η| <= (2u² + …) + (2 + 2)u² <= 6u² +
O(u³)` by this crude accounting (the published bound for that case is `3u²`).

What the derivation does **not** cover: any radix but 2 (the bounds `|low| <= u |high|` and Sterbenz's lemma are used in their
binary forms; the library's decimal type therefore keeps the three-digit divide, unchanged); operands or products outside (A);
directed rounding.

### Is it weaker than what it replaces, and do the callers still close?

The three-digit divide has no proved bound, so nothing proved is weakened. Its *measured* error is smaller (see `RESULT.txt`,
taken after this was written), so each caller is checked against `14.01 u²`:

- **One divide feeding a one-word result** (step terms, arguments, the left tail's nodes, the binomial and hypergeometric
  general paths): the result is rounded to one word, an error of up to `u / 2`; `14 u²` is `2^-49` of `u`.
- **The gamma series.** A term is the last times `x / (a + n)`: a product (`7u²` by the published bound for the library's
  two-word product) and this divide, `21.01 u²` a term, so the `n`-th term is off by at most `21.01 n u²` relatively and the
  sum by no more than its largest term's. The series is cut at the type's iteration budget; at `n = 2^20` terms that is
  `2^-81.6`, against the `S ε / 128 = 2^-59 S` the proof of the one-word tail allows the whole tail.
- **Lentz's fractions and the mixed forms.** Each level is `b + a / c` or the like with one to three divides; the fractions
  converge to `ε^(3/2) = 2^-78`, and the forward recurrence's errors do not grow where it is used (that is the premise of the
  existing proofs, which this does not touch). `3 · 14.01 u²` a level over at most `2^20` levels is again `2^-80`.
- **The mixtures' walks.** A step multiplies the term by a ratio formed with up to four divides and as many products: at most
  `85 u²` a step. A walk of `n = 10^6` steps is off by `8.5e7 u² = 2^-79.7`.

Every one stays more than twenty binary orders under one unit in the last place of a `Double`. What can change is the last
bit of a result whose exact value lies within about `2^-90` of a rounding boundary of the one-word answer, for either divide.
