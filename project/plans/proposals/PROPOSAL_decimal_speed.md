# Proposal: Making `RealDecimal128` fast

**Date:** 2026-12-21
**Status:** Phase 2 implemented for five functions (`exp`, `log`, `logGamma`, `erf`, `erfc`) on 2026-12-21, branch
`agent/fast-path`; measured against this document's predictions in section 18. Phase 1 (option H), `gamma`, `erfc` from 6
up, and phases 3 to 5 are not implemented. Reviewed independently on 2026-12-22 (no wrong result, no false bound; the test
gap it found is closed: `DECIMAL_READINESS.md`, "Review of the fast paths"). Not yet run on Linux. The owner settled open question 1: a fast result is the correctly rounded value,
and where that differs from today's last digit the change is recorded. The rest of this document is the proposal as written.
**Scope:** `Sources/BusinessMathDecimal` (the functions), `Sources/BusinessMath/Statistics/SpecialFunctions` and
`Sources/BusinessMath/Statistics/Probability Distribution/Beta Distribution` (the solvers that call them), and the
`decimal-sweep` tool (measurement).
**Base:** `f7df6b09` (main, after conformance batch 3).
**Master Plan Reference:** the 3.0.0 gate (`RealDecimal128`), "speed" item recorded in
`project/plans/DECIMAL_READINESS.md`, section "Speed: `Double` against `RealDecimal128`".

The owner named four options: (a) a roughly 40-digit fixed-width fast path with a proven error bound and a Ziv-style
fallback, (b) solvers seeded in `Double` and finished in decimal, (c) inline storage for `Wide`, (d) cheaper
per-function methods. They are designed together below. **The measurements contradict the premise in four places
(section 2.4), and the proposal adds one option the owner did not list (H, hoist the repeated `logGamma`), because it
is the largest single saving and costs almost nothing.** Read section 2.4 before the design.

---

## 1. Objective

Make the 34-digit decimal type fast enough that the Swift side of the 56-family sweep, the decimal tests and the
solvers stop being the thing everyone waits for, **without** lowering accuracy anywhere the sweeps measure it. Numbers
the proposal commits to, each defended in section 5:

| Target | Today | After phases 1 to 3 | Basis |
|---|---|---|---|
| `logGamma`, `erf`, `erfc`, `sin` ... (13 `Wide` functions) | 40 to 265 microseconds | 0.5 to 4 microseconds | prototype multiply, op counts |
| `inverseRegularizedIncompleteBeta` | 7.6 ms | about 0.25 ms | allocation counts, section 2.3 |
| Swift CPU of the 56-family sweep | 508 s | 60 to 90 s | per-family CPU, section 2.5 |
| Accuracy (`compare_sweep_outputs.py`) | baseline | no row loses more than 0.5 digit | gate G1 |

## 2. Motivation and measurements

### 2.1 How this was measured

Everything below is reproducible from `f7df6b09` with `swift build -c release --product decimal-sweep` (Swift 6.4.3,
Apple M1 Max, macOS 27.2.1).

**Honest caveat first: the machine was not quiet.** Load average was 40 to 230 on 10 cores for the whole session (other
sessions building). Wall-clock nanoseconds taken here are inflated 1.3x to 3x and noisy (the `Double` column of
`decimal-sweep bench` even moved by 10x). So:

- **Time baselines are the committed quiet-machine figures** from `DECIMAL_READINESS.md` (2026-12-09, three runs, spread
  1.5%). A rerun of the same `bench` here (load 200) gave exp2 102 us, erf 172 us, logGamma 264 us, inverseBeta 33 ms: the
  same ordering and ratios, larger spread. It is kept in this document only as a sanity check.
- **Allocation counts are exact** and load independent (a `malloc`/`calloc`/`realloc` interposer, `DYLD_INSERT_LIBRARIES`,
  counting calls inside a loop of the public `RealDecimal128` function).
- **Profiles** are `sample(1)` stack samples of a loop of one public function, grouped by where the top frame is. They are
  fractions of CPU, which survive load much better than elapsed time.
- **CPU seconds** (`/usr/bin/time -p` user time) are used for the family sweep. They are not exact under SMT contention
  but are far steadier than wall time.
- Ratios between two things measured in the same minute (UInt128 multiply against UInt128 divide, a prototype against
  `Fixed38`) are valid; absolute nanoseconds of those are inflated and are labelled.

The harnesses are throwaway and live outside the repository: a malloc counter dylib and a Swift executable depending on
the package by path (`micro`). If the owner wants them kept, phase 0 promotes them (an allocation count needs an
interposer on Darwin and `LD_PRELOAD` on Linux).

### 2.2 Baseline: the 28 functions

Quiet-machine nanoseconds per call (committed, `decimal-sweep bench`, 64 rows per operation drawn at **ordinary**
arguments: the bench states that it does not time extremes where the functions take longer). Allocations per call are
measured here (one argument each; `Wide` functions only, the others allocate nothing).

| Function(s) | Path today | Decimal ns | `Double` ns | Allocs/call |
|---|---|---:|---:|---:|
| `+` `*` `/` `sqrt` | DecimalAnnex `Decimal128` | 6, 16, 28, 22 | under 0.3 | 0 |
| `hypot` | `Decimal128`, `sqrt` of a sum of squares | 157 | 1.6 | 0 |
| `exp`, `exp10` | `Fixed38` (UInt128, 38 digits) | 1,970, 1,962 | 2.3 | 0 |
| `expMinusOne` (below 0.5) | `Fixed38` | 1,558 | 2.7 | 0 |
| `log`, `log(onePlus:)`, `log2`, `log10` | `Fixed38` | 2,268, 2,986, 2,307, 2,202 | 2.7 to 4.0 | 0 |
| `pow`, `pow(x, 7)`, `root(x, 3)` | `Fixed38` | 4,958, 5,103, 5,113 | 2.4 to 8.8 | 0 |
| `sinh` `cosh` `tanh` | `Fixed38` | 1,607, 1,735, 2,134 | 3.5 to 3.9 | 0 |
| `asinh` `acosh` `atanh` | `Fixed38` | 2,511, 2,415, 2,449 | 4.5 to 6.0 | 0 |
| `expMinusOne` (0.5 and up), `exp2` | `Wide` (100 digits) | 39,224, 39,649 | 2.2 to 2.7 | 424, 419 |
| `erf`, `erfc` | `Wide` | 166,137, 175,116 | 10.4 to 10.9 | 1,631, 1,639 |
| `gamma`, `logGamma` | `Wide` | 223,889, 264,934 | 11 to 25 | 2,306, 2,660 |
| `sin`, `cos`, `tan` | `Wide` | 87,696, 87,649, 93,791 | 2.9 to 4.4 | 857, 859, 907 |
| `sin` at 1e20 | `Wide`, reduction by 2/pi | 87,564 | 6.0 | 1,017 |
| `asin`, `acos`, `atan`, `atan2` | `Wide` | 100,380, 121,285, 95,152, 103,948 | 3.5 to 5.8 | 1,151, 1,081, 1,114, 1,137 |

Three groups, not one: **cheap** (arithmetic, 6 to 160 ns), **mid** (16 `Fixed38` functions, 1.5 to 5 us, no allocation),
**expensive** (13 `Wide` functions, 40 to 265 us, 400 to 2,700 allocations per call).

### 2.3 Baseline: the solvers and what they are made of

| Operation | Decimal ns (quiet) | Allocs/call (measured) | Reading |
|---|---:|---:|---|
| `regularizedLowerIncompleteGamma`, a in 1 to 50 | 263,333 | 2,660 | **exactly one `logGamma`** (265 us, 2,660 allocs) |
| `regularizedIncompleteBeta`, a, b in 1 to 20 | 785,403 | 8,186 | **three `logGamma`** (3 x 2,660 = 7,980 of 8,186 allocations) |
| `inverseRegularizedLowerIncompleteGamma` | 3,133,610 | 29,456 | 11 forward evaluations, each one `logGamma` |
| `inverseRegularizedIncompleteBeta` | 7,611,671 | 73,675 | about 9 forward evaluations, each three `logGamma` |
| `normalCDF` | 138,000 | 1,461 | one `erfc` |
| `Bond.yieldToMaturity`, `AmortizingBond.yieldToMaturity` | 1.73 ms, 3.59 ms | n/m | 1.7x and 1.4x `Double`: already near parity |
| `bondPrice` (21 `pow`), `npv`, `irr` | 62.9 us, 61.7 us, 611 us | n/m | 9.8x, 18x, 19x `Double` |

`regularizedIncompleteBeta` does its continued fraction in plain `Decimal128` arithmetic (about 20 us) and then forms the
prefactor `exp(a ln x + b ln(1-x) - logBeta(a, b))`; `logBeta` is `lgamma(a) + lgamma(b) - lgamma(a + b)`. The
inverse recomputes `logBeta` on **every** iteration (`betaIterationError` calls the public forward function, which has
no way to be handed the constant) even though the inverse already computed it once for itself. Same for the gamma
inverse: `logGammaPrefix` calls `logGamma(a)` on every iteration, and `a` never changes.

### 2.4 Where the time goes (profiles) and where the premise is wrong

**Inside a `Wide` function** (`sample`, loops of `logGamma`, `erf`, `sin`; percent of samples at the top of the stack):

| Where | `logGamma` | `erf` | `sin` |
|---|---:|---:|---:|
| Swift runtime (`swift_allocObject`, refcount, **generic-metadata cache lookups for `[UInt32]`/`[UInt64]`**) | 35.5 | 37.9 | 34.3 |
| `malloc` / `free` | 29.1 | 20.6 | 26.0 |
| `Natural.multiplied(by:)` limb loop (the arithmetic) | 26.3 | 22.4 | 22.0 |
| Other `Wide` / `Natural` code (add, shift, divide-by-small) | 7.9 | 14.5 | 13.7 |

(An earlier run with the counting interposer loaded shows the same split with malloc inflated to 35%, so the
interposer is not what is being measured.) **Allocation and runtime overhead is 58 to 65% of the time; the arithmetic is
22 to 26%.** Each `Natural` multiply allocates a `[UInt64]` scratch array, then `map`s it to a `[UInt32]`; each add
allocates, each `shiftedRight` allocates, each `rounded()` allocates.

**Inside the family sweep's slow paths** (inclusive percentages from `sample`, whole `decimal-sweep family X` run):

| Family | Share inside `logGamma` | Other |
|---|---:|---|
| Beta (and Pert, BetaGeneralised, BetaSubjective, T, F, StudentT by the same route) | 96% (`Wide.ln` 65%, `Wide.exp` 54% of the total) | continued fraction 0.8% |
| ChiSquared (and Gamma, Erlang) | 53% | rest is the gamma series in `Decimal128`, 87% of samples touch DecimalAnnex arithmetic |
| Poisson | 97% | `cdf` 98.7%, `quantile` 1.3% |
| InverseGaussian | 0% | 98.7% in `erfc`, via `normalCDF` |
| MomentFit | 0% | `sin` 27%, `exp` 18%, `erf` 9% |

**The four places the measurements contradict the premise:**

1. **(b), seeding solvers in `Double`, is not where the solver time goes.** The forward functions are essentially all
   `logGamma`. The inverse beta is about 9 forward evaluations because the iteration starts at the distribution's mean
   (Newton with a bracket); a `Double` seed would cut that to 2 or 3, a 3x saving. But hoisting the constant `logBeta`
   out of the loop (option H, below) cuts the same 7.6 ms to about 1.0 ms (7.5x), changes no digit, needs no
   `Double` round trip and no new protocol, and applies to the `Double` path too. **After H, (b) buys 11% on beta**
   (0.8 ms for the one remaining `logBeta` plus 9 x 26 us, against 3 x 26 us); **it matters only once `logGamma` itself is
   cheap** (then 2.7x on top). Bond and amortizing yield are 1.4x to 2.7x of `Double` already (the `Double` version is
   itself 1 to 6 ms), so they are **dropped from (b)**.
2. **(c), inline storage, caps at about 2.5x and is mostly obsolete if (a) lands.** Allocation plus runtime is 58 to
   65%; remove all of it and the 22 to 26% arithmetic plus 8 to 15% logic remains: 2.5x to 3x. That is a 2.5x on 13
   functions. (a) is 50x to 100x on the same 13 and then the `Wide` path runs on well under 0.1% of calls (section 5.1).
3. **(a) already half exists, and its base is wrong.** `Fixed38` is a 38-digit decimal fixed-point on `UInt128`,
   used by 16 functions, **unproven** (documented errors 0.50 to 4.54 ulp, not correctly rounded) and **slow for a reason
   that is not the digit count**: `UInt128.multipliedFullWidth` is 1.8 ns but the `dividingFullWidth` that rescales by
   10^38 is 45 ns (both measured in one process at load 200, so read the ratio: **26x**). Exp's
   Taylor series is 40 terms x 47 ns, which is exactly its 2 us. A decimal fixed-point rescales by division; a binary
   one rescales by a shift. A 3-limb (192-bit) **binary** prototype multiplies in 8.5 ns and does `exp` in 215 ns,
   against `Fixed38` `exp` at 3,157 ns in the same minute (14.7x) and `Wide` `exp2` at 60,816 ns (283x). The right
   "~40 digit" path is binary, three 64-bit limbs, and it is **57** digits (23 guard digits), not 40; section 5.1 shows
   why a two-limb 38-digit path would fall back so often it is slower.
4. **The sweep's wall time is not all Swift.** Swift CPU for all 56 families is 508 s (8.5 minutes; section 2.5). The
   remaining families' Python oracle (mpmath at 120 digits plus 240-digit rechecks) is a third to three quarters of
   several families' CPU (Beta 72%, T 80%, Normal 67%, F 53%) and negligible for others (InverseGaussian 12%, Poisson under 1%). The "50 minutes" cannot be reduced below the oracle's
   share by anything in this proposal. The Swift part falls from 508 s to roughly 60 to 90 s of CPU (section 5.5); the
   sweep then costs about what mpmath and DecimalAnnex's arithmetic cost. Poisson is the exception that proves the
   rule: its Python oracle is under 1 s of its 173 s, so for it (and HyperGeometric) the Swift speed-up is the whole
   speed-up.

### 2.5 The 56-family sweep, per family

`decimal-sweep family <Name> 20261212 100` (500 cases, the sweep's canonical draw), user CPU seconds, one process each,
release build, load 40 to 230:

| Family | Swift CPU s | Share of 508 s | Oracle (Python) CPU s, measured |
|---|---:|---:|---:|
| Poisson | 172.9 | 34.0% | under 1 (total 172.7 including Swift) |
| HyperGeometric | 143.5 | 28.2% | not measured |
| InverseGaussian | 27.0 | 5.3% | 3.7 |
| NonCentralF | 16.6 | 3.3% | not measured |
| ChiSquared | 13.3 | 2.6% | 4.1 |
| BetaGeneralised | 12.7 | 2.5% | not measured |
| Pearson6 | 12.7 | 2.5% | 6.6 |
| MomentFit | 12.6 | 2.5% | not measured |
| Beta | 12.2 | 2.4% | 31.0 |
| Pert, StudentT, BetaSubjective, T | 11.4, 11.3, 11.2, 11.2 | 2.2% each | T 43.8 |
| F | 9.9 | 2.0% | 11.1 |
| Gamma, Pearson5, Erlang | 4.8, 4.5, 3.4 | 0.9%, 0.9%, 0.7% | Gamma 2.4, Erlang 1.3 |
| the other 40 families | 0.00 to 2.3 each, 28 s together | 5.5% | Normal 1.8, Cauchy 0.4 |

Two families, **Poisson and HyperGeometric, are 62% of all Swift CPU** and both are 97% `logGamma` (Poisson measured;
HyperGeometric not sampled, expected from its `lnFactorial` use, to be confirmed in phase 0). Ten families containing a
beta or gamma inverse are another 25%, 53% to 96% `logGamma`. InverseGaussian (5.3%) is all `erfc`. So **`logGamma`
alone is about 80% of the sweep's Swift CPU and `erfc` another 5%.**

### 2.6 Test suite time: what was and was not measured

- **macOS CI does not build the decimal target at all** (`Package.swift`: `#if compiler(>=6.4)`; the macOS job runs Xcode
  26.6 = Swift 6.3.3). Its 593 s test run, which has little headroom under `timeout-minutes: 30`, is unaffected by anything
  here. Decimal speed matters for **Linux CI** (Swift 6.4.2, 440 s whole run, job 21 minutes) and for the **local
  pre-commit gate** (full suite, 11 to 25 minutes a commit per `HANDOFF.md`).
- **Not measured: per-suite decimal test time.** Swift Testing runs suites concurrently in one process and the CI logs
  report each suite's end time since the run began (every suite reads 431 to 593 s), so the logs cannot attribute time. The
  HANDOFF record is the best available: the moment-fit termination test was 304 s in a debug build before it was cut to
  2.2 s, the decimal band test 45 s down to 15 s. Phase 0 measures this properly: `swift test --filter` per decimal suite,
  serially, on a quiet machine, debug build (as CI), with `--enable-xunit-output`.
- Because the tests run in **debug**, the hot loops are 10x to 30x slower there than in release, and **inline storage and
  a binary 3-limb type matter more in debug** (no inlining, no stack promotion). Phase 0 therefore times the tests in
  debug as well as release.

## 3. Proposed architecture

No public API changes. Everything below is `internal` to `BusinessMathDecimal` except the internal overloads that the
solvers use (internal to `BusinessMath`, module-private).

**New files**

- `Sources/BusinessMathDecimal/Float192.swift`: the working number (section 4.1).
- `Sources/BusinessMathDecimal/Float192Functions.swift`, `Float192Trigonometry.swift`, `Float192Special.swift`: `exp`,
  `ln`, `sin`/`cos`, `atan`, `erf`, `lnGamma` on `Float192`, each with its error bound as a named constant.
- `Sources/BusinessMathDecimal/ZivRounding.swift`: the conversion `Float192` with radius to `Decimal128?`.
- `Sources/BusinessMathDecimal/Float192Constants.swift`: generated (`Scripts/reference-fixtures/generate_float192_constants.py`,
  mpmath 1.4.1 at 130 digits, header says do not edit), like `WideConstants.swift`.
- `Tests/BusinessMathTests/Support/Float192Tests.swift`, `ZivRoundingTests.swift`, `FastPathDifferentialTests.swift`;
  fixtures `Fixtures/float192Operations.json` (operands and exact results from Python integers) and
  `Fixtures/decimalFastPath.json` (hard cases, section 7).
- `Sources/DecimalSweep/ZivDifferential.swift`: `decimal-sweep ziv <function> <seed> <count>` prints, for each drawn
  argument, the fast result, the `Wide` result and whether the fast path accepted; the differential gate reads it.

**Modified files**

- `DecimalMath.swift`, `DecimalMath+Special.swift`, `WideTrigonometry.swift`: each function becomes
  `if let fast = FastPath.f(x) { return fast }` before its present body. The present body is **not edited** and is the
  fallback.
- `regularizedIncompleteBeta.swift`, `regularizedLowerIncompleteGamma.swift`, `inverseRegularizedIncompleteBeta.swift`,
  `inverseRegularizedLowerIncompleteGamma.swift`: option H (section 4.5).
- `Benchmark.swift` / `BenchmarkOperations.swift`: add rows for the harder arguments (section 7.3).

**Module placement:** `BusinessMathDecimal` (depends on swift-numerics and DecimalCore only, as now). No new dependency.

## 4. Design

### 4.1 The number: `Float192`

```
struct Float192: Sendable {
    var negative: Bool
    var exponent: Int32      // value = 0.m * 2^exponent, m normalised (top bit of limb 2 set) or zero
    var limb0, limb1, limb2: UInt64   // little-endian significand, 192 bits
}
```

A value type with no heap storage (it is three words and a flag). Operations are named methods (`multiplied(by:)`,
`added(to:)`, `subtracting`, `dividedBy(small:)`, `reciprocal()`), **not** operators, so no generic-looking expression
reaches the type checker (section 8, risk on CI).

**Operation contracts** (these are what the proofs use; each is tested exhaustively against `Natural`, which is already
an exact reference, and against Python integers). Let `u = 2^-190`. Results are formed by truncation (round toward
zero), so every error is one-sided, which is what makes the proof short.

| Operation | Contract |
|---|---|
| `multiplied(by:)` | result = exact x (1 - delta), 0 <= delta < 2^-190 = u (nine 64x64 partial products, low 192 bits dropped; both significands are at least 2^191, so the product is at least 2^382 and one dropped unit is under 2^-190 of it) |
| `added(to:)`, same sign | 0 <= delta < 2^-191 |
| `subtracting`, exponents differing by more than 1 | 0 <= delta < 2^-191 relative to the **result**; one guard word and a sticky bit make this hold under cancellation to 192 bits |
| `subtracting`, exponents differing by at most 1 | exact (Sterbenz, in limb arithmetic) |
| `dividedBy(small: UInt64)` | 0 <= delta < 2^-191 |
| `reciprocal()` | Newton from a `Double` seed, 3 steps, last step verified by a multiply: delta < 2^-188 |
| conversion from `Decimal128` | exact for coefficients (113 bits); times a power of ten from a 192-bit table, delta < 2^-190 |
| constants | each rounded to nearest at 192 bits: delta <= 2^-192 |

### 4.2 The error bound: how it is proved and checked (answers the owner's first question)

**What bound.** For each fast function `f` and each argument region R (a finite list per function, written in the doc
comment and as a `static let regions`), a constant `relativeBound_f,R` such that, for every `Decimal128` argument in R,
the fast value `y` satisfies `|y - f(x)| <= relativeBound x |f(x)|`. The bound is a **relative** one because the
result is a float.

**How it is proved.** By forward error analysis with the contracts of 4.1, written out in the function's doc comment
as a short derivation. Worked example, `exp` (the same shape serves `exp2`, `sinh`, `cosh`, `expMinusOne`):

1. `k = round(x / ln 2)` as an exact integer from `Double` arithmetic (`+ - * /` only; no `libm`, so the choice is the same
   on macOS and Linux; a wrong `k` by one is harmless, it only makes `|r|` up to `ln 2` instead of `ln 2 / 2`).
2. `r = x - k L`, `L` = ln 2 at 192 bits (delta <= 2^-192, so absolute error in `kL` <= `|k| 2^-192`). With `|x| <= 2^12`
   (`|k| <= 2^13`), absolute error of `r` is <= 2^-179. The relative error of `e^r` equals the absolute error of `r` (it is
   the derivative of `ln e^r`), so this contributes <= 2^-179.
3. `s = r / 64` (exact, an exponent change), `|s| <= 0.0109`. The Taylor sum to degree 20 has truncation
   `s^21 / 21! < 2^-198`. Horner: 20 multiplies and 20 adds, each relative error < 2^-190, and the Horner recurrence keeps
   all terms positive, so the accumulated relative error is **at most 40 x 2^-190 < 2^-184.7**.
4. Six squarings to undo the /64. Squaring doubles a relative error and adds one rounding: `e_{j+1} <= 2 e_j + 2^-190`,
   so `e_6 <= 64 e_0 + 63 x 2^-190 < 2^-178.7 + 2^-184 < 2^-178.5`.
5. Total `<= 2^-178.5 + 2^-179 < 2^-177.5 = 3.7e-54`. **Declared: `relativeBound_exp = 2^-177` = 5.2e-54.**

That is 53 digits against the 34 needed: **19 guard digits.**

**How it is tested** (three layers, all in the commit that adds the function):

- **Contract tests.** Every primitive against `Natural`/Python-integer arithmetic on 10^7 random operand pairs plus every
  carry pattern (limb values 0, 1, 2^63, 2^64 - 1 in all nine positions), asserting each contract inequality exactly.
  This is what makes step "each op has error < 2^-190" a theorem and not an assumption.
- **A tracked run.** `Float192Tracking` instantiates the **same algorithm source** over a second type that carries
  `(value, relativeBound)` and applies the contract of each operation to the bound. The test runs it on 10^6 draws per
  function per region (SwiftDeterminism, seed in the file) and asserts that the tracked bound is no larger than the
  declared `relativeBound_f,R` (so the analytic constant is a true upper bound over everything drawn) **and** that the
  exact value (mpmath at 120 digits, a committed fixture, generated by a committed script from `decimal-sweep` draws)
  lies inside `value x (1 +- bound)` for every draw (so the contracts are not secretly wrong). The tracking type is
  test-only; the algorithm is written once as generic over a small protocol `Float192Arithmetic` whose methods are all
  named (`multiplied(by:)` ...). The generic is instantiated at two concrete types and is never called with
  an expression, so there is no type-check hazard.
- **Dense and exhaustive checks.** Per function: 10^7 draws from the sweep's regions (sweep seed 20261209 for
  functions, 20261211 solvers), every argument of 1 to 4 significant digits in the region (exhaustive for the
  short decimals the sweep calls "short decimals"), every power of ten and every integer in range, and the exactly-
  representable-result cases (`exp(0)`, `log(1)`, `sqrt` squares, `pow(10, n)`, `root(8, 3)`, `sin(0)`).

### 4.3 The Ziv test and why the output stays bit-identical

For a fast value `y` (a `Float192`) and bound `b`: compute the interval `[y(1 - b), y(1 + b)]` (two multiplies), convert
each endpoint to a 34-digit decimal with round-half-even (`ZivRounding`: scale by a table power of ten chosen from the
leading `Double`, take the 128-bit coefficient and the discarded remainder, so each rounding is exact), and
**accept iff both endpoints give the same `Decimal128`**. Rounding is monotone, so the true `f(x)` rounds to that same
value: **an accepted result is the correctly rounded 34-digit value, with no assumption.** Otherwise the function returns
`nil` and the caller runs the present `Wide` (or `Fixed38`) body unchanged.

**Where the output equals today's, and where it does not.**

- **The 13 `Wide` functions: bit-identical wherever today's output is correctly rounded.** Today's output is the 100-digit
  value rounded once; the sweeps measured every one of them as correctly rounded in every argument sampled (worst error
  0.499984 to 0.499995 ulp, 10,000 arguments each, plus the committed 3,885-case fixture), and `Wide`'s own error is
  about 10^-97 so a misrounding is a probability of about 10^-63 per call. An accepted fast result equals the correctly
  rounded value; a fallback **is** today's code. So the two agree except where today's is wrong, which no sweep has found.
  The gate is zero differences in 10^7 draws per function (section 6), and every difference is investigated with a
  240-digit oracle before anything else is said.
- **The 16 `Fixed38` functions: not bit-identical, deliberately and in one direction.** Today they are *not* correctly
  rounded (documented worst error: `exp` family 0.50, `log` 0.63, `log2` 0.74, `log(onePlus:)` 0.84, `log10` 0.999,
  `pow`/`root`/`tanh` 1.5, `acosh` 3.0, `atanh` 3.5, `asinh` 4.54 ulp). The fast path returns the correctly rounded value,
  so wherever it differs from today's, **today's was the one that was wrong**: the new error is at most 0.5 ulp, never
  larger than the old. **Measured now** (`sweep_decimal_functions.py`, seed 20261209, 10,000 arguments each, mpmath 120
  digits, run for this proposal): the share of arguments whose 34-digit result is **not** the correctly rounded one
  (the column `>0.5`) is `exp` 1 in 9,773, `exp10` 1 in 10,000, `sinh` and `cosh` 0, `tanh` 0.4%, `log` 1.3%,
  `log(onePlus:)` 2.1%, `log2` 4.5%, `log10` 5.4%, whole-number `pow` 13.6%, `root` 14.6%, `asinh` 14.5%, `pow` 16.7%,
  `acosh` 18.3%, `atanh` 20.8% (of which 10% are more than a whole unit wrong). **So the correctly rounded path changes
  the last digit of about one call in six for the six worst functions.** That is an accuracy improvement and also a change of
  output for the 16 functions that the sweeps, fixtures and any downstream pin have seen since 2026-12-09.
  **This is a decision for the owner** (section 17): the alternative is to leave the 16 on `Fixed38` and give up their 5x
  to 15x. The five that are already almost correct (`exp`, `exp10`, `expMinusOne`, `sinh`, `cosh`) change at most one call
  in 10,000 and can be done without much debate.
- **Pinned tests.** Any test or fixture that pins a `Fixed38` function's current last digit at a misrounded argument
  will fail and must be regenerated from mpmath, never from the new code (`correct_answers.md`). The differential report
  lists them in advance (phase 4).

**Why the fallback is rare, and why that has to be measured anyway.** The probability a given argument is not decided is about
`2 b / (relative spacing of 34-digit decimals)`; relative spacing is 10^-34 to 10^-33, mean about 3 x 10^-34. For `exp`
above, `b = 5.2e-54`, so the probability is about **3.5e-20**. For the worst function (`gamma` with a 45-factor shifted
product, `b` about 2^-170 = 6.7e-52) it is still about 5e-18. **So the fallback fires essentially only on exactly-representable and
exactly-halfway results**, which the table-maker's argument says exist (`exp(0) = 1`, `pow(2, 10)`, `sqrt`-like roots) and
which the exactly-representable test list plants. Cases that are hard but not exact exist at 10^-34 relative distance from
a midpoint, which a 10^-54 bound still decides. The decision logic is exercised in tests by a seam, `ZivRounding.testingBound`,
that inflates `b` to 10^-36 (0.4% fallback) and 10^-33 (about 100%): both must still give today's output, which tests the
branch without needing a hard case.

**Why 192 bits and not 128.** With a two-limb, 38.5-digit significand the unit roundoff is 2^-126 and a 20-operation
function has `b` of about 2^-118 = 3.0e-36; the fallback probability is about 2% for `exp` and the 80-factor `gamma` is
undecidable. At a fallback cost 100x the fast path, 2% fallback already doubles the average cost and 10% makes the
"fast" path slower than `Wide`. **Gate: if a function measures fallback above 1% on the sweep's regions, it moves to
four limbs or stays on `Wide`** (section 9, cut lines). 3 limbs is chosen because it leaves 17 to 20 digits of margin
over the worst `b` so the fallback does not need tuning.

### 4.4 Option (d) folded in: per-function methods chosen from the bound

The methods change from "100 digits, then round" to "the fewest terms that put the truncation below 2^-198, given the
region", with the term count written next to the bound it comes from (a unit test recomputes each count from mpmath
and fails if a constant is larger than needed by more than 2, or smaller than required):

| Function | Today (`Wide`, 100 digits) | Fast method at 192 bits | Operations (est.) |
|---|---|---|---:|
| `exp`, `exp2`, `exp10`, `expMinusOne`, `sinh`, `cosh` | `r/1024`, 30-term Taylor, 10 squarings | `k = round(x/ln 2)`, `r/64`, 20-term Horner, 6 squarings (4.2) | 26 mul |
| `ln`, `log`, `log2`, `log10`, `log(onePlus:)` | 2 Halley steps, each a full `exp` (60 muls) | 128-entry table of `ln c_i` and `1/c_i` for `m in [1, 2)`; `z = (m - c_i)/(m + c_i)`; atanh series, `|z| < 2^-8`, 14 terms | 20 mul, 1 reciprocal |
| `pow`, `root` | `Fixed38` `ln` then `exp` | `ln` then multiply then `exp`, `ln` carried to 192 bits (loses `log2 |y ln x|` bits, so region `|y ln x| < 2^16`) | 50 mul |
| `erf` (below 6) | positive Taylor series, up to 250 terms of 100 digits, then `exp(-a^2)` | same series, 192 bits, terms from the bound, then fast `exp` | 120 x (mul + small div + add) |
| `erfc` (6 and up) | continued fraction, 100 digits | same recurrence, 192 bits (positive terms, no cancellation) | up to 200 steps |
| `logGamma`, `gamma` | shift to 80 (80 muls), Stirling 40 terms at 100 digits, `ln y` by Halley | shift to 45 (45 muls; Stirling 24 terms reach 2^-198 at 45), fast `ln` | 45 + 24 + 20 |
| `sin`, `cos`, `tan` | reduction by 2/pi to just the digits the exponent needs, 100-digit Taylor | the same reduction (192 bits for `|x| < 2^20`, else fall back), 16-term kernel with a 32-entry table of `sin/cos(j pi/128)` | 20 mul |
| `atan`, `asin`, `acos`, `atan2` | argument halving, 100-digit series | 3 halvings, 16-term series at `|t| < 0.13`, constants at 192 bits | 25 mul |
| `sinh/cosh/tanh/asinh/acosh/atanh` | `Fixed38` | via fast `exp`, `ln` with the cancellation regions handled by `expMinusOne`/`log(onePlus:)` | 30 to 50 mul |

The fast path is restricted to regions where the bound holds (argument size, result size inside `1e-30` to `1e30`). Outside
them it returns `nil` and today's code runs. That is a feature: **the huge-exponent paths (`sin` at 1e6000, `exp` at 1e4, `logGamma` at 1e6000, subnormal results) are
the hardest and the most carefully tested today; they are not touched.**

### 4.5 Option H (added): hoist the loop-invariant `logGamma`

In `inverseIncompleteBetaRoot`, `logBeta` is computed once and then every iteration calls
`regularizedIncompleteBeta(x:complement:a:b:iterationLimit:)`, which recomputes `logBeta(a, b)` (three `logGamma`).
`inverseRegularizedLowerIncompleteGamma` likewise calls `regularizedLowerIncompleteGamma(a:x:)` whose `logGammaPrefix`
recomputes `logGamma(a)`. The change adds `internal` overloads that take the constant (`logBeta:` and `logGammaOfShape:`) and
makes the public functions call them with the value they would have computed. **For `Double`, `Float` and
`RealDecimal128` the arithmetic performed on each value is the same as today, so the results are identical bit for bit.**
This is gate H: `compare_sweep_outputs.py` between before and after reports **zero** rows moved, and the committed fixtures
need no change; for `Double` `DoubleSamplingPinTests` and the bit-pattern tests catch any slip.

One subtlety: when `x > (a + 1)/(a + b + 2)` the forward function recurses with the shapes swapped. `logBeta(b, a)` is
`lgamma(b) + lgamma(a) - lgamma(a + b)`; floating-point addition is commutative, so this equals `logBeta(a, b)` bit for
bit and a single hoisted value serves both orders (a test asserts it over the sweep's draws).

### 4.6 Option (b): solvers seeded in `Double`, restated and narrowed

Only for `inverseRegularizedIncompleteBeta` and `inverseRegularizedLowerIncompleteGamma` (and `MomentFit`'s shape solve,
to be profiled first), and **only after** `logGamma` is cheap (phase 2), because before that the saving on beta is 11%
(2.4). Mechanism: `internal protocol SolverSeeding { var seedValue: Double { get }; init(seed: Double) }`, conformed by
`Double`, `Float`, `RealDecimal128`; the generic functions test `T.self is SolverSeeding.Type` **once per solve** (not
per iteration). The `Double` solver (already 12.5 digits in the good regions, `DECIMAL_READINESS.md`) is run on the
`Double` inputs; the seed is **verified in the type** by two forward evaluations that bracket it
(`f(seed (1 - 4e-12)) < 0 <= f(seed (1 + 4e-12))`, the bracket test the tiny-root path already uses); then Halley (cubic)
steps finish: 12.5 digits to 37 to more than 34, so 2 steps and a convergence check. If the seed does not bracket (a
`Double` overflow, a tail, a large shape: the regions where `Double` has no answer) the present code runs unchanged.
**Not bit-identical**: the final iterate satisfies the same stopping rule but may differ in the last 1 to 3 ulps from
today's, so it is gated by `compare_sweep_outputs.py` (0.5 digit) and the committed quantile fixtures, not by equality.

### 4.7 Option (c): inline storage for `Wide`, as a contingency

If phase 2 is cut (section 9) or the fallback path turns out to run in a measurable fraction of calls, `Natural` gets
fixed capacity: `limbs` becomes `InlineArray<28, UInt32>` plus a count (12 limbs for 100 digits, 24 for a product,
4 spare), and `multiplied(by:)`, `adding`, `shifted*` work in place. `InlineArray` is in Swift 6.2; the repository's
floor for this target is 6.4, so it is available on every toolchain that builds the target (Linux 6.4.2 and local 6.4.3).
The expected gain is 2.5x to 3x (2.4, point 2) and it is bit-identical by construction (a refactor of storage; `Wide`'s
golden fixtures and the committed `decimalFunctions.json` must pass unchanged). It is **not** part of the recommended
path.

## 5. Expected speedup per option, with the evidence

### 5.1 (a) Float192 plus Ziv

Prototype (not a deliverable, scratch code, three `UInt64` limbs, fixed point with 160 fractional bits,
nine full-width multiplies, no dropped products): multiply 8.5 ns, `exp` (17-term Horner plus 6 squarings) 215 ns **at load 200**,
agreeing with mpmath to 4e-45 (it had only 17 terms; the production version has 20 and a bound of 5e-54). The same minute:
`Fixed38` `exp` 3,157 ns, `Wide` `exp2` 60,816 ns. A quiet machine will show all three smaller; the ratios, 14.7x and 283x,
are the evidence. Estimates for the production functions, each op priced at the prototype's multiply (8.5 ns, add 3,
small divide 12) and **assuming 2x of that for normalisation, bounds checks and the Ziv conversion (about 120 ns)**:

| Function | Today | Estimated fast path | Speedup |
|---|---:|---:|---:|
| `exp`, `exp10`, `sinh`, `cosh` (`Fixed38`) | 1.6 to 2.0 us | 0.25 to 0.4 us | 5x to 8x |
| `log` family (`Fixed38`) | 2.2 to 3.0 us | 0.3 to 0.5 us | 6x to 8x |
| `pow`, `root` (`Fixed38`) | 5.0 us | 0.7 to 1.0 us | 5x to 7x |
| `asinh` `acosh` `atanh` (`Fixed38`) | 2.4 to 2.5 us | 0.5 to 0.8 us | 3x to 5x |
| `exp2`, `expMinusOne` large (`Wide`) | 39.6 us | 0.35 us | 110x |
| `erf`, `erfc` | 166 to 175 us | 3 to 5 us | 35x to 55x |
| `gamma`, `logGamma` | 224 to 265 us | 2.5 to 4 us | 60x to 100x |
| `sin` `cos` `tan` | 88 to 94 us | 0.7 to 1.2 us | 75x to 130x |
| `asin` `acos` `atan` `atan2` | 95 to 121 us | 1.0 to 1.5 us | 70x to 100x |

The `Fixed38` rows are the least certain (5x to 8x rests on one prototype function) and the ones the owner may drop.

### 5.2 H (hoist)

Allocation arithmetic: `regularizedIncompleteBeta` is 8,186 allocations, of which 7,980 are the three `logGamma`.
Taking the continued fraction plus three transcendental calls at about 25 us per iteration (20 CF iterations x ~25
`Decimal128` ops x 28 ns plus 3 x 2 us), `inverseBeta` is 9 forward evaluations: **7.6 ms now,
0.8 ms (one `logBeta`) + 9 x 26 us = 1.0 ms after H, 7.5x**. `inverseGamma`: 11 evaluations, 3.13 ms now;
0.27 ms (one `logGamma`) + 11 x 25 us = 0.55 ms, **5.7x**. Single forward calls (`incompleteBeta`, `incompleteGamma`) do not
change. In the family sweep this helps the 10 families whose quantile iterates (Beta, Pert, T, F, ChiSquared ...): expected
`Beta` 12 s to about 4 s of Swift CPU (per case the family makes about 36 `logGamma`-equivalents, 27 of them in the
quantile; after H about 12); ChiSquared 13 s to about 8 s (53% is `logGamma`, 13 per case before, 3 after). It does **nothing** for Poisson and HyperGeometric (62% of Swift CPU), which call `logGamma` with a
different argument every time.

### 5.3 (b) Double seeds

On top of H the saving is the 6 to 8 forward iterations avoided: 9 x 26 us to 3 x 26 us = 0.16 ms of 1.0 ms (16%).
Once `logGamma` is 3 us: after (a) and H the beta inverse is 3 x 3 + 9 x 26 = 0.24 ms; with seeds 9 + 78 = 0.09 ms: 2.7x on top.
Not worth building before phase 2.

### 5.4 (c) inline storage

2.5x to 3x on the 13 `Wide` functions (58 to 65% of the time is allocation and runtime; fixed trip counts also let the compiler unroll the multiply loop,
which cannot be unrolled today because its limb count is a run-time value). Estimated at the high end because `Wide.+`
makes three allocations (`shiftedLeft` twice, `adding`) plus `rounded()`. In **debug** builds (the tests) the gain is larger.

### 5.5 Totals

| Scenario | `logGamma` | `inverseBeta` | Swift CPU of the 56-family sweep |
|---|---:|---:|---:|
| Today | 265 us | 7.6 ms | 508 s |
| H only | 265 us | 1.0 ms | about 440 s (Poisson and HyperGeometric untouched) |
| (c) only | about 100 us | about 3 ms | about 250 s |
| (a) only | 3 us | about 0.3 ms | about 80 s |
| H + (a) | 3 us | 0.24 ms | **60 to 90 s** |
| H + (a) + (b) | 3 us | 0.09 ms | 60 to 85 s (the quantile is no longer what is left) |

How the 60 to 90 s is built, family by family (Swift CPU after H + (a), from 2.5): Poisson 173 s at 97% `logGamma`, 60x
to 100x faster, about 5 to 8 s; HyperGeometric (same assumption, to be confirmed) about 5 to 8 s; InverseGaussian 27 s at
99% `erfc`, about 1 s; the beta group (Beta, Pert, T, StudentT, F, Pearson6, BetaGeneralised, BetaSubjective, 92 s) about
6 to 10 s after H and (a); ChiSquared, Gamma, Erlang, Pearson5 (26 s) about 8 to 12 s (the gamma series in
`Decimal128` arithmetic is untouched); NonCentralF 17 s about 8 s; MomentFit 13 s about 6 s; the other 40 families 28 s
about 20 s. **The floor is arithmetic this proposal does not touch** (`Decimal128` multiply 16 ns, divide 28 ns, in
DecimalAnnex), not the transcendental functions.

## 6. Acceptance gates

All gates are checked at the end of every phase that touches the function they name, and re-run before merging.

- **G1, accuracy.** `Scripts/reference-fixtures/compare_sweep_outputs.py BEFORE AFTER` exits 0 (no row loses more than
  0.5 digit) on all five outputs: `functions.txt`, `solvers_dec.txt`, `solvers_dbl.txt`, `families_dec.txt`, `families_dbl.txt`.
  **Stricter for H: zero rows move**, because H is bit-identical. For the `Wide` functions the expectation is zero rows
  move; for the 16 `Fixed38` functions rows move **up** (worst ulp falls) and a row that moves down is a defect.
- **G2, the differential.** `decimal-sweep ziv <function> 20261221 10000000` for every fast function over all the
  sweep's regions (and the exhaustive short-decimal lists) shows **zero** differences from the `Wide` result for the 13
  `Wide` functions; for the 16 `Fixed38` functions every difference has `|new - exact| <= 0.5 ulp` against mpmath 240.
- **G3, the proof.** For each function: the bound's derivation is in its doc comment; the tracked run's maximum is at most
  the declared constant over 10^6 draws per region; the declared constant is at most 2^-170 (51 digits, 17 guard);
  every primitive's contract test passes on 10^7 pairs plus the carry patterns.
- **G4, the fallback rate.** Measured per function over the sweep draws: at most 0.01% for the `Wide` functions. If a
  function exceeds 1% it does not ship on three limbs.
- **G5, speed.** Release `decimal-sweep bench`, three runs, quiet machine, each rewritten function at least 5x faster at
  its bench row (`Fixed38` group) or 30x (`Wide` group); `inverseBeta` and `inverseGamma` at least 5x after H. A function that
  misses is reverted to its present path, not shipped as a smaller win.
- **G6, the rest stays green.** The committed fixtures (`decimalFunctions.json` 3,885 cases, `decimalKernels.json`,
  `quantileRange.json`, ...) pass **unchanged** for H and the `Wide` functions; the full suite on Linux and local; the
  quality gate at 0 errors, 0 warnings (`--check all --no-cache`) with no suppression, no override, no baseline growth.
- **G7, platforms.** Differential run on Linux x86_64 (Chromedome or Starscream, the machine the 2026-11-29 platform
  check used, Swift 6.4.3; Linux CI is 6.4.2) and on macOS arm64 produce **byte-identical** `decimal-sweep ziv` output.
  Integer arithmetic only on the decision path (no `libm`), so this is a property of the design, and the gate checks it.

## 7. Test strategy

**Reference truth.** mpmath 1.4.1 at 120 digits (240 on any disagreement), the same oracle as every sweep; committed
generators in `Scripts/reference-fixtures/`, every draw from SwiftDeterminism (`decimal-sweep draws`), nothing unseeded,
no expected value computed by the code under test (`feedback_expectation_must_not_call_the_code`).

**Validation trace (inputs to the golden-path tests).** 34-digit correctly rounded values, from mpmath 1.4.1:

| Call | Exact value (45 digits) | Correct 34-digit result |
|---|---|---|
| `exp(1)` | 2.71828182845904523536028747135266249775724709 | 2.718281828459045235360287471352662 |
| `logGamma(0.5)` | 0.572364942924700087071713675676529355823647406 | 0.5723649429247000870717136756765294 |
| `erf(1)` | 0.842700792949714869341220635082609259296066998 | 0.8427007929497148693412206350826093 |
| `sin(1)` | 0.841470984807896506652502321630298999622563061 | 0.8414709848078965066525023216302990 |
| `gamma(5.5)` | 52.3427777845535201811490084924181936794901324 | 52.34277778455352018114900849241819 |

**Tests, in TDD order per function** (red first, shown red on the old code as the preamble requires):

1. `Float192Tests`: contracts of 4.1; `Natural` as the exact reference; carry-pattern table; 10^7 random pairs.
2. `FastPathDifferentialTests` (fixture `decimalFastPath.json`): for each function, the committed hard-case list (exact
   results, short decimals, regions' edges, arguments at 1 ulp from a region boundary, 1e-6000 and 1e6000 sentinels that
   must fall back) against mpmath; the inflated-bound seam to exercise the fallback branch (4.3).
3. `ZivRoundingTests`: half-way coefficients, ties-to-even, coefficient 10^34 (rounds up to the next decade), subnormal
   results (fall back), negative, zero.
4. The existing suites unchanged, plus `compare_sweep_outputs.py` runs recorded in `DECIMAL_READINESS.md`.
5. **Mutation check** for the proof: change one constant (a table entry, the Horner count, a reduction constant) and show the tracked-run or differential
   gate **fails**; a bound that cannot fail proves nothing (`feedback_tolerance_that_cannot_fail`).

**Performance tests assert nothing about time** (no timing in tests, as now). Timing is `decimal-sweep bench`, committed
output in `DECIMAL_READINESS.md`. The suite's time limits stay `testHangGuard`.

### 7.3 Benchmark changes

The bench draws ordinary arguments and says so; the sweep does not. Add rows at the arguments where today's code takes
longest: `erf` at 5.9, `logGamma` at 1e-3 and at 80, `gamma` at 170.5, `sin` at 1e6, `pow` with a negative base and integer exponent, `normalCDF` at -8,
`inverseBeta` with a tail probability, `Poisson.cdf`, `Hypergeometric.pmf`. The owner's question "which family/quantile/solver
paths dominate" is answered by 2.5 and needs those rows to be comparable over time.

## 8. Constraints and compliance

- **Concurrency:** `Float192` is a `Sendable` value type; no shared mutable state; the constant tables are `static let`.
- **Safety:** no force unwrap, no `try!`, no `as!`; division guarded; `Decimal128?` returned by the fast path never a
  sentinel. **Principle from the owner: never return something that looks like an answer** is the fallback design itself: a fast result is returned only if
  proven correctly rounded; otherwise nothing, and the old code answers.
- **Type-check timeouts in generic code on CI (CLAUDE.md).** The new code is **not generic over `Real`**: `Float192` is a
  concrete type and its operations are named methods, so there is no compound arithmetic for the solver to search. The
  one generic is `Float192Arithmetic` (4.2), instantiated at exactly two types, and every call is a single named method
  with explicit `: Float192` bindings. H touches generic `<T: Real>` code, but only by adding a stored constant argument
  (`let logBeta: T`), no new arithmetic expression; the existing expressions are moved, not rewritten. **The first CI run
  of each phase is the oracle**; do not trust a green local build (CLAUDE.md measurements).
- **Linux vs macOS.** The decimal target exists only where `compiler(>=6.4)`: Linux CI (6.4.2) and local (6.4.3); macOS CI
  (6.3.3) does not build it, so **a macOS-only failure cannot happen in CI and a Linux-only one will show only there**.
  Mitigations: G7; integers only on decision paths; `UInt64.multipliedFullWidth` and `UInt128` are standard library on both;
  no `Accelerate`, no `Foundation` math; 6.4.2 versus 6.4.3 differences are watched through the 25-test-file type-checker
  timeout note in CLAUDE.md (the Linux job is pinned to 6.4.2 for that reason).
- **Debug builds.** Tests run in debug. A 3-limb struct passed by value is cheap there; but the `Float192Tracking` generic
  instantiated at the tracking type is test-only and will be slow in debug (budgeted: 10^6 draws per region only in the
  release-built `decimal-sweep ziv`, a smaller 10^4 draw per region in the unit test).
- **Documentation:** DocC on every internal type as the repository does for internals; the bound derivation in each
  function's comment; `DECIMAL_READINESS.md` gets the measured outcome per phase; **README/CHANGELOG/HANDOFF/master_plan
  reconciled at each phase end** (Doc Housekeeping rule).
- **Source and API compatibility:** no public signature changes. **Behaviour changes** only in the 16 `Fixed38` functions
  (4.3), documented in `CHANGELOG [Unreleased]` with the measured fractions. **Incremental adoption:** every function is its
  own commit behind `if let fast = ... else existing`; reverting one function is a one-line change.
- **MCP schema:** N/A, internal numerical change with no new public surface.

## 9. Ordering, dependencies and phased plan

```
Phase 0  measure  ->  Phase 1  H  ->  Phase 2  Float192 + Ziv + logGamma/gamma/erf/erfc/exp/ln
                                                      |
                                                      +-> Phase 3  trig, exp2, expMinusOne
                                                      +-> Phase 4  the 16 Fixed38 (owner decision)
                                                      +-> Phase 5  (b) Double seeds (only if profile says so)
                                       (c) inline storage: contingency, only if Phase 2 is cut
```

- **Phase 0, measurement harness (small).** Promote the allocation counter and the per-family CPU script into
  `decimal-sweep` (`alloc` subcommand) and `Scripts/`; commit a baseline table; per-suite decimal test times on Linux
  and local in debug and release; sample HyperGeometric and NonCentralF; rerun `bench` on a quiet machine and replace the
  loaded figures here. **Checkpoint 0:** baseline committed. **Cut line:** none; this is cheap and everything is judged against it.
- **Phase 1, H (small, ships first).** Add the overloads, hoist, test bit-identity of `Double` and decimal sweep outputs
  (G1 strict). **Checkpoint 1:** `inverseBeta` at most 1.2 ms, `inverseGamma` at most 0.7 ms (release bench); sweep outputs
  byte-identical. **Cut line:** if the bit-identity test finds any moved row, stop and find the cause; do not loosen the gate.
- **Phase 2, `Float192`, `ZivRounding`, `exp`, `ln`, `logGamma`, `gamma`, `erf`, `erfc` (the bulk).** Order inside the phase:
  type and contracts (G3 layer 1) -> `exp` and the tracked-run infrastructure (the first complete proof) -> `ln` -> `logGamma`
  (the 80% of sweep CPU) -> `gamma` -> `erf`/`erfc` (5%). **Checkpoint 2a (after `exp`):** bound proven and tested, fallback rate
  measured, 20x or better over `Fixed38` `exp`. **Cut line 2a:** if `exp` is under 5x `Fixed38` or its fallback rate is over 1%,
  stop and reconsider the representation (four limbs, or the fixed-point prototype's cheaper reduction) before writing
  the other functions. **Checkpoint 2b (after `logGamma`):** Poisson and HyperGeometric Swift CPU under 15 s each.
  **Cut line 2b:** if `logGamma` is under 30x, do (c) for the fallback path and re-measure.
- **Phase 3, trig, `exp2`, `expMinusOne`.** `sin`/`cos`/`tan` first (MomentFit, 27%), reduction only for `|x| < 2^20` with
  the 192-bit 2/pi; larger arguments fall back. **Cut line:** a function whose fast path gains under 20x is left on `Wide`.
- **Phase 4, the 16 `Fixed38` functions (owner decision, section 17).** `exp` family first, then `log`, `pow`/`root`, then the
  hyperbolics. **Cut line:** these are the least valuable per unit effort (5x to 8x, 1.5 to 5 us today). Stop at any function
  whose gain is under 4x or whose differential shows pinned tests that cannot be regenerated from mpmath.
- **Phase 5, (b).** Only if after phases 1 and 2 the profile of a beta or gamma quantile shows the iteration count is still
  over 30% of its time. **Cut line:** otherwise **not built**; bond and amortizing yield are never built.
- **(c), contingency.** Built only if phase 2 is cut, or if G4 shows the fallback path is more than about 1% of any hot
  function's calls.

Each phase ends with: gate run (`quality-gate --check all --no-cache`, zero and zero), full suite, the doc reconciliation,
one commit per function (a green state each), and a pause for the owner.

## 10. Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| A bound is wrong (a contract off by one bit, a region edge mis-stated) so a misrounded value is accepted | medium, and the worst outcome | three layers (4.2), the mutation check, the inflated-bound seam, 10^7 differential per function; a bound is declared 2^-170 at most although the analysis usually gives 2^-177 (7 bits of slack) |
| `Fixed38` outputs change and a pinned test or a downstream consumer notices | high (by design) | the differential report lists every changed value in advance; owner decision before phase 4 |
| 3 limbs not enough for `gamma` near poles, `tan` near pi/2, `pow` with a large `y ln x`, `asinh` of a tiny negative | medium | regions state where the bound holds; outside it the function returns `nil`; the fallback rate gate catches a region chosen too wide |
| CI type-check timeout in a test (CLAUDE.md: `#expect` is the tightest budget) | medium | every intermediate bound to a named `let` with an explicit type, no arithmetic inside `#expect`, no recomputation in failure messages; sweep `Tests/` as well as `Sources/` for the pattern before each push; watch the first Linux run |
| Linux 6.4.2 versus local 6.4.3 differ in codegen for `multipliedFullWidth` loops | low | integer arithmetic is exact; G7 compares output bytes across platforms |
| Speedups smaller than estimated (the estimate rests on one prototype function and op counts) | medium | checkpoint 2a measures the real thing before 12 more functions are written; the cut lines exist for this |
| The measurements in this document are from a loaded machine | certain | phase 0 re-measures; no target in section 1 depends on a figure that was not corroborated by two independent measurements (allocation counts and profiles are load independent) |
| H changes `Double` results | low | the same arithmetic on the same values in the same order; `Double` pins (`DoubleSamplingPinTests`, bit patterns) are the guard, and the bit-identity gate covers `solvers_dbl.txt` and `families_dbl.txt` |
| Time spent on speed displaces correctness work | owner's call | phases 0 and 1 are small and are 90% of the available win for the solver sweeps |

## 11. Adversarial review

**Strongest case for a different approach.** Skip all of this for `Float192`: write `Wide` once more, with fixed storage
and 50 digits, plus the Ziv test against a 100-digit fallback ("(c) plus (d)"). It reuses every algorithm and constant
already proven, it is bit-identical by construction rather than by a differential run, and a 4x to 6x gain on the 13 functions
plus H already brings the sweep's Swift CPU from 508 s to roughly 150 to 250 s (5.5). Its ceiling is lower (no 100x), but it is much less
code, has no second number system to prove, and there is no new class of bug. That case is real: **if checkpoint 2a shows
`Float192` is not 20x, this is what we do instead**, and it is why (c) is kept as a contingency rather than deleted.

**Where this design is most likely wrong.** (1) The assumption that three binary limbs make the fallback negligible
for *all* thirteen functions: `gamma` near negative-integer poles and `tan` near pi/2 amplify error (condition numbers
of 10^5 or more) and the stated `b` of 2^-170 is a bound on the computation, not on the conditioning; the region lists are
where that is handled and could be wrong. (2) That the 16 `Fixed38` functions' current error (up to 4.54 ulp) is acceptable
to replace: if some downstream test or the owner's own published figures are pinned to those digits, the "improvement"
is a regression of reproducibility. (3) That prototype timings under a load of 200 transfer: they are ratios, but both
sides of each ratio were measured in the same minute and, as the committed table shows, `Double` rows moved 10x under
this load; the decimal rows moved about 1.3x to 3x. (4) That `DYLD_INSERT_LIBRARIES`' counts equal what a user sees: they are exact for
`malloc`/`calloc`/`realloc` but Swift may use `posix_memalign`-style paths for large arrays that this counter missed (a
lower bound on allocations).

**What an experienced critic would say.** "You are about to write a second, 192-bit arithmetic library and a proof
obligation for 29 functions, to speed up a type nobody has yet asked to be fast, when two thirds of the pain is one repeated
`logGamma` call that costs a day to fix." **We proceed anyway** because the day-sized fix (H) is phase 1 and ships first,
and because phase 2 is gated at its first function: if `exp` does not clear its checkpoint nothing else is written.

## 12. Alternatives considered

- **A. Make `Wide` itself fixed-width and smaller (50 digits), keep it decimal.** Simple, bit-identical to the extent that
  both are correctly rounded; but `Natural` base 10^9 limbs still divide by 10^9 per limb and the multiply loop is only
  22 to 26% of the time, so the best case is 4x to 6x; no 100x. Kept as the contingency of 11.
- **B. A decimal fixed-point 40-digit type on `UInt128` (the owner's literal (a)).** Measured: the rescale by 10^38 is the
  45 ns step; `Fixed38` already is this and is 2 us for `exp`. Rejected on measurement (2.4, point 3).
- **C. Binary `Double-Double` or `Float128`-style (two `Double`s).** About 32 digits: fewer than the 34 needed, so it
  cannot be a Ziv fast path for a 34-digit target. Rejected.
- **D. Port CORE-MATH's correctly rounded algorithms** (the 2026-12-10 decision for cross-platform `Double`
  reproducibility). Those are binary64/binary32 results and their proofs are for those formats; the *method* (a fast path with a
  proven bound plus a rare slow path) is exactly this proposal's, and its test suites (worst-case argument lists) are the
  model for 7. Not reusable as code for 34 decimal digits.
- **E. Cache `logGamma` results by argument (memoise).** Helps only repeated arguments (the inverse loop, which H already
  handles exactly) and adds a global or a lock; for Poisson and HyperGeometric every argument differs. Rejected.
- **F. Call out to an external multiprecision library (MPFR, via a C target).** Ruled out by the 2026-12-10 decision (no C target) and by Linux/macOS
  packaging; also its results are correct but its speed (a few microseconds) is no better than `Float192` here.

## 13. Dependencies

**Internal:** `Natural` (as the exact reference in tests), `Wide` and `Fixed38` (the fallbacks, unchanged), `DecimalMath`,
`WideConstants` (format of the generated constants file), `decimal-sweep` and the five sweep scripts, `compare_sweep_outputs.py`,
SwiftDeterminism (draws). **External:** none new (swift-numerics, DecimalCore as now); mpmath 1.4.1 for oracles (already used).

## 14. ADR check

- [x] Reviewed `architecture_decisions.md`: no ADR on numeric representation of the decimal path.
- Supersedes: none. Amends: none.
- New ADR required: **yes, on approval.** Title: "Fast paths are returned only when proven correctly rounded, otherwise the existing path
  answers." Category: architecture/numerics. Key decision: a result may be taken from a faster, narrower computation only
  if a stated error bound proves its 34-digit rounding; otherwise the slower computation is the answer.

## 15. Documentation strategy

**Documentation type:** API docs only for the internals (DocC on every type and function), plus one narrative section in
`DECIMAL_READINESS.md`, "Speed after the fast path", with the measured tables and the proofs' summary. Complexity check:
combines more than 3 internal types, needs theory, 50+ lines: **a narrative article is warranted** but it is internal
(`DECIMAL_READINESS.md`), not a DocC article, because no public symbol changes; a DocC article named `Float192Guide` would
document internals only, so it is not proposed.

## 16. Future directions

- A `Float192`-based `Decimal128` multiply/divide that bypasses DecimalAnnex for the arithmetic inside series (the 15% floor).
- Table-maker's-dilemma worst cases for the 29 functions found by lattice reduction (Lefevre's method), committed as fixtures,
  which would turn "bit-identical in 10^7 draws" into "bit-identical on every known hard case".
- A `RealDecimal64` path, which would need only two limbs and a 16-digit target.
- Batch interfaces (`exp` of an array) that amortise reduction-table loads.

## 17. Open questions for the owner

1. **The 16 `Fixed38` functions:** replace them with correctly rounded fast ones (they get 4x to 8x faster and up to 4.5 ulp
   more accurate, but a few last digits change), or leave their outputs bit-for-bit as they are and not speed them up?
2. **Which machine is the quiet reference** for the phase 0 baseline (Chromedome's x86_64 as well as the M1)? Linux and
   macOS multiply speeds will differ and the targets should be stated for one.
3. Is `InlineArray` (Swift 6.2) acceptable in `BusinessMathDecimal`, given the target's 6.4 floor? (Only for the contingency.)
4. Should phase 0's per-suite decimal test timing be a committed artefact (a table in `DECIMAL_READINESS.md`) or a one-off?
5. Does the owner want the `Poisson`/`HyperGeometric` sweeps shortened by a smaller case count in the interim (62% of
   Swift CPU, 100 cases per region) while this lands? That changes the sweep's own acceptance power and is not proposed.

## 18. Outcome: phase 2 for five functions (2026-12-21)

Implemented on `agent/fast-path`: `Float192`, `ZivRounding`, and fast paths for `exp`, `log`, `logGamma` (positive
arguments), `erf` and `erfc` (below 6). Full tables are in `DECIMAL_READINESS.md`, "The fast paths".

### Measured against predicted

| Quantity | Predicted here | Measured |
|---|---|---|
| `exp` | 0.25 to 0.4 us, 5x to 8x | 0.34 us, 6.1x |
| `log` | 0.3 to 0.5 us, 6x to 8x | 0.33 us, 7.5x; 2.7x within 0.001 of one, where `Fixed38` was already 0.77 us |
| `erf`, `erfc` | 3 to 5 us, 35x to 55x | 3.5 to 3.7 us (44x to 45x) below 3; 8.2 to 8.4 us (36x) from 3 to 6; from 6 up not done |
| `logGamma` | 2.5 to 4 us, 60x to 100x | 1.8 us (143x) below 48, 1.1 us (129x) from 48 |
| Unit roundoff of an operation | `2^-190`, with a weaker contract for subtraction | `2^-191` for every operation, subtraction included: each is the exact result rounded toward zero |
| Declared bounds | "at most `2^-170`" | `2^-175` to `2^-188` |
| Undecided share, `exp` | `3.5e-20` | `1.7e-19` predicted from the window widths (the rounding test's own slack is counted); 0 observed on arguments drawn without design |
| `Fixed38` last digits that change | `exp` 1 in 9,773, `log` 1.3% | `exp` 1 of 9,773 and `log` 128 of 9,997 on the function sweep, all now correctly rounded |
| `Wide` functions: differences from today | zero in 10^7 draws | zero in 600,000 (`logGamma`, `erf`, `erfc`); 10^7 was not run |
| Checkpoint 2a (`exp` at least 5x, fallback under 1%) | | passed: 6.1x |
| Checkpoint 2b (Poisson, HyperGeometric Swift CPU under 15 s) | 173 s and 143.5 s before | passed: Poisson 182.5 s to 2.5 s, HyperGeometric 236.4 s to 2.0 s (user CPU, the same loaded minute for each pair) |
| InverseGaussian, Beta Swift CPU | about 1 s; 6 to 10 s for the beta group after H | InverseGaussian 30.1 s to 17.5 s (`erfc` from 6 up is still `Wide`); Beta 19.7 s to 8.3 s (without H) |
| Gate G5 (`Wide` group at least 30x, `Fixed38` group at least 5x) | | met by all five; `log` within 0.001 of one is 2.7x and is kept, because there the point is the rounding, not the speed |

The speed figures are minima of 31 repetitions on a machine at a load average of 100 to 220; the `before` minima agree
with the quiet figures of 2026-12-09, so they are usable, but a quiet rerun is owed.

### Where the implementation departs from the design above

- **The two power series are summed in fixed point** (`Fixed191`, units of `2^-191`), not in `Float192`. A floating add
  cost more than the multiply beside it; with the binary point fixed a Horner step is one multiply and three add-with-carry
  steps. That is what brought `exp` from 1.6 us (no faster than `Fixed38`) to 0.34 us. The multiply sums its nine word
  products by column, so they are independent and the carry chain is short.
- **`log` uses a 128-entry table and a 26-term series of `log(1 + r)`**, with the multiplier a 17-bit number and the offset
  tabulated for the exact multiplier, so no division and no reciprocal is needed. The design's `atanh` series needed one.
- **`logGamma` shifts to 49 and sums 26 Stirling terms** (the design: 45 and 24), so the truncation is `2^-212` and the
  shift's whole part can be off by one without consequence.
- **No `Float192Tracking`.** The design's second instantiation of each algorithm over a (value, bound) pair was not built.
  The bounds are derived by hand in the doc comments and checked against mpmath: every estimate of the million swept
  arguments lies within its claimed bound, at 0.02 to 0.35 of it, and tightening the claims by three bits makes the check
  fail. That is evidence, not a proof of the arithmetic of the derivations; a tracked run remains worth building.
- **Contract tests use tens of thousands of operand pairs**, not 10^7, because the suite runs in debug.
- **Bounds on a cancelling result are absolute**, and the rounding test turns them into a window that widens as the result
  shrinks. The design's "region lists" for `logGamma` near 1 and 2 are therefore not needed: those arguments fall back by
  arithmetic, not by a list.
- **The reference for `log` was not good enough near one** and was repaired (`logOnePlusSeries`): `Wide.ln`'s absolute
  `1e-100` is `1e-67` of a result near `1e-33`, and `log(1 - 1e-33)` is a tie but for a term `3e-67` of the result. The
  design assumed `Wide` was correctly rounded wherever it was used.
- **G7 (Linux and macOS byte-identical) was not run.** `decimal-sweep ziv-hash` and `FastPathPlatformTests` now exist to
  run it: the macOS digests are recorded, and the Linux job compares itself with them.

## Appendix A. Reproducing this document's measurements

```
export PATH="$HOME/.swiftly/bin:$PATH"
swift build -c release --product decimal-sweep
.build/release/decimal-sweep bench                              # committed baseline table
for n in $(.build/release/decimal-sweep family-names); do      # per-family Swift CPU (user seconds)
  /usr/bin/time -p .build/release/decimal-sweep family $n 20261212 100 > /dev/null
done
python3 Scripts/reference-fixtures/sweep_decimal_families.py --only Beta --jobs 1   # Swift plus oracle CPU
# allocation counts: a malloc/calloc/realloc interposer dylib + DYLD_INSERT_LIBRARIES on a loop of the public
# function; profiles: sample(1) on the same loop, grouped by the top frame (section 2.4).
```

Measured on this machine at load 40 to 230. The scratch tools (counter dylib, micro executable, 3-limb prototype,
UInt128 multiply/divide timing) are not committed; phase 0 promotes what is worth keeping.
