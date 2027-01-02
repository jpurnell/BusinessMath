# BusinessMath Master Plan

**Purpose:** Source of truth for project vision, architecture, and goals.

## Mission

A Swift library for financial analysis, forecasting and quantitative modelling whose numbers can
be trusted without being re-derived. Two things follow from that and shape most decisions here:

1. **The library does not lie about what it does.** A wrong number is a bug; a confident wrong
   *answer* is worse, because the caller has no reason to check it. Where a capability was
   documented and did not exist, the correction has been retraction, not silence — see the 2.6.0
   removal of the two circular-dependency detectors.
2. **Where a number cannot be exact, the library says so.** Measured accuracy belongs in the doc
   comment, non-reproducibility belongs in the signature, and a seeded path that silently falls
   through to a global generator is a defect even when every test passes.

The long form of this, with the ordering and the reasoning, is `project/plans/TrustPlan.md`.

---

## Targets

Four targets, declared in `Package.swift` at `swift-tools-version: 6.2`.

| target | shape | what it is for |
|---|---|---|
| **BusinessMath** | 714 source files, ~195,844 lines | The library. Time series and fiscal calendars, time value of money, forecasting and seasonal decomposition, financial statements, securities and credit valuation, risk analytics, Monte Carlo, optimisation (simplex, branch-and-bound, heuristics, GPU), statistics and distributions. Generic over `T: Real`; sampling, statistics, forecasting, text formatting and the randomised optimizers also require `BinaryFloatingPoint`. |
| **BusinessMathDSL** | 15 source files, 4,129 lines | A declarative result-builder surface over the modelling types, for expressing scenarios and models as prose-shaped Swift. Depends only on swift-numerics; deliberately not merged into the core. |
| **BusinessMathMacros** | 2 source files, 294 lines | The macro declarations, backed by the `BusinessMathMacrosImpl` SwiftSyntax compiler plugin. Kept out of `BusinessMath`'s dependency list so Playgrounds do not have to load a plugin. Not built on Linux. |
| **TestSupport** | 11 source files, test-only | Shared test infrastructure — `FloatingPointClaims` (which kind of exactness an assertion claims), `SeededRNG` / `DeterministicHelpers` (reproducible draws), `ConditionTraits` and `PlatformSupport` (skip conditions that name their reason). Used throughout `BusinessMathTests`. |

A previous generated revision of this document recorded "TestSupport — Not yet implemented".
That was wrong: it exists at `Tests/TestSupport`, is declared in `Package.swift`, and the test
suite depends on it.

---

## Current Status

**3.0.0-alpha.23, 2027-01-01 (tagged `v3.0.0-alpha.23`): everything below since alpha.22, plus the calendar sweep, the bond dates and the Network adjacency layer.** The calendar sweep (PRs #46 to #48) refuses a date the calendar cannot answer for at every public entry point, makes the bond initialisers throw (source-breaking), anchors coupon dates to maturity under Excel's end-of-month rule (`CouponRollRule`), rebuilds `CallableBond`'s tree against an independent oracle (volatility now additive, a behaviour change), prices a matured bond at zero and reads years before 1 CE astronomically. The Network module gains `GraphAdjacency`, `CSRGraph` and `adjacency:` entries for every algorithm under `AlgorithmLimits`, parallel and deterministic PageRank, eigenvector and degree, Dijkstra (`WeightedPaths`), pivot sampling and eigenvector by component (PRs #49 and #50, ADR-012 and its addendum; SwiftGraphEngine's phase 5 consumes it), every existing graph answer unchanged. Figures: `CHANGELOG.md` [3.0.0-alpha.23]. 3.0.0 is still not tagged.

**3.0.0-alpha.22 plus conformance batches 2 and 3, 2026-12-16 to 2026-12-21 (released in alpha.23; on `main` at `f7df6b09` then): the distribution families are fixed against the 56-family sweep, quantiles say when they overflow, and the ends of the support are the ends.** Batch 2 (fourth set: shared inverses, bounded metalog, moment-fit residuals) and batch 3 (fifth set: subnormal and near-overflow arguments across 20 families, large-shape saddle-point forms, quantiles clamped to the support) are merged. Added `ContinuousDistribution.quantileResult(_:)` and `QuantileResult` (`.value`, `.overflow(sign:)`, `.underflow`); a quantile whose true value is positive but below the smallest positive number now returns that number, not 0 (owner decision 2026-12-20, the generalised inverse); `quantile(0)` and `quantile(1)` are the ends of the support for Gamma, ChiSquared, F and T (they were NaN; `QuantileEndpointTests` holds all 49 continuous conformers to it, in `Double` and `RealDecimal128`); the inverse incomplete gamma and beta no longer bisect a bit at a time at a tiny normal root (1e-3000 in well under a second). Also added `DiscreteDistribution.quantileValue(_:)` and the Latin hypercube / Sobol fix for value tables. Housekeeping on top of that (2026-12-21): the last unseeded draws in `Tests/` are seeded, `CreditSpreadModel.creditSpread` and `CreditCurve.hazardRate` no longer clamp an out-of-domain input to a plausible number, `DenseMatrix.cholesky()` and `choleskyDecomposition` share one scale-aware pivot floor, and the README counts are measured. Figures and open items: `CHANGELOG.md` [Unreleased], `HANDOFF.md`, `project/plans/DECIMAL_READINESS.md`. Nothing in the 3.0.0 release gate changed: 3.0.0 is still not tagged.

**3.0.0-alpha.22, 2026-12-16: the shared inverses, the bounded metalog and the moment-fit residuals are fixed.** Pearson V and Student t quantiles keep their digits in the upper tail (`Double` Pearson V 2.0 to 13.3 digits, 78 failures to 0); chi-squared and gamma quantiles below the smallest `Double` return the correctly rounded value; the bounded metalog cdf bisects on the offset from the bound (0.9 to 27.6 digits decimal); the moment fit reaches the lognormal line and the boundary in milliseconds. Figures: `project/plans/DECIMAL_READINESS.md`, "fourth set". Open: the discrete-quantile API (`Int.max` sentinel), the speed work, the correctly rounded `Double` package. 3.0.0 is not tagged.

**3.0.0-alpha.22, 2026-12-10: the generic distribution families are measured by a seeded sweep (measurement only).** `decimal-sweep family` and `sweep_decimal_families.py` (seed 20261212; 56 families, 500 cases each, decimal and `Double`) compare density, distribution function and quantile with mpmath at 120 digits, rechecked at 240. Most closed-form families are 29 to 34 digits in decimal; the defects (a wrong negative-binomial quantile, Pearson VI infinities, the moment fit refusing near-normal moments, cancellation near support bounds, a 22 to 28 digit group at extreme shapes) are listed in `project/plans/DECIMAL_READINESS.md` and the negative-binomial, logarithmic and Poisson quantiles, the differences near one and the distances to an upper bound were fixed the same day (the bounded metalog remains; the moment fit was fixed in the third set: starts near the normal and the lognormal line, cancellation-free central moments, no `1 - p` for a negative skewness, the `MomentFit` sweep complete in decimal and `Double`; the Pearson VI quantile and cdf, the general distribution's upper tail, the t quantile, the Levy quantile and the non-central F were fixed afterwards, second set; `DECIMAL_READINESS.md`, "Fixes of 2026-12-10" and "second set"). This closes the "measure the distribution families in decimal" item of the owner's order of work; the fixes are the next one.

**3.0.0-alpha.22, 2026-12-10: the `Double`-only distribution structs are becoming generic over `Real` (3.0.0 breaking, no aliases).** `DistributionMetalog`, `MetalogBoundedness`, `DistributionMomentFit`, `DistributionMVNormal`, `DistributionMVLogNormal`, `CorrelatedNormals` and the Nelson-Siegel curve are generic (tolerances derived, analytic densities). Three defects the conversion left are fixed (inverse Gaussian `cdf` beyond `2λ/μ = 700`, `DistributionGeneral.quantile`, `nonCentralFCDF`; figures in `DECIMAL_READINESS.md`). Group 3 (the six tabulated and discrete tables and the alias table) is done too, and so are the four types it had left: the metalog, the moment fit, the multivariate normal and log-normal and the Nelson-Siegel curve (its calibration stays `Double`, reason in `DECIMAL_READINESS.md`). Group 2 (chi-squared, F, t, Student t, Poisson, hypergeometric, negative binomial, logarithmic) is done on the same terms (worst 1.2e-31 relative in decimal). Group 1 (22 types: Cauchy, Laplace, Levy, Burr XII, Dagum, log-logistic, reciprocal, Pareto II, the three extreme-value laws, inverse Gaussian, the three Johnson-family laws, Erf, Erlang, Pearson V and VI, generalised and subjective beta, Myerson) is done: `Double` draws and values bit-identical (pinned), decimal accuracy measured at fixture level (worst 2.1e-30 relative, typically 1e-33). Remaining groups and the types that stay `Double`, with reasons, are in `project/plans/DECIMAL_READINESS.md`.

**3.0.0-alpha.22, 2026-12-08: a real decimal type is adopted.** `BusinessMathDecimal` (a fifth library target, built only on
Swift 6.4 and later) provides `RealDecimal128`, a wrapper BusinessMath owns around DecimalAnnex's `Decimal128`, conforming
to `Real`. This is the step 3.0.0 was waiting for (see the release gate below), and it is not yet sufficient to release:
- [x] BusinessMathDecimal: the wrapper, its `Real` conformance, and the test that fails when upstream conforms.
- [x] `DecimalReadinessTests.check(RealDecimal128.self)` passes: the package's assumptions hold for a real decimal type.
- [x] Accuracy measured against mpmath for the sixteen elementary functions computed in decimal (0.50 to 4.54 units in the last place by the committed sweep; `expMinusOne` was 4.43 and is fixed: 0.499999 from 2026-12-09), and
      through `payment`, `presentValue`, `futureValue`, `npv`, `irr`, the annuity functions and `numberOfPeriods`.
- [x] `erf`, `erfc`, `gamma` and `logGamma` computed in decimal at 100 digits (2026-12-09) and correctly rounded in every
      argument of the committed sweep against mpmath (10,000 each; worst error 0.499995, 0.499944, 0.499921 and 0.499984 of
      a unit in the last place), with the type's range rather than `Double`'s. Twenty functions are in decimal.
- [x] The accuracy sweeps are reproducible from the repository (2026-12-09): the `decimal-sweep` executable target draws
      arguments from SwiftDeterminism's generator, and `Scripts/reference-fixtures/sweep_decimal_functions.py` (no arguments)
      is the canonical run. The earlier figures came from scripts using Python's `random` and could not be rerun.
- [x] A committed speed comparison (2026-12-09): `swift run -c release decimal-sweep bench`; `RealDecimal128` takes 6 to 28 ns for arithmetic (tens to a hundred times `Double`), 400 to 800 times for the sixteen 38-digit functions (`root` 2,100), and 9,000 to 35,000 times for the 100-digit and trigonometric ones (40 to 260 microseconds a call); through `npv`/`irr` 18 to 19 times. See `DECIMAL_READINESS.md`, "Speed".
- [x] Fast paths for `exp`, `log`, `logGamma`, `erf` and `erfc` (2026-12-21, branch `agent/fast-path`, not yet merged): a 192-bit binary computation with a derived error bound, returned only when the bound proves the 34-digit rounding, `Wide` otherwise. `exp` and `log` are now correctly rounded (their last digit changed where the 38-digit fixed point was not the nearest value; listed in `project/plans/decimal_fast_path_changes.tsv`); 6x to 7.5x faster, `erf` and `erfc` 36x to 45x, `logGamma` 129x to 145x. Measured against mpmath on 200,000 arguments per function: `DECIMAL_READINESS.md`, "The fast paths". Option H and the other functions of `PROPOSAL_decimal_speed.md` are not done.
- [x] `sin`, `cos`, `tan`, `asin`, `acos`, `atan` and `atan2` computed in decimal (2026-12-09), in `Wide`, with a reduction modulo π/2
      that carries as many digits of 2/π as the argument's exponent needs (6,900 stored) and retries near a multiple of π/2;
      correctly rounded in every argument of the committed sweep (worst 0.499994 ulp; 10,000 each), over the whole range.
      `exp2` is correctly rounded too (it was measured at 8.94). All 27 `Real` functions are in decimal; none goes through `Double`.
      The normal, t, chi-squared and beta families can now reach 34 digits; their own accuracy in decimal is unmeasured.
- [ ] The macOS CI job runs Swift 6.3.3 and does not build or test the module. Only the Linux jobs (6.4.2) do.
- [ ] No accuracy measurement yet for statistics, simulation or the iterative solvers other than `irr`.
- [ ] DecimalAnnex is 0.4.2. Its API may change before 1.0, and it requires Apple OS 26.

**The 3.0.0 release gate (decided 2026-12-07):** no more alphas; 3.0.0 is released once a real decimal type is adopted
and its accuracy measured. The type is the Swift Forums one (xwu/DecimalAnnex), reached through a wrapper and never a
retroactive conformance. The heuristic optimizers keep `BinaryFloatingPoint` on purpose.

**3.0.0-alpha.23 (2027-01-01; tagged `v3.0.0-alpha.23`)** — the calendar sweep and bond dates (source-breaking: bond initialisers throw), and the Network adjacency layer at engine scale (additive). SwiftGraphEngine pins it by exact version for its `SwiftGraphAlgorithms` product.

**3.0.0-alpha.22 (2026-12-16; tagged `v3.0.0-alpha.22`)** — a real decimal type (`BusinessMathDecimal`), distributions generic over `Real` (source-breaking), and the defects found by the seeded family sweep. This revises the 2026-12-07 decision above of no more alphas: downstream packages (the SwiftExcel family) need a tag to build against.

**3.0.0-alpha.21 tagged 2026-12-05** (`v3.0.0-alpha.21`; no GitHub release entry, as for the alphas after alpha.13) — many money paths no longer require `BinaryFloatingPoint` (statistics, sampling, forecasting, formatting and randomised optimizers still do), in preparation for a decimal
type: the unneeded constraints removed, dated money functions built from integer day counts, risk quantiles and the CDS spread counted
without `Int` conversion, and debt covenants made generic (source-breaking; also fixes a `preconditionFailure` on non-`Double` custom
covenants). Statistics and simulation that compute in `Double` keep the constraint. Audit and plan:
`project/plans/proposals/BinaryFloatingPointAudit.md`.

**3.0.0-alpha.20 (2026-11-25; tagged `v3.0.0-alpha.20` at `9f9a1f06`) — a NaN `Date` no longer traps `Period.day` or `FiscalCalendar` on Linux (Swift 6.4.x).** `calendarSafe(_:)` substitutes the Julian epoch (what Darwin answers) before `Calendar` is called; infinities and finite dates are unchanged; `Period.custom` and decoding still reject non-finite dates. Guarded by `NaNDateSafetyTests` (child-process exit tests, red on Linux first). No API change.

**3.0.0-alpha.19 (2026-11-23; tagged `v3.0.0-alpha.19` at `2028ca17`) — speed fix and swift-crypto floor.** The grouped-ranking toolkit and the penalised `LogisticRegression.fit` carry `@_specialize(exported: true, where T == Double)` so a caller using `Double` runs about thirty times faster (guarded by `GroupedRankingPerformanceTests`, optimised build only); no API or result change. The minimum swift-crypto is now 5.1.2 (Linux and Android only; resolution and a macOS build checked, Linux not run locally).

**3.0.0-alpha.18 (2026-11-21; tag pending the owner after the release PR merges) — `Statistics/GroupedRanking` and a penalised
`LogisticRegression.fit`**, built as phases B1 to B7 of `project/plans/proposals/BusinessMathGroupedRanking.md` (ADR-011), documented in the DocC
article `2.8-GroupedRanking`. A generic toolkit for fitting what predicts a choice **within** each group: the conditional-logit (subset) and
Plackett-Luce (ranking) likelihoods over `GroupedChoiceData` (dense or sparse, optional fixed offsets), a prior-centred penalty on each
weight's relative change with non-negativity, per-group ranking metrics, a bootstrap over groups, grouped and nested k-fold, and
`HeldOutComparison`; and `LogisticRegression.fit(penalty:)`, a ridge-type fit that returns a result where the unpenalised fit refuses separated
data. Additive; no existing symbol changes. Pending: the MCP tools (phase D, in businessMathMCP) and ClassGraph's migration onto this toolkit
(phase C, in ClassGraph).

**3.0.0-alpha.17 shipped 2026-11-14** — the Network module gains weighted graphs and the graph measures that lived in the ClassGraph package
(`WeightedGraph`, weighted centrality, community and brokerage measures, diffusion, seed selection, p-median siting, a metric registry with a
stored-record envelope; ADR-006 to ADR-010, plan `project/plans/upcoming/NetworkWeightedGraph.md`). Two existing functions change their answers:
`Graph.eigenvectorCentrality` is correct on bipartite graphs and returns `nil` when not converged within `maxIterations`, and
`Graph.louvainCommunities` contracts communities between passes. Signatures unchanged.

**3.0.0-alpha.16 shipped 2026-11-13** — exact, tie-aware Spearman's rho: `spearmanDistribution`, `spearmanCriticalValues`, `spearmanTest`, checked
against brute force, an independent exact programme, R, SciPy, Monte Carlo and Zar's table. Additive.

**3.0.0-alpha.15 shipped 2026-11-12** — `wilsonInterval`, `medianAbsoluteDeviation` and `poissonSurvival` for the Diagnostics Hub's analysis
slice, checked against R and SciPy, plus an assessment of the library's anomaly detectors against the hub's spike rule. Additive.

**3.0.0-alpha.14 shipped 2026-11-12** — exact, tie-aware rank-sum distribution and critical values (`rankSumDistribution`,
`rankSumCriticalValues`), checked against brute force, exact Python integers, NumPy, R and Monte Carlo. Additive.

**3.0.0-alpha.13 shipped 2026-11-11** — tie-corrected concordance checked against SciPy and R, `ConcordanceResult.friedmanCorrected`; an all-tied
panel now answers `nan`; SABR ATM and `SimulatedAnnealing` guards.

**3.0.0-alpha.12 shipped 2026-10-10** — a security fix: `CapitalAllocationOptimizer.optimizeIntegerProjects` sized a table from caller-supplied
numbers and could end the process; the validating form `optimizeIntegerProjects(validating:budget:)` bounds it (see the CHANGELOG entry).

**3.0.0-alpha.11 shipped 2026-10-04** — twenty-two divisions a wider `fp-division-unguarded`
reads (a divisor followed back through `let d = Double(n)`, and a `Double` parameter as a divisor
in its own right). Eighteen were already safe and now carry the bound where the division is.
Four sat in three public functions that answered for a zero divisor — `bs`, `applyAntiDilution`,
`Lease.depreciation` — and now return `.nan`; `Lease.carryingValue` looks the period up before it
divides. No signature changed. 8,975 tests / 837 suites.

**3.0.0-alpha.10 shipped 2026-09-30** — `FormattedValue` supplies `<=` and `>=` rather than
letting Swift synthesise them as negations, which invert on a NaN. Prophylaxis: the type
constrains `T: FloatingPoint`, so the hazard is never conditional, but no validation guard uses
it yet. 8,962 tests / 835 suites, gate 46/46 at 0 errors and 0 warnings.

**3.0.0-alpha.9 shipped 2026-09-29** — the Linux fallback logger is compiled on every platform
as `BusinessMathFallbackLogger` and aliased to `Logger` only where OSLog is absent. No behaviour
change; the change is that a Mac now typechecks it and can test it. Nine tests cover what had
been broken.

**3.0.0-alpha.8 shipped 2026-09-29** — the contaminated-input campaign, all five phases closed.
~1,200 sites read, ~215 real defects, 6 hard crashes, 32 commits. One class: *a guard that is
correct while the value it returns is a claim landing at the favourable end of a scale the
caller reads.* The principle it produced is worth more than any individual fix:

> The question is not "does this check for NaN". It is: **when the comparison cannot be
> evaluated, which way does the default fall?**

`GaussianElimination` was clean because an unevaluable comparison lands on the failure enum.
`FinancialValidation` held the campaign's worst defect because the identical mechanism landed
on "valid" — `ModelValidator` printed `✅ Validation PASSED — 0 errors, 0 warnings` for a
projection with NaN assets and NaN revenue. Full accounting in CHANGELOG.md; the campaign
narrative and its phase table are in `HANDOFF.md`.

**A note on this section's own drift.** alpha.8 and alpha.9 were tagged on 2026-09-29 and
reached neither this file nor the CHANGELOG — the campaign's 32 commits sat under
`[Unreleased]`, and this file's Last Updated still read 2026-09-18 / alpha.7 three releases
later. The doc-housekeeping rule exists because nothing compiles these files, and this is what
it looks like when the rule is skipped: not a wrong statement, an absent one.

Two older irregularities were checked during this pass and are **not** drift:

- **alpha.4 has no CHANGELOG heading of its own, deliberately.** Its content is folded into the
  alpha.5 section under a note saying exactly that — "so the record says what happened instead
  of implying a tidier history". Left alone; retro-fitting it would undo a decision that was
  made on purpose and written down.
- **alpha.1, alpha.2 and alpha.3 have GitHub releases whose git tags do not exist**, in this
  clone or on the remote. The releases survive as orphans pointing at `main`. Recreating them
  would mean guessing which commit each shipped from, so they are recorded here instead.

The real release-side gap was the inverse: **alpha.4 through alpha.9 were tagged and never
released on GitHub.** Backfilled 2026-09-30.

**The four Bessel functions landed 2026-09-11**, unreleased. `besselJ`, `besselY`, `besselI`
and `besselK` in `Statistics/SpecialFunctions/`. With them, Excel's engineering block holds no
mathematics this package lacks. Additive, so `PROPOSAL_bessel_functions.md` §8 places them in
**3.1.0**, and nothing about them blocks 3.0.0 final.

The design proposal's §5.3 method — ascending series below a crossover, Hankel asymptotic above
— was **not** used, and the reason is worth keeping: the two carry `ε·e^x` and `e^(−2x)`, which
move in opposite directions, leaving a band where neither reaches the §6.4 bar of 1e-12. For K
that band is most of a decade of argument. Temme's series and Steed's continued fraction, which
converge rather than being asymptotic, close it. Measured at better than 1.8e-13 across 59,928
argument-order pairs against mpmath.

**3.0.0-alpha.2 shipped 2026-09-09** — the breaking set complete.

**3.0.0-alpha.1 shipped 2026-09-09** — the breaking set, and only the breaking set. Both
parked branches merged: the `SaaSModel`/`SubscriptionBoxModel` LTV delegation with
`CLVDefinition.perpetuityDue` and a parametric `customerLifetimeValue`, and `optimizeDetailed`
throwing on DE and PSO so a seeded run can use the GPU again.

Shipped as a **pre-release** deliberately. `from:` ranges exclude pre-releases, so the
README's own `from: "2.7.0"` keeps every existing consumer on 2.18.0 until they ask for the
alpha by exact version. A minor bump would have upgraded them into three source-breaking
changes on their next `swift package update`, which is the thing a major version exists to
prevent — the question was never whether anyone used the API today.

Nothing was added to justify the number. §0.1 of the scope document has said since
2026-08-23 that exactly three things force the major, and this is that list arriving.

**3.0.0-alpha.2 deletes `sampleSize`**, which completes the breaking set. All four items
§0.1 named as forcing a major have now shipped: `optimizeDetailed` throwing, the
`CLVDefinition` case, the template delegation, and this deletion. **3.0.0 final is this code
with the pre-release suffix dropped**, once the alpha has been exercised.

The deletion is worth recording for its arc rather than its size. `sampleSize` was Cochran's
single-sample survey formula under an A/B test's summary line, understating a two-arm sizing
by 4.07× — 384 per arm where the answer is 1,565 — so a team using it ran at a quarter of the
sample they needed and read the null result as "no difference". Found in the 2.6.0 audit,
deprecated additively in 2.7.0 alongside a correct replacement, and deleted eleven releases
later. The finding outlived the function: the correction-factor test still asserts 4.07×,
with the legacy 384.145735 recorded as a constant rather than recomputed.

**2.18.0 shipped 2026-09-09** — the ETS parameter fitter, a complex-number text codec, one
GPU read-back fix, and chapter 7 on marketing analytics.

`TimeSeries.fitETS()` lets a Holt-Winters model search for its own alpha, beta and gamma;
`ETSSeasonality` names the three cases Excel encodes in one numeric argument and closes
`FORECAST.ETS.SEASONALITY` over detection that already existed; `smape` joins the error
metrics with the halved denominator **measured** in Excel rather than chosen. `Complex` gains
`notation` and `init?(notation:)` as members rather than a conformance, so `description` is
untouched.

The fix is worth naming because of its shape. A Metal read-back appended only on a successful
vector conversion, so a failure returned a batch shorter than the population — which the
caller then indexed by population size. An out-of-range crash rather than a wrong answer,
unreachable through the public API today and one conformance away from reachable. Batch
conversion now returns every element or `nil`, never a prefix.

**Two branches are parked, both breaking, and together they are 3.0.0.**
`feature/stage-6-template-delegation` carries the `SaaSModel`/`SubscriptionBoxModel` LTV
delegation plus `CLVDefinition.perpetuityDue` and a parametric `customerLifetimeValue`.
`feature/gpu-seeded-acceleration` makes `optimizeDetailed` throw on DE and PSO, which is what
lets GPU and a seed work together again. The remaining breaking item — deleting the
`sampleSize` deprecated in 2.7.0 — is not started. Next step is a review of the two branches
against feature-completeness, then **v3.0.0a**.

**2.17.0 shipped 2026-09-09** — stage 5 of the marketing leg, and one shipped constant turned
into a parameter. `Marketing/Attribution/` puts heuristics, Markov removal effect and exact
Shapley behind one protocol whose shared contract is efficiency; `Basket/AssociationRules`
reports lift and leverage beside the confidence that misleads; `Segmentation/Behavioural`
groups by feature similarity or shared behaviour and publishes the row order it used.

**The constraint penalty weight is no longer hardcoded.** It was the literal `100` in all five
constrained heuristics with no way in, which is a defect rather than a preference: the weight
has to match the objective's scale, and 100 against an objective measured in millions returns
an infeasible point while saying nothing. Found while reviewing an unrelated proposal, filed as
§10.5 of the optimization gap proposal, fixed additively with the default unchanged.

**Stage 6 is written and parked.** `feature/stage-6-template-delegation` carries the
`SaaSModel`/`SubscriptionBoxModel` LTV delegation, which is source-breaking and therefore waits
for 3.0.0 with the other two breaking items. 3.0.0 itself is deliberately not close — the
scope wants more than one sweep before it is cut.

**The marketing leg, now released through stage 5.** Twenty commits since 2.15.0 have added
twenty-eight source files across four new areas of `Statistics/` — Regression's
`LogisticRegression`, Classification, Survival, Concentration — a new top-level `Network/`
(graph, traversal, centrality, community, Markov, projection) and a new top-level
`Marketing/` (value, pricing, response, segmentation). Nothing was removed and no existing
signature changed, so the largest additive surface in the project's history is a *minor*
release. Stages 0 through 4 of `project/plans/upcoming/MarketingLeg.md` §3.5 are complete;
stages 5 (attribution, basket, behavioural segmentation) and 6 (template LTV delegation)
are open and mutually independent.

The theme carries over from 2.14.0 and 2.15.0 unchanged: **refusal where the wrong answer is
a well-formed number.** Separated logistic data has no MLE and the enormous coefficients an
unguarded optimizer stops at come with a perfect in-sample AUC. A survival sample with no
observed failures has short follow-up, not immortality. Inelastic demand has no
profit-maximising price and the closed form returns a negative one. A cohort that has not
reached offset three has no retention there, and scoring it as zero drags the pooled curve
down threefold while leaving it monotone and smooth.

And the verification discipline is the one the oracle audit taught: **an identity beats a
fixture.** AUC is checked against the Mann–Whitney statistic exactly, ties included;
Kaplan–Meier against the empirical survival function it must reduce to; Gini against its own
second formula; the two uplift estimators against each other, algebraically equal on a
balanced saturated design and computed by separate code paths; three demand-curve optima
against the Lerner condition, which checks three closed forms against three elasticity
functions at once. Several of those needed no reference implementation at all.

**2.15.0 shipped 2026-09-08** — Risk Solver's distribution surface, finished. 52 names
landed and 5 excluded, and the five are excluded because they are not mathematics: they
resolve stored data or declare a solver role, which is a spreadsheet host's job.

**Three rows were blocked on a wrapper, not on mathematics.** `PsiGammaAlt`,
`PsiChiSquareAlt` and `PsiStudentAlt` could not be fitted while their distributions took
whole-number shapes — a Newton solve varies a parameter continuously, and rounding it to an
integer each step gives a derivative that is zero almost everywhere. But `gammaCDF` and
`gammaQuantile` already took a `Double` shape and were being handed `Double(r)` from an
`Int` field, and `tCDF` converts `T(df)` on its second line. The mathematics was continuous
throughout; only the public signatures were narrow. Widening them was most of the work, and
`DistributionStudentT` was the single genuinely new type.

**Two closed forms replaced quadrature that was right where it was tested.**
`E(|z| − γz)^δ` on a grid is exact at `δ = 2`, so a test at the GARCH corner passes and the
method looks sound; at fractional `δ` the integrand behaves like `|z|^δ` at the origin and
Simpson's error falls off as `n^-(δ+1)` rather than `n^-4`. Writing the test against an
*exact* oracle is what exposed it — a tolerance-tuned test would have passed the grid
forever. Same shape as the audit's lesson below, one release later.

**One number came from outside the package entirely.** `PsiNormalSkew`'s skew-to-median map
is unstated in Frontline's documentation and was settled by sampling it in Excel: mean
≈ 43.5, median ≈ 45, σ ≈ 9 against this implementation's 43.4396 / 45 / 9.1147, where the
alternative reading predicted 34.45 / 35 / 9.91. Argument had reached a defensible answer;
measurement is what made it true.

**2.14.0 shipped 2026-09-07** — the oracle audit closed across all three tiers, and the
defects it found: Tukey ignoring its degrees of freedom, the simplex pricing only two
constraint shapes, branch-and-bound returning suboptimal answers as `.optimal`, BFGS
spending whole budgets on stalled searches, and a `timeLimit` that bounded nothing.

**Sixteen external oracles now stand behind the numerical estimators. Seven found
something.** The programme began from a single measurement: 116 of 153 estimator test
files, 1,359 tests, checked nothing against anything outside the package. Every one
asserted self-consistency — a p-value in [0, 1], a variance positive, residuals summing to
zero. All true of a correct implementation and all equally true of a systematically wrong
one, which is what several of them were.

The through-line in the defects is that **every one returned a plausible number**: a
feasible integer point that was not optimal, a shadow price with the right magnitude and
the wrong sign, a p-value from a distribution of the wrong shape. Not one would have been
caught by a bounds check, and bounds checks were most of what was there. Details and
technique in `project/checklists/CURRENT_OracleAudit.md`.

**2.13.0 shipped 2026-09-06** — the Risk Solver distribution surface, an `irr`/`xirr`
defect that made large models uncomputable, and six external oracles that found five
defects between them.

**29 of the 36 Risk Solver rows are done** (§3 priorities 1, 3 and 4). Those with a SciPy
analogue are checked against a committed fixture of 38 parameterisations, because a
`cdf`/`quantile` pair bound to the wrong arguments round-trips perfectly and passes every
self-consistency test. It found three cancellations on its first run.

**`irr` and `xirr` did not merely lose precision at scale — they threw.** The stopping
rule compared the NPV residual against a fixed `1e-4` in currency units, so at a billion
dollars the sum's own rounding noise exceeded the bound and Newton reported failure while
sitting on the exact answer. Both now converge on the Newton correction to the rate, which
is scale-invariant.

**The oracle audit is the larger finding.** A question about cognitive-complexity notes on
`fitGeneralLME` turned up something underneath: 116 of 153 numerical-estimator test files,
1,359 tests, checked nothing against anything outside the package. Every one asserted
self-consistency — symmetric matrices, residuals summing to zero, finite information
criteria — which a systematically wrong implementation satisfies just as well.

Six oracles built so far. Four found defects: the mixed models' REML projection (variance
components 12–24% low), `fitRandomIntercept` computing ML while documented as REML, and
two in Holt-Winters. Two came back clean — Cholesky and the G-study — and that is worth as
much, since the factorisation is what the mixed models, regression and optimisation all
solve through. Tier A is complete; Tier B (37 files) is next and will use verification
rather than fixtures, because an LP optimum certifies itself.

The uncomfortable detail: `estimatesRecoverTheTruth`, which compares against the
parameters data was simulated from, passed throughout the REML defect. A 24% bias in a
variance component sits inside the sampling noise of any one dataset. Simulation-recovery
is not a substitute for a reference implementation.

**2.12.1 shipped 2026-09-06** — a CI fix. 2.12.0 failed to compile on Linux on one
line: `PCHIP.pchipEndpoint`'s endpoint slope, which Swift 6.2.1 could not type-check in
time and Swift 6.4 solves instantly. Twenty-one further expressions sharing the shape were
decomposed, and twelve distribution tests that drew unseeded — one of which duly reddened
macOS CI — now draw from a seeded generator. The episode is recorded in `CLAUDE.md`: **no
local check predicts this class**, and the pre-push command that claimed to catch it caught
none of it.

**2.12.0 shipped 2026-09-05** — the bindable category, verified. 86 Excel functions were
marked *bindable*: computed here, reachable from no formula, and therefore never compared
to anything but their own definitions. 160 cases across 43 of them now are, and Excel's
bond functions are written from Microsoft's definitions on a proper coupon grid.

**Four defects were sitting in shipped code with green tests over them**, and the pattern
is the point rather than any one of them: a test written from the same understanding as
the code confirms the understanding, not the code. `logFactorial` used Stirling's leading
terms above n = 20 and had `n!` 0.4% wrong at n = 21. `actual365`/`actual360` measured
elapsed time rather than civil days and so depended on the machine's time zone.
`interestPayment` charged a full period's interest on an annuity due's first payment.
`xnpv` repeated the day-count mistake in a second place.

Next: the Risk Solver surface, which Phase 0's distribution contract was built for.

**2.11.0 shipped 2026-09-05** — the ten Excel financial functions and the three day-count
conventions they needed. `SLN`, `SYD`, `DDB`, `VDB`, `RATE`, `NPER`, `PDURATION`,
`NOMINAL`, `ACCRINT`, and `actualActual` / `isdaActualActual` / `thirty360European`.

Verified against a spreadsheet rather than against our own arithmetic: §2.3 of the
coverage proposal asked for a workbook whose values are the oracle, and
`Scripts/reference-fixtures/generate_excel_financial.py` is that workbook, evaluated by
LibreOffice Calc. 191 committed cases.

**Doing that found a defect in `thirty360`, which had shipped for some time.** It omitted
the NASD February end-of-month rule, counting 153 days from 28 February to 31 July where
a spreadsheet counts 151. The convention had only ever been checked against its own
definition; nothing downstream broke when it was fixed, because the bond and hazard-curve
tests happen never to use a February-end date — which is the same reason nobody noticed.

That is the argument for the next piece of work. The coverage matrix marks 86 Excel
functions **bindable**: computed by this package and reachable from no formula, and
therefore never compared to a spreadsheet. `PRICE`, `YIELD`, `DURATION` and `MDURATION`
are among them, and SwiftExcelFunctions has 28 cells carrying Excel's own cached values
for exactly those. "Computed but never compared" is now the highest-yield category we
have.

**2.10.0 shipped 2026-09-04** — a distribution can say what value sits at a given uniform, and a
simulation can choose where its sample points go. Those turned out to be one requirement rather
than two: a stratified or low-discrepancy point set hands each input a coordinate and asks what
value is there, which only an inverse transform answers.

`ContinuousDistribution` and `DiscreteDistribution` add `cdf` and `quantile`; `SamplingMethod`
adds Latin hypercube, Sobol and Halton, with Sobol matching `scipy.stats.qmc` against a committed
fixture.

**`pdf(_:)` joined `ContinuousDistribution` in 3.0.0-alpha.7**, five releases later than it
should have. The protocol asked for a CDF and a quantile and not for the density that defines
the family, and the gap was found not by design review but by `chi2pdf` being caught computing
a cumulative sum. All forty-six conformers now answer it, held to the CDF they already have by
`ContinuousDensityTests`. See `project/plans/proposals/ADensityForEveryContinuousDistribution.md`
for why there is deliberately **no default implementation**. All fifteen existing distributions were retrofitted, and doing so found four numerical
defects — three distributions and the shipped `exponentialCDF` all lost their lower tail to
`1 - exp(-y)`, which keeps no digits when `y` is small.

This is **Phase 0 of the Excel/Risk Solver coverage work**: 42 of the 49 items on
`project/plans/proposals/excel-coverage/businessmath_work.tsv` were blocked on the contract
existing. See `project/checklists/CURRENT_ExcelCoverage_Phase0.md`.

A standing rule came out of it and is recorded as ADR-005: constants are derived where they can
be derived and deleted where they cannot. Both special-function inverses opened with fitted
initial estimates carrying nine decimal coefficients between them; the estimates only seeded a
bracketed root-finder, so they were removed in favour of starting from the distribution's mean,
and all 344 SciPy reference cases still pass.

**2.9.0 shipped 2026-09-03** — a model can be written in a vocabulary that says what its numbers
mean, and the compiler checks it. `revenue * margin` compiles, `revenue + margin` does not, and
`revenu` is not a variable that exists. A typed model **is** a `ModelDefinition`: same engine,
same numbers, a spelling rather than a second implementation.

`validateUnits()` adds the checks a compiler cannot make because they depend on the model — one
name meaning two things, a rate with no period basis, and an annual rate applied to a monthly
timeline. That last is what the layer is worth building for: off by twelve, evaluating without
complaint, entirely plausible in a report.

The compile-time budget §15 Q5 left open was measured before any of it was written, and passes
with a wide margin: nothing in the worked example or a twenty-term stress file exceeds 10 ms to
type-check. Three name collisions were found by compiling — `Account`, `Duration`, and `Unit`,
the last belonging to Foundation and invisible from inside the module.

**2.8.0 shipped 2026-09-01** — the formula grammar gained functions, and a balance can move
between periods. Together those close the gap that made a cash sweep inexpressible as
configuration: a debt paydown whose interest depends on the repayment that depends on the
interest.

Seventeen function names are registered, each binding to a canonical implementation rather than
a second one written inside the evaluator, and where Excel's definition differs from the
textbook's the grammar means Excel's — `NPV` to `npvExcel`, `PMT` negative for money leaving,
`STDEV` and `STDEVP` by their denominators. Each is pinned by a test asserting the *difference*.

`PeriodDriver` and `Rollforward` make the caller's loop reusable, keeping within-period cycles
with the solver and cross-period carry separate from them. Year-one interest on a 120 draw at
10% is 11.75 — the average-balance figure, requiring a cyclic solve, where beginning-balance
accrual gives 12.00 with no cycle at all.

The waterfall types migrated into `Financial Statements/Waterfall/` with `Sendable` conformance
and throwing initializers, ahead of `BusinessMathDSL`'s removal in 3.0.0.

One defect fixed that had been latent: `accountNames(in:)` walked tokens, so a function name was
counted as a required account. It was correct before functions existed and silently wrong the
moment they did.

Additive throughout — no signature changes, nothing removed. 6,716 tests in 592 suites.
Scope and decisions: `plans/proposals/TypedModelAuthoring.md`, phases 1 and 2a–2e.

**2.7.0 shipped 2026-09-01** — tagged `v2.7.0` on the release commit, 33 commits of code
past `v2.6.0`. The last code change is `44d3774`; the release commit itself is documentation
only, so the tagged tree compiles identically to the state the tests and sibling builds below
were measured against.
Additive by construction: `Statistics/Experiment/` (two-arm design and power analysis),
`Sendable` completed on nine distribution types, and deprecations on the two `AB Test.swift`
defects. No signature changes. `plans/completed/v2.7.0_SCOPE.md` is the release's scope
document, and every item in it shipped.

Its one pre-tag open question — *do the sibling packages break on the deprecation?* — was
answered before tagging: `BusinessMathPro` (local path dependency, so it compiles this
working tree) and `businessMathMCP` (resolved at `44d37741`) both build clean with zero
deprecation warnings. Neither still calls the deprecated functions. That result holds for
consumers built with warnings-as-warnings; `v3.0.0_SCOPE.md` §230 correctly notes a
warnings-as-errors consumer must migrate first.

**2.6.0 shipped 2026-08-15** — tagged `v2.6.0` at `c6e44a7`, 159 commits past `v2.5.2`,
CI green on the tagged commit.

| | |
|---|---|
| tests | **6,632 in 585 suites**, 0 known issues, ~30s (measured 2026-09-01 at `44d3774`) |
| build | **0 warnings**, library and test target |
| quality gate | **0 errors, 0 warnings**, verified against the installed binary |
| CI | green — 4/4 jobs, including `Linux release compile check` |
| gate, worktrees | excluded via `excludePatterns`, honoured — the `gpu-safety` fix landed in quality-gate `4470dfa` and is installed |
| nightly (Release Tests) | green — Ubuntu release, macOS release, and Thread Sanitizer |
| documentation coverage | 100% — 6,504 of 6,504 public APIs |
| DocC catalogue | **73 articles**, all compiling as one program under `quality-gate --check doc-code` |
| `doc-comment-code` | **0 errors** — macro modules included. The tag gate is cleared. |
| `doc-claims` | **0 errors** — cleared 2026-08-13 |
| `doc-run` | **0 errors** — 73 of 73 articles run cleanly and reproducibly |
| `quality-gate --check all` | **0 errors, 0 warnings** across **43 of 43** checkers |
| toolchain | `swift-tools-version: 6.2`, Swift 6 strict concurrency |

**Outstanding before the tag — all cleared; kept for the record.** None was a code defect.
A fifth item surfaced *after* the tag and is the live one: the quality gate has never run on
GitHub CI, because a public repository cannot resolve the reusable workflow in the private
`quality-gate-swift`. Four public repos are affected and have been dead since June. The
decision between publishing that repo and inlining its clone-and-build steps is recorded in
`HANDOFF.md`; until it is made, "CI green" in this document means build, test, lint and the
Linux compile check, and **not** the gate.

1. ~~**The `gpu-safety` exclusion fix is staged in quality-gate, uncommitted and not
   installed.** Until it lands, the installed binary reports 53 errors from stale copies
   under `.claude/worktrees/`, and a release verified on this machine today looks red. The
   0/0 above is from a local build carrying that fix.~~ **Landed** in quality-gate
   `4470dfa` and installed. Verified against the installed binary: **43 of 43 checkers,
   0 errors, 0 warnings.** Note that this entry was written while the fix was staged and
   was still asserting it *after* the commit and install — the claim was carried forward
   rather than re-checked. Cost of the check: one `git status`.
2. ~~**`--check all` runs 42 checkers; the default run is 35.** The seven it omits are
   opt-in by convention or by cost, which is a defensible default — but this project's
   config asked for all of them through a key the schema does not have (`checkers:`
   rather than `enabledCheckers:`), and unknown keys are discarded silently. That is how
   `recursion` came never to run, and how a crashable parser reached a release candidate.~~
   **Fixed upstream, both halves.** An unknown key is now a **startup refusal** rather
   than a silent discard — the gate declines to run against a configuration it cannot
   fully read, on the reasoning that a 35-checker run and a 42-checker run otherwise print
   an identical `PASSED`. And the summary now states its roster (`43 of 43 checkers`), so
   the count is visible without inspecting the config. Three of the four proposals filed
   from this release are implemented; `UnboundedRecursionIsAnError` remains proposed,
   pending its advisory window.
3. ~~Commits not yet on `origin`.~~ **Pushed.** `main` and `origin/main` agree.
4. **`doc-run`'s 30-second deadline is wall-clock, and the checker pool is concurrent.**
   `2.5-ModelValidationGuide.md` runs in **5.7 seconds** on its own and was killed at the
   deadline during a `--check all` run — the same invocation in which `doc-run` itself took
   121s rather than its usual 43s. Nothing is wrong with the article. A gate that fails on
   contention rather than on content is the flake that teaches people to re-run rather than
   read, so this is worth a fix upstream: measure CPU time, or give the runner a share of
   the pool rather than competing with 42 other checkers for it. Filed alongside the other
   quality-gate proposals.
4. ~~`5.10-ParallelOptimization.md` hangs under `doc-run`.~~ **Resolved.** Both articles
   run, and all 73 in the catalogue now run cleanly and reproducibly. The hang was an
   arithmetic explosion rather than a loop — `ParallelOptimizer` forwards `maxIterations`
   to the constrained algorithms as their *outer* count, and each outer step runs an inner
   BFGS solve of up to 1,000 iterations. Chasing it also found that `VectorN.zero`
   annihilated the vector it was added to, which was giving `5.4-VectorOperations.md` a
   different answer on every run.

The test figure is measured. A `--bootstrap --check status` run estimates 7,818 by counting
test-shaped declarations; that heuristic is not the number of tests and should not be quoted.

### Known Issues

The honest list. Sources: `project/plans/TrustPlan.md`, and the gate's own output.

**In the gate**

The gate is at **0 errors and 10 warnings across 42 checkers** (2026-09-14,
`--no-cache --check all`). The ten are a single `[test-quality]` class — a test *claims* an
improvement but asserts `<=` or `>=`, which an unchanged implementation also satisfies — spread
across ten directories. They are not drift: they are the population a rule would burn down, and
they have not moved while the rest of the suite was swept. What follows is not currently firing.

- **Nothing was running the gate between June and August 2026.** This repository had no
  pre-commit hook, and CI could not supply one: `.github/workflows/quality-gate.yml` failed at
  startup in 0 seconds on every scheduled run, because BusinessMath is public and
  `jpurnell/quality-gate-swift` is private, so a public repo cannot call its reusable workflow.
  The count had reached **1,187 blocking findings** before anyone looked. The hook is installed
  now; **CI is still dead**, and stays that way until `quality-gate` is published somewhere a
  public repo can reach — the `swift-vigil` release-tarball-plus-Homebrew-tap pattern already
  works in this ecosystem.
- **`--exclude test` excludes the test *runner*, not test *files*.** The command in the project
  guidelines skips executing the suite, which is what it is for, but `safety` still scans
  `Tests/`. The suite's 1,111 force unwraps were in scope the whole time; the flag's name is
  what hid them.

- **A cached run executes 10 of 37 checkers and prints the same summary line.** Measured. Only
  `--no-cache` reaches `unreachable`, `doc-coverage`, `recursion`, `concurrency` and
  `release-readiness`. Every figure quoted in this document came from a `--no-cache` run; a plain
  `quality-gate` is not evidence of anything. This is the third instance of the same shape found
  in one session — see also the build checker compiling only the library, and the diagnostic
  parser that never matched a coloured line.
- **`release-readiness` reads a version out of any heading containing a number.** "…accurate to
  ~1.5e-7" was reported as a missing `v1.5` tag. Worked around here by moving the figure into the
  body; the checker bug is unfixed and lives in quality-gate-swift.
- **`TestQualityAuditor` has no warning-only state**, so the gate exits 1 at zero errors if any
  test-quality warning exists. One line, in quality-gate-swift.

**In the test suite**

- **Three performance tests carry a correctness assertion behind a wall-clock bound.**
  `Performance_SummaryGeneration` (12× margin), `ModelValidation` (16×), `ModelInspectionOnLargeModel`
  (17×) — all tighter than the 37× that went red under load, and each also asserts something real
  (`summary.contains("Revenue")`). Gating them on `RUN_BENCHMARKS` would delete that coverage, so
  they need *splitting* into a correctness test and a benchmark, which is why they were left. The
  file header's stated "10× headroom" policy is not a sufficient bar.
- **`Performance_MemoryEfficiency` asserts elapsed time and is named for memory.** ~1100× margin,
  so not a flake risk — the same name-versus-instrument defect as the test renamed
  `Benchmark_TimeSeriesCreationThroughput`, left for the same sweep as the three above.
- **~~`.timeLimit` traits sized against a test's runtime~~ — fixed 2026-08-13, `22d22a0`.** All 46
  `.timeLimit(.minutes(2))` sites now use `testHangGuard` (20 minutes). Recorded because the
  mechanism generalises: Swift Testing measures **elapsed wall clock per test, not work
  performed**, and tests run concurrently, so an `async` test that awaits is descheduled while
  others hold the cores and its clock keeps running. Tests reporting ~25s in a full run take
  **0.014s alone**. The binding number was therefore never any test's runtime — it was the whole
  suite's, because a test that starts early and awaits spans the entire run. Under
  `--sanitize thread` this suite takes ~347s against ~29s, and the 120s limit sat below that;
  `fiftyDMUsModerateScale` failed at 281s elapsed for 33ms of work. A limit tuned near observed
  runtime will fire for a busy machine long before it fires for a hang.

**In the library**

- **`Period.<` compares granularity before start date**, so a `TimeSeries` mixing annual and
  quarterly points is stored out of chronological order. Pinned in a test, not fixed.
- ~~**Three `BusinessMathError` cases still have no producer** — `negativeValue` (E301),
  `outOfRange` (E302), `resourceExhausted` (E400). E301/E302 are refactors that belong with a
  consolidation of the four parallel validation vocabularies (`BusinessMathError`,
  `Validation/ValidationTypes`, `StandardValidation`'s unused rules, and the macro-generated one),
  not standalone work. E400 is undocumented as well as unwired and needs a decision.~~
  **All three have a producer as of 2026-10-09**, and it arrived as standalone work after all:
  `CapitalAllocationOptimizer.optimizeIntegerProjects(validating:budget:)` throws each of them
  (released in 3.0.0-alpha.12, 2026-10-10). The entry above said E301/E302 were
  "not standalone work" and that E400 "needs a decision"; a caller-reachable crash made the
  decision. What it did **not** do is the consolidation — the four vocabularies are still four,
  and that is what remains of this item.
- **Traps, unbounded loops and unbounded allocations reachable from a caller's number**, found
  2026-10-09 by auditing the MCP server that forwards caller numbers into this library. None is
  fixed here; the server now refuses each input before it arrives. Each is a public function
  taking a plain number, so any other consumer is exposed the same way:
  - `augmentedDickeyFuller(lag: 0)` forms `1...0` (`Time Series/Diagnostics/Stationarity.swift:117`)
    — the plain Dickey-Fuller test stops the process — and `p + 4` overflows for a lag near
    `Int.max`.
  - `combination(_:c:)` and `permutation(_:p:)` multiply in `Int` and trap on overflow
    (`combination.swift:56`, `permutation.swift:51`): `combination(100, c: 50)` does, and so
    `binomialPMF(n: 100, k: 50, p: 0.5)` does. The `Checked` and `Double` forms exist; the
    probability mass function does not use them.
  - `seasonalIndices(values:periodsPerYear:)` computes `periodsPerYear * 2` before bounding it
    (`Seasonality.swift:242`).
  - `RiskAggregator.aggregateVaR`, `marginalVaR` and `componentVaR` answer a matrix or a weights
    array of the wrong shape with `preconditionFailure` (`Risk/RiskAggregation.swift:144`).
  - `MultivariateGradientDescent.minimize` loops over `0..<maxIterations`, which cannot be
    formed for a negative count; it, `goalSeek` and `TwoStageDDM.valuePerShare()` run for as long
    as an unbounded count says, with no convergence exit when the tolerance is zero or `nan`.
  - `InventorySimulator.simulate` and every `MonteCarloSimulation` run path call
    `reserveCapacity(iterations)` with no ceiling on `iterations`.
  - `PortfolioOptimizer.efficientFrontier` took 41 s for ten assets and 316 s for twenty-five at
    twenty points, and `maximumSharpePortfolio` 19 s for twenty-five, in a debug build. Not a
    trap; a caller cannot tell it from one.
- **Documented API that does not exist**, catalogued in
  `project/plans/proposals/IntendedSurface.md` §2. `3.15`'s ingestion subsystem and
  `Period.custom` are resolved; remaining are `FinancialModel`'s balance-sheet surface,
  `DataTable`'s fluent chain, and structured logging. Each is build-it-or-retract-it.
- **`BusinessMathDSL.ScenarioAnalysis.percentile` diverges from the core `quantile`** —
  nearest-rank against R-7, so `percentile(50)` of `[1,2,3,4]` is 2.0 rather than 2.5. Deliberate
  for now, and recorded so it is not rediscovered as a bug.
- **`BusinessMathDSL` offers no non-trapping parameter access.** `evaluate`, `statistics`, `best`,
  `worst` and `percentile` take non-throwing `(Scenario) -> Double` closures over a bare
  `[String: Double]` with no accessor, so a missing parameter can only trap or invent a number.
  Seven doc examples use `preconditionFailure` naming the key — a workaround, not a fix. Two
  remedies: make the closures throwing, as `ScenarioRunner.StatementBuilder` already is, or add
  the accessor `MonteCarloScenario` already has at `AdvancedOptimization/Scenario.swift:73`.

**In the documentation**

- **The `///` doc-comment corpus is checked now, and failing.** `doc-comment-code` landed (opt-in,
  not in the default run) and reports **852 errors**, down from 1,515. It compiles every ```swift
  fence in isolation against Foundation and this module only. The corpus is *upstream* of the
  catalogue — `RiskMetrics.swift` documented an initialiser that does not exist, and article `4.3`
  carried the identical error because it was copied out of Quick Help. **This is the tag gate.**
  Remaining shape: ~445 undefined references, the rest compile failures; the head of the tail is
  `builder` (29), `model` (26), `optimizer` (21), `result` (11), each needing a per-file
  constructor rather than a shared fixture. 33 fences contain literal `...` elision and cannot
  compile as written.
- **Published outputs are executed now.** `doc-run` (rung 2) and `doc-claims` (rung 3) both
  landed. `doc-claims` reports **8 errors**, all in `1.2-TimeSeries.md` — documented figures that
  disagree with what the code produces (`2025.0 ± 0.5` against `2026.0`; `1.0 ± 0.5` against
  `4.0`). Each needs deciding which side is wrong before either is edited; the checker cannot tell
  a numerical improvement from a regression, and editing the comment to match output is the repair
  that always works and sometimes means nothing. `4.1`'s headline figure was wrong because the code
  indexed the one-year array under a two-year label; that article is seeded end to end with all 170
  figures regenerated, and two-year growth reads 113.5%.
- **`doc-generated` landed and passes** — 0 regions found, 10 generators unused. It is not
  currently doing anything for this codebase.
- **`doc-symbol-link` has not landed.** The fourth of the four; still outstanding in
  quality-gate-swift.
- **One line in `4.1` cannot be made deterministic.** `Compute time` comes from
  `Date().timeIntervalSince(start)`. Named in the article rather than hidden, and it is the case
  `doc-claims` has to handle gracefully.

---

## Current Priorities

1. **The test-review programme — `project/plans/TEST_REVIEW_ROADMAP.md`.** This has been the
   live work since 2026-09-13 and nothing in this section mentioned it until now. Phases
   **A, B, D, E and F are complete**; **C** is specified and handed to
   `quality-gate-swift-project/plans/upcoming/`; **G** is all that remains of the roadmap.

   It has found **four library defects that ship**, none of which any linter would catch:

   - **L11** DSO/DIO/DPO off by a factor of 4.01 on any non-annual statement (alpha.5).
   - **L18** every Gomory cut infeasible by construction — emitted over tableau columns,
     imposed over structural ones. Failed safe, so answers were always right and the feature
     simply did nothing.
   - **L19** a negative lower bound written as a closure silently truncated to zero, while the
     identical bound written structurally returned the right answer.
   - **EOQ** overflowing to a non-finite order quantity with no error, found by writing the
     overflow test a review had only *suggested*.

   Plus a day-count convention that was not a convention (`365.25` applied to a seconds
   interval, at ten sites) and **six instances of "the code is right and the comment is wrong"**.

   The method that produced these is worth stating: **every review claim is validated against a
   running program before it is acted on.** Four of five roadmap entries turned out to be
   materially wrong about their own subject, and one claim was refuted outright — the reviews
   point at the right file, they are not an oracle for what is in it.

2. ~~**Finish the marketing leg — stages 5 and 6.**~~ Both done. Stage 5 shipped in 2.17.0;
   stage 6 is written and parked on `feature/stage-6-template-delegation`, breaking by design.
   **The marketing leg is complete.** What is left of it is a merge, not development.

3. ~~**The three items that actually force 3.0.0**, none of them started: `optimizeDetailed`
   gaining `throws` so DE and PSO can refuse a seeded CPU fallback; deleting `sampleSize`,
   deprecated since 2.7.0; and the stage 6 delegation.~~ **All shipped**, in `3.0.0-alpha.1`
   and `3.0.0-alpha.2`; Current Status above has carried that since 2026-09-09 while this
   entry still read "none of them started". Everything else in the shadow-3.0.0 programme
   shipped additively, which was the point of shipping it that way. **What remains is dropping
   the pre-release suffix, which is docs-only.**

4. **Bessel is done; the Excel engineering block needs nothing further from this package.**
   `PROPOSAL_bessel_functions.md` steps 1-5 are complete. Step 6, the SwiftExcelFunctions
   binding, belongs to that session and is mechanical. §2.3's framing still holds — all four
   measure zero calls across the 79-workbook corpus, so this was completeness work and was
   sized as such.

5. **The six absent optimization algorithms** in
   `project/plans/proposals/PROPOSAL_advanced_optimization_gap.md` — SQP, Interior Point,
   GRG, Network Flow, Convexity and ADMM. Verified as real gaps 2026-09-08, with one
   correction: Interior Point was written and removed, not never written. Network Flow can
   now sit on the graph engine, which did not exist when the proposal was filed.

---

### Historical: the 2.6.0 hold, kept because the reasoning still applies

**2.6.0 shipped 2026-08-15**, after being written and deliberately held. The hold was never about
the code: the work that produced this release found defects in documentation nothing was checking —
a runtime trap in `4.2` inherited from `ScenarioRunner`'s own `///` comments, two published figures
that were simply wrong, and a headline percentage computed off the wrong array. Shipping before the
codebase was clean would have meant shipping whatever else was in that class. The bar was clearing
this codebase under the new checkers, and it was met: `doc-comment-code` went 1,515 → **0** with no
`docs:illustrative` marker added to any `///` fence, and `--check all` passes **43 of 43**.

The CHANGELOG heading and the README's `from:` pin both moved to `2.6.0` in the release commit.

1. **~~Land the four `doc-*` checkers~~ — 3 of 4 done.** `doc-comment-code`, `doc-generated` and
   `doc-claims` have landed, joining `doc-run`. **`doc-symbol-link` is still outstanding.** The
   ordering argument held up: `doc-comment-code` is upstream, and repairing the catalogue while
   Quick Help still hands out the wrong signature would have let the drift return.
2. **Clear this codebase under them. This is the gate on the tag.**
   - `doc-comment-code`: **420 non-macro**, from 1,515. The live work, and the only thing
     left gating the tag. No cluster remains — 163 files, worst holds 7 — so it is per-file
     reading from here. Method and traps are in `HANDOFF.md`.
   - `doc-claims`: **0** — cleared 2026-08-13. Three causes: one miscalculated figure, four
     claims reading their input from the clock, one over-precise tolerance.
   - `doc-generated`: clean.
   - 51 further `doc-comment-code` errors are in `Sources/BusinessMathMacros/` and are not
     author-fixable: the checker compiles those fences without the macro plugin. Proposal
     filed in the quality-gate repo; being handled separately.
3. ~~**Cut 2.6.0** — tag, revert the two version strings.~~ Done, and nine minor releases
   ago; the tree is now at 2.15.0 with `doc-comment-code` at zero and `--check all` passing
   45 of 45. The two items above it are recorded as they stood at the time — item 2's "420
   non-macro" was the live figure that week, not the current one.
4. **Differential testing against published references** (TrustPlan §2.2) — still the highest
   ratio of defects-found to effort in the plan. It is how the discontinuous `inverseNormalCDF`,
   the `normalCDF` lower tail and the Black-Scholes negative prices were all found. Remaining
   targets: the distribution family, `irr`/`npv`/`xirr`, the greeks.
5. **Split the three timed correctness tests**, so a wall clock stops gating a claim about the
   library. Still open — `22d22a0` fixed the `.timeLimit` *traits*, which is a different
   instrument from the `#expect(elapsed < N)` assertions inside those three.
6. **`v3.0.0` scope**, at `project/plans/upcoming/v3.0.0_SCOPE.md`. `DifferentialEvolution` and
   `ParticleSwarmOptimization` cannot refuse a seeded CPU fallback because `optimizeDetailed` is
   non-throwing; fixing that is source-breaking and forces a major, so the major should carry the
   rest of the breaking work with it. Three open questions in §4.

---

## Roadmap

### Phase 1 — stop the lying (largely done)

- [x] Retract the two circular-dependency detectors, and build real cycle detection where the
      condition is representable (`ModelDefinition`, Tarjan, exact solution of linear cycles)
- [x] Wire `numericalInstability` (E004), `invalidDriver` (E200), `inconsistentData` (E202) to the
      sites that already detected those conditions
- [x] Rewrite `3.15` around the boundary that exists rather than an ingestion subsystem that does not
- [ ] `negativeValue`, `outOfRange`, `resourceExhausted` — with the validation-vocabulary consolidation.
      *Partly shipped, out of the order planned (3.0.0-alpha.12, 2026-10-10):* all three are thrown
      by `optimizeIntegerProjects(validating:budget:)`. The consolidation is not done, so the
      box stays open; the first half is the struck-through entry earlier in this file.
- [ ] The remaining `IntendedSurface.md` §2 items: build or retract

### Phase 0 of Excel coverage — the distribution contract (done, 2.10.0)

- [x] Promote `regularizedLowerIncompleteGamma` out of `private`, and write the two
      special-function inverses that eight-plus distributions need — Gamma, Erlang, Chi-squared,
      Beta, F, Pearson V, Pearson VI, Johnson
- [x] `ContinuousDistribution` / `DiscreteDistribution`, with inverse-transform sampling supplied
- [x] `pdf(_:)` on `ContinuousDistribution` — 3.0.0-alpha.7, and late: the protocol shipped
      without the density for five releases, and a wrong `chi2pdf` survived that whole time
- [x] Retrofit all fifteen existing distributions and verify them through one shared battery
- [x] Latin hypercube, Sobol (Joe & Kuo, vendored), Halton, Owen scrambling, Vose alias table
- [x] The `MonteCarloSimulation` seam, refusing rather than downgrading when an input has no
      quantile
- [x] Reference-fixture harness against SciPy, committed and version-pinned (ADR-004)
- [x] **The Excel financial ten** — done in 2.11.0, along with the two `DayCountConvention`
      cases they needed and a third. Original note follows.
- [ ] ~~**Next: the Excel financial ten**~~ — `RATE`, `NPER`, `PDURATION`, `NOMINAL`, `SLN`, `DDB`,
      `SYD`, `VDB`, `ACCRINT`, plus the two `DayCountConvention` cases they need. Independent of
      the distribution work; measured as the higher priority after SwiftExcelFunctions found all
      3,425 corpus `YEARFRAC` calls use the default basis, which BusinessMath already covers.
- [x] **The 33 distributions and the AR/GARCH family** — done across 2.13.0 and 2.15.0. 2.13.0
      closed the 49-row Risk Solver work list; 2.15.0 closed the 57 names that list did not reach,
      at 52 landed and 5 excluded. The contract this line was waiting on —
      `ContinuousDistribution` from Phase 0 — is what made the `Psi*Alt` forms cost ten lines each
      instead of a solver each, so the sequencing recorded here was right.

### Phase 2 — say when a number is inexact (in progress)

- [x] `normalCDF` in the lower tail — `erfc(-x/√2)/2`, 2.2e-5 → 5.3e-15 at p = 1e-12
- [x] One canonical `inverseNormalCDF`, one Box-Muller, one empirical quantile
- [x] Seeds that survive: `seed: UInt64?` / `using: inout G` across the distribution family,
      `integrate`, `ScenarioGenerator`, the GPU path, and `bayesianICC`
- [ ] Differential suites for the distribution family, the TVM functions and the greeks
- [ ] Record measured accuracy in every doc comment where the answer is approximate, as
      `inverseNormalCDF` now does

### Phase 3 — the published numbers must be real (in progress)

Specified in `quality-gate-swift/project/plans/proposals/DocOutputVerification.md`, which measured
the corpus first: 101 output claims across 16 of the 73 articles, in three spellings
(`// Result:` 85, `// Output:` 9, `// →` 7).

- [x] Seed every Monte Carlo example in the catalogue — a precondition, not a nicety. An unseeded
      example has no pinned output, so rung 3 cannot verify it at all. There were 29 this morning.
- [x] `doc-run` (rung 2): execute the assembled article. Committed in quality-gate-swift.
- [x] `doc-claims` (rung 3): compare printed output against the documented claims. Landed;
      **8 errors outstanding**, all in `1.2-TimeSeries.md`. **No `--fix`, ever** — an autofixer
      that rewrites a documented number to match the program launders regressions into
      documentation, and this release produced the case that proves it. The shipped checker
      states this in its own diagnostic: *"editing the comment to match the output is the one
      repair that always works and sometimes means nothing."*
- [x] `doc-comment-code`: the `///` corpus, upstream of the catalogue. Landed as opt-in;
      **852 errors outstanding**, from 1,515. This is the gate on the 2.6.0 tag.
- [x] `doc-generated`: landed, passes — 0 regions found, 10 generators unused.
- [ ] `doc-symbol-link`: the last of the four, still outstanding in quality-gate-swift.

The known limit, recorded rather than resolved: rung 3 is a change detector, not a truth detector.
Fixing `normalCDF` moved five expectations that had been recorded from this library's own output —
under rung 3 that correct fix turns documented figures red, and the tempting repair is to edit the
documentation. It enforces "published numbers are real" and is silent on "the library does not
lie".

### Candidates, not commitments

- Cross-period reference in the formula language (`openingDebt(t) = closingDebt(t−1)`), which is
  what would make the canonical circular-interest example expressible at all
- Reconcile `BusinessMathDSL.ScenarioAnalysis.percentile` with the core `quantile`

---

## A recurring shape

Recorded here rather than in a session summary, because it has now produced defects in three
unrelated subsystems and will produce more.

**A check that appears to assert a property of the code, while actually measuring the
environment.** Each of these passed for months, then failed when the environment moved — never
when the code did:

| the check | appeared to assert | actually measured |
|---|---|---|
| `.timeLimit(.minutes(2))` | this test is not pathologically slow | how busy the runner is |
| `seed: 42` on the optimizer, `seed: nil` on its scenarios | this optimization is reproducible | one draw from an unseeded stream |
| GPU path with silent CPU fallback | this seed reproduces | whether the GPU happened to succeed |
| a cached `quality-gate` run | 37 checkers pass | 10 checkers pass |
| `grep -c '❌ error:'` on a failed invocation | zero errors | the command did not run |

The tell is the same every time: the failing and passing runs are **byte-identical in the code
under test**. When that is true, no property of that code can be the cause, and the search should
start at the instrument.

This is the same family as the 2026-08-11 table of checkers reporting honestly on an input
narrower than anyone believed (build checker never compiling the test target; the diagnostic
parser never matching a coloured line; `stochastic-determinism` skipping test files entirely).
The earlier table was about *scope*; this one is about *what is being measured*.

---

**Last Updated:** 2027-01-01 — 3.0.0-alpha.23 release: `Unreleased` notes moved under the tag, with an entry added for the Network adjacency work (#49, #50), which had merged without one; README notice and Current Status updated. No Roadmap or Priorities item moved.

**Previously, 2026-12-21 —** reconciled Current Status for conformance batches 2 and 3 (fifth set, `quantileResult`, the quantile endpoints, the inverse-speed fix), which had shipped to `main` without an entry here; README counts re-measured. No Roadmap or Priorities item moved.

**Previously, 2026-12-16 — 3.0.0-alpha.22 release: `Unreleased` notes moved under the tag; README and Current Status updated.

**Previously, 2026-12-10 — sweep defects group 5 fixed (`DistributionMomentFit`: near-normal and near-lognormal-line moments, negative-skewness tails, the `Double` sweep) and recorded in Current Status, `DECIMAL_READINESS.md`, `CHANGELOG.md` and `HANDOFF.md`; its three slow unit tests bounded (a boundary band moved to `decimal-sweep moment-fit-time`); reconciled: no Roadmap or Priorities item shipped (the bounded metalog stays open). Earlier — sweep defects group 4 fixed (Pearson VI quantile and cdf, General, t and Student t quantiles, Levy, non-central F) and recorded in Current Status, `DECIMAL_READINESS.md`, `CHANGELOG.md` and `HANDOFF.md`; reconciled: no Roadmap or Priorities item shipped (the moment fit and the bounded metalog stay open). Earlier the same day — sweep defects groups 1 to 3 fixed (count quantiles, differences near one, upper-bound distances) and recorded in Current Status and `DECIMAL_READINESS.md`; reconciled: no Roadmap or Priorities item shipped (the Pearson VI quantile, the moment fit and the bounded metalog stay open there). Earlier the same day — the family accuracy sweep (decimal and `Double`) recorded in Current Status and `DECIMAL_READINESS.md`; reconciled: no Roadmap or Priorities item shipped; the planning docs checked against the shipped tooling, no stale claim found. Earlier the same day — Nelson-Siegel curve made generic, its calibration left in `Double` (Current Status); no Roadmap or Priorities item shipped. Earlier the same day — the multivariate normal and log-normal made generic (Current Status); no Roadmap or Priorities item shipped. Earlier the same day — `DistributionMomentFit` made generic (Current Status); no Roadmap or Priorities item shipped. Earlier the same day — `DistributionMetalog` made generic with derived tolerances (Current Status); no Roadmap or Priorities item shipped. Earlier the same day — the three defects the conversion left (inverse Gaussian cdf, General quantile, non-central F) fixed and recorded in Current Status; no Roadmap or Priorities item shipped. Earlier the same day — group 3 of the distribution-struct conversion (tabulated and discrete tables: 36 of the 38 `Double`-only distributions are now generic; metalog and moment-fit remain, with the multivariate normals and Nelson-Siegel, see Current Status); no Roadmap or Priorities item shipped. Earlier the same day — group 2 of the distribution-struct conversion (8 more distributions generic over `Real`); no Roadmap or Priorities item shipped. Earlier the same day — group 1 of the distribution-struct conversion (22 distributions generic over `Real`) recorded in Current Status; no Roadmap or Priorities item shipped. Earlier the same day — `SweepDraws` uses SwiftDeterminism 1.4.0's `uniform(below:)` (no draw changed; no Roadmap or Priorities item shipped). Earlier — 2026-12-09 — the non-central chi-squared and t CDFs lose their normal approximations (no Roadmap or Priorities item shipped). Earlier the same day — `inverseNormalCDF` iterates to convergence (no Roadmap or Priorities item shipped). Earlier the same day — `binomialPMF` no longer traps above n = 66 and `hypergeometric` is computed in `T` (no Roadmap or Priorities item shipped). Earlier the same day — negative yields in `Bond` and `AmortizingBond` yield to maturity and the `Double` inverse beta lower tail fixed (no Roadmap or Priorities item shipped). Earlier the same day — the decimal sweeps and BEFORE measurements for the inverse normal CDF, the non-central chi-squared and t CDFs, `hypergeometric`, `binomialPMF` and negative-yield bonds recorded in `DECIMAL_READINESS.md` (measurement tooling only; no Roadmap or Priorities item shipped). Earlier the same day — `Bond` and `AmortizingBond` yield to maturity now stop on a scale-invariant relative correction (5 to 7 digits became 12 in `Double`, 29 in decimal); the decimal solver programme (incomplete beta and gamma, their inverses, yield to maturity) is measured and recorded in `DECIMAL_READINESS.md`; no Roadmap or Priorities item shipped. Earlier the same day — the two inverse solvers (beta, gamma) now stop at the noise floor of their forward function and throw when they do not converge; no Roadmap or Priorities item shipped. Earlier the same day — the incomplete beta and gamma now iterate to the precision of their type (no Roadmap or Priorities item shipped; the decimal readiness plan has the measurements). Earlier the same day — the decimal solver sweeps (incomplete beta and gamma, their inverses, yield to maturity) and their BEFORE measurements recorded; no Roadmap or Priorities item shipped. Earlier the same day — `decimal-sweep bench` and its measured speed table recorded in Current Status. Earlier the same day — the seven trigonometric functions and `exp2` computed in decimal, correctly rounded in the committed sweep; all `Real` functions are in decimal, so the "`Double`-routed" sentences in Current Status are reconciled; no Roadmap or Priorities item shipped. Earlier the same day — `expMinusOne` fixed (correctly rounded, was 4.43 units off); decimal status lines reconciled; no Roadmap or Priorities item shipped. Earlier the same day — Decimal accuracy figures re-derived from the committed, seeded sweep (`decimal-sweep`); `expMinusOne` corrected from within 1 unit to within 5; no Roadmap or Priorities item shipped. Earlier the same day — Current Status of the decimal work reconciled: `erf`, `erfc`, `gamma` and `logGamma` now computed in decimal (twenty functions in decimal, seven trigonometric ones still `Double`); roadmap and priorities tables list no item this shipped. Previously 2026-12-08 — decimal adoption recorded in Current Status: `BusinessMathDecimal` and `RealDecimal128`, what is measured and what is still computed in `Double`; the 3.0.0 release gate written down here for the first time (it had lived only in `HANDOFF.md`). Not reconciled in this pass: the README's test and documentation counts, which predate alpha.21. Previously 2026-12-06 — alpha.21 now reads as tagged. Unreleased on `feature/generic-sampling`: the sampling functions need only `Real`, seven distribution types are generic, the geometric and triangular fixes, and `@inlinable` sampling; beta, gamma and PERT are not yet converted. Previously 2026-12-05 — reconciled before tagging alpha.21: target sizes and constraint description, alpha.20 tag, macOS CI time limit. Also 2026-12-05 — alpha.21 extended to drivers, curves, vectors, risk parity, capital allocation and the Cox process. Previously 2026-12-04 — prepared release 3.0.0-alpha.21 (tag pending): decimal-ready generics. Previously 2026-11-25 — prepared release 3.0.0-alpha.20 (tag pending): the NaN `Date` fix moved from Unreleased in the CHANGELOG; Current Status gains alpha.20 and alpha.19 now reads as tagged; no Roadmap or Priorities item shipped; README notice and install line name alpha.20. Previous note: 2026-11-23 — prepared release 3.0.0-alpha.19 (tag pending): the grouped-ranking speed fix and the swift-crypto 5.1.2 floor moved from Unreleased in the CHANGELOG; Current Status gains alpha.19; no Roadmap or Priorities item shipped; README notice and install line name alpha.19. Previous note: 2026-11-21 — prepared release 3.0.0-alpha.18 (tag pending): the grouped-ranking toolkit and the penalised `LogisticRegression.fit` (phases B1 to B7, ADR-011) moved from Unreleased in the CHANGELOG; Current Status now carries alpha.12 to alpha.18, reconciled against the CHANGELOG headlines (they had stopped at alpha.11; that drift is repaired here); the Roadmap and Priorities tables list no item that these releases shipped, so none moved; README notice and install line name alpha.18. Previous note: 2026-11-14, tagged v3.0.0-alpha.17 (weighted graphs and the graph measures in the Network module, ADR-006 to ADR-010).

**Previously, 2026-11-13 — reconciled for step 4 of `project/plans/upcoming/NetworkWeightedGraph.md` (ADR-009): the weighted-graph plan's Status now reads steps 0 to 4 done, and its section 6 no longer says the silent behaviours close in step 5. Nothing in Current Status advanced (the weighted graph is on its feature branch, not released).

**Previously, 2026-11-13 — tagged v3.0.0-alpha.16: the CHANGELOG's `[Unreleased]` block (exact, tie-aware Spearman's ρ distribution, critical values and test, checked against brute force, an independent exact programme, R, SciPy, Monte Carlo and Zar's table) became the release, with alpha.15 merged in; the README notice and install line name it. Nothing in Current Status advanced.

**Previously, 2026-11-12 — tagged v3.0.0-alpha.15: the CHANGELOG's `[Unreleased]` block (`wilsonInterval`, `medianAbsoluteDeviation`, `poissonSurvival` for the Diagnostics Hub's analysis slice, checked against R and SciPy, and an assessment of the library's anomaly detectors against the hub's spike rule) became the release; the README notice and install line name it. Nothing in Current Status advanced.

**Previously, 2026-11-12 — tagged v3.0.0-alpha.14: the CHANGELOG's `[Unreleased]` block (exact, tie-aware rank-sum distribution and critical values, `rankSumDistribution` and `rankSumCriticalValues`, checked against brute force, exact Python integers, NumPy, R and Monte Carlo) became the release; the README notice and install line name it. Nothing in Current Status advanced.

**Previously, 2026-11-11 — tagged v3.0.0-alpha.13: the CHANGELOG's `[Unreleased]` block (tie-corrected concordance checked against SciPy and R, `friedmanCorrected`, an all-tied panel is `nan`, SABR ATM and `SimulatedAnnealing` guards) became the release; the README notice and install line name it. Planning tables reconciled against the CHANGELOG; nothing in Current Status advanced.

**Previously, 2026-10-10 — tagged v3.0.0-alpha.12: the CHANGELOG's `[Unreleased]` block
is the release, and the README's pre-release notice and install line name it. Before that,
2026-10-09 (second pass) — release preparation for the hotfix below, with nothing tagged. Reconciled against the source rather than against the CHANGELOG: the README said
3.0.0-alpha.8 through alpha.11 "add no API and are not source-breaking", and alpha.8 changes a
dozen public signatures — found when the MCP server, pinned at alpha.7, stopped compiling in
three places the CHANGELOG had not named. The README now lists what alpha.8 breaks and carries
the unreleased hotfix; the CHANGELOG's alpha.8 entry has a dated addendum; a doc comment that
dated `DistributionGeometric`'s failable initialiser to alpha.7 says alpha.8. Known Issues: the
"three error cases have no producer" entry is struck through, because the hotfix produces all
three, and an entry is added for the traps and unbounded loops that the same audit found in
other public functions and did not fix. Roadmap Phase 1's matching item is annotated as partly
shipped. Current Status is still not advanced.

**Previously, 2026-10-09** — a security hotfix, unreleased and intended as 3.0.0-alpha.12:
`CapitalAllocationOptimizer.optimizeIntegerProjects` could be made to trap or to request an
arbitrarily large table by one caller-supplied number. Added
`optimizeIntegerProjects(validating:budget:)` with typed refusals, `maximumAmount` (2^53) and
`maximumTableCells` (10,000,000); the non-throwing form now marks unusable input with `nan`
totals rather than dropping a project. Recorded in the CHANGELOG's `[Unreleased]` block; Current
Status is not advanced because nothing has been tagged. One baseline record retired (61 → 60).

**Previously, 2026-10-04** — reconciled for 3.0.0-alpha.11: added to Current Status, the
CHANGELOG's `[Unreleased]` block promoted to the release, and the README's pre-release notice,
install line and source-compatibility claim moved to alpha.11 with the four changed answers named.

**Previously, 2026-09-30** — reconciled for 3.0.0-alpha.8, alpha.9 and alpha.10 together,
because none of the three had been recorded. Added all three to Current Status with the design
principle the contaminated-input campaign produced, and carved the CHANGELOG's `[Unreleased]`
block into the releases it had actually shipped as. Checked two older irregularities and found
neither was drift: alpha.4's missing heading is a recorded decision, and alpha.1-3 have releases
whose tags no longer exist. Backfilled the GitHub releases for alpha.4 through alpha.9, which
had been tagged and never released.
3.0.0-alpha.10 measures 8,962 tests / 835 suites with the gate at 46/46, 0 errors, 0 warnings.

**Previously, 2026-09-18** — reconciled for 3.0.0-alpha.7. Recorded `pdf(_:)` joining
`ContinuousDistribution` in the Phase 0 narrative and its checklist, both of which described a
protocol of two requirements. The 2.6.0 status table below is left as written: it is a record of
what was measured at that tag, not a live status line, and 3.0.0-alpha.7 measures 7,908 tests
with the gate passing uncached.

**Previously, 2026-09-14** — reconciled against the test-review programme, which had run for
two days without appearing in Current Priorities at all. Added it as priority 1 with the four
library defects it has found, and renumbered the rest. Corrected the gate line, which read
"0 errors, 0 warnings across 44 of 45 checkers (2026-08-24)" and is now 0 errors and 10 warnings
across 42 — the ten being one `[test-quality]` class rather than drift.
