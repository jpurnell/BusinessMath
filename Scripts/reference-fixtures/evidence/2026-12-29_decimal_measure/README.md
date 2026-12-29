# Where the decimal cost lives (2026-12-29)

A measurement of `RealDecimal128` (module BusinessMathDecimal, wrapping DecimalAnnex `Decimal128`). It asks
whether the cost sits in the type, in generic dispatch, or in the algorithms. **No library source was changed.**
The tree measured is `e840487e`, the tip of `agent/double-speed-wip`.

Every number in this file is labelled. **Measured** means it came from a timed or counted run whose raw file is in
`raw/`. **ESTIMATE** means it is an operation count or cost for an algorithm that was not built. Each ESTIMATE says
how it was derived, and none of them is a result.

## Machine, builds, loads

- Starscream: AMD Ryzen 5 8640HS, 12 logical cores, governor `powersave`, Ubuntu 26.04.1, Linux 7.0.0-48. Swift
  6.4.3 (swift-6.4.3-RELEASE), x86_64.
- Library: `git archive` of `e840487e`, at `~/decimal-speed-20261229/BusinessMath`.
- Harness: `harness/`. It is a copy of `agent-work/starscream-bench/harness` (decimal-bench, last harness commit
  `50fcff9b`) with the additions listed below. Its dependency pins are in `harness/Package.resolved`, which is the
  file as resolved on Starscream.
- Three binaries (`scripts/build.sh`, `scripts/build-gammaparts.sh`; logs in `raw/build-*.log`, every exit code 0):
  - `DecimalBench`: a plain `-c release` build. Every public-API timing comes from this binary.
    - Runs 1-3: sha256 `32d983dd2f132223`.
    - Rebuilt at 10:52 with one more row: `ca06848f1d1c1704`. **Runs 4-6 come from this build and are the ones used
      in the tables.**
  - `DecimalInternals`: release with `-enable-testing`, for `@testable import BusinessMathDecimal`.
    - itime 1-2: sha256 `7c8b36a1f577b475`.
    - itime 3-4: `105853d7cebcbfc0`, rebuilt to add the small-operand rows.
  - `GammaParts`: release with `-enable-testing`, for `@testable import BusinessMath`. sha256 `455a9ade417a9d46`.
- Every timed run was gated by `scripts/run.sh`. A run starts only when 1-minute load is at most 2 and no
  swift-build or test process is running. The load is written before and after each run:

| run | load1 before | load1 after |
|---|---|---|
| time-1, 2, 3 | 1.32, 1.19, 1.20 | 1.19, 1.20, 1.12 |
| time-4, 5, 6 (tables) | 1.12, 1.13, 1.17 | 1.13, 1.17, 1.16 |
| itime-1, 2, 3, 4 | 1.12, 1.11, 1.16, 1.14 | 1.11, 1.11, 1.14, 1.21 |
| gtime-1, 2 | 1.64, 1.21 | 1.67, 1.21 |

- Timing method: decimal-bench `time`. For each type it calibrates to about 20 ms a batch and runs one warm batch.
  Then it runs 7 batches, alternating Double and decimal. The clock is `CLOCK_MONOTONIC_RAW`.
  - Tables use, for each row, the minimum over runs 4-6 of the per-run minimum, in ns per call.
  - Chained primitive rows do 64 dependent operations a call. Their per-operation figure is (row less the
    identity row) / 64. The identity call is 1.19 ns for Double and 1.28 ns for decimal.
  - Run 1-3 against run 4-6 agrees within 4.1% on every decimal row (`summary/reproducibility.csv`).
- The Mac was not used for any timing or heavy build.

## What was added to the harness (harness code only)

- `harness/Sources/DecimalBench/Probe.swift`:
  - Rows at the owner's points: `payment.r005n360`, `gammaP.a2.5x1.667`, `pow.real`, `pow.wholeReal` and
    `powInt`. 0.005 and 1.667 are read exactly in decimal and rounded in Double, so the two types' inputs differ
    by up to half a Double ulp. That is why `check` shows a 50-ulp answer difference for payment.
  - Unspecialized-generic rows `sqrtadd.full.generic` and `fma.full.generic`.
  - Two-word rows `dw.addsub`, `dw.mul` and `dw.div`, each also in a `.generic` version. `DoubleWord` is internal to
    BusinessMath, so its add, multiply and divide are copied from `doubleWordArithmetic.swift` at e840487e, with
    the lines cited per function. The copy is the x86_64 path: Dekker splitting, because the arm64 fused product is
    compiled out on Starscream. For `RealDecimal128` the same rows run the radix-10 branches, which is the
    arithmetic `wholePowerInTwoWords` performs.
- `harness/Sources/DecimalBench/main.swift`: `count` now makes one uncounted pass before counting. Without it, the
  two-word constants that `DoubleWordArithmetic<T>.derived()` computes once per type would be charged to whichever
  row ran first.
- `harness/Sources/DecimalInternals/main.swift`: instrumented copies of the internal loops, with the library file
  and line cited on each. Every copy was compared bit for bit with the library's own internal function and with
  the public function, at every point (`raw/icount-*.csv`, column `copy_matches_library`: all `yes`):
  - Wide: sine and cosine Taylor, `Wide.exp`, `Wide.ln`, Stirling, `logGammaShifted`, `gamma`.
  - Float192: exp, log, erf and logGamma fast paths.
  - Fixed38: `powerOfPositive`.
  It also times the internal unit operations.
- `harness/Sources/GammaParts/main.swift`: counts and times the parts of P(2.5, 1.667) and of payment.
  `Counted.swift` and `BenchReal.swift` there are copies of the DecimalBench files.
- `analyze.py`: arithmetic over `raw/`. It writes `summary/*.csv` and `summary/analysis-output.txt`. Python
  computes; it draws nothing.

## Q1. Per-operation cost of the type (measured; `summary/primitives.csv`)

All figures are ns per operation. The primitive rows are latency chains of 64 dependent operations, except compare
and fromInt, which are throughput.

| operation | Double, specialized | Double, generic | Decimal128, specialized | Decimal128, generic | decimal / Double, specialized | generic / specialized, decimal |
|---|---|---|---|---|---|---|
| add/sub (alternating) | 0.625 | 5.40 | 5.52 | 10.67 | 8.8x | 1.93x |
| multiply | 0.625 | 5.38 | 16.66 | 23.44 | 26.7x | 1.41x |
| divide | 2.66 | 5.94 | 29.50 | 35.89 | 11.1x | 1.22x |
| fused multiply-add | 1.73 | 6.43 | 52.54 | 55.06 | 30.3x | 1.05x |
| sqrt (inferred: sqrt+add less add) | 4.08 | 4.49 | 32.58 | 33.83 | 8.0x | 1.04x |
| compare (throughput) | 0.10 | 4.90 | 2.45 | 6.43 | 24x | 2.62x |
| fromInt (throughput) | 0.195 | about 4.0 (inferred) | 0.183 | about 4.8 (inferred) | 0.94x | n/a |
| two-word add/sub | 6.95 | 98.0 | 114.4 | 189.4 | 16.5x | 1.66x |
| two-word multiply | 6.25 | 106.4 | 129.2 | 163.5 | 20.7x | 1.27x |
| two-word divide | 14.74 | 200.3 | 602.0 | 886.6 | 40.8x | 1.47x |

Notes on reading the table:

- The add and subtract figure is one number, measured on alternating `x + b; x - b`. The two were not timed
  separately.
- sqrt alone is an inference from two rows, not a row of its own.
- The fromInt rows run near the loop's resolution, and the generic fromInt row includes one add per conversion.
  The 0.18 ns throughput figure says the conversion is cheap. It is not a latency.
- Dispatch through unspecialized generic code adds roughly 4.5 to 6.5 ns to every operation, for both types. For
  Double that is a factor of 2 to 9. For decimal it is 1.04x to 1.9x, because the operation itself is already
  expensive.
- **Decimal against double-double at similar precision** (34 digits against about 32), both specialized:
  - Decimal add is faster: 5.52 ns against 6.95.
  - Decimal multiply is 2.7x slower: 16.7 against 6.25.
  - Decimal divide is 2.0x slower: 29.5 against 14.7.
  - Through generic code, double-double is the slower of the two by a wide margin: add 98 against 10.7, multiply
    106 against 23.4. Each double-double operation is 9 to 30 Double operations, and every one of them pays the
    witness-table call.
  - These double-double figures use Dekker splitting, which is the library's x86_64 path. Its arm64 path, which uses
    a fused multiply-add, was not measured.

## Q2. Functions: operations per call and ns per call (measured; `summary/functions.csv`)

How to read the table:

- "ns" is the minimum per call. The ratio is decimal time over Double time, both unsubtracted.
- "lib ops" counts what a `Counted<RealDecimal128>` sees: Decimal128 primitives plus function calls, at
  BusinessMath's generic level.
- "internal ops" counts the Wide, Float192 and Fixed38 operations below the public function, from the instrumented
  copies, averaged over the row's arguments.
- "recon." sums the internal operation counts times the measured internal unit costs (`raw/itime-3,4.csv`), as a
  fraction of the measured time. The remainder is work the counters do not see.

| function | Double ns | decimal ns | ratio | lib ops (decimal) | internal ops (decimal) | ns per op | recon. |
|---|---|---|---|---|---|---|---|
| sin | 7.96 | 44,312 | 5,563x | 0 + 1 call | 163.1 Wide | 271.6 | 0.78 |
| cos | 7.90 | 44,859 | 5,676x | 0 + 1 call | 163.1 Wide | 275.0 | 0.77 |
| tan | 8.96 | 47,796 | 5,336x | 0 + 1 call | 165.1 Wide | 289.4 | 0.79 |
| exp | 6.28 | 286 | 46x | 0 + 1 call | 29.8 Float192/Fixed191 | 9.6 | 0.64 |
| log | 5.42 | 290 | 54x | 0 + 1 call | 32.2 Float192/Fixed191 | 9.0 | 0.71 |
| pow, real y | 9.25 | 1,978 | 214x | 0 + 1 call | 138 Fixed38 and Decimal128 | 14.3 | 0.69 |
| pow, whole y given as T | 9.29 | 1,915 | 206x | 0 + 1 call | as powInt | | |
| pow(x, n: Int) | 10.80 | 1,896 | 176x | 0 + 1 call | 124.8 | 15.2 | 0.58 |
| sqrt | 3.21 | 21.2 | 6.6x | 1 | (DecimalAnnex internal, not read) | | |
| gamma | 46.5 | 126,063 | 2,709x | 0 + 1 call | 496 Wide | 254.2 | 0.85 |
| logGamma | 21.6 | 1,492 | 69x | 0 + 1 call | 178.5 Float192 | 8.4 | 0.88 |
| erf | 24.4 | 2,661 | 109x | 0 + 1 call | 208.1 Float192 | 12.8 | 0.83 |
| normalCDF | 31.5 | 3,188 | 101x | 9 + 1 erf/erfc | (as erf) | | |
| P(2.5, 1.667) | 280.1 | 173,096 | 618x | 12,293 | | 14.1 | |
| incomplete beta (5 points) | 2,223 | 184,592 | 83x | 13,812 + 6 calls | | | |
| payment(250000, .005, 360) | 13.52 | 2,464 | 182x | 127 | | 19.4 | |
| npv, 20 flows | 166.5 | 22,384 | 134x | 1,070 | | 20.9 | |
| irr (4 sets) | 13,723 | 150,201 | 10.9x | 5,904 | | 25.4 | |
| amortizationSchedule360 | 68,534 | 4,440,737 | 65x | 222,006 | | 20.0 | |
| interestPayment | 16.7 | 3,496 | 210x | 174 | | 20.1 | |
| cumulativeInterest (3 ranges) | 16,219 | 619,224 | 38x | 30,818 | | 20.1 | |
| bondPrice | 6,321 | 36,250 | 5.7x | 106 + 21 pow | | | |

The internal unit costs, measured in the `-enable-testing` build, ns per operation:

| type | operation | ns |
|---|---|---|
| Wide | add/sub | 60.1 |
| Wide | multiply | 296.6 |
| Wide | divide by small | 248.3 |
| Wide | reciprocal | 2,929 |
| Wide | sqrt | 4,240 |
| Wide | `reduceModuloHalfPi` | 2,234 |
| Wide | to Decimal128 | 149.8 |
| Wide | from Decimal128 | 58.4 |
| Float192 | multiply | 5.59 |
| Float192 | add | 8.94 |
| Float192 | divide by small | 20.0 |
| Float192 | multiply by small | 4.07 |
| Float192 | reciprocal | 72.5 |
| Fixed191 | multiply-add | 6.25 (the 21-coefficient series, 125 ns, over 20) |
| Fixed38 | multiply | 15.2 |
| Fixed38 | divide | 15.3 |
| Fixed38 | divide by small | 7.5 |

The `-enable-testing` flag hardly changes the public functions:

| function | testable build, ns | plain build, ns |
|---|---|---|
| sin | 44,413 | 44,312 |
| exp | 280.6 | 286.2 |
| gamma | 126,465 | 126,063 |

### What the counts say about each algorithm

- **sin and cos.** 52 Wide adds, 55 multiplies and 53 small divides a call, plus 0.75 argument reductions and two
  conversions. Both series are summed at 100 digits, sine for 22 to 31 terms and cosine for 22 to 31 terms, and
  one of the two is thrown away. Each Wide operation costs 60 to 300 ns. **tan** adds one Wide reciprocal (2.9 µs)
  and one multiply.
- **exp and log.** The Float192 fast path answered at all 16 points, so the Wide path was never taken.
  - exp: 20 Fixed191 multiply-adds and 7 Float192 multiplies (the 6 squarings and the Decimal128 conversion).
  - log: a 128-entry table and 25 multiply-adds.
  - About a third of the time is conversion and the Ziv decision, not series.
- **pow.** It takes the Fixed38 path (UInt128 fixed point):
  - The log kernel's `inverseTangentSeries` is followed by `Fixed38.exponential`, an **unreduced** Taylor series
    of e^r, whose term count comes from a Double loop that runs until the term is 1e-40.
  - 41 to 102 Fixed38 multiplies, each a 256-by-128-bit division, plus as many small divides.
  - `pow(x, n: Int)` first squares in Decimal128, 3 to 8 squarings and 2 to 4 multiplies. That was inexact at all 4
    points, so it then ran the same Fixed38 path anyway.
- **gamma.** 496 Wide operations:
  - The argument is shifted up to 80, which costs 48 to 81 Wide multiplies.
  - 40-term Stirling.
  - `Wide.ln` is 2 Halley steps, each calling `Wide.exp` (23 terms and 10 squarings).
  - Then `Wide.exp` of the result, 25 to 26 terms.
  - 4 Wide reciprocals, which alone are 11.7 µs.
- **logGamma.** It takes the Float192 fast path, shifted to 48:
  - 16 to 49 Float192 multiply-and-add pairs, 2 logarithms and 26 Stirling coefficients.
  - There is no shift at 120.5, where it takes 90 operations.
- **erf.** It takes the Float192 fast path: the positive Taylor series, summed to 2^-200, then `exponential`.
  - The term counts are 19, 22, 35, 44, 53, 76, 88 and 132. They match a Python recount of the same stopping rule
    exactly.
  - Each term has a Float192 divide-by-small at 20 ns.
- **P(2.5, 1.667)**: 12,293 Decimal128 operations. Split by GammaParts (`raw/gcount-1.csv`, `raw/gtime-*.csv`,
  testable build):

| part | ops | time | share |
|---|---|---|---|
| the series (`incompleteGammaOverStepTerm`, two words, tolerance eps^1.5) | 1,155 | 15.8 µs | 9% |
| the step term (`incompleteGammaStepTermScaled`: power and exponential) | 1,873 | 29.4 µs | 17% |
| the shape constant (`GammaStepTermShape`) | 9,143 | 119.3 µs | 71% |
| within it, `stirlingRemainderWord` | 7,782 | 99.6 µs | 59% |
| `DoubleWordArithmetic<T>()` | 0 counted | 86 ns | |
| whole | 12,293 | 168.3 µs | |

  Notes on the parts:

  - `stirlingRemainderWord` steps z from 3 to 40 one unit at a time. Each step does a two-word reciprocal and a
    one-word series of up to 60 terms.
  - The shape constant depends only on a, and P recomputes it on every call.
  - For Double, `incompleteGammaStepTermScaled` takes a tabulated path for half-integer shapes
    (`incompleteFunctionStepTerms.swift:44`, `a as? Double`). So the 280 ns Double figure is a different algorithm.
    The `Counted<Double>` counts for the gammaP rows (10,927) are **not** Double's production path, because the
    cast fails for the wrapper. They are given only for completeness.
- **payment.** 127 operations, of which 117 are `wholePowerInTwoWords`: 12 two-word multiplies by repeated squaring
  of 1.005 to the 360th, 2.22 µs. The rest is 10 one-word operations and the 86 ns construction of
  `DoubleWordArithmetic<T>()`. That construction does a cast, a lock and a dictionary lookup, every call
  (`doubleWordArithmetic.swift:84`, `:754`). Double takes `T.pow` instead: 11 operations and one libm pow.
- **npv, irr, schedules, cumulativeInterest, interestPayment.**
  - Every period calls `wholePower(1 + r, period)` (NPV.swift:88, Payment.swift:96, :243), and with it a new
    `DoubleWordArithmetic`. That is about 53 operations a flow.
  - `interestPayment` recomputes `payment`, and so its 360th power, on every call.
  - So the 360-period schedule is 720 library calls and 222,006 operations, and `cumulativeInterest(1...360)` is the
    same shape.
  - irr is Newton, with npv and its derivative each built from per-period powers.
- **bondPrice.** 21 `T.pow` calls (the same in both types) at about 1.9 µs each in decimal. That accounts for the
  whole 36 µs.

## Q3. The decimal code paths, read (file:line at e840487e)

- **sin.** `RealDecimal128+Functions.swift:206` calls `DecimalMath.sin` (`WideTrigonometry.swift:215-220`), which
  calls `sineAndCosine` (`:181-212`). The work is all in `Wide`, 100 decimal digits held as base-10^9 limbs in a
  Swift `[UInt32]` (`Wide.swift:11-22, 240-247`).
  - **Argument reduction.** For |x| ≥ 0.5, `reduceModuloHalfPi` (`:153-178`) multiplies by 2/π exactly. On every
    call it parses 140 or more digits of the constant from a String (`:159`, `Natural(digits:)`). Then it
    multiplies by a stored π/2 to give |r| ≤ π/4, and it retries with 128 more digits if digits were lost: 1
    attempt at every measured point that needed reduction.
  - **Series.** The Taylor sine (`DecimalMath+Special.swift:213-226`) **and** the Taylor cosine
    (`WideTrigonometry.swift:37-50`) are both summed (`:193-194`), until a term is 103 digits below the sum, which
    is 22 to 31 terms each. The quadrant then picks one of them.
  - Rounded once, to 34 digits (`Wide.swift:456-486`).
  - No fast path, no table, no Double conversion.
  - Every Wide operation allocates arrays:
    - `multiplied` builds a `[UInt64]` and maps it to `[UInt32]` (`Wide.swift:145-159`).
    - `rounded()` shifts by a small divide (`:326-331`).
    - `divided(bySmall:)` first lifts to 110 digits (`:393-401`).
    - `/` is a multiply by a reciprocal, which is 4 Newton steps (8 multiplies) (`:407-424`).
    - `compare` is a subtraction (`:427-431`).
- **exp.** `:29` calls `expCorrectlyRounded` (`DecimalFastPath.swift:281-285`), which first calls
  `DecimalFastPath.value(.exp)` (`:178-181`) and then `exponentialEstimate` (`:74-83`):
  - Reduce by k·ln10 in Float192, a 192-bit binary type.
  - Then `Float192Math.exponential` (`Float192Functions.swift:77-89`): reduce by ln 2, scale by 2^-6, sum a
    21-coefficient Fixed191 series (`Fixed191.swift:121-136`), and square 6 times.
  - The error bound is 181 or 175 bits. `ZivRounding.decide` (`ZivRounding.swift:143-217`) returns the 34-digit
    result if the bound proves it, and otherwise falls to `expReference`, which is `Wide.exp`
    (`WideFunctions.swift:17-36`: reduce by ln 10, divide by 1024, about 30 terms, 10 squarings).
  - The fast path decided at all 8 points.
- **log.** `:50` calls `logCorrectlyRounded` (`DecimalFastPath.swift:289-293`), then `logarithmEstimate`
  (`:99-120`), then `Float192Math.logarithm` (`Float192Functions.swift:128-142`):
  - Take the binary exponent off.
  - A 128-entry table of multipliers reduces the argument to |r| < 2^-7.
  - Sum a 26-coefficient series in Fixed191.
  - Ziv decides. Near 1 (within 0.0039) there is a separate series (`logOnePlusSmall`). Otherwise the Wide
    fallback is `Wide.ln`: 2 Halley steps on `Wide.exp`.
  - The fast path decided at all 8 points.
- **gamma.** `:173` calls `DecimalMath.gamma` (`DecimalMath+Special.swift:241-272`), which calls `gammaPositive`
  (`:234-238`). It is all Wide, with no fast path:
  - `logGammaShifted` (`WideFunctions.swift:107-122`) multiplies the factors x(x+1)… until y ≥ 80. That is 48 to 81
    factors, set by `shift = 80 - floor(x) + 1`.
  - `stirling` (`:76-91`) is `Wide.ln(y)` plus a 40-term Horner. `Wide.ln` is 2 Halley steps, each with
    `Wide.exp`.
  - Then `Wide.exp(logGamma)`, then times the product's reciprocal.
  - Positive whole numbers below 200 are an exact factorial (`:248-253`). Negative arguments use the reflection
    formula with `sineTaylor` at 100 digits (`:205-209`).
- **erf.** `:149-152` tries `DecimalFastPath.value(.erf)` first, then `errorFunctionEstimate`
  (`DecimalFastPath.swift:131-136`), then `Float192Math.errorFunction` (`Float192Functions.swift:268-290`):
  - The positive series erf x = 2x/√π · e^(−x²) · Σ (2x²)^n/(2n+1)!!.
  - It stops when the term is 2^-200 below the sum and 2n+3 ≥ 2.5·2x², with up to 400 terms, so x = 4.5 takes
    132.
  - The error bound is 179 bits, decided by Ziv. Below 6 the Wide fallback is the same series at 100 digits
    (`DecimalMath+Special.swift:39-54`); from 6 to 9 it is a continued fraction for erfc (`:62-88`).
  - The fast path decided at all 8 points.
- **Incomplete gamma P(a, x)** (BusinessMath, generic; nothing in BusinessMathDecimal). It starts at
  `regularizedLowerIncompleteGamma.swift:68` and runs `incompleteGammaParts` (`:119-…`):
  - Build `DoubleWordArithmetic<T>()` (`:122`).
  - The two-word series for x < a+1 (`:475-523`), with tolerance eps·√eps (`:489`), which is about 1e-49.5 for
    decimal. It switches to a one-word tail once 336·r·t ≤ S(1−r)² (`:505-515`).
  - Times the step term from `walkGammaStepTerm` (`incompleteFunctionStepTerms.swift:254`):
    - The Double table, for Double only (`:44`).
    - Otherwise `GammaStepTermShape` (`:72-95`). That is `stirlingRemainderWord` (`:97-135`: shift from 3 to 40,
      at most 64 passes, each with a two-word reciprocal and a one-word series of up to 59 terms), a two-word
      exponential (`doubleWordArithmetic.swift:681-691`, up to 80 terms, each with a two-word divide), and a
      two-word square root.
    - Then `incompleteGammaStepTermScaled` (`:137-170`): a two-word power and exponential.
  - Every operation is a generic `Real` operation on `RealDecimal128`, through unspecialized code. The library
    carries `@_specialize(exported: true, where T == Double)` only, so Double runs specialized code and decimal
    does not.
  - No step falls through to Double.

## Q4. What a sound algorithm would need at 34 digits (ESTIMATE throughout)

The working target is a relative error of 1e-40. That is 6 digits past the 34 kept. With a Ziv test against the
existing Wide path, it would leave an undecided case about once per 10^5 to 10^6 calls. This target is an
assumption, not a requirement anyone stated. Term counts were computed by `python3`, with the commands in this
session's log, re-runnable from the formulas given here.

| function | sound algorithm (ESTIMATE) | sound ops (ESTIMATE) | measured ops | ratio |
|---|---|---|---|---|
| sin (A) | reduce to \|r\| ≤ 1/128 with a 64-entry table of sin/cos(k/64); sine and cosine series of 7 terms each (r^14/15! < 1e-40); combine (4 ops); 2 conversions; Float192/Fixed191 | about 20 | 163.1 Wide | 8.2x |
| sin (B) | reduce to \|r\| ≤ π/4; **one** series (sine or cosine, by quadrant), 17 terms (first omitted (π/4)^34/35! < 1e-40), by Float192 Horner | about 38 | 163.1 Wide | 4.3x |
| exp | as the library's fast path, but reduced to \|r\| ≤ ln2/2/64 with 6 squarings: 14 to 17 terms at 1e-40, against the 20 the library uses at 2^-191 | about 24 | 29.8 | 1.2x |
| log | table to \|r\| ≤ 2^-8; atanh form with 8 odd terms, or log1p with 17 terms at 1e-40 | about 12 to 20 | 32.2 | 1.6x to 2.7x |
| gamma | exp(logGamma(x)) from the library's own Float192 fast paths, with an error bound for the composition | about 210 (logGamma 178.5 and exp 29.8, both measured) | 496 Wide | 2.4x (time: about 1.8 µs against 126 µs) |
| erf | the same positive series stopped at 1e-40: 13 to 105 terms for these points, against 19 to 132; for x ≥ about 4, the erfc continued fraction (49 terms at x = 4.5, mpmath recount) | about 75% of the measured count | 208.1 | about 1.3x |
| P(2.5, 1.667) | the series as now (45 terms at eps^1.5; 1,155 ops measured); the step term as now (1,873 measured); the shape constant by shifting to 20 (17 two-word multiplies) and 18 Stirling terms at 1e-40 (table below) in two words, about 825 to 2,000 ops; setup 122 | about 3,975 to 5,150 | 12,293 | 2.4x to 3.1x |
| payment | 1.005^360 by squaring in two words: 8 squarings and 4 multiplies = 12 two-word multiplies of 9 operations (the `dw.mul` count); 9 one-word operations for the formula | about 117 | 127 | 1.09x |

Stirling terms needed for 1e-40, after shifting the argument to Y (`B_{2K+2}` bound):

| Y | 15 | 20 | 25 | 30 | 40 | 48 | 80 |
|---|---|---|---|---|---|---|---|
| K | 33 | 22 | 18 | 16 | 14 | 13 | 11 |

At 1e-36 instead: Y = 20 needs K = 18.

Why a 1-ulp payment cannot use a one-word power: in repeated squaring the relative error doubles at each squaring
and gains one rounding, so a one-word 1.005^360 can be off by on the order of n·u. That is a derivation, not a
measurement. Two words are therefore sound, and payment's algorithm is close to minimal: the measured excess is
1.09x.

## Q5. Decompositions (`summary/decomposition.csv`)

Totals use identity-subtracted times on both sides, so they are a little larger than the table ratios above. In
every table, the factors multiply to the total.

**sin** (total 6,539x: 44,311 ns over 6.78 ns, measured):

| factor | design A (table) | design B (no table) | kind |
|---|---|---|---|
| dispatch (generic call over direct call) | 1.00 | 1.00 | measured on exp; the sin row is a direct call |
| floor: a sound decimal sin over Double sin | 35x (237 ns) | 56x (379 ns) | ESTIMATE |
| op-count excess (counted Wide ops over sound ops) | 8.2x | 4.3x | ESTIMATE (numerator measured) |
| per-op excess (211.8 ns per counted op over 11.9 or 10.0 ns per sound op) | 17.9x | 21.2x | ESTIMATE (numerator measured) |
| Wide bookkeeping the counters do not see (measured over reconstructed) | 1.28x | 1.28x | measured |

- The owner's type floor, the cost of a Decimal128 operation over a Double operation, **does not enter sin at
  all**. sin performs no Decimal128 arithmetic.
- The "sound decimal sin" cost is built from measured pieces:
  - 14 or 17 Fixed191 or Float192 steps at their measured unit costs;
  - plus the fixed cost the exp fast path pays, 120.7 ns: exp's measured time less its series and its multiplies.
    It covers the conversion in, the Ziv decision and the reduction.
- Largest factor: the representation. A Wide operation costs 60 to 300 ns, against 6 to 15 ns in Float192, so
  per-op excess is 18 to 21x. Op count is next, at 4.3 to 8.2x, and about 2x of that is the unused second series.
- The implementation's total excess over a sound design is about 117 to 187x (44,311 over 237 to 379 ns). The
  remaining 35 to 56x is the floor of a correctly rounded 34-digit result.
- Certainty:
  - The op counts and unit costs are measured. The sound-design cost is an estimate, and its range is set by the two
    designs.
  - The floor is the least certain factor, because no such sin exists to time. The exp fast path, which does exist,
    is measured at 46x Double, which supports the 35 to 56x range.

**payment(250000, .005, 360)** (total 199.7x: 2,462 ns over 12.33 ns, measured):

| factor | value | kind |
|---|---|---|
| dispatch: op list at generic decimal cost over specialized decimal cost | 1.40x | measured unit costs times counted ops |
| residual: measured over generic op list (the 86 ns `DoubleWordArithmetic` construction, loop overhead) | 1.04x | measured |
| type floor: op list at specialized decimal cost over the same list at Double cost | 18.5x | measured unit costs times counted ops |
| work: decimal's op list at Double cost over Double's own time | 7.44x | measured |
| of which, op-count excess (127 over 117) | 1.09x | ESTIMATE |
| of which, design (two-word squaring against one libm pow) | 6.85x | ESTIMATE (derived) |

Largest factor: the type floor (18.5x) times the two-word design (6.9x). Dispatch is 1.4x and excess is about 1.1x.
High confidence: every factor except the 1.09/6.85 split rests on measured unit costs and counts.

**P(2.5, 1.667)** (total 620.7x: 173,095 ns over 278.9 ns, measured):

| factor | value | kind |
|---|---|---|
| dispatch | 1.57x | measured unit costs times counted ops |
| residual: measured over reconstructed | 0.98x | measured |
| type floor | 12.4x | measured unit costs times counted ops |
| work: decimal's op list at Double cost over Double's time | 32.4x | measured |
| of which, op-count excess | 3.1x (2.4x to 3.1x) | ESTIMATE |
| of which, design | 10.5x | ESTIMATE (derived) |

The design factor here includes Double's tabulated shortcut, which decimal lacks.

Largest factor: the work ratio (32x). The single largest measured component of it is `stirlingRemainderWord`, at 59%
of the time and 63% of the operations, for a constant that depends only on the shape. Then the type floor (12x),
then dispatch (1.6x). The op-count/design split is an estimate. The part times are measured.

## Q6. Where optimization would pay (ranked; no code)

**Money core**

1. **Stop recomputing powers per period.** This covers `interestPayment`, `principalPayment`, `cumulativeInterest`,
   `npv`, `irr` and the schedules.
   - The measured 360-period schedule is 222,006 ops and 4.44 ms. Each call recomputes `payment` (a 360th power) and
     a power to the period.
   - Lever: fused loops and recurrences. For the balance, B_k+1 = B_k(1+r) − PMT in two words. For npv and irr,
     Horner in v = 1/(1+r), with f and f' in the same pass.
   - ESTIMATE: about 20x on the schedule and on `cumulativeInterest(1...360)`, about 3x on npv, 3 to 5x on irr.
   - Before it ships:
     - an error analysis of each recurrence, since its error grows with n, while the closed form's does not;
     - fixtures against an independent oracle at 50 digits, with tolerances measured, not chosen;
     - Excel parity rechecks.
     - It also changes Double results, which share the generic code, so the Double bit sweep must be re-baselined.
2. **A decimal-specific power.** (1+r)^n in Float192 (multiply 5.6 ns), against two-word decimal (multiply
   129 to 163 ns), rounded once by Ziv, with the current two-word squaring as the fallback.
   - ESTIMATE: payment from 2.46 µs to about 0.3 to 0.5 µs.
   - Before it ships:
     - a Float192 error bound for squaring (about 2n·2^-191 relative);
     - an expm1/log1p form where n·r is small and (1+r)^n − 1 cancels;
     - an API decision, because BusinessMath cannot import BusinessMathDecimal and so needs a customization point
       on a protocol.
3. **Build `DoubleWordArithmetic<T>()` once.** Measured at 86 ns per construction, with 20 per npv call: 1.7 µs, or
   7.7% of npv, and 3.5% of payment.
   - Lever: hoist it out of the loops or pass it in.
   - Before it ships: a pure refactor, so the bit sweep must show identical results.
4. **Specialization** (`@inlinable` so clients specialize; `@_specialize` for `RealDecimal128` is impossible
   without a dependency).
   - Measured dispatch ceiling: 1.40x on payment, 1.57x on P, 1.27 to 1.66x on two-word operations.
   - Before it ships: bit identity (the operations are correctly rounded, so it is expected) and a resilience/ABI
     review.
5. **bondPrice.** 21 decimal pow calls at about 1.9 µs each, in the Fixed38 path.
   - Lever: a discount-factor recurrence, with one pow for the stub, or a faster pow (see special functions,
     item 5).
   - Before it ships: an error bound for the recurrence and Excel parity.

**Special functions**

1. **sin, cos, tan, atan, gamma: a Float192 fast path with Ziv, keeping Wide as the fallback.** This is the pattern
   exp, log, logGamma and erf already use.
   - ESTIMATE: sin from 44 µs to 0.24 to 0.38 µs; gamma from 126 µs to about 1.8 µs, through exp(logGamma).
   - An interim step inside Wide: sum only the series the quadrant needs. That halves the counted ops for sin and
     cos, since about half are the unused series. tan needs both.
   - Cache the parsed 2/π constant (`WideTrigonometry.swift:159`, parsed on every reduction; a reduction measured
     2.2 µs as a unit).
   - Before it ships:
     - a derived error bound per kernel, as was done for exp, and the reduction's worst case;
     - bit identity with the current outputs on the committed mpmath sweeps (both are correctly rounded, so any
       difference is a bug).
2. **Wide itself.** 60 to 300 ns per operation, from array allocation in every operation.
   - Lever: fixed-size inline limbs. ESTIMATE: 5 to 20x on everything that falls back to Wide, which today is gamma,
     the trigonometric functions, atan, the larger expm1, and every Ziv fallback.
   - Before it ships: a differential test for bit identity. The arithmetic is deterministic integer arithmetic, so
     results must be exactly equal.
3. **P, Q and the incomplete beta: the shape constant.**
   - Measured: 71% of P's time, 59% of it in `stirlingRemainderWord`, which shifts 3 to 40.
   - Lever: shift to about 20 and use a Stirling series (ESTIMATE 2.4 to 3.1x fewer ops for P), or cache it per
     shape (the library already has `preparedShape` for solvers), which saves the measured 71% for repeated-shape
     calls.
   - Before it ships: a two-word error analysis of the new remainder, and fixtures against mpmath.
4. **erf.**
   - Lever: replace the per-term Float192 divide-by-small. By reconstruction it costs 20 ns times 58.6 terms, about
     1.17 µs of 2.66 µs. Use a table of 1/(2n+1) and a Fixed191 multiply-add, and use the continued fraction from
     about x = 4.
   - ESTIMATE: about 2x.
   - Before it ships: re-derive the 179-bit bound.
5. **pow (Fixed38).** The exponential series is unreduced, 40 to 57 terms, each with a 256-by-128-bit division.
   `pow(x, Int)` squares in Decimal128 and then discards the result when it is inexact.
   - Lever: argument reduction with squarings, or build pow on the Float192 log and exp fast paths (0.29 µs each).
   - ESTIMATE: 2 to 3x.
   - Before it ships: an error bound that carries y·log x amplification into the Ziv decision.

## What this could not determine

- The Double operation counts of glibc's sin and pow. The libm internals were not instrumented, so "Double's work"
  enters only as its measured time.
- DecimalAnnex's own internals: why its multiply is 3x its add, and what its sqrt does. They were not read. Its
  per-operation costs are measured, but not explained.
- The arm64 behaviour: the two-word fused product, and any of these numbers on the Mac. Nothing was timed on the
  Mac, by instruction. The owner's 76 to 90 µs figure for sin is not reproduced here; Starscream gives 44.3 µs.
- Effective add and effective subtract as separate costs, and sqrt as a row of its own. sqrt is inferred as
  (sqrt + add) − add.
- Whether the Ziv fallback is ever taken outside the 16 exp and log points, the 8 erf points and the 6 logGamma
  points counted. For those, the fast path decided every time.
- Double's real operation count for P(a, x). `Counted<Double>` cannot take the `as? Double` path, so its 10,927 is
  not what Double runs.
- Every "sound" figure, by construction. Each is labelled ESTIMATE.
- `check` (`raw/check-1.csv`) shows one row whose counted Double answer differs from the plain answer in 1 of 3
  points: `nonCentralTCDF.leftSmallDelta`. That row is outside this study, and it is reported, not investigated.
