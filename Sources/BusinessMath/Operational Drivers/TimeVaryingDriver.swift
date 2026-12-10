//
//  TimeVaryingDriver.swift
//  BusinessMath
//
//  Created by Justin Purnell on 10/15/25.
//

import Foundation
import Numerics

/// A driver whose distribution or behavior varies by time period.
///
/// `TimeVaryingDriver` enables modeling of business variables that change over time,
/// such as seasonality, growth trends, or period-specific uncertainty.
///
/// ## Use Cases
///
/// **Seasonality:**
/// - Holiday sales spikes (Q4 revenue boost)
/// - Summer slowdowns
/// - Monthly patterns (payroll timing)
///
/// **Growth/Decline:**
/// - Inflation (costs increase over time)
/// - Market penetration (revenue growth)
/// - Depreciation (asset values decline)
///
/// **Period-Specific Uncertainty:**
/// - Q1 forecasts more uncertain than Q4 actuals
/// - Launch periods have higher variance
/// - Stable vs volatile periods
///
/// ## Creating Time-Varying Drivers
///
/// ### Seasonal Revenue (Discrete Periods)
///
/// ```swift
/// let period = Period.documentationQuarters[0]
/// let seasonalRevenue = TimeVaryingDriver<Double>(name: "Seasonal Revenue") { period in
///     let baseRevenue = 100_000.0
///
///     // Q4 gets 30% holiday boost
///     let seasonalMultiplier: Double
///     if period.type == .quarterly && period.quarter == 4 {
///         seasonalMultiplier = 1.3
///     } else {
///         seasonalMultiplier = 1.0
///     }
///
///     // Sample from scaled distribution
///     let mean = baseRevenue * seasonalMultiplier
///     return ProbabilisticDriver<Double>.normal(name: "Revenue", mean: mean, stdDev: 10_000.0)
///         .sample(for: period)
/// }
/// ```
///
/// ### Growth with Inflation (Continuous)
///
/// ```swift
/// let period = Period.documentationQuarters[0]
/// let inflationaryCosts = TimeVaryingDriver<Double>(name: "Costs with Inflation") { period in
///     let baseCost = 50_000.0
///     let inflationRate = 0.03  // 3% annual
///
///     // Calculate years since baseline
///     let yearsSince2025 = Double(period.year - 2025)
///     let inflationMultiplier = pow(1.0 + inflationRate, yearsSince2025)
///
///     let adjustedCost = baseCost * inflationMultiplier
///     return DeterministicDriver<Double>(name: "Cost", value: adjustedCost).sample(for: period)
/// }
/// ```
///
/// ### Declining Uncertainty Over Time
///
/// ```swift
/// let period = Period.documentationQuarters[0]
/// let periods = Period.documentationQuarters
/// let forecastRevenue = TimeVaryingDriver<Double>(name: "Forecast Revenue") { period in
///     let meanRevenue = 100_000.0
///
///     // Earlier periods more uncertain
///     let monthsOut = period.startDate.timeIntervalSince(Date()) / (30.0 * 24.0 * 60.0 * 60.0)
///     let baseStdDev = 5_000.0
///     let uncertaintyMultiplier = 1.0 + (monthsOut / 12.0)  // Grows with time
///     let stdDev = baseStdDev * uncertaintyMultiplier
///
///     return ProbabilisticDriver<Double>.normal(name: "Revenue", mean: meanRevenue, stdDev: stdDev)
///         .sample(for: period)
/// }
/// ```
///
/// ### Product Lifecycle
///
/// ```swift
/// let period = Period.documentationQuarters[0]
/// let launchDate = Calendar.current.date(from: DateComponents(year: 2025, month: 1, day: 1)) ?? Date()
///
/// let productRevenue = TimeVaryingDriver<Double>(name: "Product Lifecycle") { period in
///     let elapsed = Calendar.current.dateComponents([.month], from: launchDate, to: period.startDate)
///     let monthsSinceLaunch = max(0, elapsed.month ?? 0)
///
///     let (mean, stdDev): (Double, Double)
///     if monthsSinceLaunch < 6 {
///         // Launch phase: Low mean, high variance
///         mean = 50_000.0
///         stdDev = 20_000.0
///     } else if monthsSinceLaunch < 24 {
///         // Growth phase: Increasing mean, moderate variance
///         mean = 50_000.0 + Double(monthsSinceLaunch - 6) * 10_000.0
///         stdDev = 15_000.0
///     } else {
///         // Mature phase: Stable mean, low variance
///         mean = 200_000.0
///         stdDev = 10_000.0
///     }
///
///     return ProbabilisticDriver<Double>.normal(name: "Revenue", mean: mean, stdDev: stdDev)
///         .sample(for: period)
/// }
/// ```
///
/// ## Combining with Other Drivers
///
/// Time-varying drivers work seamlessly with all operations:
///
/// ```swift
/// let seasonalQuantity = TimeVaryingDriver<Double>(name: "Quantity") { period in
///     period.quarter == 4 ? 1_800.0 : 1_000.0
/// }
/// let fixedPrice = DeterministicDriver(name: "Price", value: 100.0)
/// let revenue = seasonalQuantity * fixedPrice  // Product still works
/// ```
///
/// ## Monte Carlo Projection
///
/// Time-varying drivers fully support Monte Carlo analysis:
///
/// ```swift
/// let quarters = Period.documentationQuarters
/// let periods = Period.year(2025).quarters()
/// let seasonalRevenue = TimeVaryingDriver<Double>(name: "Seasonal Revenue") { period in
///     period.quarter == 4 ? 180_000.0 : 100_000.0
/// }
///
/// let projection = DriverProjection(driver: seasonalRevenue, periods: periods)
/// let results = projection.projectMonteCarlo(iterations: 10_000)
///
/// // Each period has different statistics reflecting its distribution
/// for period in periods {
///     print("\(period.label): Mean = \(results.statistics[period]!.mean)")
/// }
/// ```
///
/// ## Important Notes
///
/// - The sampler closure is called once per period per iteration
/// - For deterministic time variation, return a fixed value
/// - For probabilistic time variation, sample from appropriate distribution
/// - The period parameter provides full date/time context for logic
public struct TimeVaryingDriver<T>: Driver, Sendable where T: Real, T: Sendable {
	// MARK: - Properties

	/// The name of this driver.
	public let name: String

	/// The period-specific sampling function.
	///
	/// This closure receives the period and returns a sampled value.
	/// It can implement any time-dependent logic needed.
	private let sampler: @Sendable (Period) -> T

	/// The period-specific sampling function that draws from a caller's generator, when the
	/// driver was built with one. `nil` for a driver built from a bare closure.
	private let seededSampler: (@Sendable (Period, inout Xoshiro256StarStar) throws -> T)?

	// MARK: - Initialization

	/// Creates a time-varying driver with period-specific sampling logic.
	///
	/// The sampler closure receives the period and should return an appropriate
	/// value for that specific time period. This enables modeling of seasonality,
	/// growth trends, and any other time-dependent behavior.
	///
	/// - Parameters:
	///   - name: The name of this driver for reporting and debugging.
	///   - sampler: A closure that generates values based on the period.
	///
	/// ## Example
	/// ```swift
	/// let period = Period.documentationQuarters[0]
	/// let seasonal = TimeVaryingDriver<Double>(name: "Seasonal Sales") { period in
	///     let base = 100_000.0
	///     let q4Boost = period.quarter == 4 ? 1.3 : 1.0
	///     let mean = base * q4Boost
	///     return ProbabilisticDriver<Double>.normal(name: "Sales", mean: mean, stdDev: 10_000.0)
	///         .sample(for: period)
	/// }
	/// ```
	///
	/// A driver built this way cannot honor a seed: the closure owns whatever randomness it
	/// uses, and there is nothing to thread a generator into. Use
	/// ``init(name:sampler:seededSampler:)`` to supply a seeded path as well.
	public init(name: String, sampler: @escaping @Sendable (Period) -> T) {
		self.name = name
		self.sampler = sampler
		self.seededSampler = nil
	}

	/// Creates a time-varying driver that can sample from a caller-supplied generator.
	///
	/// Supply the same probability law twice: once drawing from wherever the closure draws
	/// today (`sampler`), once drawing only from the generator it is handed
	/// (`seededSampler`). The driver then conforms to ``SeedableDriver`` and reports
	/// ``supportsSeeding`` as `true`, so a model built on it can be projected with a seed.
	///
	/// - Parameters:
	///   - name: The name of this driver for reporting and debugging.
	///   - sampler: The unseeded sampler, as in ``init(name:sampler:)``.
	///   - seededSampler: The same law, drawing every random number from the generator.
	///     It must consume nothing from any other source, or a seed will not reproduce.
	///
	/// ## Example
	/// ```swift
	/// let sales = TimeVaryingDriver<Double>(
	///     name: "Sales",
	///     sampler: { period in
	///         ProbabilisticDriver<Double>.normal(name: "Sales", mean: 100.0, stdDev: 10.0)
	///             .sample(for: period)
	///     },
	///     seededSampler: { period, generator in
	///         try ProbabilisticDriver<Double>.normal(name: "Sales", mean: 100.0, stdDev: 10.0)
	///             .sample(for: period, using: &generator)
	///     }
	/// )
	/// var generator = Xoshiro256StarStar(seed: 7)
	/// let value = try sales.sample(for: Period.year(2025).quarters()[0], using: &generator)
	/// ```
	public init(
		name: String,
		sampler: @escaping @Sendable (Period) -> T,
		seededSampler: @escaping @Sendable (Period, inout Xoshiro256StarStar) throws -> T
	) {
		self.name = name
		self.sampler = sampler
		self.seededSampler = seededSampler
	}

	// MARK: - Driver Protocol

	/// Generates a value for the specified period using the period-specific logic.
	///
	/// - Parameter period: The time period for which to generate a value.
	/// - Returns: A value appropriate for the specified period.
	public func sample(for period: Period) -> T {
		return sampler(period)
	}
}

// MARK: - Seeded Sampling

extension TimeVaryingDriver: SeedableDriver {
	/// Whether this driver was built with a seeded sampler.
	///
	/// `false` for a driver built from a bare closure (``init(name:sampler:)``), `true` for
	/// one built with ``init(name:sampler:seededSampler:)`` and for the ``withGrowth(name:baseValue:annualGrowthRate:baseYear:stdDevPercentage:)``
	/// and ``withSeasonality(name:baseValue:q1Multiplier:q2Multiplier:q3Multiplier:q4Multiplier:stdDevPercentage:)`` factories.
	public var supportsSeeding: Bool { seededSampler != nil }

	/// Generates a value for the period, drawing all randomness from `generator`.
	///
	/// - Parameters:
	///   - period: The time period for which to generate a value.
	///   - generator: The random source.
	/// - Returns: A value following the same law as ``sample(for:)``.
	/// - Throws: `SimulationError.seedingUnsupported` when the driver was built from a
	///   bare closure and so has no seeded path.
	public func sample(for period: Period, using generator: inout Xoshiro256StarStar) throws -> T {
		guard let seededSampler else {
			throw SimulationError.seedingUnsupported(
				inputName: name,
				details: "Driver was built from a closure with no seeded sampler"
			)
		}
		return try seededSampler(period, &generator)
	}
}

// MARK: - Convenience Factory Methods

extension TimeVaryingDriver {
	/// Creates a time-varying driver with linear growth.
	///
	/// - Parameters:
	///   - name: The name of this driver.
	///   - baseValue: The starting value.
	///   - annualGrowthRate: The annual growth rate (e.g., 0.03 for 3%).
	///   - baseYear: The reference year for the base value.
	///   - stdDevPercentage: Optional standard deviation as percentage of mean (for uncertainty).
	///
	/// ## Example
	/// ```swift
	/// // Costs grow 3% per year with 5% uncertainty
	/// let growingCosts = TimeVaryingDriver.withGrowth(
	///     name: "Operating Costs",
	///     baseValue: 50_000.0,
	///     annualGrowthRate: 0.03,
	///     baseYear: 2025,
	///     stdDevPercentage: 0.05
	/// )
	/// ```
	public static func withGrowth(
		name: String,
		baseValue: T,
		annualGrowthRate: T,
		baseYear: Int,
		stdDevPercentage: T? = nil
	) -> TimeVaryingDriver<T> {
		// The mean for a period, then the (optional) normal driver around it. The unseeded and
		// seeded samplers share this one definition so the two cannot drift apart.
		let lawFor: @Sendable (Period) -> (mean: T, driver: ProbabilisticDriver<T>?) = { period in
			let yearsSinceBase = T(period.year - baseYear)
			let annualFactor: T = 1 + annualGrowthRate
			let growthMultiplier: T = T.pow(annualFactor, yearsSinceBase)
			let adjustedValue: T = baseValue * growthMultiplier

			guard let stdDevPct = stdDevPercentage else { return (adjustedValue, nil) }
			let stdDev: T = adjustedValue * stdDevPct
			return (adjustedValue, ProbabilisticDriver.normal(name: name, mean: adjustedValue, stdDev: stdDev))
		}
		return TimeVaryingDriver(
			name: name,
			sampler: { period in
				let law = lawFor(period)
				return law.driver?.sample(for: period) ?? law.mean
			},
			seededSampler: { period, generator in
				let law = lawFor(period)
				guard let driver = law.driver else { return law.mean }
				return try driver.sample(for: period, using: &generator)
			}
		)
	}

	/// Creates a time-varying driver with quarterly seasonality.
	///
	/// - Parameters:
	///   - name: The name of this driver.
	///   - baseValue: The baseline value for non-seasonal periods.
	///   - q1Multiplier: Multiplier for Q1 (default: 1.0).
	///   - q2Multiplier: Multiplier for Q2 (default: 1.0).
	///   - q3Multiplier: Multiplier for Q3 (default: 1.0).
	///   - q4Multiplier: Multiplier for Q4 (default: 1.0).
	///   - stdDevPercentage: Optional standard deviation as percentage of seasonally-adjusted mean.
	///
	/// ## Example
	/// ```swift
	/// // Retail revenue: Q4 gets 30% boost, Q1 has 10% decline
	/// let retailRevenue = TimeVaryingDriver.withSeasonality(
	///     name: "Retail Revenue",
	///     baseValue: 100_000.0,
	///     q1Multiplier: 0.9,
	///     q2Multiplier: 1.0,
	///     q3Multiplier: 1.0,
	///     q4Multiplier: 1.3,
	///     stdDevPercentage: 0.10
	/// )
	/// ```
	public static func withSeasonality(
		name: String,
		baseValue: T,
		q1Multiplier: T = 1,
		q2Multiplier: T = 1,
		q3Multiplier: T = 1,
		q4Multiplier: T = 1,
		stdDevPercentage: T? = nil
	) -> TimeVaryingDriver<T> {
		// As in `withGrowth`: one definition of the law, two ways of drawing from it.
		let lawFor: @Sendable (Period) -> (mean: T, driver: ProbabilisticDriver<T>?) = { period in
			// Determine seasonal multiplier
			let multiplier: T
			if period.type == .quarterly {
				switch period.quarter {
				case 1: multiplier = q1Multiplier
				case 2: multiplier = q2Multiplier
				case 3: multiplier = q3Multiplier
				case 4: multiplier = q4Multiplier
				default: multiplier = 1
				}
			} else {
				// For non-quarterly periods, use average
				let firstHalf: T = q1Multiplier + q2Multiplier
				let firstThree: T = firstHalf + q3Multiplier
				let total: T = firstThree + q4Multiplier
				multiplier = total / 4
			}

			let adjustedValue: T = baseValue * multiplier

			guard let stdDevPct = stdDevPercentage else { return (adjustedValue, nil) }
			let stdDev: T = adjustedValue * stdDevPct
			return (adjustedValue, ProbabilisticDriver.normal(name: name, mean: adjustedValue, stdDev: stdDev))
		}
		return TimeVaryingDriver(
			name: name,
			sampler: { period in
				let law = lawFor(period)
				return law.driver?.sample(for: period) ?? law.mean
			},
			seededSampler: { period, generator in
				let law = lawFor(period)
				guard let driver = law.driver else { return law.mean }
				return try driver.sample(for: period, using: &generator)
			}
		)
	}
}
