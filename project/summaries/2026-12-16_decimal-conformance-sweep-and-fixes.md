# Session Summary: Full `Real` conformance for `RealDecimal128`, the family accuracy sweep, and the defects it found

| Date | Phase | Status |
| :--- | :--- | :--- |
| 2026-12-10 to 2026-12-16 | 3.0.0 gate: decimal conformance, then speed | PARTIAL: conformance work merged; open accuracy items and all speed work remain. **3.0.0 is not tagged.** |

## 1. Core Objective

Finish full, accurate `Real` conformance for `RealDecimal128` across the package, then try four speed options together (set by the owner: "finish conformance, and then ... a combination of all four").

## 2. Design Decisions

- **Distributions are generic over `Real`, no compatibility aliases** (owner: "Better to do it now"). 36 structs converted in #35/#36.
- **`DistributionChiSquared` real-valued initialiser renamed** `init?(realDegreesOfFreedom:)` (owner approved the rename). A bare `DistributionChiSquared(degreesOfFreedom: 5)` no longer compiles instead of silently returning an optional.
- **Cross-platform `Double` reproducibility (decided, not started):** a standalone package, own design proposal, covering the full `Real` surface, as a pure Swift port of CORE-MATH's correctly rounded functions. No C target, no wrapper around C. Rationale and constraints in memory `project_cross_platform_double_reproducibility.md`. Verify CORE-MATH's licence and binary64 function list first; functions with no proven correctly rounded source (`root`, integer `pow`, possibly gamma/logGamma) do not ship under the guarantee.
- **Time limits on tests use `testHangGuard`** (`Tests/TestSupport/HangGuard.swift`), never raw minutes: a CI time limit measures the suite's duration, not the test. 29 Network tests moved (#36). Memory `feedback_ci_time_limit_is_the_suite_not_the_test.md`.
- **Isolated clones, not worktrees,** for parallel agents (the gate reports a false pass from a worktree path); file ownership stated per brief; one writer for shared docs.

## 3. Work Completed

Merged to `main` (all with a merge commit; CI green on each):

- **#35** exact non-central CDFs, a convergent inverse normal, negative yields, 36 generic distributions, SwiftDeterminism 1.4.0.
- **#36** Metalog, moment fit, multivariate normals, Nelson-Siegel curve generic; inverse Gaussian cdf second term, `DistributionGeneral.quantile`, non-central F; chi-squared rename; hang-guard fix.
- **#37** seeded family accuracy sweep (`sweep_decimal_families.py`, `decimal-sweep family ...`; seed 20261212; 56 families).
- **#38** the sweep's defects: capped quantile searches (negative binomial, logarithmic, Poisson); cancellation near one and near a bound (about 25 functions across 20 families); Pearson VI quantile and cdf; General, t, Lévy, non-central F; the moment fit (starting grid, closed-form central moments, negative-skew quantile reflection, bounded oracle). The owner added `release: 3.0.0-alpha.22` to the branch and merged it on 2026-12-16 (`801c1062`); tag `v3.0.0-alpha.22` exists.

Accuracy outcome (worst digits, `RealDecimal128`): most family and function pairs 27 to 33; see `project/plans/DECIMAL_READINESS.md` for the full table, before and after.

Deterministic seeds used: 20261209 (functions), 20261210 (`Double` sampling pins), 20261211 (solvers), 20261212 (families).

Documentation: CHANGELOG, HANDOFF, DECIMAL_READINESS and master plan were updated in the commits that changed behaviour; this session added the capability map entries (Decimal Arithmetic; Distribution family generic).

## 4. Mandatory Quality Gate

Not rerun for this summary. Recorded results:

- Pre-push gate on the last commit I pushed (`9cfaea72`): `53 of 53 checkers`, PASSED, 0 errors, 0 warnings.
- Last full suite I ran on the merged code (`89fbd678`): 10,116 tests in 993 suites, exit 0. The moment-fit agent's later tree (`70f30f42`): 10,117 tests, exit 0, 203 s.
- CI on `main` at `801c1062`: success.
- The moment-fit agent's final gate run showed one `doc-comment-code` environment error (a missing module map; it passes alone) and the repo-wide `consistency` score of 0.45 (466 catch-without-logging occurrences, pre-existing). It did not get one run with zero warnings and zero errors.

## 5. Open items

Accuracy (all recorded in DECIMAL_READINESS.md):

- Pearson V quantile in `Double` (78 failed) and Student t at small or extreme degrees of freedom: need an upper-tail entry point on the shared inverse incomplete gamma and beta. Diagnosed from code, not isolated by experiment.
- Bounded Metalog pdf and cdf near a bound: needs a redesign that bisects on the offset from the nearer bound.
- Myerson near its bounded end (23.5 digits): diagnosed as conditioning.
- Moment fit: two bounded sets within 7e-7 and 3.5e-6 of the log-normal line still return `didNotConverge`; moments just above `skewness² + 1` fit only partly; decimal bounded fits near the line are slow.
- Chi-squared and gamma quantiles return NaN in `Double` where the answer underflows (0 would be the rounded value): **owner decision.**
- `NelsonSiegel` calibration is `Double`-only; decimal accuracy unmeasured.
- The full 56-family sweep has not been rerun since #38; about 50 minutes per type.
- Decision pending from the owner on `Int.max` for uncountable negative binomial and logarithmic quantiles (chosen by an agent to match `DistributionGeometric`; merged).

Housekeeping: about 58 unseeded test sites in 11 files; `stochastic-determinism` checker cannot see seeded overloads; README test and doc counts stale; `CreditSpreadModel` clamps unexamined; `Fixed38.sineSeries`/`cosineSeries`/`DecimalMath.sinPi` have no production caller; `DenseMatrix.cholesky()` accepts a pivot of 1e-300 where `CorrelatedNormals` refuses under about 1e-10; two `.minutes(3)` time limits (`ArticleRestorationProbe.swift`, `MatrixBackendBenchmarks.swift`) are the same mistake as the Network ones.

## 6. Exact next step

1. Decide the chi-squared and gamma underflow answer and the `Int.max` convention (owner).
2. Rerun the full 56-family sweep in decimal and `Double` on `main` as the final conformance check, and record it.
3. Then speed: the four options (fast fixed-width path with a proven error bound and a 100-digit fallback; solvers seeded in `Double`; inline storage for the 100-digit type; cheaper per-function methods). Candidates: `inverseNormalCDF` `Double` cost, `hypergeometric`, bond yield, the `Wide` functions, and the moment fit's failing-start cost. Write a design proposal for the fast path first.
4. In parallel, read-only: verify CORE-MATH's licence and binary64 list, then write the correctly rounded package proposal.

## 7. Blockers

None. Two owner decisions above.
