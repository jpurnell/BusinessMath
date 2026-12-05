//
//  DriverProjection.swift
//  BusinessMath
//
//  Created by Justin Purnell on 10/15/25.
//

import Foundation
import Numerics

/// Projects a driver over multiple time periods, with optional Monte Carlo analysis.
///
/// `DriverProjection` converts a driver into time series projections. It supports both:
/// - **Deterministic projection**: Single expected path
/// - **Probabilistic projection**: Monte Carlo simulation with uncertainty quantification
///
/// ## Basic Projection
///
/// ```swift
/// let quarters = Period.documentationQuarters
/// let sales = ProbabilisticDriver<Double>.normal(name: "Sales", mean: 1000.0, stdDev: 100.0)
/// let periods = Period.year(2025).quarters()
/// let projection = DriverProjection(driver: sales, periods: periods)
///
/// // Single deterministic path (one sample per period)
/// let expectedPath = projection.project()
/// ```
///
/// ## Monte Carlo Projection
///
/// ```swift
/// let projection = DriverProjection(driver: DeterministicDriver(name: "Sales", value: 100.0), periods: Period.documentationQuarters)
/// let periods = Period.documentationQuarters
/// // Run 10,000 simulations
/// let results = projection.projectMonteCarlo(iterations: 10_000)
///
/// // Analyze uncertainty for each period
/// for period in periods {
///     let stats = results.statistics[period]!
///     let pctiles = results.percentiles[period]!
///
///     print("\(period.label):")
///     print("  Expected: \(stats.mean)")
///     print("  Std Dev: \(stats.stdDev)")
///     print("  P5-P95 Range: [\(pctiles.p5), \(pctiles.p95)]")
/// }
///
/// // Extract time series at different confidence levels
/// let expectedSeries = results.expected()  // Mean for each period
/// let medianSeries = results.percentile(0.50)  // Median
/// let p95Series = results.percentile(0.95)  // 95th percentile
/// ```
///
/// ## Revenue Example with Uncertainty
///
/// ```swift
/// let periods = Period.documentationQuarters
/// // Revenue = Quantity × Price (both uncertain)
/// let quantity = ProbabilisticDriver<Double>.normal(name: "Quantity", mean: 1000.0, stdDev: 100.0)
/// let price = ProbabilisticDriver<Double>.triangular(name: "Price", low: 95.0, high: 105.0, base: 100.0)
/// let revenue = quantity * price
///
/// let quarters = Period.year(2025).quarters()
/// let projection = DriverProjection(driver: revenue, periods: quarters)
/// let results = projection.projectMonteCarlo(iterations: 10_000)
///
/// // Expected revenue around 1000 × 100 = 100,000 per quarter
/// // But with uncertainty from both quantity and price
/// ```
///
/// ## Use Cases
///
/// - **Revenue Forecasting**: Project uncertain sales and pricing
/// - **Cost Modeling**: Model variable and fixed costs with uncertainty
/// - **Profit Analysis**: Understand range of possible profit outcomes
/// - **Risk Assessment**: Quantify downside risk (P5, P10) and upside potential (P90, P95)
/// - **Scenario Planning**: Generate multiple possible future paths
/// - **Budget Planning**: Set realistic targets based on probability distributions
public struct DriverProjection<T: Real & Sendable>: Sendable {
	// MARK: - Properties

	/// The driver to project.
	private let driver: AnyDriver<T>

	/// The periods over which to project.
	public let periods: [Period]

	// MARK: - Initialization

	/// Creates a projection for a driver over specified periods.
	///
	/// - Parameters:
	///   - driver: The driver to project.
	///   - periods: The time periods for the projection.
	///
	/// ## Example
	/// ```swift
	/// let sales = ProbabilisticDriver<Double>.normal(name: "Sales", mean: 1000.0, stdDev: 100.0)
	/// let periods = Period.year(2025).months()
	/// let projection = DriverProjection(driver: sales, periods: periods)
	/// ```
	public init<D: Driver>(driver: D, periods: [Period]) where D.Value == T {
		self.driver = AnyDriver(driver)
		self.periods = periods
	}

	// MARK: - Deterministic Projection

	/// Projects the driver over the specified periods (single sample per period).
	///
	/// This method generates one sample from the driver for each period, creating
	/// a single time series path. For deterministic drivers, this is the exact value.
	/// For probabilistic drivers, this is one possible realization.
	///
	/// - Returns: A time series containing the projected values.
	///
	/// ## Example
	/// ```swift
	/// let salesDriver = DeterministicDriver(name: "Sales", value: 100.0)
	/// let periods = Period.documentationQuarters
	/// let quarters = Period.documentationQuarters
	/// let projection = DriverProjection(driver: salesDriver, periods: quarters)
	/// let timeSeries = projection.project()
	/// ```
	public func project() -> TimeSeries<T> {
		var values: [T] = []
		values.reserveCapacity(periods.count)

		for period in periods {
			values.append(driver.sample(for: period))
		}

		let metadata = TimeSeriesMetadata(
			name: driver.name,
			description: "Projected \(driver.name)"
		)

		return TimeSeries(periods: periods, values: values, metadata: metadata)
	}

	// MARK: - Monte Carlo Projection

	/// Projects the driver using Monte Carlo simulation.
	///
	/// This method runs multiple iterations, sampling the driver for each period
	/// in each iteration. It returns comprehensive statistics and percentiles for
	/// each period, enabling uncertainty quantification.
	///
	/// - Parameter iterations: The number of Monte Carlo iterations to run.
	/// - Returns: Projection results containing statistics for each period.
	///
	/// ## Memory
	///
	/// The returned ``ProjectionResults`` retains every sampled value, not just
	/// the summary statistics. It keeps each period's draws in `T`, from which the
	/// series are computed, and for a binary `T` the ``Percentiles`` for each period
	/// also keeps them in `Double`, in sampled and sorted order. Retained memory is
	/// therefore **linear in `iterations × periods.count`**: roughly 24 bytes per
	/// sample per period when `T` is `Double`. That is about 960 KB for 10,000
	/// iterations over four quarters, 14 MB for 10,000 over 60 monthly periods, and
	/// 144 MB for 100,000 over 60. ``ProjectionResults/percentile(_:)`` sorts a
	/// period's draws each time it is called.
	/// Size `iterations` with that in mind before reaching for millions.
	///
	/// ## Example
	/// ```swift
	/// let projection = DriverProjection(driver: DeterministicDriver(name: "Sales", value: 100.0), periods: Period.documentationQuarters)
	/// let periods = Period.documentationQuarters
	/// let results = projection.projectMonteCarlo(iterations: 10_000)
	///
	/// // Access statistics for a specific period
	/// let q1Stats = results.statistics[periods[0]]!
	/// print("Q1 Mean: \(q1Stats.mean)")
	/// print("Q1 StdDev: \(q1Stats.stdDev)")
	///
	/// // Get time series at different confidence levels
	/// let expectedRevenue = results.expected()
	/// let worstCase = results.percentile(0.05)
	/// let bestCase = results.percentile(0.95)
	/// ```
	public func projectMonteCarlo(iterations: Int) -> ProjectionResults<T> {
		guard iterations > 0 else {
			preconditionFailure("iterations must be positive")
		}

		// Store all samples: [period index][iteration]
		var allSamples: [[T]] = Array(repeating: [], count: periods.count)
		for i in 0..<periods.count {
			allSamples[i].reserveCapacity(iterations)
		}

		// Run iterations
		for _ in 0..<iterations {
			for (periodIndex, period) in periods.enumerated() {
				let sample = driver.sample(for: period)
				allSamples[periodIndex].append(sample)
			}
		}

		return summarize(allSamples)
	}

	/// Projects the driver using Monte Carlo simulation, reproducibly.
	///
	/// Identical to ``projectMonteCarlo(iterations:)`` except that every draw is taken from
	/// a single ``Xoshiro256StarStar`` seeded with `seed`, in period order within each
	/// iteration. The same seed reproduces the whole run — statistics, percentiles and the
	/// retained samples underneath them — and a different seed does not.
	///
	/// The driver must be able to honor the seed. Every built-in distribution conforms to
	/// ``SeedableDistribution``, so drivers built through ``ProbabilisticDriver/normal(name:mean:stdDev:)``
	/// and its siblings qualify, as do composites of such drivers. A driver whose randomness
	/// comes from a source the generator does not control makes this method throw rather than
	/// return a result that looks reproducible and is not — the same rule
	/// ``MonteCarloSimulation`` applies to its inputs.
	///
	/// - Parameters:
	///   - iterations: The number of Monte Carlo iterations to run.
	///   - seed: The seed making the run reproducible.
	/// - Returns: Projection results containing statistics for each period.
	/// - Throws: `SimulationError.seedingUnsupported` when the driver — or one of its
	///   operands — cannot source its randomness from the seeded generator.
	///
	/// ## Memory
	///
	/// Identical to ``projectMonteCarlo(iterations:)``; see the memory note there before
	/// sizing `iterations`.
	///
	/// ## Example
	/// ```swift
	/// let periods = Period.documentationQuarters
	/// let quarters = Period.documentationQuarters
	/// let growth = ProbabilisticDriver<Double>.normal(name: "Growth", mean: 0.10, stdDev: 0.05)
	/// let projection = DriverProjection(driver: growth, periods: quarters)
	///
	/// let results = try projection.projectMonteCarlo(iterations: 10_000, seed: 42)
	/// let again = try projection.projectMonteCarlo(iterations: 10_000, seed: 42)
	/// // results.statistics == again.statistics, exactly
	/// ```
	public func projectMonteCarlo(iterations: Int, seed: UInt64) throws -> ProjectionResults<T> {
		guard iterations > 0 else {
			preconditionFailure("iterations must be positive")
		}

		guard driver.supportsSeeding else {
			throw SimulationError.seedingUnsupported(
				inputName: driver.name,
				details: "Driver does not support seeded sampling"
			)
		}

		// Store all samples: [period index][iteration]
		var allSamples: [[T]] = Array(repeating: [], count: periods.count)
		for i in 0..<periods.count {
			allSamples[i].reserveCapacity(iterations)
		}

		var generator = Xoshiro256StarStar(seed: seed)
		for _ in 0..<iterations {
			for (periodIndex, period) in periods.enumerated() {
				let sample = try driver.sample(for: period, using: &generator)
				allSamples[periodIndex].append(sample)
			}
		}

		return summarize(allSamples)
	}

	/// Reduces per-period samples to the statistics and percentiles a projection reports.
	///
	/// Shared by the seeded and unseeded Monte Carlo paths so the two cannot drift in how
	/// they summarize an identical set of draws.
	///
	/// - Parameter allSamples: Samples indexed by period index, then by iteration.
	/// - Returns: Projection results over ``periods``.
	private func summarize(_ allSamples: [[T]]) -> ProjectionResults<T> {
		var samples: [Period: [T]] = [:]
		var statistics: [Period: SimulationStatistics] = [:]
		var percentiles: [Period: Percentiles] = [:]

		for (periodIndex, period) in periods.enumerated() {
			let periodSamples = allSamples[periodIndex]
			samples[period] = periodSamples

			// `SimulationStatistics` and `Percentiles` are Double analytics. They exist when T
			// is a binary type, which converts to Double. For any other type they are left out,
			// and the series on `ProjectionResults`, computed in T, are the answer.
			let doubleSamples: [Double] = periodSamples.compactMap { sample in
				guard let binary = sample as? any BinaryFloatingPoint else { return nil }
				return Double(binary)
			}
			guard doubleSamples.count == periodSamples.count else { continue }
			let results = SimulationResults(values: doubleSamples)
			statistics[period] = results.statistics
			percentiles[period] = results.percentiles
		}

		return ProjectionResults(
			driver: driver,
			periods: periods,
			samples: samples,
			statistics: statistics,
			percentiles: percentiles
		)
	}
}

// MARK: - ProjectionResults

/// Results from a Monte Carlo driver projection.
///
/// Contains comprehensive statistics and percentiles for each period in the projection.
///
/// ## Accessing Results
///
/// ```swift
/// let values = [100.0, 110.0, 120.0, 130.0]
/// let projection = DriverProjection(driver: DeterministicDriver(name: "Sales", value: 100.0), periods: Period.documentationQuarters)
/// let results = projection.projectMonteCarlo(iterations: 10_000)
///
/// // Statistics for specific period
/// let q1 = Period.quarter(year: 2025, quarter: 1)
/// let stats = results.statistics[q1]!
/// print("Mean: \(stats.mean), StdDev: \(stats.stdDev)")
///
/// // Extract time series
/// let expectedSeries = results.expected()  // Mean values
/// let medianSeries = results.percentile(0.50)  // Median values
/// let p95Series = results.percentile(0.95)  // 95th percentile
/// ```
public struct ProjectionResults<T: Real & Sendable>: Sendable {
	/// The driver that was projected.
	private let driver: AnyDriver<T>

	/// The periods in the projection.
	public let periods: [Period]

	/// Every draw for each period, in `T`. The series below are computed from these.
	private let samples: [Period: [T]]

	/// Statistics for each period, in `Double`.
	///
	/// Filled only when `T` is a binary floating-point type. For any other type this is empty,
	/// and ``expected()`` and ``standardDeviation()``, computed in `T`, are the answer.
	public let statistics: [Period: SimulationStatistics]

	/// Percentiles for each period.
	///
	/// Each ``Percentiles`` retains the period's full sample, which is what
	/// lets ``percentile(_:)`` answer arbitrary probabilities exactly. See the
	/// memory note on ``DriverProjection/projectMonteCarlo(iterations:)``.
	public let percentiles: [Period: Percentiles]

	/// Creates projection results.
	///
	/// This initializer is internal - users receive `ProjectionResults` from
	/// `DriverProjection.projectMonteCarlo()`.
	internal init(
		driver: AnyDriver<T>,
		periods: [Period],
		samples: [Period: [T]],
		statistics: [Period: SimulationStatistics],
		percentiles: [Period: Percentiles]
	) {
		self.driver = driver
		self.periods = periods
		self.samples = samples
		self.statistics = statistics
		self.percentiles = percentiles
	}

	// MARK: - Time Series Extraction

	/// Returns the expected (mean) time series.
	///
	/// - Returns: A time series containing the mean value for each period.
	///
	/// ## Example
	/// ```swift
	/// let projection = DriverProjection(driver: DeterministicDriver(name: "Sales", value: 100.0), periods: Period.documentationQuarters)
	/// let results = projection.projectMonteCarlo(iterations: 10_000)
	/// let expectedRevenue = results.expected()
	/// ```
	public func expected() -> TimeSeries<T> {
		let values = periods.map { period in
			// Total by construction: `summarize(_:)` stores samples for every period, and
			// `iterations` is positive, so the fallback is unreachable.
			guard let draws = samples[period] else { return T.nan }
			return mean(draws)
		}

		let metadata = TimeSeriesMetadata(
			name: driver.name,
			description: "Expected (Mean) \(driver.name)"
		)

		return TimeSeries(periods: periods, values: values, metadata: metadata)
	}

	/// Returns a time series at the specified percentile.
	///
	/// Any `p` is answered exactly, from the full sample retained for each
	/// period, using ``quantile(sorted:p:)`` — linear interpolation between
	/// order statistics (type 7, the R and NumPy default). `p` outside
	/// `[0, 1]` clamps to the sample minimum or maximum.
	///
	/// - Note: Earlier versions snapped `p` to the nearest of the five stored
	///   summary percentiles, so `percentile(0.30)` returned p25 verbatim and
	///   `percentile(0.40)` returned the median. Values other than
	///   0.05/0.25/0.50/0.75/0.95 now differ from those releases.
	///
	/// - Parameter p: The percentile (0.0 to 1.0).
	/// - Returns: A time series containing the percentile value for each period.
	///
	/// ## Example
	/// ```swift
	/// let projection = DriverProjection(driver: DeterministicDriver(name: "Sales", value: 100.0), periods: Period.documentationQuarters)
	/// let results = projection.projectMonteCarlo(iterations: 1_000)
	/// let medianRevenue = results.percentile(0.50)  // Median
	/// let worstCase = results.percentile(0.05)  // 5th percentile (downside risk)
	/// let bestCase = results.percentile(0.95)  // 95th percentile (upside potential)
	/// let p30 = results.percentile(0.30)  // Exact, not rounded to p25
	/// ```
	public func percentile(_ p: Double) -> TimeSeries<T> {
		let values = periods.map { period -> T in
			// Total by construction: `summarize(_:)` stores samples for every period, and
			// `iterations` is positive, so the fallback is unreachable.
			guard let draws = samples[period], draws.allSatisfy(\.isFinite) else { return T.nan }
			return quantile(sorted: draws.sorted(), p: realValue(of: p))
		}

		let metadata = TimeSeriesMetadata(
			name: driver.name,
			description: "\(Self.percentLabel(p)) \(driver.name)"
		)

		return TimeSeries(periods: periods, values: values, metadata: metadata)
	}

	/// Returns the median (50th percentile) time series.
	///
	/// - Returns: A time series containing the median value for each period.
	///
	/// ## Example
	/// ```swift
	/// let projection = DriverProjection(driver: DeterministicDriver(name: "Sales", value: 100.0), periods: Period.documentationQuarters)
	/// let results = projection.projectMonteCarlo(iterations: 1_000)
	/// let medianRevenue = results.median()
	/// ```
	public func median() -> TimeSeries<T> {
		return percentile(0.50)
	}

	/// Returns the standard deviation time series.
	///
	/// Shows how uncertainty varies across periods.
	///
	/// - Returns: A time series of standard deviations for each period.
	///
	/// ## Example
	/// ```swift
	/// let projection = DriverProjection(driver: DeterministicDriver(name: "Sales", value: 100.0), periods: Period.documentationQuarters)
	/// let results = projection.projectMonteCarlo(iterations: 1_000)
	/// let values = [100.0, 110.0, 120.0, 130.0]
	/// let periods = Period.documentationQuarters
	/// let uncertainty = results.standardDeviation()
	/// // Higher values indicate more uncertain periods
	/// ```
	public func standardDeviation() -> TimeSeries<T> {
		let values = periods.map { period in
			// Total by construction: `summarize(_:)` stores samples for every period, and
			// `iterations` is positive, so the fallback is unreachable.
			guard let draws = samples[period] else { return T.nan }
			guard draws.count > 1 else { return T.zero }
			return stdDev(draws, .sample)
		}

		let metadata = TimeSeriesMetadata(
			name: "\(driver.name) StdDev",
			description: "Standard Deviation of \(driver.name)"
		)

		return TimeSeries(periods: periods, values: values, metadata: metadata)
	}

	/// A percentile label that cannot trap.
	///
	/// `Int(_:)` on a `Double` is a trapping conversion: it crashes on a non-finite value and
	/// on anything outside `Int`'s range. A series' *name* is the last place that should be
	/// able to bring a process down, and before this guard `percentile(.nan)` did exactly
	/// that — not in the statistics, in the metadata string built after them.
	///
	/// This is the same contract, and deliberately the same shape, as `percentLabel` in
	/// `BusinessMathDSL/ScenarioAnalysis.swift`, which fixed the identical defect in a
	/// scenario name. The two must keep agreeing.
	///
	/// - Parameter p: The percentile being labelled, as a fraction.
	/// - Returns: `"P"` followed by the percentile as a whole number, or by its plain
	///   description when that conversion is not safe.
	private static func percentLabel(_ p: Double) -> String {
		let percent = p * 100
		guard percent.isFinite, percent.magnitude < 1e15 else { return "P\(percent)" }
		return "P\(Int(percent))"
	}
}
