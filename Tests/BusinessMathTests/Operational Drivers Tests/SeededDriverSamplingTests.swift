//
//  SeededDriverSamplingTests.swift
//  BusinessMath
//
//  Created by Justin Purnell on 2026-08-11.
//

import Foundation
import Numerics
import TestSupport  // Cross-platform math functions
import Testing
@testable import BusinessMath

/// A distribution that cannot honor a seed.
///
/// Deliberately conforms to `DistributionRandom` only — never `SeedableDistribution` — so a
/// driver built from it must report `supportsSeeding == false` and throw rather than quietly
/// returning a draw the caller's generator did not produce.
///
/// Its value is fixed rather than random on purpose. What these tests exercise is the
/// *absence of conformance*, not randomness, and a fixed value keeps the tests deterministic
/// while still being a source no generator controls.
private struct UnseedableDistribution: DistributionRandom, Sendable {
	static let value = 0.375

	func next() -> Double {
		Self.value
	}
}

/// Whether two sample streams are bit-identical.
///
/// Reproducibility is a bit-identity claim, so it is stated as one: `==` reports NaN as
/// unequal to itself and `+0.0` as equal to `-0.0`, either of which would let a stream that
/// is not actually reproducible pass or fail for the wrong reason.
private func isBitIdentical(_ lhs: [Double], _ rhs: [Double]) -> Bool {
	lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { $0.bitPattern == $1.bitPattern }
}

@Suite("Seeded Driver Sampling")
struct SeededDriverSamplingTests {

	private let q1 = Period.quarter(year: 2025, quarter: 1)
	private let q2 = Period.quarter(year: 2025, quarter: 2)

	// MARK: - ProbabilisticDriver

	@Test("Same seed reproduces the same sequence")
	func sameSeedReproducesSequence() throws {
		let driver = ProbabilisticDriver<Double>.normal(name: "Growth", mean: 0.10, stdDev: 0.05)

		var a = Xoshiro256StarStar(seed: 20_260_811)
		var b = Xoshiro256StarStar(seed: 20_260_811)

		var first: [Double] = []
		var second: [Double] = []
		for _ in 0..<256 {
			first.append(try driver.sample(for: q1, using: &a))
			second.append(try driver.sample(for: q1, using: &b))
		}

		#expect(isBitIdentical(first, second))
		// A stream of 256 identical draws would satisfy bit-identity without being a stream.
		#expect(Set(first.map(\.bitPattern)).count > 200)
	}

	@Test("A different seed produces a different sequence")
	func differentSeedDiffers() throws {
		let driver = ProbabilisticDriver<Double>.normal(name: "Growth", mean: 0.10, stdDev: 0.05)

		var a = Xoshiro256StarStar(seed: 20_260_811)
		var b = Xoshiro256StarStar(seed: 20_260_812)

		var first: [Double] = []
		var second: [Double] = []
		for _ in 0..<64 {
			first.append(try driver.sample(for: q1, using: &a))
			second.append(try driver.sample(for: q1, using: &b))
		}

		#expect(!isBitIdentical(first, second))
	}

	@Test("Seeded draws follow the same law as unseeded draws")
	func seededDrawsFollowTheDistribution() throws {
		let driver = ProbabilisticDriver<Double>.normal(name: "Growth", mean: 0.10, stdDev: 0.05)

		var generator = Xoshiro256StarStar(seed: 7)
		var samples: [Double] = []
		for _ in 0..<20_000 {
			samples.append(try driver.sample(for: q1, using: &generator))
		}

		let mean = samples.reduce(0, +) / Double(samples.count)
		let variance = samples.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(samples.count)
		#expect(abs(mean - 0.10) < 0.005)
		#expect(abs(variance.squareRoot() - 0.05) < 0.005)
	}

	@Test("Unseeded sampling is unchanged")
	func unseededSamplingUnchanged() {
		let driver = ProbabilisticDriver<Double>.normal(name: "Growth", mean: 0.10, stdDev: 0.05)

		let samples = (0..<200).map { _ in driver.sample(for: q1) }
		#expect(Set(samples.map(\.bitPattern)).count > 150)

		let mean = samples.reduce(0, +) / Double(samples.count)
		#expect(abs(mean - 0.10) < 0.05)
	}

	@Test("Convenience initializers support seeding")
	func convenienceInitializersSupportSeeding() throws {
		let normal = ProbabilisticDriver<Double>.normal(name: "N", mean: 100.0, stdDev: 10.0)
		let triangular = ProbabilisticDriver<Double>.triangular(name: "T", low: 95.0, high: 105.0, base: 100.0)
		let uniform = ProbabilisticDriver<Double>.uniform(name: "U", min: 45.0, max: 55.0)

		#expect(normal.supportsSeeding)
		#expect(triangular.supportsSeeding)
		#expect(uniform.supportsSeeding)

		for driver in [normal, triangular, uniform] {
			var a = Xoshiro256StarStar(seed: 99)
			var b = Xoshiro256StarStar(seed: 99)
			let first = try (0..<32).map { _ in try driver.sample(for: q1, using: &a) }
			let second = try (0..<32).map { _ in try driver.sample(for: q1, using: &b) }
			#expect(isBitIdentical(first, second), "\(driver.name) did not reproduce")
		}
	}

	@Test("A driver over a non-seedable distribution throws rather than losing determinism")
	func nonSeedableDistributionThrows() throws {
		let driver = ProbabilisticDriver<Double>(name: "Opaque", distribution: UnseedableDistribution())

		#expect(!driver.supportsSeeding)

		var generator = Xoshiro256StarStar(seed: 1)
		#expect {
			_ = try driver.sample(for: q1, using: &generator)
		} throws: { error in
			guard case let SimulationError.seedingUnsupported(inputName, details) = error else { return false }
			return inputName == "Opaque" && details == "Driver uses a distribution that does not conform to SeedableDistribution"
		}

		// The unseeded path still works.
		#expect(driver.sample(for: q1).bitPattern == UnseedableDistribution.value.bitPattern)
	}

	// MARK: - DeterministicDriver

	@Test("DeterministicDriver seeds without consuming generator state")
	func deterministicDriverConsumesNothing() throws {
		let fixed = DeterministicDriver(name: "Rent", value: 10_000.0)
		#expect(fixed.supportsSeeding)

		var generator = Xoshiro256StarStar(seed: 5)
		var reference = Xoshiro256StarStar(seed: 5)

		let sampled = try fixed.sample(for: q1, using: &generator)
		#expect(sampled.bitPattern == 10_000.0.bitPattern)
		// The generator is untouched, so a deterministic operand does not shift the stream
		// its probabilistic siblings draw from.
		#expect(generator.next() == reference.next())
	}

	// MARK: - Type Erasure

	@Test("AnyDriver carries the seeded path through erasure")
	func anyDriverPropagatesSeeding() throws {
		let seedable = AnyDriver(ProbabilisticDriver<Double>.normal(name: "N", mean: 1.0, stdDev: 0.2))
		#expect(seedable.supportsSeeding)

		var a = Xoshiro256StarStar(seed: 11)
		var b = Xoshiro256StarStar(seed: 11)
		let first = try (0..<32).map { _ in try seedable.sample(for: q1, using: &a) }
		let second = try (0..<32).map { _ in try seedable.sample(for: q1, using: &b) }
		#expect(isBitIdentical(first, second))

		let opaque = AnyDriver(ProbabilisticDriver<Double>(name: "Opaque", distribution: UnseedableDistribution()))
		#expect(!opaque.supportsSeeding)
		var generator = Xoshiro256StarStar(seed: 1)
		#expect {
			_ = try opaque.sample(for: q1, using: &generator)
		} throws: { error in
			guard case let SimulationError.seedingUnsupported(inputName, details) = error else { return false }
			return inputName == "Opaque" && details == "Driver does not support seeded sampling"
		}
	}

	// MARK: - Composites

	@Test("SumDriver and ProductDriver reproduce under a seed")
	func compositesReproduce() throws {
		let quantity = ProbabilisticDriver<Double>.normal(name: "Quantity", mean: 1_000.0, stdDev: 100.0)
		let price = ProbabilisticDriver<Double>.triangular(name: "Price", low: 95.0, high: 105.0, base: 100.0)

		let revenue = ProductDriver(name: "Revenue", lhs: quantity, rhs: price)
		let total = SumDriver(name: "Total", lhs: quantity, rhs: price)

		#expect(revenue.supportsSeeding)
		#expect(total.supportsSeeding)

		for driver in [AnyDriver(revenue), AnyDriver(total)] {
			var a = Xoshiro256StarStar(seed: 2_026)
			var b = Xoshiro256StarStar(seed: 2_026)
			var c = Xoshiro256StarStar(seed: 2_027)
			let first = try (0..<64).map { _ in try driver.sample(for: q1, using: &a) }
			let second = try (0..<64).map { _ in try driver.sample(for: q1, using: &b) }
			let other = try (0..<64).map { _ in try driver.sample(for: q1, using: &c) }
			#expect(isBitIdentical(first, second), "\(driver.name) did not reproduce")
			#expect(!isBitIdentical(first, other), "\(driver.name) ignored the seed")
		}
	}

	/// The composition identity, which reproducibility cannot detect.
	///
	/// `compositesReproduce` above asserts that the same seed gives the same values, and a
	/// composite that **re-draws its operands** passes it: re-drawing from a seeded
	/// generator is still deterministic, so the stream repeats perfectly while being the
	/// wrong stream. Reproducibility tests a composite against itself, which is the one
	/// comparison that cannot catch this.
	///
	/// The identity compares it against its parts instead. Drawing the composite from one
	/// generator must consume exactly what drawing `lhs` then `rhs` consumes from an
	/// identically-seeded one, and produce exactly their sum or product. Bit-for-bit, not
	/// to a tolerance — an operand re-drawn from a different position in the stream gives a
	/// plausible number, never the same number.
	@Test("A composite equals its operands drawn in order from the same stream")
	func compositeEqualsItsOperands() throws {
		let quantity = ProbabilisticDriver<Double>.normal(name: "Quantity", mean: 1_000.0, stdDev: 100.0)
		let price = ProbabilisticDriver<Double>.triangular(name: "Price", low: 95.0, high: 105.0, base: 100.0)

		let sum = SumDriver(name: "Total", lhs: quantity, rhs: price)
		let product = ProductDriver(name: "Revenue", lhs: quantity, rhs: price)

		// Several draws, because a composite that re-seeds per call can coincide on the
		// first and diverge afterwards.
		for draw in 0..<16 {
			var composite = Xoshiro256StarStar(seed: 4_242)
			var parts = Xoshiro256StarStar(seed: 4_242)

			// Advance both streams identically to reach draw `draw`.
			for _ in 0..<draw {
				_ = try sum.sample(for: q1, using: &composite)
				_ = try quantity.sample(for: q1, using: &parts)
				_ = try price.sample(for: q1, using: &parts)
			}

			let whole: Double = try sum.sample(for: q1, using: &composite)
			let left: Double = try quantity.sample(for: q1, using: &parts)
			let right: Double = try price.sample(for: q1, using: &parts)

			#expect(identical(whole, left + right),
					"draw \(draw): sum gave \(whole), operands gave \(left) + \(right) = \(left + right)")
		}

		for draw in 0..<16 {
			var composite = Xoshiro256StarStar(seed: 9_001)
			var parts = Xoshiro256StarStar(seed: 9_001)

			for _ in 0..<draw {
				_ = try product.sample(for: q1, using: &composite)
				_ = try quantity.sample(for: q1, using: &parts)
				_ = try price.sample(for: q1, using: &parts)
			}

			let whole: Double = try product.sample(for: q1, using: &composite)
			let left: Double = try quantity.sample(for: q1, using: &parts)
			let right: Double = try price.sample(for: q1, using: &parts)

			#expect(identical(whole, left * right),
					"draw \(draw): product gave \(whole), operands gave \(left) * \(right) = \(left * right)")
		}
	}

	@Test("A composite mixing a deterministic and a probabilistic operand reproduces")
	func mixedCompositeReproduces() throws {
		let fixedCost = DeterministicDriver(name: "Fixed", value: 10_000.0)
		let variableCost = ProbabilisticDriver<Double>.normal(name: "Variable", mean: 50_000.0, stdDev: 5_000.0)
		let total = SumDriver(name: "Total Cost", lhs: fixedCost, rhs: variableCost)

		#expect(total.supportsSeeding)

		var a = Xoshiro256StarStar(seed: 17)
		var b = Xoshiro256StarStar(seed: 17)
		let first = try (0..<32).map { _ in try total.sample(for: q1, using: &a) }
		let second = try (0..<32).map { _ in try total.sample(for: q1, using: &b) }
		#expect(isBitIdentical(first, second))
	}

	@Test("A composite over an unseedable leaf throws and names the leaf")
	func compositeOverUnseedableLeafThrows() throws {
		let good = ProbabilisticDriver<Double>.normal(name: "Good", mean: 1.0, stdDev: 0.1)
		let bad = ProbabilisticDriver<Double>(name: "Bad Leaf", distribution: UnseedableDistribution())
		let sum = SumDriver(name: "Sum", lhs: good, rhs: bad)

		#expect(!sum.supportsSeeding)

		var generator = Xoshiro256StarStar(seed: 1)
		do {
			_ = try sum.sample(for: q1, using: &generator)
			Issue.record("Expected seedingUnsupported")
		} catch let error as SimulationError {
			guard case .seedingUnsupported(let inputName, _) = error else {
				Issue.record("Expected seedingUnsupported, got \(error)")
				return
			}
			#expect(inputName == "Bad Leaf")
		} catch {
			Issue.record("Unexpected error \(error)")
		}
	}

	@Test("The subtraction operator preserves the seeded path")
	func subtractionPreservesSeeding() throws {
		let revenue = ProbabilisticDriver<Double>.normal(name: "Revenue", mean: 100_000.0, stdDev: 10_000.0)
		let cost = ProbabilisticDriver<Double>.normal(name: "Cost", mean: 70_000.0, stdDev: 7_000.0)
		let profit = revenue - cost

		#expect(profit.supportsSeeding)

		var a = Xoshiro256StarStar(seed: 42)
		var b = Xoshiro256StarStar(seed: 42)
		let first = try (0..<32).map { _ in try profit.sample(for: q1, using: &a) }
		let second = try (0..<32).map { _ in try profit.sample(for: q1, using: &b) }
		#expect(isBitIdentical(first, second))
	}

	@Test("ConstrainedDriver propagates seeding through the constraint")
	func constrainedDriverPropagatesSeeding() throws {
		let base = ProbabilisticDriver<Double>.normal(name: "Growth", mean: 0.0, stdDev: 1.0)
		let clamped = base.clamped(min: -0.5, max: 0.5)

		#expect(clamped.supportsSeeding)

		var a = Xoshiro256StarStar(seed: 8)
		var b = Xoshiro256StarStar(seed: 8)
		let first = try (0..<128).map { _ in try clamped.sample(for: q1, using: &a) }
		let second = try (0..<128).map { _ in try clamped.sample(for: q1, using: &b) }
		#expect(isBitIdentical(first, second))
		#expect(first.allSatisfy { $0 >= -0.5 && $0 <= 0.5 })
		// The constraint really bit — clamping is not a no-op over 128 unit normals.
		#expect(first.contains { $0.bitPattern == 0.5.bitPattern || $0.bitPattern == (-0.5).bitPattern })
	}

	// MARK: - TimeVaryingDriver

	@Test("A TimeVaryingDriver built from a bare closure reports that it cannot be seeded")
	func timeVaryingFromClosureRefusesSeed() {
		let driver = TimeVaryingDriver<Double>(name: "Opaque") { _ in 0.5 }

		// Its sampler is a caller-supplied closure that owns its randomness; there is
		// nothing to thread a generator into, so it says so and throws rather than
		// returning a draw the generator did not produce.
		#expect(!driver.supportsSeeding)
		var generator = Xoshiro256StarStar(seed: 1)
		#expect {
			_ = try driver.sample(for: q1, using: &generator)
		} throws: { error in
			guard case let SimulationError.seedingUnsupported(inputName, _) = error else { return false }
			return inputName == "Opaque"
		}
	}

	@Test("A TimeVaryingDriver given a seeded sampler reproduces under a seed")
	func timeVaryingWithSeededSamplerReproduces() throws {
		let law = { @Sendable (period: Period) -> ProbabilisticDriver<Double> in
			ProbabilisticDriver<Double>.normal(name: "Sales", mean: 100.0, stdDev: 10.0)
		}
		let driver = TimeVaryingDriver<Double>(
			name: "Sales",
			sampler: { period in law(period).sample(for: period) },
			seededSampler: { period, generator in try law(period).sample(for: period, using: &generator) }
		)
		#expect(driver.supportsSeeding)

		var a = Xoshiro256StarStar(seed: 31)
		var b = Xoshiro256StarStar(seed: 31)
		var c = Xoshiro256StarStar(seed: 32)
		var first: [Double] = []
		var second: [Double] = []
		var other: [Double] = []
		for _ in 0..<64 {
			first.append(try driver.sample(for: q1, using: &a))
			second.append(try driver.sample(for: q1, using: &b))
			other.append(try driver.sample(for: q1, using: &c))
		}
		#expect(isBitIdentical(first, second))
		#expect(!isBitIdentical(first, other))

		// The seeded draw is the wrapped driver's own draw, not a stand-in.
		var replay = Xoshiro256StarStar(seed: 31)
		let direct = try ProbabilisticDriver<Double>.normal(name: "Sales", mean: 100.0, stdDev: 10.0)
			.sample(for: q1, using: &replay)
		#expect(first[0].bitPattern == direct.bitPattern)
	}

	@Test("withGrowth and withSeasonality reproduce under a seed, with and without uncertainty")
	func timeVaryingFactoriesAreSeedable() throws {
		let growing = TimeVaryingDriver<Double>.withGrowth(
			name: "Growing", baseValue: 100.0, annualGrowthRate: 0.10, baseYear: 2025, stdDevPercentage: 0.05
		)
		let flat = TimeVaryingDriver<Double>.withGrowth(
			name: "Flat", baseValue: 100.0, annualGrowthRate: 0.10, baseYear: 2025
		)
		let seasonal = TimeVaryingDriver<Double>.withSeasonality(
			name: "Seasonal", baseValue: 100.0, q1Multiplier: 0.9, q4Multiplier: 1.3, stdDevPercentage: 0.05
		)
		#expect(growing.supportsSeeding && flat.supportsSeeding && seasonal.supportsSeeding)

		var a = Xoshiro256StarStar(seed: 5)
		var b = Xoshiro256StarStar(seed: 5)
		let g1 = try growing.sample(for: q1, using: &a)
		let g2 = try growing.sample(for: q1, using: &b)
		#expect(g1.bitPattern == g2.bitPattern)
		#expect(!g1.isEqual(to: 100.0))

		// No uncertainty: the value is the mean, and the generator is left untouched.
		var untouched = Xoshiro256StarStar(seed: 5)
		let value = try flat.sample(for: Period.quarter(year: 2026, quarter: 1), using: &untouched)
		#expect(abs(value - 110.0) < 1e-12)
		#expect(untouched == Xoshiro256StarStar(seed: 5))

		let s1 = try seasonal.sample(for: q1, using: &a)
		let s2 = try seasonal.sample(for: q1, using: &b)
		#expect(s1.bitPattern == s2.bitPattern)
	}

	@Test("The SaaS model's drivers all honor a seed, and a seeded projection reproduces")
	func saasModelIsSeedable() throws {
		let model = SaaSFinancialModel()
		#expect(model.users.supportsSeeding)
		#expect(model.profit.supportsSeeding)

		let quarters = Period.year(2025).quarters()
		let first = try model.projectMonteCarlo(periods: quarters, iterations: 200, seed: 77)
		let second = try model.projectMonteCarlo(periods: quarters, iterations: 200, seed: 77)
		let other = try model.projectMonteCarlo(periods: quarters, iterations: 200, seed: 78)
		let a = try #require(first["profit"]?.statistics[quarters[0]]).mean
		let b = try #require(second["profit"]?.statistics[quarters[0]]).mean
		let c = try #require(other["profit"]?.statistics[quarters[0]]).mean
		#expect(a.bitPattern == b.bitPattern)
		#expect(a.bitPattern != c.bitPattern)
	}

	@Test("A composite containing a TimeVaryingDriver refuses the seed")
	func compositeOverTimeVaryingRefusesSeed() throws {
		let good = ProbabilisticDriver<Double>.normal(name: "Good", mean: 1.0, stdDev: 0.1)
		let opaque = TimeVaryingDriver<Double>(name: "Opaque") { _ in 0.5 }
		let product = ProductDriver(name: "Product", lhs: good, rhs: opaque)

		#expect(!product.supportsSeeding)

		var generator = Xoshiro256StarStar(seed: 1)
		#expect {
			_ = try product.sample(for: q1, using: &generator)
		} throws: { error in
			guard case let SimulationError.seedingUnsupported(inputName, details) = error else { return false }
			return inputName == "Opaque" && details == "Driver does not support seeded sampling"
		}
	}

	// MARK: - Projection

	@Test("Seeded Monte Carlo projection reproduces exactly")
	func seededProjectionReproduces() throws {
		let driver = ProbabilisticDriver<Double>.normal(name: "Growth", mean: 0.10, stdDev: 0.05)
		let quarters = [q1, q2]
		let projection = DriverProjection(driver: driver, periods: quarters)

		let first = try projection.projectMonteCarlo(iterations: 2_000, seed: 2_026)
		let second = try projection.projectMonteCarlo(iterations: 2_000, seed: 2_026)
		let other = try projection.projectMonteCarlo(iterations: 2_000, seed: 2_027)

		for quarter in quarters {
			#expect(try #require(first.statistics[quarter]).mean.bitPattern == (try #require(second.statistics[quarter])).mean.bitPattern)
			#expect(try #require(first.percentiles[quarter]).p5.bitPattern == (try #require(second.percentiles[quarter])).p5.bitPattern)
			#expect(try #require(first.statistics[quarter]).mean.bitPattern != (try #require(other.statistics[quarter])).mean.bitPattern)
		}
	}

	@Test("Seeded projection over an unseedable driver throws")
	func seededProjectionOverUnseedableThrows() throws {
		let driver = ProbabilisticDriver<Double>(name: "Opaque", distribution: UnseedableDistribution())
		let projection = DriverProjection(driver: driver, periods: [q1])

		#expect {
			_ = try projection.projectMonteCarlo(iterations: 10, seed: 1)
		} throws: { error in
			guard case let SimulationError.seedingUnsupported(inputName, details) = error else { return false }
			return inputName == "Opaque" && details == "Driver does not support seeded sampling"
		}
	}
}
