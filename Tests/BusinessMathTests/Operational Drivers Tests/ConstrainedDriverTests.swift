//
//  ConstrainedDriverTests.swift
//  BusinessMath
//
//  Created by Justin Purnell on 10/15/25.
//

import Foundation
import Testing
@testable import BusinessMath

@Suite("Constrained Driver Tests")
struct ConstrainedDriverTests {

	// MARK: - Clamping Tests

	@Test("Clamped driver enforces minimum")
	func clampedEnforcesMinimum() throws {
		var generator = Xoshiro256StarStar(seed: 2026120930)
		// Base driver that can go negative
		let base = ProbabilisticDriver<Double>.normal(name: "Value", mean: 10.0, stdDev: 20.0)
		let clamped = base.clamped(min: 0.0)

		let period = Period.month(year: 2025, month: 1)

		// Sample many times - should never be negative
		for _ in 0..<1000 {
			let value = try clamped.sample(for: period, using: &generator)
			#expect(value >= 0.0, "Value should never be negative")
		}
	}

	@Test("Clamped driver enforces maximum")
	func clampedEnforcesMaximum() throws {
		var generator = Xoshiro256StarStar(seed: 2026120931)
		let base = ProbabilisticDriver<Double>.normal(name: "Value", mean: 100.0, stdDev: 50.0)
		let clamped = base.clamped(max: 150.0)

		let period = Period.month(year: 2025, month: 1)

		for _ in 0..<1000 {
			let value = try clamped.sample(for: period, using: &generator)
			#expect(value <= 150.0, "Value should never exceed maximum")
		}
	}

	@Test("Clamped driver enforces both min and max")
	func clampedEnforcesBothBounds() throws {
		var generator = Xoshiro256StarStar(seed: 2026120932)
		let base = ProbabilisticDriver<Double>.normal(name: "Utilization", mean: 0.5, stdDev: 0.3)
		let clamped = base.clamped(min: 0.0, max: 1.0)

		let period = Period.month(year: 2025, month: 1)

		for _ in 0..<1000 {
			let value = try clamped.sample(for: period, using: &generator)
			#expect(value >= 0.0 && value <= 1.0, "Value should be in [0, 1]")
		}
	}

	@Test("Clamped values affect Monte Carlo statistics")
	func clampedAffectsStatistics() throws {
		// Normal(0, 10) clamped to [0, ∞) will have positive bias
		let base = ProbabilisticDriver<Double>.normal(name: "Value", mean: 0.0, stdDev: 10.0)
		let clamped = base.positive()

		let periods = [Period.month(year: 2025, month: 1)]
		let projection = DriverProjection(driver: clamped, periods: periods)
		let results = try projection.projectMonteCarlo(iterations: 10_000, seed: 2026120933)

		let stats = try #require(results.statistics[periods[0]])

		// Mean of max(0, X) for X ~ N(0, 10) is sigma / sqrt(2 pi) = 3.9894, and its per-draw
		// sd is sigma * sqrt(1/2 - 1/(2 pi)) = 5.838; the old `> 1.0` floor was 50 standard
		// errors from the truth and would have passed a driver clamped at any positive value.
		#expect(meanIsNear(stats.mean, 3.9894, perDrawSD: 5.838, draws: 10_000), "clamped mean")

		// Minimum should be exactly 0
		#expect(stats.min >= 0.0, "Minimum should be non-negative")

		// No negative values
		#expect(try #require(results.percentiles[periods[0]]).p5 >= 0.0)
	}

	// MARK: - Positive Tests

	@Test("Positive driver ensures non-negative values")
	func positiveEnforcesNonNegative() throws {
		var generator = Xoshiro256StarStar(seed: 2026120934)
		let base = ProbabilisticDriver<Double>.normal(name: "Price", mean: 100.0, stdDev: 150.0)
		let positive = base.positive()

		let period = Period.month(year: 2025, month: 1)

		for _ in 0..<1000 {
			let value = try positive.sample(for: period, using: &generator)
			#expect(value >= 0.0, "Positive driver should never be negative")
		}
	}

	// MARK: - Rounding Tests

	@Test("Rounded driver produces integers")
	func roundedProducesIntegers() throws {
		var generator = Xoshiro256StarStar(seed: 2026120935)
		let base = ProbabilisticDriver<Double>.normal(name: "Headcount", mean: 50.0, stdDev: 5.0)
		let rounded = base.rounded()

		let period = Period.month(year: 2025, month: 1)

		for _ in 0..<100 {
			let value = try rounded.sample(for: period, using: &generator)
			#expect(value == value.rounded(), "Value should be an integer")
		}
	}

	@Test("Floored driver rounds down")
	func flooredRoundsDown() {
		// Always returns values that round down
		let base = DeterministicDriver(name: "Value", value: 47.8)
		let floored = base.floored()

		let period = Period.month(year: 2025, month: 1)
		let value = floored.sample(for: period)

		#expect(abs(value - 47.0) < 1e-6)
	}

	@Test("Ceiling driver rounds up")
	func ceilingRoundsUp() {
		let base = DeterministicDriver(name: "Value", value: 47.2)
		let ceiling = base.ceiling()

		let period = Period.month(year: 2025, month: 1)
		let value = ceiling.sample(for: period)

		#expect(abs(value - 48.0) < 1e-6)
	}

	// MARK: - Transformed Tests

	@Test("Transformed driver applies custom function")
	func transformedAppliesCustomFunction() {
		let base = DeterministicDriver(name: "Value", value: 100.0)

		// Double the value
		let transformed = base.transformed { $0 * 2.0 }

		let period = Period.month(year: 2025, month: 1)
		let value = transformed.sample(for: period)

		#expect(abs(value - 200.0) < 1e-6)
	}

	@Test("Transformed driver with complex logic")
	func transformedWithComplexLogic() throws {
		var generator = Xoshiro256StarStar(seed: 2026120936)
		let base = ProbabilisticDriver<Double>.uniform(name: "Value", min: 0.0, max: 100.0)

		// Snap to grid of 5
		let snapped = base.transformed { value in
			(value / 5.0).rounded() * 5.0
		}

		let period = Period.month(year: 2025, month: 1)

		for _ in 0..<100 {
			let value = try snapped.sample(for: period, using: &generator)
			// Should be multiple of 5
			let remainder = value.truncatingRemainder(dividingBy: 5.0)
			#expect(abs(remainder) < 0.01, "Value should be multiple of 5")
		}
	}

	// MARK: - Chaining Constraints

	@Test("Multiple constraints can be chained")
	func multipleConstraintsChained() throws {
		var generator = Xoshiro256StarStar(seed: 2026120937)
		// Start with wide distribution
		let base = ProbabilisticDriver<Double>.normal(name: "Value", mean: 50.0, stdDev: 30.0)

		// Apply: clamp to [0, 100], then round
		let constrained = base
			.clamped(min: 0.0, max: 100.0)
			.rounded()

		let period = Period.month(year: 2025, month: 1)

		for _ in 0..<1000 {
			let value = try constrained.sample(for: period, using: &generator)

			// Should be in [0, 100]
			#expect(value >= 0.0 && value <= 100.0)

			// Should be integer
			#expect(value == value.rounded())
		}
	}

	// MARK: - Real-World Scenarios

	@Test("Revenue model with positive constraint")
	func revenueModelWithPositiveConstraint() throws {
		var generator = Xoshiro256StarStar(seed: 2026120938)
		// Revenue = Quantity × Price
		// Both must be positive
		let quantity = ProbabilisticDriver<Double>.normal(name: "Quantity", mean: 1000.0, stdDev: 200.0)
			.positive()
			.rounded()

		let price = ProbabilisticDriver<Double>.triangular(name: "Price", low: 80.0, high: 120.0, base: 100.0)
			.positive()

		let revenue = quantity * price

		let period = Period.month(year: 2025, month: 1)

		for _ in 0..<100 {
			let value = try revenue.sample(for: period, using: &generator)
			#expect(value >= 0.0, "Revenue should be positive")
		}
	}

	@Test("Utilization rate bounded to [0, 1]")
	func utilizationRateBounded() throws {
		let utilization = ProbabilisticDriver<Double>.normal(name: "Utilization", mean: 0.75, stdDev: 0.2)
			.clamped(min: 0.0, max: 1.0)

		let periods = [Period.month(year: 2025, month: 1)]
		let projection = DriverProjection(driver: utilization, periods: periods)
		let results = try projection.projectMonteCarlo(iterations: 5000, seed: 2026120939)

		let stats = try #require(results.statistics[periods[0]])

		// All values should be in [0, 1]
		#expect(stats.min >= 0.0)
		#expect(stats.max <= 1.0)
		#expect(try #require(results.percentiles[periods[0]]).p5 >= 0.0)
		#expect(try #require(results.percentiles[periods[0]]).p95 <= 1.0)
	}

	@Test("Headcount must be positive integer")
	func headcountMustBePositiveInteger() throws {
		var generator = Xoshiro256StarStar(seed: 2026120940)
		let headcount = ProbabilisticDriver<Double>.normal(name: "Headcount", mean: 50.0, stdDev: 5.0)
			.positive()
			.rounded()

		let period = Period.month(year: 2025, month: 1)

		for _ in 0..<100 {
			let value = try headcount.sample(for: period, using: &generator)

			// Must be positive
			#expect(value >= 0.0)

			// Must be integer
			#expect(value == value.rounded())
		}
	}

	@Test("Growth rate constrained to realistic bounds")
	func growthRateConstrained() throws {
		var generator = Xoshiro256StarStar(seed: 2026120941)
		// Growth rate should be between -50% and +200%
		let growthRate = ProbabilisticDriver<Double>.normal(name: "Growth", mean: 0.10, stdDev: 0.30)
			.clamped(min: -0.50, max: 2.0)

		let period = Period.month(year: 2025, month: 1)

		for _ in 0..<1000 {
			let value = try growthRate.sample(for: period, using: &generator)
			#expect(value >= -0.50 && value <= 2.0)
		}
	}

	// MARK: - Integration with Other Drivers

	@Test("Constrained drivers work with ProductDriver")
	func constrainedWithProductDriver() throws {
		var generator = Xoshiro256StarStar(seed: 2026120942)
		let quantity = ProbabilisticDriver<Double>.normal(name: "Quantity", mean: 1000.0, stdDev: 100.0)
			.positive()
			.rounded()

		let price = DeterministicDriver(name: "Price", value: 50.0)

		let revenue = quantity * price

		let period = Period.month(year: 2025, month: 1)
		let value = try revenue.sample(for: period, using: &generator)

		// Revenue should be positive multiple of 50
		#expect(value >= 0.0)
		let remainder = value.truncatingRemainder(dividingBy: 50.0)
		#expect(abs(remainder) < 0.01, "Revenue should be multiple of 50")
	}

	@Test("Constrained drivers work with time-varying drivers")
	func constrainedWithTimeVarying() throws {
		var generator = Xoshiro256StarStar(seed: 2026120943)
		let law = { @Sendable (period: Period) -> ProbabilisticDriver<Double> in
			let mean = period.quarter == 4 ? 150.0 : 100.0
			return ProbabilisticDriver<Double>.normal(name: "Value", mean: mean, stdDev: 50.0)
		}
		let base = TimeVaryingDriver<Double>(
			name: "Seasonal",
			sampler: { period in law(period).sample(for: period) },
			seededSampler: { period, generator in try law(period).sample(for: period, using: &generator) }
		)

		let constrained = base.positive().rounded()

		let q1 = Period.quarter(year: 2025, quarter: 1)
		let q4 = Period.quarter(year: 2025, quarter: 4)

		// Sample many times
		var q1Samples: [Double] = []
		var q4Samples: [Double] = []

		for _ in 0..<100 {
			q1Samples.append(try constrained.sample(for: q1, using: &generator))
			q4Samples.append(try constrained.sample(for: q4, using: &generator))
		}

		// All should be positive integers
		for value in q1Samples + q4Samples {
			#expect(value >= 0.0)
			#expect(value == value.rounded())
		}

		// Q4 mean should be higher
		// Expected means of max(0, N(mu, 50)): mu Phi(mu/50) + 50 phi(mu/50) = 100.42 for
		// mu = 100 and 150.02 for mu = 150 (rounding is unbiased). Per-draw sd is 49.6 and
		// 50.0; 50 is used for both.
		let q1Mean = mean(q1Samples)
		let q4Mean = mean(q4Samples)
		#expect(meanIsNear(q1Mean, 100.42, perDrawSD: 50.0, draws: q1Samples.count), "Q1 mean")
		#expect(meanIsNear(q4Mean, 150.02, perDrawSD: 50.0, draws: q4Samples.count), "Q4 mean")
		#expect(q4Mean > q1Mean)
	}

	// MARK: - Monte Carlo Integration

	@Test("Constrained drivers in full Monte Carlo projection")
	func fullMonteCarloWithConstraints() throws {
		// Model: Profit = (Quantity × Price) - (Fixed + Variable × Quantity)
		// All constrained appropriately

		let quantity = ProbabilisticDriver<Double>.normal(name: "Units", mean: 1000.0, stdDev: 100.0)
			.positive()
			.rounded()

		let price = ProbabilisticDriver<Double>.triangular(name: "Price", low: 95.0, high: 105.0, base: 100.0)
			.clamped(min: 50.0)

		let fixedCost = DeterministicDriver(name: "Fixed", value: 10_000.0)

		let variableCostPerUnit = DeterministicDriver(name: "Variable/Unit", value: 60.0)

		let revenue = quantity * price
		let variableCost = quantity * variableCostPerUnit
		let totalCost = fixedCost + variableCost
		let profit = revenue - totalCost

		let periods = Period.year(2025).quarters()
		let projection = DriverProjection(driver: profit, periods: periods)
		let results = try projection.projectMonteCarlo(iterations: 5000, seed: 0xC0D10369)

		// Expected profit: (1000 × 100) - (10,000 + 60 × 1000) = 30,000
		for period in periods {
			let stats = try #require(results.statistics[period])
			print("Stats:\n\(stats.formattedDescription)")
			#expect(abs(stats.mean - 30_000.0) < 5000.0)
		}
	}
}

@Suite("Constrained Driver Additional Tests")
struct ConstrainedDriverAdditionalTests {

	@Test("Rounded uses away-from-zero for halves")
	func roundedHalvesBehavior() {
		let posHalf = DeterministicDriver(name: "Half+", value: 2.5).rounded()
		let negHalf = DeterministicDriver(name: "Half-", value: -2.5).rounded()

		let p = Period.month(year: 2025, month: 1)
		#expect(abs(posHalf.sample(for: p) - 3.0) < 1e-6)
		#expect(abs(negHalf.sample(for: p) - (-3.0)) < 1e-6)
	}

	@Test("Positive clamps deterministic negatives to zero")
	func positiveClampsDeterministic() {
		let neg = DeterministicDriver(name: "Neg", value: -42.0).positive()
		let p = Period.month(year: 2025, month: 1)
		#expect(abs(neg.sample(for: p) - 0.0) < 1e-6)
	}

	@Test("Clamp does not change values within bounds")
	func clampPassThrough() {
		let base = DeterministicDriver(name: "Value", value: 42.0)
		let clamped = base.clamped(min: 0.0, max: 100.0)
		let p = Period.month(year: 2025, month: 1)
		#expect(abs(clamped.sample(for: p) - 42.0) < 1e-6)
	}

	@Test("Floor and ceiling on negatives behave correctly")
	func floorCeilNegative() {
		let floorDrv = DeterministicDriver(name: "Neg", value: -3.2).floored()
		let ceilDrv = DeterministicDriver(name: "Neg", value: -3.2).ceiling()

		let p = Period.month(year: 2025, month: 1)
		#expect(abs(floorDrv.sample(for: p) - (-4.0)) < 1e-6)
		#expect(abs(ceilDrv.sample(for: p) - (-3.0)) < 1e-6)
	}

	@Test("Percentiles consistent with min/max after clamping")
	func percentilesWithinBounds() throws {
		let drv = ProbabilisticDriver<Double>.normal(name: "Util", mean: 0.5, stdDev: 0.4)
			.clamped(min: 0.0, max: 1.0)

		let periods = [Period.month(year: 2025, month: 1)]
		let proj = DriverProjection(driver: drv, periods: periods)
		let results = try proj.projectMonteCarlo(iterations: 5000, seed: 0xC0D10425)

		let p = periods[0]
		let s = try #require(results.statistics[p])
		let q = try #require(results.percentiles[p])
		#expect(s.min >= 0.0)
		#expect(s.max <= 1.0)
		#expect(q.p5 >= s.min && q.p95 <= s.max)
		#expect(s.min <= q.p5 && q.p5 <= q.p50 && q.p50 <= q.p95 && q.p95 <= s.max)
	}
}
