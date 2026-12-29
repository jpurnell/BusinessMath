# The incomplete gamma series in one word from the start: why it cannot be done under a proved bound, and what is left

2026-12-28. Standalone; the code referred to is `Sources/BusinessMath/Statistics/SpecialFunctions/regularizedLowerIncompleteGamma.swift`
at commit `80fd3bcc`. **Conclusion first: the idea (mine, in the previous report) does not survive its own derivation. Nothing
in the library was changed for it.** What follows is the derivation that kills it, the measurement that agrees, where the
time actually goes, and what could still be done.

`u = 2^-53`; a *unit* is a unit in the last place of the result. IEEE binary64, round to nearest.

## 1. What is there now

`incompleteGammaParts` forms `P(a, x) = t · R`, where `t = x^a e^-x / Γ(a + 1)` is the step term (two words; from tabulated
constants at whole and half-integer shapes up to 1,024, proved to `2^-67.8`) and `R = 1 + x/(a+1) + x²/((a+1)(a+2)) + …` is
the series, for `x < a + 1`. The series is already **mixed** (`oneWordTail: true`):

- terms are carried in two words until `336 r t_m <= S_m (1 - r)²`, with `r = x / (a + m + 1)` the next ratio;
- from there each term is one word, `τ_k = fl(fl(τ_(k-1) x) / fl(a + k))`, added into the two-word sum.

Its proved bound (the function's doc comment): the one-word tail changes the sum by at most `S ε / 128 = 2^-59 S`. With the
two-word head (`21 u²` a term), the step term and the final product, the value before rounding is within about `2^-58.9` of
exact, so **the result is within `0.5 + 2^-5.9 = 0.517` units of exact**. Where the caller takes `1 - P` and that is below
`P / 8`, the series is summed again entirely in two words.

## 2. What the callers promise

Nothing in the library promises correct rounding. What is held, and where:

- `CentralIncompleteTests`: `P` and `Q` within `2.3e-16` relatively of mpmath on 1,155 cases, about one unit (measured: every
  case is the reference rounded to a `Double`).
- `HoistedConstantBitIdentityTests` and `DoubleSamplingPinTests`: recorded bit patterns (13,800 values and 35 rows), each
  checked once against mpmath to four units (`check_rerecorded_values.py`); measured worst for the gamma, `0.50` units.
- `decimal-sweep double-bits`: 2,986 recorded results that every change since has had to reproduce byte for byte.

So the working standard is *one unit proved-or-measured, and no recorded bit may move*. A replacement has to give the same
`Double` as today's path on everything recorded, and should give the same `Double` everywhere unless it is provably nearer.

## 3. One word from the first term: the bound, and why no acceptance test can pass

Take the cheapest possible form: the step term as it is (two words), the whole series in one word.

**Per operation.** `τ_n = fl(fl(τ_(n-1) x) / (a + n))`: two roundings a term when `a + n` is exact (a whole or half-integer
shape) and three otherwise; `τ_n = t_n (1 + θ_n)`, `|θ_n| <= (1 + u)^(2n) - 1 =: γ(2n)`. The running sum `s_n = fl(s_(n-1) +
τ_n)` adds one rounding a term, each at most `u s_n <= u S`. For `N` terms,

`|Ŝ - S| <= γ(2N) Σ t_n + (N - 1) u S (1 + γ) <= (3N - 1) u S (1 + O(N u))`,

and the first rounding alone, `fl(1 + τ_1)`, is already up to `u S`.

**Series length.** Terms are summed until `t_n < 2^-78 S`. On the benchmark's rows `N` is 18 to 31; at a shape of 40, 63 to
80; at 300, 170 to 190 (counted, section 5).

**Enclosure.** So a rigorous a priori enclosure of the one-word value `v` has half-width `(3N - 1) u |v|`. A unit is between
`u |v|` and `2u |v|`, so that is **between 26 and 92 units for `N` from 18 to 31**.
A running (a posteriori) bound, which adds the actual `u |s_n|` at each step instead of a worst case, is no better than
`(N - 1) u |v|`: every addition into a sum of size `S` contributes its half unit whatever the terms are.

**Acceptance test (Ziv).** Accept the cheap value iff every number in its enclosure rounds to the same `Double`. Rounding
boundaries (midpoints between adjacent `Double`s) are one unit apart, so *any interval wider than one unit contains one*, and
the test fails. An enclosure of half-width `h` units passes with probability `max(0, 1 - 2h)` for a value placed at random
within its unit. With `h >= 26`, **the test never passes: fallback rate 100%**, and the one-word evaluation is pure overhead.
This does not depend on the shape, the argument or how cleverly the bound is tracked; it needs only that at least two
roundings of full weight sit between the inputs and the result, and the series has `3N`.

**Measured** (`OneWordSeriesMeasurementTests`, 48,008 points: 120 whole and half-integer shapes from 0.5 to 60, 400 arguments
each below `a + 1`, and the eight series arguments of the benchmark rows): the one-word series with the two-word step term is
on average 1.39 units and at worst 12 units from the all-two-word value, and equal to it or its neighbour at 30,250 points
(63%). So even without any proof it would move the last bit of 37% of results by two or more units. The a priori bound is
pessimistic by a factor of five to ten, as such bounds are; the conclusion does not need it to be tight.

For comparison, `main`'s 78 ns `Gamma.cdf` is this one-word series *and* a one-word prefactor from logarithms; that
combination is what measured up to 1,071 units from exact before any of this work.

## 4. Ziv on the mixed evaluation: possible, proved, and slower

The mixed evaluation is the only cheap stage whose enclosure is narrower than a unit. Used as the first stage of a Ziv test:

- First stage: today's path, value `v1` as two words, proved `|v1 - exact| <= 2^-58.9 |exact|` (section 1).
- Second stage: all two words, value `v2`, proved `|v2 - exact| <= 2^-67 |exact|` at tabulated shapes.
- Test: accept `RN(v1)` iff the interval `v1 (1 ± (2^-58.9 + 2^-67))` rounds to one `Double`. Then `v2` is inside that
  interval, so `RN(v1) = RN(v2)`: **the result is bit-identical to the all-two-word path by construction.** Otherwise compute
  `v2`.

Expected fallback: the interval is `2 · 2^-58.9 / 2^-53` to twice that of a unit wide, **1.7% to 3.4%**. Measured on the
48,008 points: **1,188 fallbacks, 2.5%; none on the eight benchmark arguments.**

This is not a speed-up. It is today's cost plus 2.5% of an all-two-word evaluation. What it would buy is a guarantee today's
path does not have: measured on the same points, **the mixed value and the all-two-word value round to different `Double`s at
18 of 48,008 points (0.04%)**. Both are within their bounds (0.517 and 0.5002 units). I have not implemented it: it would change such results (towards the
more accurate value), I have not checked whether any recorded value is among them, and the task was speed. It is the owner's call whether that guarantee is wanted.

Making the first stage cheaper by switching to one word sooner does not help. The tail's error is proportional to the term
at the switch; switching one term earlier multiplies it by `1 / r`, two to four on these rows. One term earlier saves about
80 operations of roughly 1,000 and takes the fallback from 2.5% to between 5% and 10% of an evaluation that costs half again
as much: a loss.

## 5. Where the time is (counted, not timed; the Mac was at a load above 200)

Operations of the `Double` path, by reading the code: a two-word product is 24 floating-point operations (Dekker's exact
product is 17 of them), a two-word number times or over a word 22 and 25, the two-digit divide 30, a two-word sum 20, a
two-word plus a word 10.

Series terms (`m` in two words at about 80 operations each: product, divide, sum, the switch test; the rest in one word at
about 14 each: product, quotient, two-word-plus-word, comparison):

| shape, argument | two-word terms | one-word terms | series operations |
|---|---|---|---|
| 2.5, 0.5 | 2 | 16 | 384 |
| 2.5, 1.667 (the `Gamma(2.5; 1.5)` row at 2.5) | 4 | 22 | 628 |
| 2.5, 2.833 | 7 | 24 | 896 |
| 2 (chi-squared, 4 df), 0.25 / 1.125 / 2.375 | 2 / 4 / 6 | 14 / 19 / 24 | 356 / 586 / 816 |
| 7.5 (chi-squared, 15 df), 3.25 / 6.125 | 5 / 8 | 24 / 31 | 736 / 1,074 |
| 40, 30 / 40 | 13 / 22 | 50 / 58 | 1,740 / 2,572 |
| 300.5, 280 / 300 | 46 / 62 | 122 / 129 | 5,388 / 6,766 |

So **the series is already three-quarters one-word terms**, and they are a third to a half of its operations.

A whole `P(2.5, 1.667)`, about 1,000 operations: the series 628; the step term about 270 (a quotient, a square and a square
root in two words, an exponential from a table and a short polynomial, four two-word products); the rest about 110 (the
reciprocal of `x` that `recurrenceFactor` forms and the series does not use, 32; the final product, the complement and two
roundings). `main`'s version of the same call is about 200 (26 terms of 4 operations and three library calls). **The factor
of five by count, eight to sixteen by the clock on Linux, is the price of the two-word head and the tabulated step term, that
is, of the last three decimal digits.** There is no part of it that is waste on the scale of the gap.

`Poisson.pmf` (2.65 times `main` on Linux, and did not move): it calls neither the divide nor anything specialized this
week. Its `Double` path is `DoubleDiscrete.poisson`, about 290 operations at the row's counts (2 to 30): one two-word-over-word
quotient (25), a whole power by squaring (4 to 9 two-word products, 96 to 216), the exponential (about 55 with its product),
two more products (48), the table and the final scaling. Eight to thirteen Dekker products, 136 to 221 of the operations.
`main`'s is seven operations and three library calls. On Apple silicon the same code is 0.68 times `main`; on Starscream it
is 2.65 times, which says the difference is how the two machines run Dekker's 17-operation product against a `lgamma` call,
not anything in the algorithm.

## 6. What could still be done, in order of what it would buy

1. **The exact product by a fused multiply-add** in binary64 (`x.addingProduct`, as the library already does in decimal).
   `2Prod` returns the same two words either way wherever neither overflows nor underflows, so every result would be
   bit-identical by construction and the proofs untouched. It takes Dekker's 17 operations to 2: about 310 of the 1,000
   above become 40, `Poisson.pmf` goes from about 290 to about 150, and the two-word head of every series, every walk and
   every continued fraction drops by a third to a half. It is the one lever that applies to every row. Its cost is a policy
   question, not a numerical one: where the target has no FMA instruction (x86-64 without `-mfma`, as SwiftPM builds by
   default) the call goes to the C library's `fma`, which is correct by IEEE 754 but is a library call deciding bits, and
   slow if it is the software one. The owner ruled on that for another package; I have not assumed the ruling extends here.
2. **Not forming the reciprocal of `x`** where the series is taken (`recurrenceFactor` forms it eagerly; the series never
   reads it): 32 operations and two divisions a call, about 3%, bit-identical by construction.
3. **The Ziv guard of section 4**, for the guarantee and not for speed.

I would not pursue a cheaper series beyond that. Sections 3 and 4 are the reason.

## What I did not do

- No library change; `decimal-sweep double-bits` is therefore unchanged (sha256 `6c7c7361…`), and was not rerun.
- No timing. The operation counts are by reading the code, not from a counter in the `Double` path (the harness's counting
  type takes the general path, not this one).
- The incomplete beta: it has no series. It is Lentz's continued fraction with one-word inner levels under its own proved
  bound (`continuedFractionBetaMixed`), which is the same kind of mixed evaluation as section 1, and the argument of section 3
  applies to an all-one-word fraction unchanged (each level is three roundings of full weight). I did not count its
  operations.
- The continued-fraction half of the gamma (`x >= a + 1`), likewise not counted.
