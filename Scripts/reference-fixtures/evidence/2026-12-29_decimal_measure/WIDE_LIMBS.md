# Wide without per-operation allocation: design note (step 4, 2026-12-29)

**Goal.** Make `Wide`'s arithmetic, the reference and fallback path of every decimal special function, cheaper.
Its results must stay **bit-identical** to `2d4c4792`: the same `negative`, the same `Natural` limbs and the same
`exponent` for every operation.

## Where the time goes today (measured in step 0, `raw/itime-3,4.csv`)

| operation | ns | allocations, counted from the code |
|---|---|---|
| `Wide *` | 297 | 4 |
| `Wide.divided(bySmall:)` | 248 | 3 |
| `Wide +` | 60 | 3 to 4 |

The four allocations in `Wide *`:

1. `Natural.multiplied(by:)` builds a `[UInt64]`.
2. It maps that to `[UInt32]`.
3. `rounded()` builds `Array(limbs[whole...])` in `shiftedRight`.
4. `rounded()` builds the quotient array in `divided(bySmall:)`.

The three to four in `Wide +`: each `shiftedLeft` builds a scaled array and a concatenation, and then come the
sum and `rounded()`.

## Representation

`Natural` keeps its `[UInt32]` limbs (base 10^9, least significant first, trimmed), and its API is unchanged. One
operation family at a time, the `Wide` operation is rewritten to do all its intermediate work in a fixed-size
`InlineArray` on the stack. The result's array is built once, so each operation allocates once instead of three to
five times. The last allocation, the result's own array, would take a change of `Natural`'s storage. That is a later
family, and only if the measured gain of the first ones justifies it.

**Bounds.** A rounded `Wide` has at most 100 digits, which is 12 limbs. The constants (`WideConstants`, about 110
digits) have 13. A fused operation takes its fast path only when its operands fit the scratch:

| operation | scratch | condition |
|---|---|---|
| `*` | `InlineArray<36, UInt64>` | `x.count + y.count ≤ 36` |
| `+` | `InlineArray<40, UInt32>` per aligned operand | the aligned length fits |

Anything larger, such as `reduceModuloHalfPi`'s product with up to 767 limbs of 2/π (which calls `Natural` directly
in any case), takes **the old code, unchanged, which stays in the file as the fallback**. The capacity check is a
plain comparison of limb counts, decided before any arithmetic.

## Why each fused result equals the old one

`Wide`'s arithmetic is integer arithmetic on `Natural`, and `Natural`'s representation is canonical: trimmed, with
no zero top limb. Two `Natural` values are equal as integers if and only if their limb arrays are equal. So it is
enough to show that each fused operation computes **the same integers**:

- **`*`.** The magnitude is `P = x·y`, exactly. *(Corrected 2026-12-30: the committed code is not the old loop.)* The
  committed fused code forms `P` column by column (Comba). Limb `k` is `Σ x[i]·y[k−i]` plus the carry, reduced once,
  into a scratch of `UInt64` limbs, each below `10^9` at the end. Any exact algorithm gives the same integer, so this
  is the same `P` as the old row-by-row loop. The old loop, verbatim in scratch, was variant (a) of family 1, measured
  and not committed.
  - Overflow: the capacity of 36 limbs together keeps the shorter operand at 18 limbs or fewer, so a column is
    below `1.8000001e19 < 2^64`. The capacity is conservative. An all-nines column of 19 terms is
    `18,999,999,962,000,000,019`, which exceeds `2^64` only when `n + m ≥ 38`, so 37 would be provably safe too. The
    capacity is left at 36. Then `rounded()` gives
  `⌊P / 10^drop⌋` with `drop = digits(P) − 100` when `digits(P) > 100`: the whole limbs dropped, and a division of
  the rest by `10^(drop mod 9)`, high limb first. The fused code does the same floor division in place. The exponent
  is `a.exponent + b.exponent + drop`, and `Wide(negative:magnitude:exponent:)` normalises the sign of zero, as
  before.
- **`+` and `−`.** The two early returns are kept exactly: a zero operand, and an operand more than 102 digits below
  the other. Each magnitude is then scaled to the common exponent `low` (`× 10^(exponent − low)`). They are added, or
  compared and subtracted, and `rounded()` is applied. All of these are the same integer functions, so the fused code
  computes the same integers.

These are arguments that the integers are equal. The **checks** are separate:

1. **A frozen legacy copy.** `Tests/BusinessMathTests/Support/LegacyWide.swift` holds a verbatim copy of `Natural`
   and `Wide` as they are at `2d4c4792`, with the types renamed. The differential test compares, field for field, the
   new operation against the legacy one.
2. **Operands.** The test uses drawn operands (SwiftDeterminism, counts set by an environment variable: 200,000 per
   family in the suite, millions on Starscream) and every edge class:
   - limbs of 999,999,999 (carries across every limb), zero and one;
   - the maximal limb counts at the capacity edge, and one past it (the fallback);
   - operands of different lengths;
   - exact powers of ten;
   - operands with few digits (the short-coefficient cases);
   - exponent gaps of ±99 to ±105 and 0, either side of the early return at 102;
   - since 2026-12-30, operands at the 40-limb seam of the fused sum (aligned length 37 to 43, so 39 and 40 fused, 41
     and 42 fallback), and of the fused division (37 to 42 limbs), with all-nines tops.
3. **Mutants.** For each family, a copy of the tree with a single fault in the fused code shows that the test fails.
4. **The functions.** Every function that depends on `Wide` is compared bit for bit with `2d4c4792`: the references
   of the ten fast paths, and the public functions on drawn and constructed arguments.
5. **Speed.** ns per operation and per function, before and after, alternated, on Starscream at load ≤ 2.

## Families, in order

1. `Wide *` (fused product and rounding).
2. `Wide +` and `−` (fused alignment, sum or difference, and rounding).
3. If 1 and 2 pay: `divided(bySmall:)`, then `reciprocal` and `squareRoot` (made of 1 to 3), then perhaps
   `Natural`'s storage.

This round stops after families 1 and 2, as instructed.

## Family 1: `Wide *` (results)

**Two variants were measured.** Both are differentially identical. Times are ns per operation, the minimum of two
alternated runs against the 2d4c4792 build, load1 1.6–1.9:

| variant | `wide.mul` before | after | speed-up |
|---|---|---|---|
| (a) the old row-by-row loop, verbatim, in stack scratch | 287 | 204 | 1.41x |
| (b) column by column (Comba), one reduction per column instead of one per partial product | 289 | 142 | 2.04x |

Data: (a) `raw/itime-s6-s7-*`, `raw/itime-s7-*`; (b) `raw/itime-s6-s7b-*`, `raw/itime-s7b-*`.

**(b) is the one committed.** Its column sum is proved not to overflow `UInt64`: the shorter operand has at most 18
limbs, each product is below `(10^9 − 1)²`, and the carry is below `18·10^9`, so a column is below `1.8000001e19 <
2^64`. A Swift overflow would trap, not wrap.

**What the measurements say about the estimate.** Variant (a) shows that the allocations were only about 80 of the
287 ns. Most of the cost was the two divisions by 10^9 in every partial product, and (b) removes that. The design's
5–20x ESTIMATE does not hold for multiplication alone: the measured gain is 2.04x per multiply.

**Effect downstream** (ns per call for 8 arguments; the multiply alone changed):

| | speed-up |
|---|---|
| `reciprocal` | 1.54x |
| `squareRoot` | 1.45x |
| the `Wide` references of the ten fast-path functions | 1.25x (sin) to 1.40x (gamma) |
| the Taylor series of sine and cosine | 1.21x |

The Taylor series are dominated by `divided(bySmall:)`, which is unchanged at 245 ns. The public functions are
unchanged, because their fast paths answer. `wide.addsub` reads 0.88–0.91x in both runs although its code is
unchanged. That has not been explained: it may be code layout. It is family 2's subject.

**Checks** (tree s7b, Starscream):

- **Bit identity** (`raw/refs-s7b-summary.txt`). The references of all ten fast-path functions and 9 other `Wide`
  functions (expm1, asin, acos, atan2, exp2, pow, sinPi, gamma, logGamma) are compared with 2d4c4792 on 400,000
  drawn arguments, in four classes: moderate, the whole range, short and tiny. That is 7.6 million results: all
  SAME, on 8 of 8 seeds.
- **Differential test** (`raw/test-s7b-widediff.log`). Multiplication over 5,000,000 drawn pairs and every edge pair
  passes. So does the addition and subtraction test, against the unchanged code.
- **Targeted suites** (`raw/test-s7b.log`). 57 tests in 9 suites pass.
- **Mutant** (`raw/test-s7b-m-mutation.diff`, the rounding threshold `> precision` changed to `> precision + 1`).
  The multiplication test fails (`raw/test-s7b-m.log`). The first variant's run is kept, under the `s7` names.

## Family 2: `Wide +` and `−` (results)

**What changed.** The aligned sum or difference of two operands is fused in stack scratch: `alignedInto` and
`summedFused`. The early returns are kept as they were (a zero operand, or an exponent gap beyond 102 digits), and an
aligned operand longer than 40 limbs takes the old code.

**Speed** (ns, minimum of two alternated runs against 2d4c4792, load1 1.5–1.7). Data: `raw/itime-s6-s8-*`,
`raw/itime-s8-*`, and `raw/itime-s7b-*` for family 1 alone.

| | 2d4c4792 | family 1 | families 1 and 2 | total | family 2's step |
|---|---|---|---|---|---|
| `wide.mul` | 288.5 | 141.9 | 148.6 | 1.94x | 0.95x |
| `wide.reciprocal` | 2,853 | 1,863 | 1,481 | 1.93x | 1.26x |
| `wide.squareRoot` | 4,233 | 2,873 | 2,552 | 1.66x | 1.13x |
| sine Taylor at π/4 | 26,330 | 21,429 | 17,106 | 1.54x | 1.25x |
| reference sin / cos / tan | | | | 1.51x / 1.52x / 1.52x | |
| reference exp / log | | | | 1.62x / 1.66x | |
| reference logGamma / gamma | | | | 1.75x / 1.78x | |
| reference erf / erfc / atan | | | | 1.51x / 1.54x / 1.65x | |

**One regression, measured and explained.** The `wide.addsub` microbenchmark is *slower*: 55.5 → 65.7 ns, 0.84x. It
adds 1/7 to a value near 1/3, two 100-digit operands at the same exponent. For that case the old code allocated once
(`shiftedLeft(0)` returns its operand, and the sum needs no rounding), and the fused path zeroes about 480 bytes of
scratch. In the functions, where terms come at different exponents and the sum needs rounding, the fused path wins,
as the reference timings show. A same-exponent shortcut into the old code would remove the regression. It is not
done in this round.

Some unchanged operations read 5–8% slower in this run: `divided(bySmall:)`, `fromDecimal128`, `toDecimal128`. They
were within 1% after family 1. This is attributed to code layout and machine state, and not investigated.

**Checks** (tree s8):

- **Bit identity** (`raw/refs-s8-summary.txt`). The same 400,000 arguments as family 1, 7.6 million results: SAME,
  8 of 8.
- **Differential test** (`raw/test-s8-widediff.log`). 5,000,000 drawn pairs each for addition and subtraction, with
  second exponents at gaps of −130 to 130, and every edge pair at gaps of ±99 to ±105 and with its negation, plus
  multiplication. All pass.
- **Targeted suites** (`raw/test-s8.log`). 57 tests in 9 suites pass.
- **Mutant** (`raw/test-s8-m-mutation.diff`, the borrow dropped from the fused subtraction). Both the sum test and
  the difference test fail (`raw/test-s8-m.log`).

**Full suite on s8** (`raw/suite-s8-extract.txt`, exit 1): 10,308 tests in 1,043 suites, 1,325 s.

- The one failure is the BondPricing long-maturity test. It predates this work: `asOf` defaults to `Date()`.
- The inverses bit-identity test passed, in 1,325 s.

**Where step 4 stands.**

- Families 1 and 2 are done. The `Wide` references are 1.51–1.78x faster, not the 5–20x of the design ESTIMATE.
- The remaining per-operation costs are:
  - `divided(bySmall:)`, about 250 ns: three allocations, and the 110-digit lift;
  - the reduction's `Natural` work, about 700 ns;
  - the conversions, about 60 and 150 ns.
- Family 3 would take `divided(bySmall:)`, which dominates the Taylor series. It is not started, as instructed.

## Stage A (2026-12-30): family 3, the same-exponent shortcut, and the re-measurement

### Were the "5–8% slowdowns" real?

**No.** `divided(bySmall:)`, `fromDecimal128` and `toDecimal128` were unchanged by families 1 and 2. They were
re-measured six times, alternating 2d4c4792 (s6) with families 1 and 2 (s8), three runs each, at load1 1.52–1.70
(`raw/itime-rm-*`):

| operation | s6 runs (ns) | s8 runs (ns) | minimum against minimum |
|---|---|---|---|
| `divided(bySmall:)` | 240.2, 239.5, 261.3 | 248.0, 249.2, 242.6 | 1.3% |
| `fromDecimal128` | 57.9, 57.0, 64.6 | 62.7, 61.5, 59.0 | 3.5% |
| `toDecimal128` | 145.2, 147.3, 178.0 | 155.6, 154.4, 145.4 | 0.1% |

The run-to-run spread within one binary is up to 13–23%, larger than any of these gaps. So the earlier 5–8% was
run-to-run variation, not a change in the code's speed. The `wide.addsub` gap, 10% (54.4 against 60.4), stood out from
that spread, and the shortcut below removes it.

### Family 3: `divided(bySmall:)`, and the same-exponent add

**What changed.**

- `dividedFused`: the lift to 110 digits (through `alignedInto`), the division from the top limb, and the rounding,
  all in stack scratch, with one allocation. A lifted magnitude over 40 limbs takes the old code.
- In `+`, operands at the same exponent take the old code, which allocates once for them.

**Speed** (ns; minimum of two alternated runs against s6, load1 1.61–1.83). Files: `raw/itime-s6-s9-*`,
`raw/itime-s9-*`, and `raw/itime-rm-s8-*` for families 1 and 2.

| | 2d4c4792 | families 1–2 | families 1–3 | total | step 3 |
|---|---|---|---|---|---|
| `divided(bySmall:)` | 241.0 | 242.6 | 130.9 | 1.84x | 1.85x |
| `wide.addsub` (same exponent) | 55.6 | 60.4 | 57.8 | 0.96x, within the spread | 1.04x |
| sine and cosine Taylor at π/4 | 25,642 | 16,899 | 11,508 | 2.23x | 1.47x |
| `squareRoot` | 4,190 | 2,380 | 2,091 | 2.00x | 1.14x |

`reciprocal` uses no small division: 1.99x in total, and its step-3 change is within the spread.

**The `Wide` references against 2d4c4792** (8 arguments):

| reference | speed-up |
|---|---|
| sin | 2.15x |
| cos | 2.17x |
| tan | 2.21x |
| atan | 2.04x |
| exp | 2.07x |
| log | 2.06x |
| logGamma | 1.99x |
| gamma | 2.05x |
| erf | 1.96x |
| erfc | 1.96x |

**The conversions were not rewritten.** `fromDecimal128` (59 ns) and `toDecimal128` (149 ns) run once per call, so
they are about 1% of a reference that costs 10–25 µs. The gain does not justify it.

### Checks (tree s9)

- **Bit identity** (`raw/refs-s9-summary.txt`). 7.6 million results on 400,000 fresh arguments, against 2d4c4792:
  all SAME, 8 of 8.
- **Differential tests** (`raw/test-s9-widediff.log`). 5,000,000 drawn pairs each for small division (14 fixed
  divisors from 1 to 2^32 − 1, and drawn ones), add, subtract (the gap list now includes 0) and multiply. All pass.
- **Targeted suites** (`raw/test-s9.log`). 58 tests in 9 suites pass.
- **Mutant** (`raw/test-s9-m-mutation.diff`, the carried remainder dropped from the fused division). The division
  test fails (`raw/test-s9-m.log`).

**Full suite on s9** (`raw/suite-s9-extract.txt`, exit 1): 10,309 tests in 1,043 suites, 1,367 s.

- The one failure is the BondPricing long-maturity test. It predates this work.
- The inverses bit-identity test passed, in 1,349 s.

Stage A is complete.


## Review gap fixes (2026-12-30)

**The seam was never tested.** The independent review found that `WideDifferentialTests` never reached the fused
sum's 40-limb seam or its fallback. The edge operands had at most 24 limbs and gaps of at most 105; the drawn ones
had at most 20 limbs and gaps of ±130, so the aligned length stopped near 36. The review's mutant **M4** (the
alignment cap without its `+ 1`) passed the test, and traps at run time.

**What was added.**

- `seamPairs`: operands of 25 to 41 limbs with all-nines tops, aligned so that the operand's aligned length (shift
  divided by 9, plus limbs, plus 1) runs from 37 to 43. Either operand is the shifted one, and both signs are used.
- The review's other classes:
  - operands a unit apart;
  - operands that share their top k limbs, at the same exponent and one apart;
  - exact self-cancellation;
  - a negative zero.
- A new test, `sumSeamIsReached`, which checks that 40 or more pairs sit at aligned length 39–40 and 40 or more at
  41–42.
- The division test gains magnitudes of 37 to 42 limbs that are not lifted, with all-nines tops.

**Shown to fail.** M4 makes the committed test fail: with M4 the add test crashes with `Fatal error: Index out of bounds` in `alignedInto` under `summedFused`, exit 1. The clean tree passes all four tests, exit 0. See `raw/test-gap-m4-extract.txt`, `raw/test-gap-m4-mutation.diff` and
`raw/test-gap-clean.log`.

**Timing hygiene, from now on.** Every before/after table reports three or more alternated runs and the spread within
one build. The review measured the baseline `wide.addsub` itself at 55.5 and at 69.4 ns, so a single claim under
about 15% on a micro-operation is noise.
