# Handoff — 2026-12-10 (the decimal type is on `main`; further accuracy work is on `feature/decimal-adoption`)

The previous handoff (2026-12-08 morning, the decimal-readiness merge and branch cleanup) is in git history at `43a85907`.

## First thing to do on /recover

1. **PR #34 was merged to `main` on 2026-12-09** (merge commit `bca2d52a`), at the owner's instruction, with its description rewritten to match the branch. **3.0.0 is not tagged**; the owner has not asked for a tag. Work after `e5666d3c` (the limited distribution algorithms, negative yields, SwiftDeterminism 1.4.0) is on `feature/decimal-adoption` and needs its own pull request: find it with `gh pr list`.
   - `gh pr checks <n>`. The macOS jobs run Swift 6.3.3 and do **not** build `BusinessMathDecimal`; only the two Linux jobs (6.4.2) compile and test it. A green macOS job says nothing about the decimal code.
   - A type-check timeout on Linux is the likely failure. The real location is the line just before `in expansion of macro` (see `CLAUDE.md`).
2. **Order of work the owner set (2026-12-09):** finish conformance (make the `Double`-only distribution structs generic over `Real`, a 3.0.0 breaking change with no aliases; then measure the distribution families in decimal), and only then speed, by all four routes together: a 40-digit fast path with a proven bound and a 100-digit fallback, solvers seeded in `Double`, inline storage for `Wide`, cheaper methods per function.
3. **SwiftDeterminism 1.4.0** (tagged 2026-12-09) has `uniform(below:)` and `unitInterval()`; `SweepDraws` uses the first.

## Distribution structs made generic (2026-12-10, in progress on this branch)

Inventory and per-group dispositions are in `project/plans/DECIMAL_READINESS.md` ("Inventory: which distributions...", then "Disposition and measurement: group ..."). **Group 3 done** (7 types: the cumulative, general, histogram, discrete, discrete-uniform and cumulative-discrete tables and `AliasTable`). **Metalog, moment-fit, the multivariate normal and log-normal, and Nelson-Siegel are not converted** (reasons in `DECIMAL_READINESS.md`, "What is not converted"). **Group 2 done** (8 types: chi-squared, F, t, Student t, Poisson, hypergeometric, negative binomial, logarithmic; the `Int`-initialiser ones need `<Double>`, and `DistributionChiSquared(degreesOfFreedom: 5)` silently becomes an optional if left alone). **Group 1 done** (22 types: the closed-form families, the gamma and beta families, Johnson, Erf, Myerson): `<T: Real & Sendable>`, no aliases, `Double` bit-identical (`DoubleSamplingPinTests`, captured in `9e7a32e0` before any conversion), decimal fixture-level accuracy in `DistributionFamilyDecimalTests` (`generate_decimal_distribution_families.py`; add a family to its `ENABLED` set in the commit that converts it). Rules learned: a `Real` has no float literal (write `T(1) / T(2)`); a helper called from an `@inlinable` body needs `@usableFromInline`; `PercentileParameterisable` conformances become `where T == Double`; `ls` in this checkout is aliased (do not count with it). The pre-commit gate runs the full suite and took 11 to 25 minutes per commit.

## Defects the conversion left, fixed (2026-12-10, commit on this branch)

Inverse Gaussian `cdf` for `2λ/μ >= 700` (was up to 5.7% off, now 6e-15), `DistributionGeneral.quantile` (stable quadratic root, no flatness threshold; the `General` pin moved by one ulp in two places, see `DoubleSamplingPinTests`' header) and `nonCentralFCDF` (mode-first Poisson series; it returned 0 for `lambda` above about 1,400). Measurements and the overload-shape finding (`DistributionStudentT`, `DistributionCumulativeDiscrete`) are in `DECIMAL_READINESS.md`, "Defects the conversion left, fixed". `general_quantile_pin_change.py` replays old and new in IEEE arithmetic.

## Metalog converted (2026-12-10, second commit of the follow-up)

`DistributionMetalog<T>` and `MetalogBoundedness<T>`: derived tolerances, analytic density, decimal fixture (`Metalog` family), `DistributionMetalogAccuracyTests` for `Double`. The `fitted` pin row's `Metalog` digest changed on purpose (pdf and cdf grid). `DistributionMomentFit`, the multivariate normals and Nelson-Siegel follow in their own commits; see `DECIMAL_READINESS.md`.

## What the branch contains

- **`BusinessMathDecimal`, a new library target**, with `RealDecimal128`: a wrapper BusinessMath owns around `Decimal128` from xwu/DecimalAnnex 0.4.2, conforming to `Real`. A test fails the day upstream adds its own conformance.
- **`Package.swift` gates the dependency, target and product on `#if compiler(>=6.4)`.** DecimalAnnex declares tools 6.4, and an older toolchain refuses to resolve it. `traits: []` keeps swift-syntax at 600.
- **Sixteen elementary functions computed in decimal** (`DecimalMath.swift`), with the inner work in 38-digit fixed point on `UInt128` (`Fixed38.swift`). Measured against mpmath by the committed sweep: 0.50 to 4.54 units in the 34th digit.
- **`erf`, `erfc`, `gamma` and `logGamma` computed in decimal** (`DecimalMath+Special.swift`), at 100 digits in `Wide` (`Wide.swift`, `WideFunctions.swift`, constants in `WideConstants.swift`). Correctly rounded in every argument of the committed sweep against mpmath (10,000 each, `Scripts/reference-fixtures/sweep_decimal_functions.py`); worst error 0.499995, 0.499944, 0.499921 and 0.499984 of a unit in the last place. Method per range is in `project/plans/DECIMAL_READINESS.md`.
- **`sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2` and `exp2` computed in decimal (2026-12-09)**, in `Wide`, correctly rounded in every sampled argument (worst 0.499994 ulp; `project/plans/DECIMAL_READINESS.md`, "The trigonometric functions in decimal"). `WideTrigonometry.swift` has the reduction (6,900 digits of 2/π in `WideTrigConstants.swift`, retried with more digits near a multiple of π/2) and the functions. **No `Real` function goes through `Double` now.** `Fixed38.sineSeries`/`cosineSeries` and `DecimalMath.sinPi` have no production caller; they are kept with their tests.
- **Tests:** `RealDecimal128Tests` (the type), `RealDecimal128FunctionTests` (2,208 mpmath cases, with ceilings that a second test holds tight), `DecimalKernelTests` (282 cases for the internal sine kernels), `RealDecimal128FinanceTests` (the package's own TVM functions in decimal).
- **`project/plans/DECIMAL_READINESS.md`** has a new "Adoption" section: what the plan predicted, three things it did not, how the functions are computed, and what is not done.
- **Fixture generator:** `Scripts/reference-fixtures/generate_decimal_functions.py`, needing `mpmath==1.4.1` (`requirements-decimal.txt`).

## Reproducibility fixes (2026-12-09)

- **Part 1, committed:** the operational-driver tests are seeded (`IntegrationExampleTests`, `DriverTests`, `ConstrainedDriverTests`, `TimeVaryingDriverTests`, `ScenarioTests`, `ScenarioRunnerTests`). Closing it needed a library change: `TimeVaryingDriver` had no seeded path, so `SaaSFinancialModel.users` could not be seeded. It now conforms to `SeedableDriver` through `init(name:sampler:seededSampler:)`, and `SaaSFinancialModel.projectMonteCarlo(periods:iterations:seed:)` exists. Bounds are derived (expected value from the parameters, four standard errors); `Support/SeededSampleChecks.swift` is the shared check. `SeededDriverSamplingTests.timeVaryingDoesNotConform` was a deliberate contract and was changed on purpose: a bare-closure `TimeVaryingDriver` now reports `supportsSeeding == false` instead of not conforming.
- **Part 2, committed:** the decimal accuracy sweeps are reproducible from the repository. `swift build --product decimal-sweep` builds the executable (`Sources/DecimalSweep`); `Scripts/reference-fixtures/sweep_decimal_functions.py` (no arguments, `mpmath==1.4.1`, a Swift 6.4 toolchain on `PATH`) is the canonical sweep, and `generate_decimal_functions.py` now takes every random choice from the same executable. The fixtures were regenerated, which found larger errors than the old fixture held; the ceilings in `RealDecimal128FunctionTests` and the documented bounds changed (see `CHANGELOG.md`). `expMinusOne` was 4.43 units off from 1.2 up; fixed the same day by taking `e^x` in `Wide` from 0.5 up (worst now 0.499999). Findings it left open: `exp2` is not swept. *Closed (the rejection-branch and bounded-draw items) 2026-12-10:* `SweepDraws.below` is SwiftDeterminism 1.4.0's `uniform(below:)` (it keeps its own guard for a bound of 0, which `uniform(below:)` traps on), and the rejection branch is pinned upstream by a scripted-generator test; the `SwiftDeterminism` requirement is `from: "1.4.0"`. No draw changed: every sweep's raw lines and the draw server's answers are byte-identical before and after (62 files compared), and the committed fixtures regenerate unchanged.
- **Still unseeded in `Tests/` (inventory, not fixed):** `DriverProjectionTests` (12 `projectMonteCarlo(iterations:)`), `ProjectionResultsPercentileTests` (1), `FinancialSimulationTests` (15 `runFinancialSimulation` calls), `MonteCarloSimulationTests` (9), `MultiVariableMonteCarloTests` (12), `QuasiRandomSamplingTests` (1), `SimulationSeedTests` (1) constructions of `MonteCarloSimulation` with no seed, and 7 `distribution.next()` calls (`RayleighDistributionTests` 2, `LogNormalDistributionTests` 1, `GPU/MonteCarloDistributionTests` 3, `Simulation Tests.swift` 1). Seeded APIs exist for all of them. The quality gate's `stochastic-determinism` rule `stochastic-unseeded-test-call` only knows callables that declare a *defaulted `seed:` parameter*; a driver's seeded path is a separate overload (`sample(for:using:)`, `projectMonteCarlo(iterations:seed:)` with a required seed), so omitting it is invisible to the rule.

## Speed (2026-12-09)

`swift run -c release decimal-sweep bench` times `Double` against `RealDecimal128` (table, spread and machine in `project/plans/DECIMAL_READINESS.md`, "Speed"). Arithmetic takes 6 to 28 ns (tens to a hundred times `Double`, whose figure is below the harness's resolution); the sixteen 38-digit functions 400 to 800 times; the 100-digit and trigonometric functions 40 to 260 microseconds a call (9,000 to 35,000 times); `normalCDF` is one `erf` (138 microseconds), `irr` 0.6 ms. The `Wide` functions are the place to gain, if speed matters. **`source ~/.swiftly/env.sh` did not put 6.4.3 first on `PATH`** (it only prepends when the directory is absent from `PATH`; here it was already present, later), so `swift` was Xcode's 6.4.2 until `PATH="$HOME/.swiftly/bin:$PATH"` was set explicitly; check `swift --version` after sourcing.

## Solvers in decimal (2026-12-09, in progress on this branch)

`decimal-sweep` now sweeps `incompleteBeta`, `incompleteGamma`, `inverseBeta`, `inverseGamma`, `bondYield` and `amortizingYield` in `RealDecimal128` (`Sources/DecimalSweep/SolverCases.swift`, checked by `Scripts/reference-fixtures/sweep_decimal_solvers.py`, seed 20261211). The BEFORE measurement is in `project/plans/DECIMAL_READINESS.md`: 15.5 to 17 digits for the special functions, 4.3 to 5.5 for yield to maturity. **Done in commit 2:** the incomplete beta and gamma iterate to `T.ulpOfOne` with a derived cap (`iterationBudget.swift`), 30 digits in decimal (was 16); the cap now throws (beta) or returns NaN (gamma). **Done in commit 4:** the inverse solvers stop at the noise floor of the forward function (step under `1024 ulp` and not halving) and throw when they do not converge: 31.3 and 30.5 digits in decimal (were 17.0 and 15.8). **Done in commit 5:** yield to maturity stops on a scale-invariant relative correction (`solveYieldToMaturity`): 28.9 and 29.3 digits in decimal (were 5.5 and 4.3), 11.8 and 12.3 in `Double`. **Open:** (1) `inverseRegularizedIncompleteBeta` in `Double` is only 9.7 digits in the lower tail (`p` down to 1e-25) and returns one value more than 1e-3 off the root for `p = 1 - 2.7e-14, a = 2.8, b = 0.61`; unchanged by this work and unexplained. (2) The log-space prefactor of the beta and gamma loses 3 to 4 digits at shapes in the hundreds (30 digits, not 34); guard digits in `Wide` would fix it. (3) `price(yield:)` limits a yield to about 29 digits (decimal) for the same kind of reason. (4) The distribution structs are still `Double`-only, and the inverse normal CDF and the non-central distributions have the same kind of fixed tolerance (not looked at).

## Distributions and the algorithms limited whatever the type (2026-12-09, in progress on this branch)

`decimal-sweep` now sweeps `inverseNormal`, `nonCentralChi2`, `nonCentralT`, `hypergeometric`, `binomial`, `bondYieldNegative` and `amortizingYieldNegative` (`Sources/DecimalSweep/DistributionCases.swift`, checked by `Scripts/reference-fixtures/sweep_decimal_distributions.py`, seed 20261212; `crosscheck_noncentral.py` checks the non-central oracles against quadrature and scipy). The BEFORE measurement is in `project/plans/DECIMAL_READINESS.md`, "Algorithms that are limited whatever the type". Where the survey was wrong: `binomialPMF` traps rather than overflowing silently; the `Double` inverse beta "wrong value" was an oracle artifact (the answer `1.0` is the nearest `Double` to a root `1 - 4e-25`), while its 9.7-digit lower tail is real; `inverseNormalCDF` is worse than the survey said (8.9 digits next to the median). **Landed:** the non-central chi-squared and t as exact mode-first Poisson series (AS 243; no approximation thresholds; the t keeps only absolute accuracy for `t < 0 < delta`); `inverseNormalCDF` run to convergence (33.1 digits decimal, 15.4 `Double`; the median residual now in `erf`); `binomialPMF` (no trap; exact `Int` coefficient when it fits, `logGamma` in `T` otherwise) and `hypergeometric` in `T` (26 to 31 digits in decimal, limited by `ln N!`); the `Double` inverse beta lower tail (14.1 digits, was 9.7: a tolerance floor of `ulpOfOne` made it absolute for roots below 2e-16) and negative yields (a domain bound and a logarithmic step far from the root; 600 of 600 sweep cases solve). Fixes follow, one commit each; this paragraph is updated as they land. `generate_decimal_distributions.py` writes `Tests/BusinessMathTests/Fixtures/decimalDistributions.json` (`decimal-sweep arguments` gives it the draws without evaluating).

## Seeded `Double` draws are not bit-identical across platforms (found 2026-12-10)

`DoubleSamplingPinTests` records Darwin's bit patterns. On Linux, four of its five tests failed in CI run 48517634614: every distribution whose sampling or density goes through `exp`, `log`, `pow` or the gamma function gives other last bits under glibc. The tabulated distributions, which use arithmetic alone, matched. The four tests now run only on Darwin. Consequences nobody has acted on: a seeded simulation in `Double` reproduces on one platform, not across them; and the claim "making the distributions generic moved no bit" is proven on macOS only. `RealDecimal128` does not have this problem, since its functions are computed by the package.

## Decisions in force

- **No more alphas.** 3.0.0 is released only once a real Decimal is adopted and its accuracy measured.
- **The Decimal is the Swift Forums one** (xwu/DecimalAnnex, forums.swift.org/t/90827), not our own IEEEDecimal.
- **A wrapper, never `@retroactive`.**
- **The heuristic optimizers keep `BinaryFloatingPoint` on purpose.**

## Decisions made on 2026-12-08 without the owner, for review

These were made overnight to keep the work moving. Each is reversible.

- **The module lives inside the BusinessMath package**, gated by compiler version, and not in a sibling package. A sibling could not reach `DecimalReadinessTests.check(_:)`, which is in the test target.
- **The type is named `RealDecimal128` and the module `BusinessMathDecimal`.**
- **Functions without a decimal implementation go through `Double`** and are converted with `Decimal128(shortest:)`, so they print at most 17 digits. The alternative was to leave `Real` unconformed until all 27 exist.
- **A whole-number power is exact when it can be and goes through the logarithm otherwise.** Repeated squaring alone was up to 4,248 units off.
- **DecimalAnnex is pinned to its 0.4 minor.**

## What is not done (the remaining distance to 3.0.0)

1. ~~Decimal implementations of the seven `Double`-routed trigonometric functions.~~ Done 2026-12-09. Accuracy of the distribution families in decimal (now that `erf`, `gamma` and the trigonometric functions are) is unmeasured.
2. **macOS CI does not exercise the module.** It needs a runner with Swift 6.4 and macOS 26.
3. **Accuracy in decimal is unmeasured** for statistics, simulation, optimisation and every solver but `irr`.
4. **`approximateDouble(of:)` returns infinity or zero outside `Double`'s range.** The battery's own check tripped on it. Its other callers have not been swept for the same thing.
5. **The sixteen older functions are not correctly rounded** (1 to 5 units); `erf`, `erfc`, `gamma`, `logGamma`, `exp2`, `expMinusOne` and the seven trigonometric functions were, in every sampled argument.
6. **README's test and documentation counts are stale** (7,908 tests; the suite has about 10,000). Reconcile before tagging.

## Things learned this session

- **A stand-in shows faults only where it differs from the real thing.** `DecimalLayoutProbe` is `Double`-backed, so it has decimal layout and `Double`'s range. The one fault the real type found was a range fault.
- **A toolchain will not resolve a dependency with a newer tools version**, used or not. Check a dependency's `swift-tools-version` and `@available` before planning around it.
- **`UInt128.multipliedFullWidth` and `dividingFullWidth` give exact 256-bit intermediates**, which is enough to build guard digits for a 34-digit type.
- **The pre-commit gate took over ten minutes** with other sessions building. A foreground commit outlives the tool's limit; read the hook's log for the real exit code, because the wrapper's status is not the commit's.
- **`#expect(a != b)` on `Double`s fails the gate.** Compare bit patterns when that is the claim.
- **The pre-push gate on `main` had one warning before this branch:** the literal `1e-322` in `DecimalLayoutProbe` lost precision. Fixed here by building the same value exactly.
