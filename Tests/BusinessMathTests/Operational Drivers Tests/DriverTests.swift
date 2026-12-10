//
//  DriverTests.swift
//  BusinessMath
//
//  Created by Justin Purnell on 10/15/25.
//

import Foundation
import TestSupport  // Cross-platform math functions
import Testing
@testable import BusinessMath

@Suite("Operational Driver Tests")
struct DriverTests {

	// MARK: - DeterministicDriver Tests

	@Test("DeterministicDriver returns fixed value")
	func deterministicFixedValue() {
		let driver = DeterministicDriver(name: "Rent", value: 10_000.0)

		let period1 = Period.month(year: 2025, month: 1)
		let period2 = Period.month(year: 2025, month: 2)

		#expect(abs(driver.sample(for: period1) - 10_000.0) < 1e-6)
		#expect(abs(driver.sample(for: period2) - 10_000.0) < 1e-6)
		#expect(driver.name == "Rent")
	}

	@Test("DeterministicDriver returns same value multiple times")
	func deterministicConsistency() {
		let driver = DeterministicDriver(name: "Price", value: 100.0)
		let period = Period.quarter(year: 2025, quarter: 1)

		let samples = (0..<100).map { _ in driver.sample(for: period) }

		// All samples should be identical
		for sample in samples {
			#expect(abs(sample - 100.0) < 1e-6)
		}
	}

	// MARK: - ProbabilisticDriver Tests

	@Test("ProbabilisticDriver samples from distribution")
	func probabilisticSampling() throws {
		var generator = Xoshiro256StarStar(seed: 2026120950)
		let driver = ProbabilisticDriver<Double>(
			name: "Sales",
			distribution: DistributionNormal(1000.0, 100.0)
		)

		let period = Period.month(year: 2025, month: 1)
		var samples: [Double] = []

		for _ in 0..<1000 {
			samples.append(try driver.sample(for: period, using: &generator))
		}

		// Check empirical statistics
		let sampleMean = mean(samples)
		let sampleSD = stdDev(samples, .population)

		// N(1000, 100), n = 1000: the mean's standard error is 100/sqrt(1000) = 3.16 and the
		// sample sd's is 100/sqrt(2 * 1000) = 2.24 (normal data).
		#expect(meanIsNear(sampleMean, 1000.0, perDrawSD: 100.0, draws: 1000), "sample mean")
		let sdPerDraw: Double = 100.0 / 2.0.squareRoot()
		#expect(meanIsNear(sampleSD, 100.0, perDrawSD: sdPerDraw, draws: 1000), "sample sd")
	}

	@Test("ProbabilisticDriver generates different samples")
	func probabilisticVariability() throws {
		var generator = Xoshiro256StarStar(seed: 2026120951)
		let driver = ProbabilisticDriver<Double>(
			name: "Random",
			distribution: DistributionNormal(0.0, 1.0)
		)

		let period = Period.month(year: 2025, month: 1)

		let sample1 = try driver.sample(for: period, using: &generator)
		let sample2 = try driver.sample(for: period, using: &generator)
		let sample3 = try driver.sample(for: period, using: &generator)

		// Three draws from a continuous distribution are distinct; with the seed fixed this is
		// a property of the stream, not a probability.
		#expect(sample1 != sample2)
		#expect(sample2 != sample3)
	}

	@Test("ProbabilisticDriver convenience initializers")
	func probabilisticConvenience() throws {
		var generator = Xoshiro256StarStar(seed: 2026120952)
		let normal = ProbabilisticDriver<Double>.normal(name: "Normal", mean: 100.0, stdDev: 10.0)
		let triangular = ProbabilisticDriver<Double>.triangular(name: "Tri", low: 90.0, high: 110.0, base: 100.0)
		let uniform = ProbabilisticDriver<Double>.uniform(name: "Uniform", min: 90.0, max: 110.0)

		let period = Period.month(year: 2025, month: 1)

		// Just verify they work without error
		_ = try normal.sample(for: period, using: &generator)
		_ = try triangular.sample(for: period, using: &generator)
		_ = try uniform.sample(for: period, using: &generator)

		#expect(normal.name == "Normal")
		#expect(triangular.name == "Tri")
		#expect(uniform.name == "Uniform")
	}

	// MARK: - ProductDriver Tests

	@Test("ProductDriver multiplies two deterministic drivers")
	func productDeterministic() {
		let quantity = DeterministicDriver(name: "Quantity", value: 100.0)
		let price = DeterministicDriver(name: "Price", value: 10.0)
		let revenue = ProductDriver(name: "Revenue", lhs: quantity, rhs: price)

		let period = Period.month(year: 2025, month: 1)

		#expect(abs(revenue.sample(for: period) - 1000.0) < 1e-6)
		#expect(revenue.name == "Revenue")
	}

	@Test("ProductDriver multiplies deterministic and probabilistic")
	func productMixed() throws {
		var generator = Xoshiro256StarStar(seed: 2026120953)
		let fixedPrice = DeterministicDriver(name: "Price", value: 100.0)
		let uncertainVolume = ProbabilisticDriver<Double>.normal(name: "Volume", mean: 1000.0, stdDev: 100.0)
		let revenue = ProductDriver(name: "Revenue", lhs: fixedPrice, rhs: uncertainVolume)

		let period = Period.month(year: 2025, month: 1)
		var samples: [Double] = []

		for _ in 0..<1000 {
			samples.append(try revenue.sample(for: period, using: &generator))
		}

		// Price is exactly 100, volume ~ N(1000, 100): revenue ~ N(100,000, 10,000).
		#expect(meanIsNear(mean(samples), 100_000.0, perDrawSD: 10_000.0, draws: 1000), "mean revenue")
	}

	@Test("ProductDriver with operator overloading")
	func productOperator() {
		let quantity = DeterministicDriver(name: "Qty", value: 50.0)
		let price = DeterministicDriver(name: "Price", value: 20.0)
		let revenue = quantity * price

		let period = Period.month(year: 2025, month: 1)

		#expect(abs(revenue.sample(for: period) - 1000.0) < 1e-6)
		#expect(revenue.name.contains("×") || revenue.name.contains("*"))
	}

	// MARK: - SumDriver Tests

	@Test("SumDriver adds two deterministic drivers")
	func sumDeterministic() {
		let fixed = DeterministicDriver(name: "Fixed", value: 10_000.0)
		let variable = DeterministicDriver(name: "Variable", value: 5_000.0)
		let total = SumDriver(name: "Total", lhs: fixed, rhs: variable)

		let period = Period.month(year: 2025, month: 1)

		#expect(abs(total.sample(for: period) - 15_000.0) < 1e-6)
		#expect(total.name == "Total")
	}

	@Test("SumDriver adds with operator overloading")
	func sumOperator() {
		let costA = DeterministicDriver(name: "Cost A", value: 1000.0)
		let costB = DeterministicDriver(name: "Cost B", value: 2000.0)
		let totalCost = costA + costB

		let period = Period.month(year: 2025, month: 1)

		#expect(abs(totalCost.sample(for: period) - 3000.0) < 1e-6)
	}

	@Test("SumDriver subtracts with operator overloading")
	func subtractOperator() {
		let revenue = DeterministicDriver(name: "Revenue", value: 100_000.0)
		let cost = DeterministicDriver(name: "Cost", value: 70_000.0)
		let profit = revenue - cost

		let period = Period.month(year: 2025, month: 1)

		#expect(abs(profit.sample(for: period) - 30_000.0) < 1e-6)
	}

	@Test("SumDriver adds probabilistic drivers")
	func sumProbabilistic() throws {
		var generator = Xoshiro256StarStar(seed: 2026120954)
		let driver1 = ProbabilisticDriver<Double>.normal(name: "A", mean: 100.0, stdDev: 10.0)
		let driver2 = ProbabilisticDriver<Double>.normal(name: "B", mean: 200.0, stdDev: 20.0)
		let sum = driver1 + driver2

		let period = Period.month(year: 2025, month: 1)
		var samples: [Double] = []

		for _ in 0..<1000 {
			samples.append(try sum.sample(for: period, using: &generator))
		}

		// Independent N(100, 10) + N(200, 20): mean 300, sd sqrt(100 + 400) = 22.36.
		#expect(meanIsNear(mean(samples), 300.0, perDrawSD: 22.36, draws: 1000), "mean sum")
	}

	// MARK: - Composite Driver Tests

	@Test("Complex formula: Revenue = Quantity × Price")
	func complexRevenue() throws {
		var generator = Xoshiro256StarStar(seed: 2026120955)
		let quantity = ProbabilisticDriver<Double>.normal(name: "Quantity", mean: 1000.0, stdDev: 100.0)
		let price = ProbabilisticDriver<Double>.triangular(name: "Price", low: 95.0, high: 105.0, base: 100.0)
		let revenue = quantity * price

		let period = Period.month(year: 2025, month: 1)
		var samples: [Double] = []

		for _ in 0..<10000 {
			samples.append(try revenue.sample(for: period, using: &generator))
		}

		// Independent Q ~ N(1000, 100) and P ~ Triangular(95, 100, 105) (variance 75/18 = 4.1667):
		// mean 100,000; var = (sQ^2 + mQ^2)(sP^2 + mP^2) - (mQ mP)^2 = 1.04208e8, sd 10,208.
		#expect(meanIsNear(mean(samples), 100_000.0, perDrawSD: 10_208.0, draws: 10_000), "mean revenue")
	}

	@Test("Complex formula: Total Cost = Fixed + (Variable × Units)")
	func complexTotalCost() throws {
		var generator = Xoshiro256StarStar(seed: 2026120956)
		let fixed = DeterministicDriver(name: "Fixed", value: 10_000.0)
		let variableCostPerUnit = DeterministicDriver(name: "Variable/Unit", value: 50.0)
		let units = ProbabilisticDriver<Double>.normal(name: "Units", mean: 1000.0, stdDev: 100.0)

		let variableCosts = variableCostPerUnit * units
		let totalCost = fixed + variableCosts

		let period = Period.month(year: 2025, month: 1)
		var samples: [Double] = []

		for _ in 0..<1000 {
			samples.append(try totalCost.sample(for: period, using: &generator))
		}

		// 10,000 + 50 U with U ~ N(1000, 100): mean 60,000, sd 5,000.
		#expect(meanIsNear(mean(samples), 60_000.0, perDrawSD: 5_000.0, draws: 1000), "mean total cost")
	}

	@Test("Complex formula: Profit = Revenue - Cost")
	func complexProfit() throws {
		var generator = Xoshiro256StarStar(seed: 2026120957)
		let revenue = ProbabilisticDriver<Double>.normal(name: "Revenue", mean: 100_000.0, stdDev: 10_000.0)
		let cost = ProbabilisticDriver<Double>.normal(name: "Cost", mean: 70_000.0, stdDev: 7_000.0)
		let profit = revenue - cost

		let period = Period.month(year: 2025, month: 1)
		var samples: [Double] = []

		for _ in 0..<1000 {
			samples.append(try profit.sample(for: period, using: &generator))
		}

		// Independent N(100,000, 10,000) - N(70,000, 7,000): mean 30,000, sd sqrt(1e8 + 4.9e7) = 12,207.
		#expect(meanIsNear(mean(samples), 30_000.0, perDrawSD: 12_207.0, draws: 1000), "mean profit")
	}
}
