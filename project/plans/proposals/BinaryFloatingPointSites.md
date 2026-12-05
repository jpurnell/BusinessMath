# Remaining BinaryFloatingPoint sites

**Status 2026-12-05:** the WRONG, FIX and REMOVE rows are done in `alpha.21`, with one correction: the six GPU-backed
heuristic optimizers now state the constraint that `VectorSpace` used to impose on them, so they are new sites. 104
constraint lines remain. `ProjectionResults` fills its `Double` statistics through a runtime check rather than a
constraint. The tables below are the state before that work.

Describes `e4bdbd4d`. Method: every constraint was replaced with `Real` in a throwaway copy and compiled with continue-after-errors; constraints were then restored where errors pointed until the library compiled. **Forced** = the declaration's own body failed without it; **Inherited** = needed only because something it uses is constrained. Restoring was greedy, tests were not compiled, and verdicts and reasons are assigned by file, not by reading every body.

| Verdict | Sites | Meaning |
|---|---|---|
| WRONG | 9 | Money is calculated in binary |
| FIX | 28 | Money path; the constraint should go |
| FORMAT | 4 | Text output |
| REMOVE | 10 | Unneeded |
| FORECAST | 8 | Forecasting |
| SAMPLING | 54 | Random sampling |
| SEARCH | 2 | Randomised optimisation |
| STATS | 31 | Statistics |

## WRONG (9)

| Site | Declaration | Need | Reason |
|---|---|---|---|
| `Operational Drivers/DriverProjection.swift:182` | `func projectMonteCarlo(iterations: Int) -> ProjectionResults<T> where T: BinaryF` | Inherited | Money samples are summarised in Double and converted back |
| `Operational Drivers/DriverProjection.swift:241` | `func projectMonteCarlo(iterations: Int, seed: UInt64) throws -> ProjectionResult` | Inherited | Money samples are summarised in Double and converted back |
| `Operational Drivers/DriverProjection.swift:277` | `func summarize(_ allSamples: [[T]]) -> ProjectionResults<T> where T: BinaryFloat` | Forced | Money samples are summarised in Double and converted back |
| `Operational Drivers/DriverProjection.swift:369` | `func expected() -> TimeSeries<T> where T: BinaryFloatingPoint` | Forced | Money samples are summarised in Double and converted back |
| `Operational Drivers/DriverProjection.swift:412` | `func percentile(_ p: Double) -> TimeSeries<T> where T: BinaryFloatingPoint` | Forced | Money samples are summarised in Double and converted back |
| `Operational Drivers/DriverProjection.swift:441` | `func median() -> TimeSeries<T> where T: BinaryFloatingPoint` | Inherited | Money samples are summarised in Double and converted back |
| `Operational Drivers/DriverProjection.swift:460` | `func standardDeviation() -> TimeSeries<T> where T: BinaryFloatingPoint` | Forced | Money samples are summarised in Double and converted back |
| `Operational Drivers/ProbabilisticDriver.swift:106` | `struct ProbabilisticDriver<T>: Driver, Sendable where T: Real, T: BinaryFloating` | Forced | Money driver values are drawn in Double and converted |
| `Operational Drivers/TimeVaryingDriver.swift:161` | `struct TimeVaryingDriver<T>: Driver, Sendable where T: Real, T: BinaryFloatingPo` | Inherited | Compounds a money base value in Double, then converts back |

## FIX (28)

| Site | Declaration | Need | Reason |
|---|---|---|---|
| `Interpolation/Akima.swift:43` | `struct AkimaInterpolator<T: Real & BinaryFloatingPoint & Sendable & Codable>: In` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/BSpline.swift:46` | `struct BSplineInterpolator<T: Real & BinaryFloatingPoint & Sendable & Codable>: ` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/BarycentricLagrange.swift:47` | `struct BarycentricLagrangeInterpolator<T: Real & BinaryFloatingPoint & Sendable ` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/CatmullRom.swift:43` | `struct CatmullRomInterpolator<T: Real & BinaryFloatingPoint & Sendable & Codable` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/CubicSpline.swift:45` | `struct CubicSplineInterpolator<T: Real & BinaryFloatingPoint & Sendable & Codabl` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/Linear.swift:32` | `struct LinearInterpolator<T: Real & BinaryFloatingPoint & Sendable & Codable>: I` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/NearestNeighbor.swift:31` | `struct NearestNeighborInterpolator<T: Real & BinaryFloatingPoint & Sendable & Co` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/NextValue.swift:30` | `struct NextValueInterpolator<T: Real & BinaryFloatingPoint & Sendable & Codable>` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/PCHIP.swift:34` | `struct PCHIPInterpolator<T: Real & BinaryFloatingPoint & Sendable & Codable>: In` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/PreviousValue.swift:30` | `struct PreviousValueInterpolator<T: Real & BinaryFloatingPoint & Sendable & Coda` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/VectorOutput/VectorInterpolators.swift:90` | `struct VectorNearestNeighborInterpolator<T: Real & BinaryFloatingPoint & Sendabl` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/VectorOutput/VectorInterpolators.swift:154` | `struct VectorPreviousValueInterpolator<T: Real & BinaryFloatingPoint & Sendable ` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/VectorOutput/VectorInterpolators.swift:218` | `struct VectorNextValueInterpolator<T: Real & BinaryFloatingPoint & Sendable & Co` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/VectorOutput/VectorInterpolators.swift:282` | `struct VectorLinearInterpolator<T: Real & BinaryFloatingPoint & Sendable & Codab` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/VectorOutput/VectorInterpolators.swift:346` | `struct VectorCubicSplineInterpolator<T: Real & BinaryFloatingPoint & Sendable & ` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/VectorOutput/VectorInterpolators.swift:430` | `struct VectorPCHIPInterpolator<T: Real & BinaryFloatingPoint & Sendable & Codabl` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/VectorOutput/VectorInterpolators.swift:498` | `struct VectorAkimaInterpolator<T: Real & BinaryFloatingPoint & Sendable & Codabl` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/VectorOutput/VectorInterpolators.swift:571` | `struct VectorCatmullRomInterpolator<T: Real & BinaryFloatingPoint & Sendable & C` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/VectorOutput/VectorInterpolators.swift:644` | `struct VectorBSplineInterpolator<T: Real & BinaryFloatingPoint & Sendable & Coda` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Interpolation/VectorOutput/VectorInterpolators.swift:727` | `struct VectorBarycentricLagrangeInterpolator<T: Real & BinaryFloatingPoint & Sen` | Inherited | Inherited from Vector1D; curves of rates and prices are money inputs |
| `Optimization/CapitalAllocationOptimizer.swift:71` | `struct CapitalAllocationOptimizer<T> where T: Real & Sendable & Codable & Compar` | Forced | Money; needed only for Int(amount) and Double values in error messages |
| `Optimization/Vector/VectorSpace.swift:43` | `associatedtype Scalar: Real & BinaryFloatingPoint & Sendable & Codable` | Inherited | Protocol demands it for random starting points; portfolio weights inherit it |
| `Optimization/Vector/VectorSpace.swift:225` | `struct Vector1D<T: Real & BinaryFloatingPoint & Sendable & Codable>: VectorSpace` | Inherited | Protocol demands it for random starting points; portfolio weights inherit it |
| `Optimization/Vector/VectorSpace.swift:308` | `struct Vector2D<T: Real & BinaryFloatingPoint & Sendable & Codable>: VectorSpace` | Inherited | Protocol demands it for random starting points; portfolio weights inherit it |
| `Optimization/Vector/VectorSpace.swift:454` | `struct Vector3D<T: Real & BinaryFloatingPoint & Sendable & Codable>: VectorSpace` | Inherited | Protocol demands it for random starting points; portfolio weights inherit it |
| `Optimization/Vector/VectorSpace.swift:614` | `struct VectorN<T: Real & BinaryFloatingPoint & Sendable & Codable>: VectorSpace` | Inherited | Protocol demands it for random starting points; portfolio weights inherit it |
| `Portfolio/RiskParity.swift:39` | `struct RiskParityOptimizer<T: Real & BinaryFloatingPoint & Sendable & Codable>` | Inherited | Portfolio weights; inherited from VectorN |
| `Valuation/CreditDerivatives/HazardRateModel.swift:393` | `extension CoxProcess where T: BinaryFloatingPoint` | Forced | Credit; only the random draws are Double |

## FORMAT (4)

| Site | Declaration | Need | Reason |
|---|---|---|---|
| `Extensions/extensionFormatted.swift:52` | `extension BinaryFloatingPoint` | Formatter | Formats through Double(self); loses digits for a wider or decimal type |
| `Financial Statements/DebtCovenants.swift:795` | `func generateReport<Number: BinaryFloatingPoint & Real & Sendable & Codable>() -` | Forced | Text report only; the numbers are not recomputed |
| `Risk/ComprehensiveRiskMetrics.swift:122` | `extension ComprehensiveRiskMetrics where T: BinaryFloatingPoint` | Forced | Text report only; the numbers are not recomputed |
| `Time Series/TimeSeriesAnalytics.swift:63` | `struct ForecastErrorMetrics<T: Real & Sendable & Codable>: Sendable where T: Bin` | Forced | Text report only; the numbers are not recomputed |

## REMOVE (10)

| Site | Declaration | Need | Reason |
|---|---|---|---|
| `Forecasting/AnomalyDetection.swift:442` | `struct IQRAnomalyDetector<T: Real & Sendable & Codable & BinaryFloatingPoint>` | — | Library compiles without it |
| `Interpolation/Interpolator.swift:67` | `associatedtype Scalar: Real & BinaryFloatingPoint & Sendable & Codable` | — | Library compiles without it |
| `Optimization/Heuristic/InitializationStrategies.swift:60` | `) -> [V] where V.Scalar: BinaryFloatingPoint` | — | Library compiles without it |
| `Optimization/Heuristic/InitializationStrategies.swift:116` | `) -> [V] where V.Scalar: BinaryFloatingPoint` | — | Library compiles without it |
| `Optimization/Heuristic/InitializationStrategies.swift:192` | `) -> [V] where V.Scalar: BinaryFloatingPoint` | — | Library compiles without it |
| `Simulation/boxMuellerSeed.swift:104` | `func openedUnitSeed<T>(seed: T) -> T where T: BinaryFloatingPoint` | — | Library compiles without it |
| `Simulation/boxMuellerSeed.swift:114` | `func boxMullerRadius<T: Real>(uniform: T) -> T where T: BinaryFloatingPoint` | — | Library compiles without it |
| `Simulation/boxMuellerSeed.swift:125` | `func boxMullerPair<T: Real>(uniform: T, angleUniform: T) -> (z1: T, z2: T) where` | — | Library compiles without it |
| `Statistics/Descriptors/Agreement/kernelWeights.swift:127` | `) throws -> T where T: BinaryFloatingPoint` | — | Library compiles without it |
| `Statistics/Regression/ModelValidation.swift:283` | `) throws -> [ParameterRecoveryReport<T>] where T: BinaryFloatingPoint` | — | Library compiles without it |

## FORECAST (8)

| Site | Declaration | Need | Reason |
|---|---|---|---|
| `Forecasting/ETS/ETSFit.swift:160` | `extension TimeSeries where T: BinaryFloatingPoint & Codable` | Forced | Fits or scores in Double; money forecasts pass through here |
| `Forecasting/ETS/ETSParameterSearch.swift:39` | `func etsSumSquaredResiduals<T: Real & Sendable & Codable & BinaryFloatingPoint>(` | Forced | Fits or scores in Double; money forecasts pass through here |
| `Forecasting/ETS/ETSParameterSearch.swift:166` | `func searchETSParameters<T: Real & Sendable & Codable & BinaryFloatingPoint>(` | Forced | Fits or scores in Double; money forecasts pass through here |
| `Forecasting/Evaluation/BacktestReport.swift:84` | `struct BacktestFold<T: Real & Sendable & Codable & BinaryFloatingPoint>: Sendabl` | Inherited | Fits or scores in Double; money forecasts pass through here |
| `Forecasting/Evaluation/BacktestReport.swift:107` | `struct BacktestReport<T: Real & Sendable & Codable & BinaryFloatingPoint>: Senda` | Inherited | Fits or scores in Double; money forecasts pass through here |
| `Forecasting/Evaluation/Forecastability.swift:53` | `extension TimeSeries where T: BinaryFloatingPoint` | Forced | Fits or scores in Double; money forecasts pass through here |
| `Forecasting/Evaluation/RollingOriginBacktest.swift:15` | `extension TimeSeries where T: BinaryFloatingPoint & Codable` | Inherited | Fits or scores in Double; money forecasts pass through here |
| `Forecasting/Evaluation/ScaledError.swift:32` | `extension TimeSeries where T: BinaryFloatingPoint & Codable` | Inherited | Fits or scores in Double; money forecasts pass through here |

## SAMPLING (54)

| Site | Declaration | Need | Reason |
|---|---|---|---|
| `Monte Carlo Integration.swift:39` | `func integrate<T: Real>(_ f: (T) -> T, iterations n: Int = 10000, seed: UInt64? ` | Inherited | Uniform draws are made in Double and converted to T |
| `Monte Carlo Integration.swift:67` | `func integrate<T: Real, G: RandomNumberGenerator>(_ f: (T) -> T, iterations n: I` | Forced | Uniform draws are made in Double and converted to T |
| `Simulation/DistributionRandom.swift:54` | `associatedtype T: Real & BinaryFloatingPoint` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/OpenUnitUniform.swift:98` | `func openUnitUniform<T: BinaryFloatingPoint, G: RandomNumberGenerator>(` | Forced | Uniform draws are made in Double and converted to T |
| `Simulation/OpenUnitUniform.swift:117` | `func openUnitUniform<T: BinaryFloatingPoint>(` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/boxMuellerSeed.swift:160` | `func boxMullerSeed<T: Real, G: RandomNumberGenerator>(using generator: inout G) ` | Forced | Uniform draws are made in Double and converted to T |
| `Simulation/boxMuellerSeed.swift:186` | `func boxMullerSeed<T: Real>(_ u1Seed: Double = openUnitUniform(), _ u2Seed: Doub` | Forced | Uniform draws are made in Double and converted to T |
| `Simulation/boxMuellerSeed.swift:201` | `func boxMullerRadius<T: Real, G: RandomNumberGenerator>(using generator: inout G` | Forced | Uniform draws are made in Double and converted to T |
| `Simulation/boxMuellerSeed.swift:211` | `func boxMullerRadius<T: Real>(_ uSeed: Double = openUnitUniform()) -> T where T:` | Forced | Uniform draws are made in Double and converted to T |
| `Simulation/boxMuellerTransform.swift:33` | `func boxMuller<T: Real>(mean: T = T(0), stdDev: T = T(1), _ u1Seed: Double = ope` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/boxMuellerTransform.swift:66` | `func boxMuller<T: Real>(mean: T, variance: T, _ u1Seed: Double = openUnitUniform` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionBeta.swift:55` | `func distributionBeta<T: Real>(alpha: T, beta: T, seed: UInt64? = nil) -> T wher` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionBeta.swift:81` | `func distributionBeta<T: Real, G: RandomNumberGenerator>(alpha: T, beta: T, usin` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionBeta.swift:134` | `) -> T where T: BinaryFloatingPoint` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionBeta.swift:159` | `) -> T where T: BinaryFloatingPoint` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionChiSquared.swift:73` | `func distributionChiSquared<T: Real>(degreesOfFreedom: Int, seed: UInt64? = nil)` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionChiSquared.swift:95` | `func distributionChiSquared<T: Real, G: RandomNumberGenerator>(degreesOfFreedom:` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionChiSquared.swift:121` | `func distributionChiSquaredThrowing<T: Real>(degreesOfFreedom: Int, seed: UInt64` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionChiSquared.swift:143` | `func distributionChiSquaredThrowing<T: Real, G: RandomNumberGenerator>(degreesOf` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionExponential.swift:25` | `func distributionExponential<T: Real>(λ: T, quantileAt u: Double) -> T where T: ` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionExponential.swift:119` | `func distributionExponential<T: Real>(λ: T, seed: UInt64? = nil) -> T where T: B` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionExponential.swift:141` | `func distributionExponential<T: Real, G: RandomNumberGenerator>(λ: T, using gene` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionF.swift:72` | `func distributionF<T: Real>(df1: Int, df2: Int, seed: UInt64? = nil) -> T where ` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionF.swift:99` | `func distributionF<T: Real, G: RandomNumberGenerator>(df1: Int, df2: Int, using ` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionGamma.swift:35` | `func distributionGamma<T: Real>(r: Int, λ: T, seed: UInt64? = nil) -> T where T:` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionGamma.swift:56` | `func distributionGamma<T: Real, G: RandomNumberGenerator>(r: Int, λ: T, using ge` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionGamma.swift:91` | `func gammaVariate<T: Real>(shape: T, scale: T, seed: UInt64? = nil) -> T where T` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionGamma.swift:114` | `func gammaVariate<T: Real, G: RandomNumberGenerator>(shape: T, scale: T, using g` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionGeometric.swift:36` | `func distributionGeometric<T: Real>(_ p: T, seed: UInt64? = nil) -> T where T: B` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionGeometric.swift:56` | `func distributionGeometric<T: Real, G: RandomNumberGenerator>(_ p: T, using gene` | Forced | Uniform draws are made in Double and converted to T |
| `Simulation/distributionLogNormal.swift:32` | `func distributionLogNormal<T: Real>(logMean: T = T(0), logStdDev: T = T(1), _ u1` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionLogNormal.swift:47` | `func distributionLogNormal<T: Real>(logMean: T = T(0), logVariance: T = T(1), _ ` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionLogNormal.swift:60` | `func distributionLogNormal<T: Real>(mean: T = T(0), stdDev: T = T(1), _ u1Seed: ` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionLogNormal.swift:73` | `func distributionLogNormal<T: Real>(mean: T = T(0), variance: T = T(1), _ u1Seed` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionLogistic.swift:40` | `func distributionLogistic<T: Real>(_ mean: T = 0, _ stdDev: T = 1, quantileAt u:` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionLogistic.swift:179` | `func distributionLogistic<T: Real>(_ mean: T = 0, _ stdDev: T = 1, seed: UInt64?` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionLogistic.swift:202` | `func distributionLogistic<T: Real, G: RandomNumberGenerator>(_ mean: T = 0, _ st` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionNormal.swift:33` | `func distributionNormal<T: Real>(mean: T = T(0), stdDev: T = T(1), _ u1Seed: Dou` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionNormal.swift:59` | `func distributionNormal<T: Real>(mean: T = T(0), variance: T = T(1), _ u1Seed: D` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionPareto.swift:72` | `func distributionPareto<T: Real>(scale: T, shape: T, quantileAt u: Double) -> T ` | Forced | Uniform draws are made in Double and converted to T |
| `Simulation/distributionPareto.swift:252` | `func distributionPareto<T: Real>(scale: T, shape: T, seed: UInt64? = nil) -> T w` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionPareto.swift:275` | `func distributionPareto<T: Real, G: RandomNumberGenerator>(scale: T, shape: T, u` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionRayleigh.swift:50` | `func distributionRayleigh<T: Real>(scale: T, quantileAt u: Double) -> T where T:` | Forced | Uniform draws are made in Double and converted to T |
| `Simulation/distributionRayleigh.swift:193` | `func distributionRayleigh<T: Real>(scale: T, seed: UInt64? = nil) -> T where T: ` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionRayleigh.swift:215` | `func distributionRayleigh<T: Real, G: RandomNumberGenerator>(scale: T, using gen` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionT.swift:66` | `func distributionT<T: Real>(degreesOfFreedom: Int, seed: UInt64? = nil) -> T whe` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionT.swift:88` | `func distributionT<T: Real, G: RandomNumberGenerator>(degreesOfFreedom: Int, usi` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionUniform.swift:30` | `func distributionUniform<T: Real>(_ randomSeed: Double = openUnitUniform()) -> T` | Forced | Uniform draws are made in Double and converted to T |
| `Simulation/distributionUniform.swift:54` | `func distributionUniform<T: Real>(min l: T, max h: T, _ randomSeed: Double = ope` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionWeibull.swift:57` | `func distributionWeibull<T: Real>(shape: T, scale: T, quantileAt u: Double) -> T` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionWeibull.swift:247` | `func distributionWeibull<T: Real>(shape: T, scale: T, seed: UInt64? = nil) -> T ` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/distributionWeibull.swift:270` | `func distributionWeibull<T: Real, G: RandomNumberGenerator>(shape: T, scale: T, ` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/sampleInverseGamma.swift:23` | `) throws -> T where T: BinaryFloatingPoint` | Inherited | Uniform draws are made in Double and converted to T |
| `Simulation/sampleInverseGamma.swift:51` | `) throws -> T where T: BinaryFloatingPoint` | Inherited | Uniform draws are made in Double and converted to T |

## SEARCH (2)

| Site | Declaration | Need | Reason |
|---|---|---|---|
| `Optimization/Heuristic/InitializationStrategies.swift:295` | `) -> [V] where V.Scalar: BinaryFloatingPoint` | Forced | Randomised search; converts random Double or Float to T |
| `Optimization/Heuristic/KMeansClustering.swift:93` | `struct KMeans<V: VectorSpace> where V: Equatable, V.Scalar: BinaryFloatingPoint` | Forced | Randomised search; converts random Double or Float to T |

## STATS (31)

| Site | Declaration | Need | Reason |
|---|---|---|---|
| `Marketing/Response/ResponseModel.swift:52` | `struct ResponseModel<T: Real & Sendable & Codable & BinaryFloatingPoint>: Sendab` | Inherited | Statistical estimate, or inherited by one |
| `Marketing/Response/Uplift.swift:144` | `struct UpliftModel<T: Real & Sendable & Codable & BinaryFloatingPoint>: Sendable` | Inherited | Statistical estimate, or inherited by one |
| `Statistics/Classification/ClassifierEvaluation.swift:38` | `struct ClassifierEvaluation<T: Real & Sendable & BinaryFloatingPoint>: Sendable` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Concentration/Concentration.swift:54` | `struct Concentration<T: Real & Sendable & BinaryFloatingPoint>: Sendable` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Descriptors/Agreement/kernelWeightedAgreement.swift:28` | `) throws -> CCCResult<T> where T: BinaryFloatingPoint` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Descriptors/Agreement/kernelWeightedAgreement.swift:77` | `) throws -> [(target: T, ccc: CCCResult<T>)] where T: BinaryFloatingPoint` | Inherited | Statistical estimate, or inherited by one |
| `Statistics/Descriptors/SpreadsheetStatistics.swift:193` | `func percentRank<T: Real & BinaryFloatingPoint>(` | Inherited | Statistical estimate, or inherited by one |
| `Statistics/Descriptors/SpreadsheetStatistics.swift:247` | `func rounded<T: Real & BinaryFloatingPoint>(_ value: T, toSignificantDigits digi` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Descriptors/descriptives.swift:61` | `extension Array where Element: Real & BinaryFloatingPoint` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Estimation/GibbsICCSweep.swift:158` | `) throws -> BayesianICCResult<T> where T: BinaryFloatingPoint` | Inherited | Statistical estimate, or inherited by one |
| `Statistics/Estimation/bayesianICC.swift:79` | `) -> T where T: BinaryFloatingPoint` | Inherited | Statistical estimate, or inherited by one |
| `Statistics/Estimation/bayesianICC.swift:118` | `) throws -> BayesianICCResult<T> where T: BinaryFloatingPoint` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Estimation/bayesianICC.swift:210` | `) throws -> BayesianICCResult<T> where T: BinaryFloatingPoint` | Inherited | Statistical estimate, or inherited by one |
| `Statistics/Estimation/bayesianICC.swift:310` | `) throws -> BayesianICCResult<T> where T: BinaryFloatingPoint` | Inherited | Statistical estimate, or inherited by one |
| `Statistics/Estimation/convergenceDiagnostics.swift:98` | `func effectiveSampleSize<T: Real>(_ samples: [T]) -> Int where T: BinaryFloating` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Experiment/Experiment.swift:74` | `struct Experiment<T: Real & BinaryFloatingPoint & Sendable>: Sendable` | Inherited | Statistical estimate, or inherited by one |
| `Statistics/GroupedRanking/GroupedChoiceModel.swift:34` | `struct GroupedChoiceModel<T: Real & Sendable & BinaryFloatingPoint>: Sendable` | Inherited | Statistical estimate, or inherited by one |
| `Statistics/GroupedRanking/GroupedCrossValidation.swift:278` | `func percentile<T: Real & BinaryFloatingPoint>(_ sorted: [T], _ q: T) -> T` | Forced | Statistical estimate, or inherited by one |
| `Statistics/MixedModels/Diagnostics/LMEDiagnostics.swift:115` | `) -> [QQPoint<T>] where T: BinaryFloatingPoint` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Probability Distribution/erfInverse.swift:71` | `func erfInv<T: Real>(y: T) -> T where T: BinaryFloatingPoint` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Probability Distribution/hyperGeometric.swift:27` | `func hypergeometric<T: BinaryFloatingPoint>(total: Int, r: Int, n: Int, x: Int) ` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Regression/LogisticRegression+Penalty.swift:66` | `struct PenalisedLogisticFit<T: Real & Sendable & Codable & BinaryFloatingPoint>:` | Inherited | Statistical estimate, or inherited by one |
| `Statistics/Regression/LogisticRegression.swift:34` | `struct LogisticFit<T: Real & Sendable & Codable & BinaryFloatingPoint>: Sendable` | Inherited | Statistical estimate, or inherited by one |
| `Statistics/Regression/LogisticRegression.swift:99` | `struct LogisticRegression<T: Real & Sendable & Codable & BinaryFloatingPoint>: S` | Inherited | Statistical estimate, or inherited by one |
| `Statistics/Regression/ModelValidation.swift:46` | `struct ParameterRecoveryReport<T: Real & Sendable & Codable>: Sendable where T: ` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Regression/ModelValidation.swift:209` | `) throws -> ParameterRecoveryReport<T> where T: BinaryFloatingPoint` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Regression/ModelValidation.swift:306` | `) -> String where T: BinaryFloatingPoint` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Regression/NonlinearRegression.swift:46` | `struct ReciprocalRegressionModel<T: Real & Sendable & Codable> where T: BinaryFl` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Regression/NonlinearRegression.swift:174` | `struct ReciprocalRegressionSimulator<T: Real & Sendable & Codable> where T: Bina` | Forced | Statistical estimate, or inherited by one |
| `Statistics/Regression/NonlinearRegression.swift:329` | `struct ReciprocalRegressionFitter<T: Real & Sendable & Codable> where T: BinaryF` | Forced | Statistical estimate, or inherited by one |
| `Time Series/Diagnostics/Stationarity.swift:47` | `extension TimeSeries where T: BinaryFloatingPoint` | Forced | Statistical estimate, or inherited by one |
