//
//  TimeVaryingDriverTests.swift
//  BusinessMath
//
//  Created by Justin Purnell on 10/15/25.
//

import Foundation
import TestSupport  // Cross-platform math functions
import Testing
@testable import BusinessMath

@Suite("Time-Varying Driver Tests")
struct TimeVaryingDriverTests {

	// MARK: - Basic Time-Varying Behavior

	@Test("TimeVaryingDriver produces different values for different periods")
	func differentPeriodsProduceDifferentValues() {
		let driver = TimeVaryingDriver<Double>(name: "Seasonal") { period in
			// Q4 gets boost
			let multiplier = period.quarter == 4 ? 1.5 : 1.0
			return 100.0 * multiplier
		}

		let q1 = Period.quarter(year: 2025, quarter: 1)
		let q4 = Period.quarter(year: 2025, quarter: 4)

		#expect(abs(driver.sample(for: q1) - 100.0) < 1e-6)
		#expect(abs(driver.sample(for: q4) - 150.0) < 1e-6)
	}

	@Test("TimeVaryingDriver with deterministic time variation")
	func deterministicTimeVariation() {
		// Linear growth: 1000 in 2025, 1030 in 2026, etc.
		let driver = TimeVaryingDriver<Double>(name: "Growing") { period in
			let yearsSince2025 = Double(period.year - 2025)
			return 1000.0 * pow(1.03, yearsSince2025)
		}

		let y2025 = Period.year(2025)
		let y2026 = Period.year(2026)
		let y2027 = Period.year(2027)

		#expect(abs(driver.sample(for: y2025) - 1000.0) < 0.1)
		#expect(abs(driver.sample(for: y2026) - 1030.0) < 0.1)
		#expect(abs(driver.sample(for: y2027) - 1060.9) < 0.1)
	}

	@Test("TimeVaryingDriver with probabilistic time variation")
	func probabilisticTimeVariation() throws {
		var generator = Xoshiro256StarStar(seed: 2026120960)
		let law = { @Sendable (period: Period) -> ProbabilisticDriver<Double> in
			let baseMean = 100.0
			let seasonalMultiplier = period.quarter == 4 ? 1.3 : 1.0
			let mean = baseMean * seasonalMultiplier

			return ProbabilisticDriver<Double>.normal(name: "Value", mean: mean, stdDev: 10.0)
		}
		let driver = TimeVaryingDriver<Double>(
			name: "Seasonal with Uncertainty",
			sampler: { period in law(period).sample(for: period) },
			seededSampler: { period, generator in try law(period).sample(for: period, using: &generator) }
		)

		let q1 = Period.quarter(year: 2025, quarter: 1)
		let q4 = Period.quarter(year: 2025, quarter: 4)

		// Sample multiple times to verify randomness
		var q1Samples: [Double] = []
		var q4Samples: [Double] = []

		for _ in 0..<100 {
			q1Samples.append(try driver.sample(for: q1, using: &generator))
			q4Samples.append(try driver.sample(for: q4, using: &generator))
		}

		let q1Mean = mean(q1Samples)
		let q4Mean = mean(q4Samples)

		// Q1 ~ N(100, 10) and Q4 ~ N(130, 10), 100 draws each: standard error 1.
		#expect(meanIsNear(q1Mean, 100.0, perDrawSD: 10.0, draws: q1Samples.count), "Q1 mean")
		#expect(meanIsNear(q4Mean, 130.0, perDrawSD: 10.0, draws: q4Samples.count), "Q4 mean")

		// Q4 should be higher than Q1
		#expect(q4Mean > q1Mean)
	}

	// MARK: - Factory Methods

	@Test("withGrowth creates driver with linear growth")
	func withGrowthLinear() {
		let driver = TimeVaryingDriver.withGrowth(
			name: "Growing Costs",
			baseValue: 1000.0,
			annualGrowthRate: 0.05,  // 5% per year
			baseYear: 2025
		)

		let y2025 = Period.year(2025)
		let y2026 = Period.year(2026)
		let y2027 = Period.year(2027)

		#expect(abs(driver.sample(for: y2025) - 1000.0) < 0.1)
		#expect(abs(driver.sample(for: y2026) - 1050.0) < 0.1)
		#expect(abs(driver.sample(for: y2027) - 1102.5) < 0.1)
	}

	@Test("withGrowth with uncertainty adds probabilistic variation")
	func withGrowthWithUncertainty() throws {
		var generator = Xoshiro256StarStar(seed: 2026120961)
		let driver = TimeVaryingDriver.withGrowth(
			name: "Growing Costs",
			baseValue: 1000.0,
			annualGrowthRate: 0.05,
			baseYear: 2025,
			stdDevPercentage: 0.10  // 10% uncertainty
		)

		let y2026 = Period.year(2026)

		var samples: [Double] = []
		for _ in 0..<1000 {
			samples.append(try driver.sample(for: y2026, using: &generator))
		}

		let sampleMean = mean(samples)
		let sampleSD = stdDev(samples, .population)

		// N(1050, 105), 1000 draws: standard error of the mean 3.32, of the sd 105/sqrt(2000) = 2.35.
		#expect(meanIsNear(sampleMean, 1050.0, perDrawSD: 105.0, draws: samples.count), "mean")
		let sdPerDraw: Double = 105.0 / 2.0.squareRoot()
		#expect(meanIsNear(sampleSD, 105.0, perDrawSD: sdPerDraw, draws: samples.count), "sd")
	}

	@Test("withSeasonality creates quarterly patterns")
	func withSeasonality() {
		let driver = TimeVaryingDriver.withSeasonality(
			name: "Seasonal Revenue",
			baseValue: 100.0,
			q1Multiplier: 0.8,
			q2Multiplier: 1.0,
			q3Multiplier: 1.0,
			q4Multiplier: 1.4
		)

		let q1 = Period.quarter(year: 2025, quarter: 1)
		let q2 = Period.quarter(year: 2025, quarter: 2)
		let q3 = Period.quarter(year: 2025, quarter: 3)
		let q4 = Period.quarter(year: 2025, quarter: 4)

		#expect(abs(driver.sample(for: q1) - 80.0) < 0.1)
		#expect(abs(driver.sample(for: q2) - 100.0) < 0.1)
		#expect(abs(driver.sample(for: q3) - 100.0) < 0.1)
		#expect(abs(driver.sample(for: q4) - 140.0) < 0.1)
	}

	@Test("withSeasonality with uncertainty")
	func withSeasonalityWithUncertainty() throws {
		var generator = Xoshiro256StarStar(seed: 2026120962)
		let driver = TimeVaryingDriver.withSeasonality(
			name: "Seasonal Revenue",
			baseValue: 100.0,
			q1Multiplier: 0.8,
			q2Multiplier: 1.0,
			q3Multiplier: 1.0,
			q4Multiplier: 1.4,
			stdDevPercentage: 0.10
		)

		let q4 = Period.quarter(year: 2025, quarter: 4)

		var samples: [Double] = []
		for _ in 0..<1000 {
			samples.append(try driver.sample(for: q4, using: &generator))
		}

		// N(140, 14) (100 * 1.4, 10% uncertainty), 1000 draws: standard error 0.443.
		#expect(meanIsNear(mean(samples), 140.0, perDrawSD: 14.0, draws: samples.count), "Q4 mean")
	}

	// MARK: - Integration with Other Drivers

	@Test("TimeVaryingDriver can be combined with operators")
	func combineWithOperators() {
		let seasonalQuantity = TimeVaryingDriver<Double>(name: "Seasonal Quantity") { period in
			let base = 1000.0
			let multiplier = period.quarter == 4 ? 1.3 : 1.0
			return base * multiplier
		}

		let fixedPrice = DeterministicDriver(name: "Price", value: 100.0)

		let revenue = seasonalQuantity * fixedPrice

		let q1 = Period.quarter(year: 2025, quarter: 1)
		let q4 = Period.quarter(year: 2025, quarter: 4)

		// Q1: 1000 * 100 = 100,000
		#expect(abs(revenue.sample(for: q1) - 100_000.0) < 0.1)

		// Q4: 1300 * 100 = 130,000
		#expect(abs(revenue.sample(for: q4) - 130_000.0) < 0.1)
	}

	// MARK: - Projection Tests

	@Test("TimeVaryingDriver projection shows different values per period")
	func projectionShowsVariation() throws {
		let driver = TimeVaryingDriver<Double>(name: "Seasonal") { period in
			let multiplier = period.quarter == 4 ? 1.5 : 1.0
			return 100.0 * multiplier
		}

		let periods = Period.year(2025).quarters()
		let projection = DriverProjection(driver: driver, periods: periods)

		let timeSeries = projection.project()

		#expect(abs(try #require(timeSeries[periods[0]]) - 100.0) < 1e-6)  // Q1
		#expect(abs(try #require(timeSeries[periods[1]]) - 100.0) < 1e-6)  // Q2
		#expect(abs(try #require(timeSeries[periods[2]]) - 100.0) < 1e-6)  // Q3
		#expect(abs(try #require(timeSeries[periods[3]]) - 150.0) < 1e-6)  // Q4
	}

	@Test("TimeVaryingDriver Monte Carlo shows period-specific statistics")
	func monteCarloShowsPeriodSpecificStats() throws {
		// Q1 has low uncertainty, Q4 has high uncertainty
		let law = { @Sendable (period: Period) -> ProbabilisticDriver<Double> in
			let mean = 100.0
			let stdDev = period.quarter == 4 ? 30.0 : 10.0

			return ProbabilisticDriver<Double>.normal(name: "Value", mean: mean, stdDev: stdDev)
		}
		let driver = TimeVaryingDriver<Double>(
			name: "Varying Uncertainty",
			sampler: { period in law(period).sample(for: period) },
			seededSampler: { period, generator in try law(period).sample(for: period, using: &generator) }
		)

		let periods = Period.year(2025).quarters()
		let projection = DriverProjection(driver: driver, periods: periods)

		let iterations = 5000
		let results = try projection.projectMonteCarlo(iterations: iterations, seed: 2026120963)

		let q1Stats = try #require(results.statistics[periods[0]])
		let q4Stats = try #require(results.statistics[periods[3]])

		// Both should have similar means: N(100, 10) and N(100, 30), 5000 draws each, so the
		// standard errors of the mean are 0.141 and 0.424 and of the sd 10/sqrt(10000) = 0.1
		// and 0.3.
		#expect(meanIsNear(q1Stats.mean, 100.0, perDrawSD: 10.0, draws: iterations), "Q1 mean")
		#expect(meanIsNear(q4Stats.mean, 100.0, perDrawSD: 30.0, draws: iterations), "Q4 mean")

		// Q4 should have much higher std dev
		let q1SDPerDraw: Double = 10.0 / 2.0.squareRoot()
		let q4SDPerDraw: Double = 30.0 / 2.0.squareRoot()
		#expect(meanIsNear(q1Stats.stdDev, 10.0, perDrawSD: q1SDPerDraw, draws: iterations), "Q1 sd")
		#expect(meanIsNear(q4Stats.stdDev, 30.0, perDrawSD: q4SDPerDraw, draws: iterations), "Q4 sd")

		// Q4 std dev should be roughly 3x Q1
		#expect(q4Stats.stdDev > q1Stats.stdDev * 2.0)
	}

	// MARK: - Real-World Scenarios

	@Test("Product lifecycle model")
	func productLifecycleModel() {
		// Product lifecycle based on calendar year/quarter
		let driver = TimeVaryingDriver<Double>(name: "Product Revenue") { period in
			// Calculate quarters since Q1 2025 (launch date)
			let quartersSinceLaunch = (period.year - 2025) * 4 + period.quarter

			let mean: Double
			if quartersSinceLaunch <= 2 {
				// Launch phase: low revenue (Q1-Q2 2025)
				mean = 50_000.0
			} else if quartersSinceLaunch <= 6 {
				// Growth phase (Q3 2025 - Q2 2026)
				mean = 50_000.0 + Double(quartersSinceLaunch - 2) * 25_000.0
			} else {
				// Mature phase (Q3 2026+)
				mean = 150_000.0
			}

			return mean
		}

		let q1_2025 = Period.quarter(year: 2025, quarter: 1)  // Quarter 1 since launch
		let q3_2025 = Period.quarter(year: 2025, quarter: 3)  // Quarter 3 since launch
		let q3_2026 = Period.quarter(year: 2026, quarter: 3)  // Quarter 7 since launch

		#expect(abs(driver.sample(for: q1_2025) - 50_000.0) < 1e-6)  // Launch: 50k
		#expect(abs(driver.sample(for: q3_2025) - 75_000.0) < 1e-6)  // Growth: 50k + (3-2)*25k = 75k
		#expect(abs(driver.sample(for: q3_2026) - 150_000.0) < 1e-6)  // Mature: 150k
	}

	@Test("Inflation-adjusted costs")
	func inflationAdjustedCosts() {
		let driver = TimeVaryingDriver.withGrowth(
			name: "Operating Costs",
			baseValue: 50_000.0,
			annualGrowthRate: 0.03,  // 3% inflation
			baseYear: 2025
		)

		let y2025 = Period.year(2025)
		let y2030 = Period.year(2030)

		let cost2025 = driver.sample(for: y2025)
		let cost2030 = driver.sample(for: y2030)

		// After 5 years at 3%: 50,000 * 1.03^5 ≈ 57,964
		#expect(abs(cost2025 - 50_000.0) < 0.1)
		#expect(abs(cost2030 - 57_964.0) < 10.0)

		// Cost should increase
		#expect(cost2030 > cost2025)
	}
}

@Suite("Time-Varying Driver Additional Tests")
struct TimeVaryingDriverAdditionalTests {

	@Test("Seasonality repeats year-over-year")
	func seasonalityRepeats() {
		let drv = TimeVaryingDriver.withSeasonality(
			name: "Seasonal",
			baseValue: 100.0,
			q1Multiplier: 0.9,
			q2Multiplier: 1.0,
			q3Multiplier: 1.1,
			q4Multiplier: 1.2
		)

		let q1_2025 = Period.quarter(year: 2025, quarter: 1)
		let q1_2026 = Period.quarter(year: 2026, quarter: 1)
		#expect(abs(drv.sample(for: q1_2025) - drv.sample(for: q1_2026)) < 1e-9)
	}
}
