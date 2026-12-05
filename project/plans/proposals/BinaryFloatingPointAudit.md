# Audit: `BinaryFloatingPoint` constraints in BusinessMath

**Status:** audit and proposed plan, 2026-12-04. Rerun with the same result on `9f9a1f06` (`v3.0.0-alpha.20`) before step 1 was applied. Steps 1-4 shipped in `alpha.21`,
together with debt covenants made generic; the counts and lists below describe the code before that work.

## Why it matters
`BinaryFloatingPoint` requires radix 2, so no decimal type can ever satisfy it. Every function
that requires it is closed to `Decimal128`, even after `Real` conformance exists.

## Method
On a scratch copy of the tracked sources: each constraint was weakened (removed where `Real` was
also present, otherwise replaced by `FloatingPoint`), then restored wherever the compiler
objected, until `swift build -c release` succeeded.

## Result

| | Declarations |
|---|---|
| Constraint lines | 321 |
| **Compile without it** | **139** |
| Restored: has its own conversion | 59 |
| Restored: only because it uses another constrained declaration | 114 |
| Restored coarsely (cause not traced) | 9 |

## Limits of this result
- **Compile-only.** The test suite has not been run against the loosened code.
- `BusinessMath` and `BusinessMathDSL` build. Test targets were not built.
- 139 is a **lower bound**: restoring was greedy, so some restored lines may not be needed.
- Release build, Swift 6.4.3, macOS. Swift 6.2 type-checking and Linux are unchecked. Three
  expressions hit type-checker timeouts when weakened.

## Is it really a requirement?
Rarely for the mathematics. `FloatingPoint` can build a value from an integer, but not from a
`Double`, and cannot be turned into a `Double` or an `Int`. The required cases come from those
three missing conversions.

| Kind | Needed? | Plan |
|---|---|---|
| P1 decimal constant `T(0.95)` | No | `T(95) / T(100)`. For `Double` this gives the same bits, since division of exact integers is correctly rounded |
| P2 `T` to `Int` | Usually no | Compare in `T` instead of converting; otherwise keep the constraint |
| P3 random sampling | Yes, the sampling is `Double` | Keep the constraint |
| P4 messages and formatting | No | Carry or print the value as text |
| P5 day counts to `T` | No | Build from integer day counts, as `yearFraction` already does |
| P6 GPU / SIMD `Float` | **Yes** | Keep the constraint |
| P7 computing in `Double` | Case by case | Money: compute in `T`. Statistics and simulation: keep |

## Proposed approach: no new protocol
Revised 2026-12-04. An earlier draft proposed a `DoubleBridging` protocol that money code was not
to use. Dropped: money code should work in its own number type, and does not need a bridge.

| Money code | Change (not yet compiled) |
|---|---|
| `XNPV` | `DayCountConvention.yearFraction<T: Real>` already builds from integers. Call it for `T` directly instead of via `Double` |
| `AccruedInterest`, `CouponPeriods` | Add a generic `days<T: Real>` built the same way as `yearFraction`; `days` returning `Double` goes through the constraint today |
| `CreditTermStructure` | Count periods by comparing `T(i)` with the bound instead of converting to `Int` |
| `DebtCovenants` | Report ratio readings in `T`, not `Double`. A public type change if the readings are exposed (to check) |
| Error payloads (`Uplift`, `CustomerLifetimeValue`) | Carry the value as text. A public type change |
| Bond functions, `xnpv` callers | Inherit the requirement; expected to fall away once the above are done |

**Statistics and simulation** that are genuinely `Double` algorithms (random sampling, test
statistics, special functions) **keep `BinaryFloatingPoint`**. The constraint says what is true,
and a decimal is refused at compile time rather than quietly reduced to about 16 digits.
GPU buffers keep it too. `Portfolio/RiskParity` depends on `VectorN`'s constraint: to be examined.

## Suggested order
1. Remove the constraints that need no code change; run the full tests, expecting identical results.
2. Day counts and `XNPV`, which clears the money path through bonds.
3. Decimal constants as `T(95) / T(100)`.
4. The remaining money items above.
5. Rerun this audit. For each remaining statistics or simulation constraint, record why it stays.

Loosening a public generic constraint keeps existing callers compiling. A new `FloatingPoint`
extension could still collide with a user's own; mention it in the 3.0 notes.

## Required, with their own conversion


### P1 (11 declarations)

| Declaration | First offending line |
|---|---|
| `Risk/ComprehensiveRiskMetrics.swift:48` | 106: `self.tailRisk = TailRisk.calculate(values: valuesArray, confidenceLevel: T(0.95))` |
| `Risk/ConditionalValueAtRisk.swift:117` | 120: `return calculate(values: values, confidenceLevel: T(0.95))` |
| `Risk/ConditionalValueAtRisk.swift:134` | 137: `return calculate(values: values, confidenceLevel: T(0.99))` |
| `Risk/TailRisk.swift:67` | 69: `confidenceLevel: T = T(0.95)` |
| `Risk/TailRisk.swift:98` | 100: `confidenceLevel: T = T(0.95)` |
| `Risk/ValueAtRisk.swift:115` | 118: `return calculate(values: values, confidenceLevel: T(0.95))` |
| `Risk/ValueAtRisk.swift:132` | 135: `return calculate(values: values, confidenceLevel: T(0.99))` |
| `Statistics/Estimation/bayesianICC.swift:118` | 147: `let lowerIdx = max(0, Int(Double(T(0.025) * T(sortedICC.count))))` |
| `Statistics/MixedModels/Diagnostics/LMEDiagnostics.swift:115` | 133: `let p = (rank - T(0.375)) / (nT + T(0.25))` |
| `Statistics/Regression/ModelValidation.swift:209` | 218: `initialGuess: ReciprocalRegressionModel<T>.Parameters(a: T(0.5), b: T(0.5), sigma: T(0.5))` |
| `Statistics/Regression/NonlinearRegression.swift:329` | 493: `initialGuess: Parameters = Parameters(a: T(0.5), b: T(0.5), sigma: T(0.5)),` |

### P2 (11 declarations)

| Declaration | First offending line |
|---|---|
| `Optimization/CapitalAllocationOptimizer.swift:71` | 512: `throw BusinessMathError.negativeValue(name: name, value: Double(amount), context: site)` |
| `Simulation/distributionGeometric.swift:56` | 83: `return T(max(1, Int(result.rounded(.up))))` |
| `Statistics/Classification/ClassifierEvaluation.swift:38` | 198: `let slot = Int(bounded)` |
| `Statistics/Concentration/Concentration.swift:54` | 137: `let rounded = Int(scaled.rounded())` |
| `Statistics/Descriptors/Agreement/kernelWeightedAgreement.swift:28` | 49: `required: 2, actual: Int(nEff),` |
| `Statistics/Descriptors/Central Tendency/quantile.swift:77` | 89: `let lowerIndex = Int(lowerPosition)` |
| `Statistics/Descriptors/descriptives.swift:61` | 69: `let doubles = self.map { Double($0) }` |
| `Statistics/Estimation/bayesianICC.swift:118` | 147: `let lowerIdx = max(0, Int(Double(T(0.025) * T(sortedICC.count))))` |
| `Statistics/Estimation/convergenceDiagnostics.swift:98` | 150: `let essInt = Int(Double(ess))` |
| `Statistics/GroupedRanking/GroupedCrossValidation.swift:275` | 279: `let below = Int(position.rounded(.down))` |
| `Valuation/CreditDerivatives/CreditTermStructure.swift:32` | 141: `let numPeriods = Int(quarterlyDates)` |

### P3 (8 declarations)

| Declaration | First offending line |
|---|---|
| `Monte Carlo Integration.swift:67` | 76: `let sample: T = T(openUnitUniform(Double.self, using: &generator))` |
| `Operational Drivers/DriverProjection.swift:277` | 285: `Double(sample)` |
| `Simulation/boxMuellerSeed.swift:160` | 166: `return boxMullerPair(uniform: T(u1), angleUniform: T(u2))` |
| `Simulation/boxMuellerSeed.swift:186` | 187: `boxMullerPair(uniform: openedUnitSeed(seed: T(u1Seed)), angleUniform: T(u2Seed))` |
| `Simulation/boxMuellerSeed.swift:201` | 203: `return boxMullerRadius(uniform: T(u))` |
| `Simulation/boxMuellerSeed.swift:211` | 212: `boxMullerRadius(uniform: openedUnitSeed(seed: T(uSeed)))` |
| `Simulation/distributionUniform.swift:30` | 31: `return T(randomSeed)` |
| `Statistics/Regression/NonlinearRegression.swift:174` | 232: `let u = T(openUnitUniform(Double.self, using: &generator))` |

### P4 (5 declarations)

| Declaration | First offending line |
|---|---|
| `Marketing/Response/Uplift.swift:144` | 253: `throw UpliftError.unbalancedAllocation(treatedShare: Double(share))` |
| `Marketing/Value/CustomerLifetimeValue.swift:290` | 299: `throw CLVError.divergentPerpetuity(retention: Double(retention),` |
| `Optimization/CapitalAllocationOptimizer.swift:71` | 512: `throw BusinessMathError.negativeValue(name: name, value: Double(amount), context: site)` |
| `Statistics/Regression/ModelValidation.swift:306` | 328: `summary += "\(name): \((Double(avgRelError) * 100).number(2))%\n"` |
| `Statistics/Regression/NonlinearRegression.swift:46` | 111: `return -logSigma - T(0.5) * log2Pi - T(0.5) * squaredError` |

### P5 (3 declarations)

| Declaration | First offending line |
|---|---|
| `Valuation/AccruedInterest.swift:58` | 95: `let days: T = T(basis.days(from: from, to: to))` |
| `Valuation/AccruedInterest.swift:156` | 161: `return T(basis.days(from: periodStart, to: periodEnd))` |
| `Valuation/Debt/CouponPeriods.swift:43` | 140: `self.daysAccrued = T(basis.days(from: previous, to: settlement))` |

### P6 (1 declarations)

| Declaration | First offending line |
|---|---|
| `Statistics/Regression/NonlinearRegression.swift:174` | 232: `let u = T(openUnitUniform(Double.self, using: &generator))` |

### P7 (27 declarations)

| Declaration | First offending line |
|---|---|
| `Extensions/extensionFormatted.swift:52` | 143: `let value = Double(self)` |
| `Financial Statements/DebtCovenants.swift:476` | 507: `if let value = ratio[period] { return Double(value) }` |
| `Financial Statements/DebtCovenants.swift:688` | 690: `return Double(val)` |
| `Forecasting/ETS/ETSFit.swift:160` | 207: `let alpha: T = T(search.alpha)` |
| `Forecasting/ETS/ETSParameterSearch.swift:39` | 55: `let scaled = Double(residual)` |
| `Forecasting/ETS/ETSParameterSearch.swift:166` | 181: `let a: T = T(alpha)` |
| `Forecasting/Evaluation/Forecastability.swift:53` | 66: `let entropy = Self.normalizedSpectralEntropy(values.map { Double($0) })` |
| `Marketing/Value/CustomerLifetimeValue.swift:290` | 299: `throw CLVError.divergentPerpetuity(retention: Double(retention),` |
| `Operational Drivers/DriverProjection.swift:369` | 377: `return T(stats.mean)` |
| `Operational Drivers/DriverProjection.swift:412` | 420: `return T(pctiles.percentile(p))` |
| `Operational Drivers/DriverProjection.swift:460` | 468: `return T(stats.stdDev)` |
| `Operational Drivers/ProbabilisticDriver.swift:106` | 197: `return T(doubleValue)` |
| `Optimization/Heuristic/InitializationStrategies.swift:295` | 324: `let totalDistanceDouble = Double(totalDistance)` |
| `Optimization/Heuristic/KMeansClustering.swift:93` | 458: `if movement >= V.Scalar(tolerance) {` |
| `Simulation/OpenUnitUniform.swift:98` | 106: `return T(centred * 0x1p-52)` |
| `Simulation/distributionPareto.swift:72` | 99: `let logComplement: T = T.log(onePlus: -T(u))` |
| `Simulation/distributionRayleigh.swift:50` | 83: `let negativeLog: T = -T.log(onePlus: -T(u))` |
| `Statistics/Descriptors/SpreadsheetStatistics.swift:247` | 249: `let magnitude = Double(abs(value))` |
| `Statistics/Descriptors/descriptives.swift:61` | 69: `let doubles = self.map { Double($0) }` |
| `Statistics/Probability Distribution/erfInverse.swift:71` | 76: `if abs(y) == T(1) { return y * T(1e308) }` |
| `Statistics/Probability Distribution/hyperGeometric.swift:27` | 43: `return T(result)` |
| `Statistics/Regression/NonlinearRegression.swift:174` | 232: `let u = T(openUnitUniform(Double.self, using: &generator))` |
| `Statistics/Regression/NonlinearRegression.swift:329` | 493: `initialGuess: Parameters = Parameters(a: T(0.5), b: T(0.5), sigma: T(0.5)),` |
| `Time Series/Diagnostics/Stationarity.swift:47` | 137: `statistic: T(stat), pValue: T(pValue), usedLag: p,` |
| `Time Series/TVM/XNPV.swift:94` | 124: `let years = T(yearsDouble)` |
| `Time Series/TVM/XNPV.swift:309` | 328: `let years = T(yearsDouble)` |
| `Valuation/CreditDerivatives/HazardRateModel.swift:393` | 505: `return T(-Double.log(u))` |

## Required only through another declaration (114)

- `Financial Statements/DebtCovenants.swift`: lines 167, 184, 376, 391, 694
- `Forecasting/AnomalyDetection.swift`: lines 442
- `Forecasting/Evaluation/BacktestReport.swift`: lines 84, 107
- `Forecasting/Evaluation/RollingOriginBacktest.swift`: lines 15
- `Forecasting/Evaluation/ScaledError.swift`: lines 32
- `Interpolation/Akima.swift`: lines 43
- `Interpolation/BSpline.swift`: lines 46
- `Interpolation/BarycentricLagrange.swift`: lines 47
- `Interpolation/CatmullRom.swift`: lines 43
- `Interpolation/CubicSpline.swift`: lines 45
- `Interpolation/Linear.swift`: lines 32
- `Interpolation/NearestNeighbor.swift`: lines 31
- `Interpolation/NextValue.swift`: lines 30
- `Interpolation/PCHIP.swift`: lines 34
- `Interpolation/PreviousValue.swift`: lines 30
- `Interpolation/VectorOutput/VectorInterpolators.swift`: lines 90, 154, 218, 282, 346, 430, 498, 571, 644, 727
- `Marketing/Response/ResponseModel.swift`: lines 52
- `Marketing/Value/CustomerLifetimeValue.swift`: lines 162, 339
- `Monte Carlo Integration.swift`: lines 39
- `Operational Drivers/DriverProjection.swift`: lines 182, 241, 441
- `Operational Drivers/TimeVaryingDriver.swift`: lines 161
- `Optimization/Vector/VectorSpace.swift`: lines 225, 308, 454, 614
- `Portfolio/RiskParity.swift`: lines 39
- `Risk/ConditionalValueAtRisk.swift`: lines 65, 148, 156, 163
- `Risk/ValueAtRisk.swift`: lines 70, 146, 154, 161
- `Simulation/OpenUnitUniform.swift`: lines 117
- `Simulation/boxMuellerTransform.swift`: lines 33, 66
- `Simulation/distributionBeta.swift`: lines 55, 81, 134, 159
- `Simulation/distributionChiSquared.swift`: lines 73, 95, 121, 143
- `Simulation/distributionExponential.swift`: lines 25, 119, 141
- `Simulation/distributionF.swift`: lines 72, 99
- `Simulation/distributionGamma.swift`: lines 35, 56, 91, 114
- `Simulation/distributionGeometric.swift`: lines 36
- `Simulation/distributionLogNormal.swift`: lines 32, 47, 60, 73
- `Simulation/distributionLogistic.swift`: lines 40, 179, 202
- `Simulation/distributionNormal.swift`: lines 33, 59
- `Simulation/distributionPareto.swift`: lines 252, 275
- `Simulation/distributionRayleigh.swift`: lines 193, 215
- `Simulation/distributionT.swift`: lines 66, 88
- `Simulation/distributionUniform.swift`: lines 54
- `Simulation/distributionWeibull.swift`: lines 57, 247, 270
- `Simulation/sampleInverseGamma.swift`: lines 23, 51
- `Statistics/Descriptors/Agreement/kernelWeightedAgreement.swift`: lines 77
- `Statistics/Descriptors/Agreement/kernelWeights.swift`: lines 127
- `Statistics/Descriptors/SpreadsheetStatistics.swift`: lines 193
- `Statistics/Estimation/GibbsICCSweep.swift`: lines 158
- `Statistics/Estimation/bayesianICC.swift`: lines 79, 210, 310
- `Statistics/Experiment/Experiment.swift`: lines 74
- `Statistics/GroupedRanking/GroupedChoiceModel.swift`: lines 34
- `Statistics/Regression/LogisticRegression+Penalty.swift`: lines 66
- `Statistics/Regression/LogisticRegression.swift`: lines 34, 99
- `Statistics/Regression/ModelValidation.swift`: lines 46, 283
- `Time Series/TVM/XNPV.swift`: lines 233
- `Time Series/TimeSeriesAnalytics.swift`: lines 63
- `Valuation/CreditDerivatives/CreditTermStructure.swift`: lines 363
- `Valuation/Debt/ExcelBondFunctions.swift`: lines 50, 121, 190, 247

## Restored coarsely, cause not traced (9)

- `Interpolation/Interpolator.swift`: lines 67
- `Optimization/Heuristic/InitializationStrategies.swift`: lines 60, 116, 192
- `Optimization/Vector/VectorSpace.swift`: lines 43
- `Simulation/DistributionRandom.swift`: lines 54
- `Simulation/boxMuellerSeed.swift`: lines 104, 114, 125

## Compile without the constraint (139)

- `Financial Statements/DebtCovenants.swift`: lines 631, 640
- `Forecasting/ETS/ETSFit.swift`: lines 49, 100
- `Forecasting/ETS/ETSSeasonality.swift`: lines 72
- `Forecasting/Evaluation/Forecastability.swift`: lines 30
- `Forecasting/Evaluation/ScaledError.swift`: lines 17
- `Interpolation/VectorOutput/VectorInterpolators.swift`: lines 33, 49, 76
- `Marketing/Pricing/PriceElasticity.swift`: lines 38, 130
- `Marketing/Pricing/PriceResponse.swift`: lines 57
- `Marketing/Response/CampaignDepth.swift`: lines 75
- `Marketing/Segmentation/RFM.swift`: lines 96
- `Marketing/Value/CohortRetention.swift`: lines 122
- `Marketing/Value/CustomerLifetimeValue.swift`: lines 238, 257
- `Network/Markov/TransitionMatrix.swift`: lines 39
- `Operational Drivers/ConstrainedDriver.swift`: lines 107, 202, 415, 494
- `Risk/Kurtosis.swift`: lines 74, 97
- `Risk/MaxDrawdown.swift`: lines 66, 119
- `Risk/RiskAdjustedRatio.swift`: lines 47
- `Risk/SharpeRatio.swift`: lines 65, 91
- `Risk/Skewness.swift`: lines 67, 92
- `Risk/SortinoRatio.swift`: lines 65, 105
- `Statistics/ANOVA/postHocTests.swift`: lines 247, 318, 395
- `Statistics/Descriptors/Agreement/concordanceCorrelationCoefficient.swift`: lines 48, 137, 146
- `Statistics/Descriptors/Agreement/kernelWeights.swift`: lines 184
- `Statistics/Descriptors/Agreement/rollingAgreement.swift`: lines 24
- `Statistics/Descriptors/Agreement/weightedConcordanceCorrelation.swift`: lines 31, 134
- `Statistics/Descriptors/Central Tendency/ascendingSample.swift`: lines 34
- `Statistics/Estimation/convergenceDiagnostics.swift`: lines 21
- `Statistics/Experiment/EffectSize.swift`: lines 12, 40
- `Statistics/Experiment/SequentialTesting.swift`: lines 41, 97, 197
- `Statistics/GroupedRanking/GroupRankingMetrics.swift`: lines 10, 31, 79, 87, 102, 117, 158
- `Statistics/GroupedRanking/GroupResampling.swift`: lines 38
- `Statistics/GroupedRanking/GroupedChoiceData.swift`: lines 55
- `Statistics/GroupedRanking/GroupedChoiceFit.swift`: lines 12
- `Statistics/GroupedRanking/GroupedCrossValidation.swift`: lines 20, 40, 64, 108, 115, 140, 193, 269
- `Statistics/GroupedRanking/HeldOutComparison.swift`: lines 10, 22, 71
- `Statistics/MixedModels/Applications/LMEApplications.swift`: lines 25, 71, 97, 125, 173, 191, 212
- `Statistics/MixedModels/Diagnostics/LMEDiagnostics.swift`: lines 28, 58, 71, 184, 218, 259, 315
- `Statistics/MixedModels/Fitting/MixedModelFittingSupport.swift`: lines 88, 129
- `Statistics/MixedModels/Fitting/fitGeneralLME.swift`: lines 28, 74, 137, 192, 280, 558, 593, 713, 778, 805, 829, 854, 898, 957, 986, 1014, 1044, 1083, 1134, 1179, 1237, 1313
- `Statistics/MixedModels/Fitting/fitRandomIntercept.swift`: lines 53
- `Statistics/MixedModels/Fitting/fitRandomSlope.swift`: lines 59
- `Statistics/MixedModels/Types/GeneralLMEModel.swift`: lines 37
- `Statistics/MixedModels/Types/GeneralLMEResult.swift`: lines 17
- `Statistics/MixedModels/Types/RandomInterceptModel.swift`: lines 22
- `Statistics/MixedModels/Types/RandomInterceptResult.swift`: lines 8
- `Statistics/MixedModels/Types/RandomSlopeModel.swift`: lines 26
- `Statistics/MixedModels/Types/RandomSlopeResult.swift`: lines 15
- `Statistics/Probability Distribution/Normal Distribution/Standard Normal Deviate/normSInv.swift`: lines 21
- `Statistics/Probability Distribution/Normal Distribution/Standard Normal Deviate/zScorePercentile.swift`: lines 51
- `Statistics/Probability Distribution/Normal Distribution/zScoreCI.swift`: lines 21
- `Statistics/Probability Distribution/confidenceInterval.swift`: lines 111
- `Statistics/Probability Distribution/confidenceIntervalProbabilistic.swift`: lines 32
- `Statistics/Probability Distribution/marginOfError.swift`: lines 21
- `Statistics/Probability Distribution/requiredSampleSize.swift`: lines 61, 87
- `Statistics/Regression/LogisticRegression+Penalty.swift`: lines 34
- `Statistics/Survival/KaplanMeier.swift`: lines 40
- `Statistics/Survival/LogRank.swift`: lines 36
- `Time Series/Diagnostics/Autocorrelation.swift`: lines 15
- `Time Series/Diagnostics/LjungBox.swift`: lines 16, 38
- `Time Series/Diagnostics/Stationarity.swift`: lines 25
- `Time Series/Growth/TrendModel.swift`: lines 485, 960, 1386
- `Time Series/TimeSeriesAnalytics.swift`: lines 382
- `Valuation/CreditDerivatives/CreditTermStructure.swift`: lines 282, 408

P-kinds were assigned by pattern matching on the offending line; check a row before acting on it.
