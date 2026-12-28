# Two-word division: what it does now, the candidates, and the bound of the one proposed

Written 2026-12-28, before the measurement in `RESULT.txt` was taken. Readable without the code; the code it describes is
`Sources/BusinessMath/Statistics/SpecialFunctions/doubleWordArithmetic.swift`.

**Revised the same day after an independent review** (verdict: correct, with gaps). The review confirmed every inequality of
steps 1 to 5 and re-derived the bound as `14u² + 69u³ + O(u⁴)`, inside the `14u² + 71u³` claimed. What it found wrong or
missing is repaired below and marked *(review)*: the range assumption said nothing was subnormal, which is false of the second
words; the dispatch admitted binary types the derivation does not cover; "(A) holds at every call" was false at one call; the
step counts were too small; one caller's bound rests on an unproved premise; and the measured maximum was worded as if it were a
supremum. The reviewer's own scripts are in `reviewer/` beside this file; they are the reviewer's, not the author's.

## Notation and standing assumptions

- The working type is IEEE 754 binary64 (`Double`), rounding to nearest, ties to even. `RN(·)` is that rounding. `u = 2^-53`.
  For any real `a` in the normal range, `RN(a) = a (1 + ε)` with `|ε| <= u`.
- A *two-word number* is a pair `(h, l)` of `Double`s standing for `h + l`. It is *normalized* when `h = RN(h + l)`, which
  gives `|l| <= ulp(h) / 2 <= u |h|`.
- `Fast2Sum(a, b)` for `|a| >= |b|` returns `s = RN(a + b)` and `t = a + b - s` exactly (Dekker). `2Sum` does the same with no
  condition (Knuth). `2Prod(a, b)` returns `p = RN(a b)` and `e = a b - p` exactly; the library forms it by Veltkamp's
  splitting and Dekker's product, which is exact when no intermediate overflows or is subnormal.
- **Range assumption (A)** *(review: restated)*. The leading words `xh` and `yh` and the quotient `xh / yh` are each, in
  magnitude, between `2^-900` and `2^900`. Nothing is assumed of the second words beyond normalization: `xl` and `yl` may be
  zero or subnormal.

  What (A) gives. No operation overflows: Veltkamp's splitting multiplies `yh` and `t1` by `2^27 + 1`, both below `2^901`. The
  exact product `2Prod(yh, t1)` is exact: `yh t1` is within `1 ± u` of `xh`, so at least `2^-901`, and every partial product
  of Dekker's product, and its error term `c1`, is a whole multiple of `2^-104 |yh| |t1| / 4 >= 2^-1008`, far above the
  smallest subnormal `2^-1074`, so each is formed without rounding beyond what Dekker's analysis already accounts for.

  What (A) does **not** give, and the first version of this text wrongly said it did: that no intermediate is subnormal. Five
  results are rounded: `c2 = RN(yl t1)`, `c3 = RN(c1 + c2)`, `d = RN(xl - rl)`, `δ = RN(p + d)` and `t2 = RN(δ / yh)`. With a
  subnormal or zero `yl` or `xl`, or by cancellation, any of them can be subnormal or zero, where the model `RN(a) = a (1 + ε)`
  fails. The model that always holds is `RN(a) = a (1 + ε) + η` with `|ε| <= u` and `|η| <= 2^-1075` (half the smallest
  subnormal), `η = 0` wherever `|a| >= 2^-1022`. (For the three sums `η` is in fact zero always: a sum of two `Double`s that
  is below `2^-1022` is exact. The bound below does not use that.) The derivation carries the `ε` terms as before; the five
  `η` terms are accounted for once, in "Subnormal intermediates" after step 5.
- The divisor is not zero, and nothing is a NaN or an infinity. (What the function returns otherwise is tabulated under
  "Outside the domain".)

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
| `incompleteGammaOverStepTerm` (Lentz), `gammaContinuedFractionMixed` | one divide a level | the fraction right to `ε^(3/2)`; the mixed form's proof treats two-word levels as exact against a one-word budget of `ε / 256`. For Lentz, see the unproved premise below |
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

**Subnormal intermediates** *(review)*. Give each of the five roundings an extra absolute error of at most `η0 = 2^-1075`.
Four of them (`c2`, `c3`, `d`, `δ`) are inside `δ`: they add at most `4 η0` to `|E|` in (3), and so at most `4 η0 (1 + u) /
|yh|` to (4). The fifth is `t2`'s own, at most `η0`, added to (4) directly. Relative to `|q| >= (1 - 2u)|xh / yh|`:

- `4 η0 (1 + u) / (|yh| |q|) <= 4 η0 (1 + 4u) / |xh| <= 4.01 · 2^-1075 · 2^900 < 2^-172.9`, using `|xh| >= 2^-900`;
- `η0 / |q| <= 2^-1075 · 2^900 (1 + 3u) < 2^-174.9`, using `|xh / yh| >= 2^-900`.

Together under `2^-172`. The steps above give `14u² + 69u³ + O(u⁴)` when the constants are carried exactly (the review's
figure; the `71` here already had slack), and `2u³ = 2^-158`, so `2^-172` is inside the slack and the bound stands as stated.
Steps 3a and 5 are unaffected: Sterbenz's lemma and `Fast2Sum` hold for subnormal operands, and `|t2| <= 4u |t1| + η0`
is still below `|t1| >= 2^-901`.

> **Bound.** For normalized two-word `x`, `y` in IEEE binary64 arithmetic rounding to nearest, under (A),
> `divideByTwoDigits(x, y) = (x / y)(1 + η)` with **`|η| <= 14u² + 71u³`**, which is under **`14.01 · 2^-106`**
> (`2^-102.19`).

For a divisor whose second word is zero the same steps give `ε2 = 0` and no `yl` term: `|η| <= (2u² + …) + (2 + 2)u² <= 6u² +
O(u³)` by this crude accounting (the published bound for that case is `3u²`).

What the derivation does **not** cover: any format but binary64; operands outside (A); directed rounding.

*(review: scope.)* The first implementation took this path for any type of radix 2, which admits `Float` and an 80-bit
extended type. The steps would go through for any binary format with its own `u` and its own range in place of (A), but that
is not derived here, so the dispatch is restricted instead: `DoubleWordArithmetic.hasBinary64Format` is `radix == 2`,
`ulpOfOne.exponent == -52`, `greatestFiniteMagnitude.exponent == 1023` and `leastNormalMagnitude.exponent == -1022`. That is
the format, not the name `Double`: a type that forwards every operation to `Double` (the tests' `NotBinary`, a counting
wrapper) has binary64 arithmetic and takes the path; `Float`, `Float80` and the decimal type keep three quotient digits.
`decimal-sweep double-bits` (2,986 `Double` results, release) is byte-identical across that change.

### Outside the domain *(review)*

The function gives no signal when its hypotheses fail. What it returns (each line is an assertion of
`TwoWordDivideDumpTests.outsideTheDomain`, except the error figure, which is the reviewer's):

| Input | Returns |
|---|---|
| `y = 0`, `x != 0`; `0 / 0` | `nan` |
| `x = 0`, `y` in range | `(0, 0)`, exact |
| `|xh / yh| >= 2^997` or so, quotient finite | `(nan, nan)`: the splitting of `t1` overflows |
| `|xh / yh|` between `2^900` and `2^996` | not covered by the derivation; `(1.5 · 2^990) / 1` is exact |
| `|xh| < 2^-900`, e.g. `(2^-1000, 0) / (3, 0)` | finite, leading word correctly rounded, second word wrong: `4.3e9 u²` off |
| `yh` subnormal | `nan` (the first digit overflows) |
| a NaN or an infinity among the operands | `nan` in one or both words |

Who keeps the operands inside (file and line at commit `758896e5` and after; `SpecialFunctions/` is
`Sources/BusinessMath/Statistics/SpecialFunctions/`):

- **Scaled arithmetic.** `divide(ScaledWord, ScaledWord)` (`doubleWordArithmetic.swift:489`) divides the two words and carries
  the exponents apart; every scaled result passes through `normalized` (`:427`), which brings the leading word within `2^±64`
  of one. All the step terms, the mixtures' walks and `binomialProbabilityScaled` divide scaled numbers.
- **`canSplitWithReciprocal`** (`doubleWordArithmetic.swift:322`) admits a positive finite value only below
  `greatestFiniteMagnitude / (4 · splitter)`, about `2^995`, with its reciprocal below the same. The incomplete gamma's
  two-word expansions require it of `x` (through `recurrenceFactor`, `:332`) and of `a`
  (`regularizedLowerIncompleteGamma.swift:480`), and take the one-word expansion otherwise.
- **Lentz's resets.** `regularizedLowerIncompleteGamma.swift:542` and `:544`, and
  `regularizedIncompleteBetaTwoWord.swift:159` to `:195`, replace a `c` or `d` below `ε²` in magnitude by `ε²`, so no divisor
  is zero or tiny.
- **`DoubleDiscrete`** checks `2^-960` to `2^960` after each product (`discreteProbabilitiesInDouble.swift:121`, `:178`) and
  does not call this divide.

**One call is outside (A), and is harmless.** `canSplitWithReciprocal` lets `x` be as small as about `2^-995`, so the first
term of the gamma series, `term = 1 · x / (a + 1)` (`regularizedLowerIncompleteGamma.swift:502`), can divide a numerator of
`2^-990` by a divisor near one: below `2^-900`, where the second word of the quotient is not to be trusted. The term's leading
word is still the correctly rounded quotient (`t1`), and the next line returns: `term.high < sum.high · ε^(3/2)` with `sum =
1 + term` (`:504`). The sum is `1` plus a number below `2^-900`; whatever the term's second word is, it is under `2^-900` of
the sum, and the function's result is the sum times the step term, rounded to one word. The three-digit divide had the same
hole (its error there was never bounded either), so this is not a regression. For any `x >= 2^-900` and `a` in range the
numerator and the quotient are inside (A) at the first term, and at every later term the term is at least `ε^(3/2)` of a sum
that is at least one.

### Is it weaker than what it replaces, and do the callers still close?

The three-digit divide has no proved bound, so nothing proved is weakened. Its *measured* error is smaller (see `RESULT.txt`,
taken after this was written), so each caller is checked against `14.01 u²`:

- **One divide feeding a one-word result** (step terms, arguments, the left tail's nodes, the binomial and hypergeometric
  general paths): the result is rounded to one word, an error of up to `u / 2`; `14 u²` is `2^-49` of `u`.
- **The gamma series** *(review: real budget)*. A term is the last times `x / (a + n)`: a product (`7u²` by the published
  bound for the library's two-word product) and this divide, `21.01 u²` a term, so the `n`-th term is off by at most
  `21.01 n u²` relatively and the sum by no more than its largest term's. The loop is cut at
  `incompleteFunctionIterationBudget`, which is clamped to `10^7` terms (`iterationBudget.swift:54`): at most
  `2.1e8 u² = 2^-78.3`, against the `S ε / 128 = 2^-59 S` that the proof of the one-word tail allows the whole tail. (The
  first version of this text used `2^20` terms.)
- **Lentz's fractions and the mixed forms** *(review: conditional)*. Each level is `b + a / c` or the like with one to three
  divides; the fractions converge to `ε^(3/2) = 2^-78`. Counting `3 · 14.01 u²` a level over at most `10^7` levels gives
  `4.2e8 u² = 2^-77.3`, **but only if an error made at one level is not amplified by the levels after it**, so that errors
  add. That premise is the existing code's, it predates this change, and **it is not proved** here or anywhere in the
  repository for the two-word Lentz recurrences (`regularizedLowerIncompleteGamma.swift:534` to `:545`,
  `continuedFractionBetaWords`). So for these callers the statement is conditional: *if* the recurrences do not amplify, the
  two-digit divide costs them at most `2^-77.3`. The three-digit divide's contribution had exactly the same dependence, with
  a constant that was never bounded at all; the change replaces an unbounded constant by `14.01`, and leaves the premise
  where it was. (The two mixed evaluations, `gammaContinuedFractionMixed` and `continuedFractionBetaMixed`, carry their own
  proved error bounds for their one-word levels and treat the two-word levels as exact against budgets of `ε / 256` and the
  like; `14.01 u²` a level is `2^-49` of such a budget. Whether those proofs' treatment of the two-word levels as exact is itself
  airtight is a question about them, not about this divide, and is not re-examined here.)
- **The mixtures' walks** *(review: real budget)*. A step multiplies the term by a ratio formed with up to four divides and as
  many products: at most `4 (14.01 + 7) u² = 84.04 u²` a step, say `85 u²`. The walks allow up to `2 · 10^7` steps below the
  mode (`belowLimit = max(2 · budget, min(top + 1, 10^7))`, `nonCentralChiSquaredCDF.swift:222`, `nonCentralFCDF.swift:238`,
  `nonCentralTCDF.swift:338`) and the budget's `10^7` above it: `3 · 10^7` steps, `2.55e9 u² = 2^-74.7`. (The first version
  used `10^6`.) Each term is the product of the ratios before it, so here the errors do add, to first order, with no premise.

Every one stays more than fifteen binary orders under `2^-59` (the tightest budget any of these callers states), the Lentz
callers conditionally as said. What can change is the last bit of a result whose exact value lies within about `2^-75` of a
rounding boundary of the one-word answer, for either divide.

## Measured, as a check and not as a bound *(review: wording)*

`RESULT.txt` has the largest errors **observed**: over the drawn pairs, and at one pair found by the reviewer's hill-climb
(`reviewer/climb.py`), which is larger than any drawn pair's: `7.72 u²` at `x = (0x1.2a839dea4a967p+0, 0x1.ef480e5e29bb4p-55)`,
`y = (0x1.0674d9bc6a03ep+0, -0x1.d6af85eabc743p-54)`. That pair is now a case of the generator (category `found`) and of a
unit test. None of these figures is a supremum; the only statement about every input is the derived bound.
