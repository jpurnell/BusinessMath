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
- `Float192Math.logGamma` returns `nil`: `x̂` outside `[2^-401, 2^96)` (`Float192Functions.swift:189-213`; the guard `x.exponent >= -400` admits `x̂ ≥ 2^-401`, which its doc comment gives as `2^-400`, corrected 2026-12-29), or its
  internal series and logarithm decline.
- `logGamma` returns any bound other than the two it is documented to return: absolute `2^-178` below 48, and
  relative `2^-186` from 48 (`2^-186 = 32u` relative to `|L|`). **This is a code check: an unexpected bound makes the fast path decline.**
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

**Below 48** (`Δ_L = 2^-178 = 8192u`). `x̂ ≥ 2^-401`, so `|L| ≤ 401·ln 2 + 0.6 < 279` (`log Γ(x) < −ln x` near zero, and
`log Γ(48) = ln 47! < 137`):

    D ≤ 8192u + 1.5001u·281.01 + 2.0001u ≤ 8615.6u,    total ≤ 8615.6u + 167.2u + (tiny) < 8783u < 16384u = 2^-177.

Declared: `.relative(bits: 177)`.

**From 48** (`Δ_L ≤ 2^-186·|L| = 32u·|L|`).

*First argument, which uses only the code's own guard.* `gammaEstimate` returns `nil` unless `|p| ≤ 6200`. `p` is
the nearest whole number to `L̂·0.4342944819032518`, computed in `Double`. That product is within a few units of
`2^-52` of `L̂/ln 10`, and `|L̂/ln 10| < 6200.5·(1 + 2^-50)`. So `|L̂| < 6200.51·ln 10 < 14,277.2`, and
`|L| ≤ |L̂|·(1 + 2^-185) < 14,277.2`:

    Δ_L ≤ 32u·14,277.2 = 456,870.4u,   D ≤ 456,870.4u + 1.5001u·14,279.21 + 2.0001u ≤ 478,293u,
    total ≤ 478,293u + 167.2u + (tiny) < 478,461u < 524,288u = 2^19·u = 2^-172      (0.913 of the bound).

*Second argument, through the branch predicate.* The branch admits only `wide.isBelow(2200)`, a comparison of
`Wide.approximation` (a `Double`) with 2200. So `x < 2200·(1 + 2^-50)`, and `|L| ≤ log Γ(2200·(1 + 2^-50)) < 14,734`;
mpmath gives 14,728.7387 for `log Γ(2200)`. Then:

    Δ_L ≤ 32u·14,734 = 471,488u,   D ≤ 471,488u + 1.5001u·14,736.01 + 2.0001u ≤ 493,597u,
    total < 493,765u < 2^-172      (0.942 of the bound).

The first argument does not depend on the `Double` inside `isBelow`, and it is the one the bound rests on.

**The margin is thin,** 6 to 9% (0.913 to 0.942 of the declared bound), and **`2^-172` is the tightest power of two
that holds.** `2^-173 = 262,144u` is below either total, and `Bound.relative` takes only whole powers of two. The
observed errors are far below the declared bound: the largest ratio measured is 0.088 (section 6). That is no excuse
for spending the margin. Any change to `logGamma`'s bound, to the guard on `p`, or to the reduction must re-derive
this paragraph.

**Correction, recorded and not erased.** The first version of this section had `Δ_L ≤ 14,734/32·u = 460.5u`. That
reads `2^-186` as `u/32` when it is `32u`, so it declared `2^-176`, an unproved bound. Bit identity passed with it on
2.45M arguments, and the decided results were all correct. **The required ratio gate caught it:** `check_fast_path.py
--only gamma` reported `BOUND FALSE`, with a largest error of 1.40 times the declared bound, at
`x = 2124.6267…` (`raw/checkfp-s5-gamma-bound176-FALSE.txt`). The observed error, about 45,900u, is inside the
corrected bound. This is the failure the review predicted: an over-tight bound that a sample of results does not
expose.

Declared: `.relative(bits: 172)`.

**Both bounds are well inside what Ziv's test needs.** `γ ≥ 172` gives an undecided share near the minimum,
`3/2^64` (ESTIMATE). The test rejects arguments near 1 and 2 only when `Γ` itself is near a rounding boundary.
`logGamma` alone always declines there, because its result is tiny against an absolute bound. Its exponential does
not: an absolute `2^-178` in `L` is a relative `2^-178` in `Γ`.

## 4. Ties, exact values and encoding

- **Ties.** `ZivRounding.decide` never accepts an exact tie, so no assumption about `Γ` is needed. (The transcendence of
  `Γ` at a general rational is not known.)
- **Exactly representable values.** An exactly representable value is accepted, and its encoding is settled by the
  rule below.
- **Overflow.** Near `x ≈ 2124.55`, where `Γ` passes the largest Decimal128, `decide` refuses any exponent above the
  highest (`ZivRounding.swift:212`). `Wide` then returns infinity, or its largest value, as before.

**Encoding: the rule, and why it is complete.** A decided result always has a 34-digit coefficient `c` in
`[10^33, 10^34)`. A Decimal128 value in the normal range whose 34-digit coefficient ends in a nonzero digit has **only
one encoding**. Every other member of its cohort would need the coefficient `c/10^j` (not a whole number) or
`c·10^j` (more than 34 digits). So wherever `c mod 10 ≠ 0`, the reference's result, when it is the same value, is
the same bits. This holds whatever `Wide` computed.

Where `c mod 10 = 0`, a reference value with fewer than 34 digits would round to the shorter member of the cohort,
the encoding difference seen in TRIG_FAST_PATH.md §5a. Reading `Wide` closely suggests that this needs a coincidence
of 100-digit numbers on this branch: `Wide.exp` returning an exact power of ten, and the product of the shift having
a terminating reciprocal. **That reading is not used.** `DecimalFastPath.value` declines every gamma result with
`c mod 10 = 0`, and the reference answers it. The rule is complete by the uniqueness above and depends on nothing in
`Wide`. Its cost is the share of results whose last digit is 0, about one in ten (measured in section 6). A narrower
rule could recover that share, but it would rest on the `Wide` reading and would need its own review, so it is
recorded as a proposal, not used.

The trigonometric ±1 rule is a special case of this argument: `1.000…0` has `c mod 10 = 0`.

## 4a. Expected fallback rate (ESTIMATE)

- **Outside the domain.** Negative, non-positive, whole below 200, beyond the ceiling, outside the table or outside
  `logGamma`'s range: all of these fall back by construction.
- **The encoding rule.** Inside the domain it declines about 10%.
- **Ziv's test.** With `γ ≥ 172` it declines about `2^(h+1)/2^64` with `h = 177 − γ ≤ 5`, so below `2^-58`.
- **`logGamma`'s own fallback.** Its series and logarithm decline essentially never in its range
  (`Float192Functions.swift:189-213`).

So inside the domain the fast path should answer about 90% of calls.

## 5. Checks (each a gate; results in section 6)

1. Bit identity against the previous tree (`d2b8a6b1`'s successor without gamma, tree s4), on fresh arguments: the
   DecimalDiff classes `moderate`, `all`, `short` and `tiny` for `gamma`, and a gamma-specific constructed list
   (`inputs/gamma_hard_arguments.txt`). The list covers whole numbers from 1 to 2200, half-integers, values beside
   1, 2, 48 and 80 at ±1 to ±2 ulp, powers of ten, the overflow edge, and negative arguments beside the poles.
2. The error-to-bound ratio against mpmath (`check_fast_path.py --only gamma`). It must be below 1, and below 0.5.
3. The gamma rows of the two fixtures, the touched suites, and the full suite at the end of step 4 (not run for this
   step, as instructed).

## 6. Results (tree s5 against tree s4 = `df14b483`'s library; Starscream, 2026-12-29)

**Bit identity** (`raw/diff-s5-summary.txt`). Every job is SAME: 2,447,325 evaluations in all.

| class | evaluations |
|---|---|
| `moderate` | 1,000,000 |
| `all` | 1,000,000 (includes the negative and the huge arguments) |
| `short` | 200,000 |
| `tiny` | 200,000 |
| `inputs/gamma_hard_arguments.txt` | 9,465 arguments, 47,325 with neighbours |

The constructed list contains the whole numbers 1–2200, the half-integers, the shift edges at 48 and 80, powers of
ten, the overflow edge, and 1,800 negative arguments beside the poles at `10^-3` to `10^-30`, together with
`−n − 1/2`. The run with the false bound, 2^-176, was also identical (`raw/diff-s5-bound176-summary.txt`). That is the
point of §3's correction.

**Required ratio gate** (`raw/checkfp-s5-gamma.txt`, 100,000 draws, seed 20261221, exit 0):

- The largest error over the declared bound is **0.0877**, at x = 2124.63.
- No wrong fast result and no wrong public result.
- 2,168 estimates are out of range: they are at the overflow edge.

The first run, with the false 2^-176, failed at 1.40 (`raw/checkfp-s5-gamma-bound176-FALSE.txt`).

**Ziv differential** (`raw/ziv-s5-gamma-summary.txt`):

| run | estimated | decided | mismatched |
|---|---|---|---|
| 300,041 arguments | 197,017 | 190,445 | 0 |
| widened by 40 bits | | | 0 |

**Encoding rule.** Of the 190,445 decided results, 19,701 (**10.3%**) have a coefficient ending in 0. `value`
declines these to `Wide` (`raw/gamma-encoding-rule-share.txt`).

**Fixtures.** `decimalFastPath.json` gains 1,150 gamma rows and `decimalFastPathBounds.json` 200, both insertion-only.
The nine earlier functions' rows, the ties and the metadata are identical, in order. The bound fixture's largest
gamma ratio is 0.086.

**Tests.**

- Tree s5, filter `GammaFastPath|DecimalFastPath|Float192TrigConstantFacts|Float192ConstantFacts|RealDecimal128Function|ZivRounding`:
  43 tests in 7 suites pass (`raw/test-s5.log`).
- Tree s5m (`raw/test-s5m-mutations.diff`) applies two mutations: the from-48 bound raised from 172 to 186 bits, an
  unproved tightening, and the encoding rule removed. On s5m, 6 issues fail (`raw/test-s5m.log`):
  - the declared-bound pin, three times;
  - `DecimalFastPathBoundTests`, on its **declaration pin**, not on the numeric check. The independent review read the
    log: 156 rows say "declares relative(bits: 186), the fixture recorded relative(bits: 172)", and the gamma count,
    44 < 190, follows from those rows being counted as failures. The earlier text here, "estimates beyond their
    declared bound", was wrong and is corrected.
  - **The numeric check is shown to work separately.** In the review's tTight176 run, the bound fixture was
    re-recorded with a declared 2^-176 (the unproved bound of §3's correction). 101 of the 156 rows then fail as
    "beyond the declared bound". So the fixture catches an over-tight bound by the error itself, not only by the
    pinned declaration.
  - the encoding test: decided coefficients ending in 0.

**Speed** (ns per call, minimum, alternated; load1 1.08–1.29; checksums unchanged; `raw/time-s4-gcmp-*`,
`raw/time-s5-*`):

| function | before | after | speed-up |
|---|---|---|---|
| gamma (5 arguments, 0.75 to 33.75) | 127,190 | 2,294 | 55x |
| logGamma, exp, sin | | | unchanged |

**Operations per call** (counted from the code, not instrumented): `logGamma`'s Float192 path, 178.5 on average
(`raw/icount-1.csv`), plus the reduction (2) and the exponential (about 30), so **about 211 Float192 operations**.
The `Wide` path counted 496 `Wide` operations. A call the encoding rule declines pays both.

**What the speed-up is in general.** The five bench arguments were all decided. Over arguments in general, the
encoding rule sends about 10% to `Wide`, so the mean is about `0.9 × 2.3 + 0.1 × 129 ≈ 15 µs`: about 8.5x, not 55x
(ESTIMATE, from the measured share and the two measured costs). **Not adopted** (owner, 2026-12-29, on the review's
advice): a narrower rule that would recover most of that 10%. It would decline only where the coefficient without
its trailing zeros is a power of 2 or of 5, which section 4's
reading of `Wide` suggests is the only way a short reference result can arise. It is left as a proposal only. The
review found it sound for today's `Wide` and for nothing more: it rests on properties of `Wide.exp` and
`Wide.reciprocal` (exact powers of ten, exact terminating reciprocals) that no test pins, so any change to `Wide`,
step 4 included, could break it without a failing test.

**Full suite** (tree s5, debug, Starscream; `raw/suite-s5-extract.txt`, exit 1): 10,306 tests in 1,042 suites, 1,279 s.
Two failures:

1. `BondPricingTests` "Long maturity bond". This predates this work: `asOf` defaults to `Date()` (TRIG_FAST_PATH.md
   §10).
2. `HoistedConstantBitIdentityTests` "RealDecimal128: the folded bit patterns of the inverses". This was a **time
   limit** (1,200 s), not a bit difference. Run alone, it passes on s5 in 1,002.7 s, with the recorded bits matching
   (`raw/test-s5-hoisted-extract.txt`). On the tree before gamma (s4) it takes 998.5 s alone (`raw/test-s4-hoisted-extract.txt`).
   In the full suite on d2b8a6b1 it took 1,438.8 s. So the test runs close to its time limit whenever the suite is
   loaded, and the gamma path does not change its time. I have not lengthened the limit. That is a decision for the
   owner.

## 7. Near ties in the suite (after the review, 2026-12-29)

**Why.** The review found that the gamma rows of `decimalFastPath.json` held no near tie. As a result an error of
`2^-160` in `L` passed every gamma rounding test: the review's mutant `mutConstSmall` changed 19,721 adversarial
near-tie results and no random one.

**What was added.** `scripts/gamma_tie_rows.py` (computes, draws nothing) builds near ties beside the minimum of `Γ`:

- It targets `Γ(x0 + d) ≈ (k + ½)·10^-34` for 3,000 values of `k` on each side of the minimum.
- It takes both 34-digit grid neighbours of each solution.
- It keeps up to 250 per decade of distance from the tie.

The result is 781 rows (`raw/gamma-tie-rows.txt`):

| distance from the tie (last places) | rows |
|---|---|
| 1e-20 | 1 |
| 1e-19 | 2 |
| 1e-18 | 28 |
| 1e-17 | 250 |
| 1e-16 | 250 |
| 1e-15 | 250 |

Each row carries mpmath's correctly rounded value at 110 digits. The rows are appended to `decimalFastPath.json`,
insertion-only: `git diff` has 3,905 added lines and none removed.

**Shown to fail.** Tree s6m is s6 with `halfLogTwoPi` lowered by `2^-160` (`raw/test-s6m-mutation.diff`).

- The committed tests fail on s6m (`raw/test-s6m.log`, exit 1):
  - `correctlyRounded`: 382 fast and 382 public results wrong;
  - `DecimalFastPathBoundTests`: estimates beyond their declared bound.
- The mutant moves logGamma's own rows as well. **The gamma rows alone are enough to catch it:** DecimalDiff on the 781
  tie arguments finds 370 public gamma results changed under the mutant (`raw/gamma-ties-mutant-diff.txt`). The clean
  tree returns the fixture's correctly rounded values, so each of those 370 is a failing gamma row.
- On the clean tree s6, 43 tests in 7 suites pass (`raw/test-s6.log`).
