# BusinessMath

**Production-ready Swift library for financial analysis, forecasting, and quantitative modeling.**

Build DCF models, optimize portfolios, run Monte Carlo simulations, and value securities—with industry-standard implementations (ISDA, Black-Scholes) that work out of the box.

[![Swift](https://img.shields.io/badge/Swift-6.2-orange.svg)](https://swift.org)
[![Platform](https://img.shields.io/badge/Platform-iOS%20|%20macOS%20|%20Linux-lightgrey.svg)](https://swift.org)
[![License](https://img.shields.io/badge/License-AGPL%20v3-blue.svg)](LICENSE)
[![Commercial](https://img.shields.io/badge/Commercial-available-green.svg)](LICENSING.md)

---

## Pre-release: 3.0.0-alpha.23

**The breaking set shipped first, in alpha.1 and alpha.2** — the items that had been waiting
for a major since August. Everything since has been correctness work and one protocol
requirement. **alpha.8 is source-breaking again**, in a handful of signatures listed below;
alpha.9 through alpha.20 are source-compatible; **alpha.21 is source-breaking** for debt covenants (now generic), the operational driver parameters, `VectorSpace` generic code, two error payloads and one description, as listed in the CHANGELOG; **alpha.22 is source-breaking** for the distribution types, which are now generic over the number type (a bare type name needs `<Double>`), and adds the `BusinessMathDecimal` library; **alpha.23 is source-breaking** for bonds: `Bond`, `AmortizingBond`, `ZeroCouponBond` and `CallableBond` initialisers now `throw` on a date the calendar cannot answer for (callers add `try`), and it changes answers: coupon dates are anchored to maturity under Excel's end-of-month rule, `CallableBond` volatility is additive (0.01 is 100 bp a year) and its tree is corrected, a matured bond prices at zero, and years before 1 CE read astronomically; it also adds the Network module's `GraphAdjacency` protocol, `CSRGraph`, `adjacency:` algorithm entries under limits, Dijkstra shortest paths and pivot-sampled centralities, with every existing graph answer unchanged; alpha.11 changes four *answers*, alpha.12
adds a validating form of one optimiser and bounds its table, alpha.13 adds
`ConcordanceResult.friedmanCorrected` and changes what an all-tied panel answers (`nan`, as in
SciPy and R, where it was a χ² of 0 and p = 1), and alpha.14 adds exact, tie-aware rank-sum
critical values (`rankSumDistribution`, `rankSumCriticalValues`), and alpha.15 adds
`wilsonInterval`, `medianAbsoluteDeviation` and `poissonSurvival` for the Diagnostics Hub, and alpha.16 adds exact,
tie-aware Spearman critical values and p-values (`spearmanDistribution`, `spearmanCriticalValues`,
`spearmanTest`), and alpha.17 adds weighted graphs and graph measures to the Network module (`WeightedGraph`, weighted centrality,
community and brokerage measures, diffusion, seed selection, siting, a metric registry) and changes the answers of two existing
functions, `Graph.eigenvectorCentrality` (correct on bipartite graphs; `nil` when not converged within `maxIterations`) and
`Graph.louvainCommunities` (now contracts communities), and alpha.18 adds a grouped-ranking toolkit (`Statistics/GroupedRanking`: conditional-logit and Plackett-Luce likelihoods, a prior-centred
penalty, per-group ranking metrics, a group bootstrap, grouped and nested k-fold, `HeldOutComparison`) and a penalised `LogisticRegression.fit(penalty:)`; alpha.19 makes that toolkit about thirty times faster for `Double` callers and raises the minimum swift-crypto to 5.1.2.

This notice said until 2026-10-09 that alpha.8 through alpha.11 "add no API at all" and that
what breaks "has not moved since alpha.7". Neither was true of alpha.8, and a consumer pinned
at alpha.7 found out by failing to compile: see *What alpha.8 breaks* below.

`from:` ranges **exclude pre-releases**, so if your `Package.swift` says
`from: "2.7.0"` you stay on 2.18.0 and nothing changes. To try the alpha, ask for it by name:

```swift
.package(url: "https://github.com/jpurnell/BusinessMath.git", exact: "3.0.0-alpha.23")
```

What breaks:

- **`optimizeDetailed` throws** on `DifferentialEvolution` and `ParticleSwarmOptimization`,
  so every call site needs `try`. That is what lets a seeded run use the GPU again: 2.6.0's
  interim declined the GPU outright when a seed was set, because a fallback to the CPU
  returns a different answer under a seed that promised otherwise. A throwing signature lets
  the optimizer refuse rather than silently substitute.
- **`CLVDefinition` gains `perpetuityDue`** — an exhaustive `switch` will stop compiling. It
  is the annuity-due perpetuity, `margin / churn` at a zero discount rate, which is what
  every subscription spreadsheet computes. Naming it is what makes the template delegation
  below value-preserving rather than a silent renumbering.
- **Seven template methods are deprecated**, six of which return an identical number through
  their replacement. The seventh was wrong: CAC payback divided by revenue where acquisition
  cost comes out of gross profit.

Every deprecated method returned `0` for something that is not zero — a lifetime value of
zero where the perpetuity diverges, a payback of zero months for missing data, an LTV:CAC of
**infinity** at zero cost. The replacements refuse instead.

**`sampleSize(ci:proportion:n:error:)` is deleted** — the fourth and last breaking item.
Deprecated in 2.7.0 and gone after eleven releases. It was Cochran's single-sample survey
formula wearing an A/B test's summary line, understating a two-arm sizing by **4.07×**: 384
per arm where the answer is 1,565. Use `Experiment.sampleSizePerArm(power:alpha:tails:)`.

**This completes the breaking set.** All four items the scope document named as forcing a
major have shipped. 3.0.0 final is this code with the pre-release suffix dropped.

**alpha.4 and alpha.5 add no API and fix six correctness defects**, five of them breaking.
Days outstanding divided an annual day count by a per-period turnover rate and was wrong by
**4.01×** on any non-annual statement; `Period` and the fiscal calendar read `Calendar.current`,
so the same instant fell in different fiscal years depending on where the process ran; a
riskless portfolio's Sharpe ratio was reported as **0** rather than unbounded; and `bayes`
returned `nan` at a zero denominator by accident rather than by decision. Each is described in
the CHANGELOG with the measurement that found it.

**alpha.6 shipped 2026-09-15.** It is breaking in one place — bonds now state the day-count
convention they are quoted on, which moves prices by cents — and fixes two more defects that
produced wrong answers: a negative lower bound written as a closure was silently truncated to
zero, and `EOQModel` overflowed to a non-finite order quantity with no error. It also adds
`ModifiedZScoreAnomalyDetector` and `IQRAnomalyDetector`, and a `seed:` on
`runFinancialSimulation`.

**alpha.8 is source-breaking; alpha.9 through alpha.20 are not.** alpha.8 closes the
contaminated-input campaign: ~1,200 sites read, ~215 real defects and 6 hard crashes, in 32
commits, against one class — *a guard that is correct while the value it returns is a claim
landing at the favourable end of a scale the caller reads.* The principle it produced:

> The question is not "does this check for NaN". It is: **when the comparison cannot be
> evaluated, which way does the default fall?**

Concretely, `ModelValidator` printed `✅ Validation PASSED — 0 errors, 0 warnings` for a
projection with NaN assets and NaN revenue; `[1,2,3,nan,5,6,7,8].rank()` put the largest element
last; `altmanZScore` returned `0.00`, the distress zone, for a solvent and profitable company.

**What alpha.8 breaks.** Moving from alpha.7 to anything later, these stop compiling:

- **`varianceTDist(_:)` is deleted.** Use `variance(_:)`.
- **Now `throws`:** `DebtInstrument.schedule()` (for a custom schedule whose payment count does
  not match its dates — it used to trap or drop the tail); `piotroskiScore` and
  `piotroskiFScore`; `SaaSModel.calculateMRR`, `calculateARR`, `calculateCustomerCount`,
  `calculateGrowthRate`, `projectMRR`, `projectCustomerCount` and `project`; the initialisers of
  `SubscriptionBoxModel` and of the projecting `MarketplaceModel`.
- **`DistributionGeometric.init(_:)` is failable** — `nil` unless `0 < p ≤ 1`.
- **`ExperimentError` gains `unrepresentableSampleSize(Double)`**, so an exhaustive `switch`
  over it needs the case. `Experiment.sampleSizePerArm` throws it where it used to trap.
- **Optional where a zero divisor used to answer zero:** `FinancialPeriodSummary`'s
  `currentRatio`, `quickRatio`, `cashRatio`, `debtToEquityRatio`, `debtToAssetsRatio` and
  `equityRatio` are `T?`; `MultiPeriodReport.currentRatioTrend()` and `debtToEquityTrend()`
  return `[T?]`.
- **Result builders:** `LiquidationWaterfallBuilder` and `CashFlowModelBuilder` build from
  arrays and finish with `buildFinalResult`; code that calls the `build*` functions directly
  no longer matches.

It also adds API — `kendallsTau(_:vs:)`, `CovenantStatus`, `VectorN.normalizedToSumOne()`,
`BondMarketData.isSchedulable` — and flips one default: `BranchAndBoundSolver` shifts variables
unless told not to (`enableVariableShifting`). The CHANGELOG's alpha.8 entry describes the
campaign by defect class rather than by signature, and three of the changes above were not in
it until an addendum of 2026-10-09.

alpha.9 compiles the Linux fallback logger on every platform, so a Mac typechecks and tests it —
it had not compiled since December, behind `#if !canImport(OSLog)` where no macOS build reads it.

alpha.10 gives `FormattedValue` explicit `<=` and `>=`. Swift synthesises them as negations of
`<`, and every comparison against a NaN is false, so both answer **true** — a guard written
`guard a >= b` fails *open*. Prophylactic here; the same shape was live in `Date`.

alpha.11 makes three public functions refuse a divisor of zero instead of answering for it.
`bs(stockPrice:strikePrice:…)` returned the stock price for a strike of zero;
`applyAntiDilution` returned infinitely many shares for a new price of zero, and a negative
count for a negative one; `Lease.depreciation` returned `0/0` or infinity for a lease with no
payments. Each now returns `.nan`, which is how those files already say a figure cannot be
computed. No signature changed. Eighteen further divisions were already safe and now say so
where the division is.

**alpha.12: a number from a caller could end the process.** `CapitalAllocationOptimizer.optimizeIntegerProjects` sizes a table from `budget`
and each project's `capitalRequired`; a negative cost indexed past it, a `nan` could not be
converted, and a finite budget of a trillion was simply allocated. There is now a throwing
form, `optimizeIntegerProjects(validating:budget:)`, which refuses with a `BusinessMathError`
that names the argument, and two stated limits — `maximumAmount` (2^53) and
`maximumTableCells` (10,000,000). The form that cannot throw answers refused input with an
empty selection and **`nan` totals** rather than dropping the project or reporting zeroes, so
**a problem it used to answer can now come back `nan`**: three projects against a budget of
five million whole units is a twenty-million-cell table. Use the validating form for any
number that arrives from outside the program, and a coarser unit for a large one. Input both
forms accept is answered with the same bits as before. Source-compatible.

**alpha.7 adds one protocol requirement and fixes a density that was computing a CDF.**

`ContinuousDistribution` now requires `pdf(_:)`, and all forty-six conformers implement it. It
is **source-breaking for any type outside this package that conforms to the protocol**, which
is the point: there is deliberately no default implementation, because a default that
differentiated `cdf(_:)` numerically would let an unconverted type ship a silently approximate
density.

The prompt was `chi2pdf(x:dF:)`, which summed the density at 0.001, 0.002, … up to `x` and
multiplied by the step — a Riemann sum of the integral, which is the *cumulative* function.
`chi2pdf(x: 10, dF: 3)` answered 0.98144, the CDF at 10, where the density is 0.0085. It is
deprecated and now delegates to `chiSquaredPDF(x:df:)`, so **it returns a different number
from previous versions**, because the previous number was wrong.

### Latest stable: 2.18.0

Three additions, one fix, and a new chapter.

**A Holt-Winters model can choose its own smoothing parameters.** `TimeSeries.fitETS()`
searches for alpha, beta and gamma rather than making you supply `alpha: 0.2` and hope.
`ETSSeasonality` names the three cases a spreadsheet encodes in one numeric argument —
non-seasonal, auto-detect, explicit cycle — and `smape` joins `mae`, `mape` and `rmse` with
the halved denominator Excel actually uses, which was measured rather than chosen.

**Complex numbers read and write in the notation people use.** `Complex(notation: "3+4i")`
parses and `z.notation` writes, as members on an extension rather than a
`LosslessStringConvertible` conformance — `description` still returns `"(3.0, 4.0)"`, because
a conformance is global and unscoped and would change every downstream caller's string
interpolation with no way to opt out.

**One fix worth reading if you use the GPU optimizers.** A Metal read-back could return fewer
vectors than the population it described, which the caller then indexed by population size —
an out-of-range crash rather than a wrong answer. Unreachable through the public API today
and one conformance away from reachable. A batch conversion now returns every element or
`nil`, never a prefix.

**Chapter 7, Marketing Analytics**, with a playground. Nine questions in the order a
marketing team asks them, and a closing table of the plausible wrong answers this library
refuses to give.

Additive apart from the fix. No signature changes, no deletions.

### Previous release: 2.17.0

Stage 5 of the marketing leg — **attribution**, **market baskets** and **behavioural
segmentation** — and one shipped constant turned into a parameter.

`Marketing/Attribution/` puts three models behind one protocol, sharing one contract:
attributed credit sums to the total converted value. The heuristics — first touch, last touch,
linear, position-based, time decay — never look at a journey that failed, which is why last
touch scores an upper-funnel channel at exactly zero. `MarkovAttribution` reads the failures
and values that same channel at a third of the budget, from the same ten journeys.
`ShapleyAttribution` enumerates every coalition exactly and pays a null player precisely zero.

`AssociationRules` reports lift and leverage beside confidence, because confidence is the
number that misleads: a rule at 80% confidence whose consequent is in 80% of all baskets has a
lift of exactly 1 and a leverage of exactly 0. `BehaviouralSegmentation` groups by feature
similarity or by shared behaviour, and publishes the row order it used so a segmentation can be
compared across runs.

**One shipped constant is now a parameter.** The constraint penalty weight was the literal
`100` in all five constrained heuristics with no way to change it. A penalty of 100 against an
objective measured in millions is negligible, and the solve returns an infeasible point without
saying so. `constraintPenaltyWeight` defaults to `100`, so nothing existing moves.

Additive. No signature changes, no deletions, no behaviour changes to existing calls.

### Previous release: 2.16.0

The marketing leg, shipped additively. Twenty-eight new source files across four new areas of
`Statistics/` — `LogisticRegression`, **Classification** (ROC/AUC, confusion matrix, calibration,
gains), **Survival** (Kaplan–Meier, log-rank, restricted mean) and **Concentration** (Gini,
Lorenz, top shares) — plus two new top-level areas: **`Network/`** (graph, Tarjan, topological
sort, Brandes betweenness, PageRank, Louvain, Markov chains with absorption and removal effect)
and **`Marketing/`** (customer lifetime value, acquisition cost, cohort retention, price
elasticity and demand-curve fitting, response and uplift models, RFM, campaign depth).

Additive. No signature changes, no deletions, no behaviour changes to existing calls. The three
items that force a major version — `optimizeDetailed` gaining `throws`, deleting the deprecated
`sampleSize`, and the template LTV delegation — are deliberately still waiting.

**The theme is refusal.** Separated logistic data has no maximum-likelihood estimate, and the
enormous coefficients an unguarded optimizer stops at arrive with a perfect in-sample AUC and no
predictive validity; this throws instead, naming the predictors. A survival sample with no
observed failures means short follow-up, not immortality. Inelastic demand has no
profit-maximising price and the closed form returns a negative one. A cohort that has not reached
its third month has no retention there, and counting it as zero drags the pooled curve down
threefold while leaving it monotone and smooth. In each case the wrong answer is a well-formed
number that nothing about its shape gives away.

**Verified by identity wherever one exists.** AUC is computed independently as the Mann–Whitney
statistic and must agree exactly, ties included. Kaplan–Meier is checked against the empirical
survival function it must reduce to without censoring. Gini is computed twice from unrelated
formulas. The two uplift estimators are algebraically the same number on a balanced design and
are computed by entirely separate code paths. Three demand-curve optima are checked against the
Lerner condition, which validates three closed forms against three elasticity functions at once.
Several of those need no reference implementation at all.

### Previous release: 2.15.0

Risk Solver's distribution surface, finished — 52 names landed, 5 excluded because they resolve
stored data or declare a solver role rather than computing anything.

The parts most likely to matter outside that scope: **Student's t, gamma and chi-squared now take
real-valued shapes**, so a fitted `ν` of 6.5 or a Satterthwaite correction is expressible;
**EGARCH and APARCH** join `GarchOneOne` for asymmetric volatility; **`CompoundLossModel`** gives
aggregate loss with a per-occurrence deductible and limit; and **`BranchAndBoundSolver.minlp(...)`**
names the mixed-integer nonlinear solve that was always possible but undiscoverable.

Additive. No signature changes, no deletions, and no behaviour changes to existing calls —
`DistributionGamma(r:λ:)` and `DistributionChiSquared(degreesOfFreedom: Int)` are untouched, and
the seeded sampling streams are preserved bit-for-bit.

One correctness fix: `DayCountConvention` used `Calendar.current` at a fourth site, the same root
cause 2.14.0 fixed at three. `siaThirty360` is added alongside `thirty360`, which keeps Excel's
answer.

### Previous release: 2.14.0

The oracle audit, closed across all three tiers. Sixteen external oracles now stand behind the
numerical estimators, and seven of them found something — including a Tukey HSD that ignored its
degrees of freedom, mixed-model REML components 12–24% low, and an `irr`/`xirr` tolerance that
made large models throw rather than converge.

### Previous release: 2.7.0

2.7.0 is additive: no signature changes, no deletions, no behaviour changes to existing calls.
It adds `Statistics/Experiment/` — two-arm experiment design with `sampleSizePerArm`,
`achievedPower`, `minimumDetectableEffect` and `analyze` — and completes `Sendable` on nine
distribution types.

It also **deprecates two functions in `AB Test.swift`**, both of which were wrong rather than
merely dated. `pValue` returned `normSDist(|z|)`, always ≥ 0.5, so a `p < 0.05` test could
never be true; `sampleSize` is Cochran's single-sample survey formula, which understates a
two-arm A/B test by roughly 4.1×. Each carries a migration message naming its replacement.
Deprecations are warnings, not errors — but a consumer building with warnings-as-errors that
calls either function will need to migrate before upgrading.

### Previous release: 2.6.0

2.6.0 is a correctness release. It changes very few signatures and a great many *numbers* —
`poissonCDF` returned `P(X ≤ k−1)` at every integer argument, `normalCDF` lost its entire lower
tail to cancellation, `DriverProjection.percentile(0.10)` returned the p5 value, and one branch of
`correctedStdErr` had never executed in any released version. The CHANGELOG opens with a table of
every result that moved and by how much; read that before upgrading.

**It also breaks compatibility in four places**, each small and each worth knowing
before you upgrade rather than after:

- `FormulaError` gains a case, `nestingTooDeep(limit:)`. A switch over it that was
  exhaustive no longer compiles. The case exists because a long enough formula —
  `((((…))))` or `-----…1` — overflowed the stack and took the process, which no caller
  could catch.
- `@MCPTool` and `@BuilderInitializable` are removed. Neither had ever worked: the first
  generated an extension on a function name and referenced three types this package does
  not contain, the second an attribute it never emitted.
- The validation macros throw `MacroValidationError` from `BusinessMathMacros`. They
  previously threw a type declared inside the compiler plugin, which vends nothing to
  compiled code, so `@Validated` could not be used by anyone in any module.
- `VectorN` arithmetic on mismatched dimensions returns `NaN` instead of a vector of
  zeros, and `VectorN.zero` is now the additive identity rather than an annihilator —
  `zero + v` was `[0, 0]`, which made `var sum = VectorN.zero` silently drop the first
  element it was given.

| | |
|---|---|
| tests | 10,185 in 1,012 suites (measured 2026-12-21), all passing under strict concurrency |
| build | 0 warnings, library and test target |
| documentation coverage | 100% — 8,465 of 8,465 public APIs documented (measured 2026-12-21) |
| DocC catalogue | 82 pages (75 guides and the appendix, the landing page, five part pages and the learning path), every code block compiled against the module |
| toolchain | `swift-tools-version: 6.2`; CI builds with Swift 6.4.2 (Linux) and Xcode 26.6 (macOS); `BusinessMathDecimal` needs 6.4 or later |

**See what's new:** [CHANGELOG.md](CHANGELOG.md)

---

## Why BusinessMath?

**Type-Safe & Concurrent**: Full Swift 6 compliance with generics (`TimeSeries<T: Real & Sendable>`) and strict concurrency for thread safety. Model closures are `@Sendable`. As of 2.6.0 the vector and optimizer types require `Real & BinaryFloatingPoint` rather than `Real` alone — the conversion that constraint supplies used to be faked with a runtime-cast ladder that answered `0.0` when it failed.

**Complete**: 75 comprehensive guides, 10,185 tests, and production implementations of valuation models, optimization algorithms, and risk analytics. **Every code block in the guides is compiled against the module** by the `doc-code` auditor (`quality-gate --check doc-code`), so an example that no longer matches the API fails the check rather than the reader.

**Accurate**: Calendar-aware calculations (365.25 days/year), industry-standard formulas (ISDA CDS pricing, Black-Scholes), and — where a result is an approximation — a measured accuracy recorded in the doc comment rather than an assurance. `inverseNormalCDF` is 2 ulp over `1e-12 ≤ p ≤ 1 − 1e-12`; `normalCDF` holds ~1e-14 relative down to `x = −37`. Numbers that changed in 2.6.0 are tabulated in the CHANGELOG with the measurement that found them.

**Fast**: GPU-accelerated genetic algorithms (10-100× for populations ≥ 1,000 on Apple Silicon), parallel and adaptive optimizer selection, and a benchmarking guide that shows how to measure your own workload rather than trusting a headline number — see [Performance Benchmarking](Sources/BusinessMath/BusinessMath.docc/5.11-PerformanceBenchmarking.md) and [Monte Carlo Performance](Sources/BusinessMath/BusinessMath.docc/4.4-MonteCarloPerformanceGuide.md).

**Ergonomic**: Fluent APIs that read like financial prose. Risk-aware examples that demonstrate real tradeoffs, not trivial solutions. Clear error messages and comprehensive debugging guides.

---

## Quick Example: Investment Analysis

```swift
import BusinessMath

// Complete investment analysis workflow
let cashFlows = [-100_000.0, 30_000, 40_000, 50_000, 60_000]

// 1. Evaluate profitability
let npvValue = npv(discountRate: 0.10, cashFlows: cashFlows)
// → $38,877 ✓ Positive NPV

let irrValue = try irr(cashFlows: cashFlows)
// → 24.9% return ✓ Exceeds hurdle rate

let pi = profitabilityIndex(rate: 0.10, cashFlows: cashFlows)
// → 1.389 ✓ Good investment (> 1.0)

// 2. Sensitivity analysis: How sensitive is NPV to discount rate?
let rates = [0.05, 0.07, 0.10, 0.12, 0.15]
let sensitivityTable = DataTable<Double, Double>.oneVariable(
  inputs: rates,
  calculate: { rate in npv(discountRate: rate, cashFlows: cashFlows) }
)

for (rate, npvResult) in sensitivityTable {
  print("Rate: \((rate * 100).smartRounded())%: NPV: \(npvResult.currency())")
}
// Shows NPV ranges from $57K (5% rate) to $23K (15% rate)

// 3. Risk assessment: Monte Carlo simulation for uncertain cash flows
//
// Pass a `seed` unless you have a reason not to. If any input can't honor it —
// a custom-closure input, or correlated sampling — `run()` throws
// `SimulationError.seedingUnsupported` rather than quietly handing back a
// non-reproducible answer that looks fine.
var simulation = MonteCarloSimulation(iterations: 10_000, seed: 42) { inputs in
  // Model uncertain cash flows with ±20% volatility
  let year1 = 30_000 * (1 + inputs[0])
  let year2 = 40_000 * (1 + inputs[1])
  let year3 = 50_000 * (1 + inputs[2])
  let year4 = 60_000 * (1 + inputs[3])

  return npv(discountRate: 0.10, cashFlows: [-100_000, year1, year2, year3, year4])
}

// Add uncertainty inputs (normal distribution with 20% std dev).
// `DistributionNormal` conforms to `SeedableDistribution`, so each input draws
// from the run's generator and the seed above actually reaches the samples.
for year in 1...4 {
  simulation.addInput(SimulationInput(
    name: "Year \(year) Return Variance",
    distribution: DistributionNormal(0.0, 0.20)
  ))
}

let results = try simulation.run()
let var95 = results.valueAtRisk(confidenceLevel: 0.95)

print("\nRisk Analysis:")
print("Expected NPV: \(results.statistics.mean.currency())")
print("95% VaR: \(abs(var95).currency()) (worst case with 95% confidence)")
print("Probability of loss: \((results.probabilityBelow(0) * 100).number())%")

// Reproducibility is guaranteed per execution path: a seeded GPU run and a
// seeded CPU run are each internally reproducible but produce different
// streams, and a GPU failure falls back to the seeded CPU path, recorded in
// `results.executionNotes`. Set `enableGPU: false` to pin one path.

// → Decision: Approve investment ✓
//    Strong positive NPV, profitable across rate scenarios, low probability of loss
```

This shows the power of BusinessMath: **calculate, analyze, and decide** in one workflow.

---

## What You Can Build

### 📊 Financial Modeling & Forecasting
Build revenue models, forecast cash flows, and model business scenarios with calendar-aware time series operations. Supports daily through annual periods with fiscal calendar alignment (Apple, Australia, UK, etc.).

→ [Guide: Building Revenue Models](Sources/BusinessMath/BusinessMath.docc/3.3-BuildingRevenueModel.md) | [Forecasting Guide](Sources/BusinessMath/BusinessMath.docc/3.2-ForecastingGuide.md)

### 💰 Investment Evaluation
Calculate NPV, IRR, MIRR, profitability index, and payback periods. Handle irregular cash flows with XNPV/XIRR. Includes loan amortization with payment breakdowns (PPMT, IPMT).

→ [Guide: Investment Analysis](Sources/BusinessMath/BusinessMath.docc/3.8-InvestmentAnalysis.md) | [Time Value of Money](Sources/BusinessMath/BusinessMath.docc/1.3-TimeValueOfMoney.md)

### 📈 Securities Valuation
Value equities (DCF, DDM, FCFE, residual income), price bonds (duration, convexity, credit spreads), and analyze credit derivatives (CDS pricing with ISDA Standard Model, Merton structural model).

→ [Equity Valuation](Sources/BusinessMath/BusinessMath.docc/3.9-EquityValuationGuide.md) | [Bond Valuation](Sources/BusinessMath/BusinessMath.docc/3.10-BondValuationGuide.md) | [Credit Derivatives](Sources/BusinessMath/BusinessMath.docc/3.11-CreditDerivativesGuide.md)

### 📉 Risk & Simulation
Run Monte Carlo simulations with 15 probability distributions. Calculate VaR/CVaR, perform stress testing, and aggregate portfolio risks. Model uncertainty with scenario analysis.

→ [Monte Carlo Guide](Sources/BusinessMath/BusinessMath.docc/4.1-MonteCarloTimeSeriesGuide.md) | [Risk Analytics](Sources/BusinessMath/BusinessMath.docc/2.3-RiskAnalyticsGuide.md)

### ⚡ Optimization
Optimize portfolios (efficient frontier, Sharpe ratio maximization), solve integer programming problems (branch-and-bound, cutting planes), and allocate capital optimally. **GPU-accelerated genetic algorithms** provide 10-100× speedup for large-scale optimization (populations ≥ 1,000) with automatic Metal acceleration on Apple Silicon.

→ [Portfolio Optimization](Sources/BusinessMath/BusinessMath.docc/5.2-PortfolioOptimizationGuide.md) | [Optimization Guide](Sources/BusinessMath/BusinessMath.docc/5.1-OptimizationGuide.md) | [GPU Acceleration](Sources/BusinessMath/BusinessMath.docc/5.16-GPUAccelerationTutorial.md)

---

## Installation

### Swift Package Manager

Add BusinessMath to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/jpurnell/BusinessMath.git", from: "2.7.0")
]
```

**Or in Xcode:** File → Add Package Dependencies → Enter repository URL

The package vends three products: **`BusinessMath`** (the library), **`BusinessMathDSL`** (a declarative result-builder surface for expressing models and scenarios), and **`BusinessMathMacros`** (macro declarations backed by a SwiftSyntax plugin; not built on Linux). `BusinessMath` does not depend on the macros, so a Playground can import it without loading a compiler plugin.

---

## Getting Started

### 📚 Documentation
**73 comprehensive guides** organized into 5 parts (Basics, Analysis, Modeling, Simulation, Optimization):

- **[Documentation Home](Sources/BusinessMath/BusinessMath.docc/BusinessMath.md)** - Complete structure and index
- **[Learning Path Guide](Sources/BusinessMath/BusinessMath.docc/LearningPath.md)** - Four specialized tracks:
  - Financial Analyst (15-20 hours)
  - Risk Manager (12-15 hours)
  - Quantitative Developer (20-25 hours)
  - General Business (10-12 hours)
- **[Getting Started](Sources/BusinessMath/BusinessMath.docc/1.1-GettingStarted.md)** - Quick introduction with examples

### 💻 Code Examples
**Detailed examples** for common workflows:

- **[QUICK_START_EXAMPLE.swift](Examples/QUICK_START_EXAMPLE.swift)** - 🚀 Copy-paste investment analysis example (start here!)
- **[EXAMPLES.md](Documentation/EXAMPLES.md)** - Time series, forecasting, loans, securities, risk, optimization
- **[All DocC Tutorials](Sources/BusinessMath/BusinessMath.docc/)** - 73 comprehensive guides with compiled examples

## What's Included

### Core Library
- ✅ **Generic time series** with calendar-aware operations
- ✅ **Time value of money** (NPV, IRR, MIRR, XNPV, XIRR, annuities)
- ✅ **Forecasting** (trend models: linear, exponential, logistic)
- ✅ **Seasonal decomposition** (additive and multiplicative)
- ✅ **Growth modeling** (CAGR, trend fitting)
- ✅ **Loan amortization** (payment schedules, PPMT, IPMT)
- ✅ **Financial statements** (role-based architecture with multi-statement account support)
- ✅ **Securities valuation** (equity: DCF, DDM, FCFE; bonds: pricing, duration, convexity; credit: CDS, Merton model)
- ✅ **Risk analytics** (VaR, CVaR, stress testing)
- ✅ **Monte Carlo simulation** (15 distributions, sensitivity analysis)
- ✅ **Portfolio optimization** (efficient frontier, Sharpe ratio, risk parity)
- ✅ **Genetic algorithms** (GPU-accelerated for populations ≥ 1,000, automatic Metal acceleration)
- ✅ **Integer programming** (branch-and-bound, cutting planes)
- ✅ **Financial ratios** (profitability, leverage, efficiency)
- ✅ **Real options** (Black-Scholes, binomial trees, Greeks)
- ✅ **Multiple linear regression** (OLS with QR decomposition; CPU, Accelerate, and Metal matrix backends)
- ✅ **Data envelopment analysis** (CCR and BCC, super-efficiency, async solver)
- ✅ **Hypothesis testing** (t-tests, chi-square, F-tests, A/B testing)
- ✅ **Model validation** (fake-data simulation, parameter recovery)
- ✅ **Reproducible simulation** (`seed: UInt64?` or `using: inout G` across the distribution family, Monte Carlo, scenario generation and the GPU path; unseeded paths are documented as non-reproducible by contract rather than left ambiguous)
- ✅ **Dependency cycles** (detection over formula-holding models, decidable linear/nonlinear classification, and exact solution of linear cycles rather than iteration)

### Documentation & Testing
- 📚 **75 comprehensive guides** (~52,400 lines of DocC documentation; 82 pages with the landing and part pages), every code block compiled against the module
- ✅ **100% documentation coverage** — 8,465 of 8,465 public APIs documented
- ✅ **10,185 tests** across 1,012 test suites (100% pass rate, 0 known issues)
- ✅ **Quality gate at 0 errors, 0 warnings** across the 53 checkers `quality-gate --check all` runs (count from the gate itself, 2026-12-21). On that date, on a machine at load 170 to 320, `test` and 49 of the others passed with nothing outstanding; `xcode-build` hit its 600 s budget and `doc-run` killed three load-sensitive articles (2.5, 5.11, 5.16), neither a finding about the code, and both are re-run on a quiet machine before a release. Which checkers the pre-commit and pre-push hooks run is set per checkout and is not counted here
- 📊 **Performance benchmarks** for typical use cases
- 🎓 **Learning paths** for different roles

## Requirements

- **Swift 6.2** or later — the manifest declares `swift-tools-version: 6.2`
- **`BusinessMathDecimal` (from 3.0.0-alpha.22) needs Swift 6.4 and, on Apple platforms, OS 26.** It provides `RealDecimal128`, an IEEE 754 decimal128 number that every `Real`-generic API accepts, built on [DecimalAnnex](https://github.com/xwu/DecimalAnnex). The module is absent on an older compiler and the rest of the package is unaffected. Every elementary and special function of `Real` is computed in decimal (none through `Double`); the trigonometric functions, `erf`, `erfc`, `gamma`, `logGamma` and `exp2` are correctly rounded in every argument of the committed sweeps. See the CHANGELOG for the measured accuracy of each.
- **Platforms**: iOS 17+, macOS 14+, tvOS 17+, watchOS 10+, visionOS 1+, as declared in `Package.swift`. Linux and Android build too, with `BusinessMathMacros` excluded on Linux; Metal-backed GPU paths require Apple Silicon and fall back to CPU elsewhere.
- **Dependencies**: [Swift Numerics](https://github.com/apple/swift-numerics) (for `Real`), [Swift Collections](https://github.com/apple/swift-collections), [swift-docc-plugin](https://github.com/swiftlang/swift-docc-plugin), SwiftDeterminism (seeded generators), and [swift-crypto](https://github.com/apple/swift-crypto) — linked only where CryptoKit is absent (Linux, Android)

---

## Real-World Applications

- **Financial Analysts**: Revenue forecasting, DCF valuation, scenario analysis
- **Risk Managers**: VaR/CVaR calculation, Monte Carlo simulation, stress testing
- **Corporate Finance**: Capital allocation, WACC, financing decisions, lease accounting
- **Portfolio Managers**: Efficient frontier, Sharpe ratio optimization, risk parity
- **Quantitative Developers**: Algorithm implementation, model validation, backtesting
- **FP&A Teams**: Budget planning, KPI tracking, executive dashboards

---

## Release Notes

📢 **[Release history](CHANGELOG.md)** - Every release back to 1.0.0. The 2.6.0 entry opens with a table of the results that changed, since most of that release moves numbers without moving signatures.

## Contributing

Contributions welcome! Please:

1. Fork the repository
2. Create a feature branch (`git checkout -b feature/amazing-feature`)
3. Ensure all tests pass (`swift test`)
4. Add tests for new functionality
5. Update documentation
6. Open a Pull Request

📖 See **[CONTRIBUTING.md](CONTRIBUTING.md)** for detailed guidelines and code standards.

---

## License

**AGPLv3, with a commercial licence available** — see [LICENSE](LICENSE) and
[LICENSING.md](LICENSING.md).

Free to use, modify and distribute if you publish your source. If you want to
embed this in a proprietary product or offer it as a hosted service without that
obligation, a commercial licence removes the copyleft terms.

The network clause (AGPLv3 §13) is deliberate: running this as a service is a
form of use the copyleft is meant to reach.

The permissive layers of the family — SwiftExcelCore, SwiftXLSX, SwiftZIP — are
Apache 2.0 and carry no copyleft.

## Support

- **Documentation**: [BusinessMath.docc](Sources/BusinessMath/BusinessMath.docc/)
- **Issues**: [GitHub Issues](https://github.com/jpurnell/BusinessMath/issues)
- **Discussions**: [GitHub Discussions](https://github.com/jpurnell/BusinessMath/discussions)
- **Examples**: [QUICK_START_EXAMPLE.swift](Examples/QUICK_START_EXAMPLE.swift) | [EXAMPLES.md](Documentation/EXAMPLES.md)

---
