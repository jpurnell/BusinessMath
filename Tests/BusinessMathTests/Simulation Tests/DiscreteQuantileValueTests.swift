//
//  DiscreteQuantileValueTests.swift
//  BusinessMath
//
//  `quantileValue(_:)` on `DiscreteDistribution`: the value a quantile stands for, as
//  opposed to `quantile(_:)`, which is a position on the table types.
//

import Foundation
import Testing
import Numerics
import TestSupport  // testHangGuard
@testable import BusinessMath
#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif

@Suite("Discrete quantileValue")
struct DiscreteQuantileValueTests {

	/// Counts and table values are exactly representable, so the claim is bit identity.
	private static func bitIdentical(_ a: [Double], _ b: [Double]) -> Bool {
		a.count == b.count && zip(a, b).allSatisfy { $0.bitPattern == $1.bitPattern }
	}

	// MARK: - The defect: quasi-random sampling turned a position into a value

	/// Expected values come from the definition: the smallest value whose cumulative
	/// probability reaches p. Cumulative of [0.1, 0.2, 0.3, 0.4] is 0.1, 0.3, 0.6, 1.0.
	@Test("A quasi-random quantile over a value table returns the values, not their positions")
	func tableQuantileClosureReturnsValues() throws {
		let table = try #require(DistributionDiscrete(values: [10.0, 20, 30, 40], weights: [0.1, 0.2, 0.3, 0.4]))
		let input = SimulationInput(name: "scenario", distribution: table)
		let closure = try #require(input.quantile)
		let probabilities: [Double] = [0.05, 0.25, 0.5, 0.95]
		let expected: [Double] = [10, 20, 30, 40]
		let got: [Double] = probabilities.map { closure($0) }
		let agrees: Bool = Self.bitIdentical(got, expected)
		#expect(agrees, "quasi-random quantile gave \(got)")
	}

	@Test("A quasi-random quantile over a uniform list returns the values, not their positions")
	func uniformQuantileClosureReturnsValues() throws {
		let list = try #require(DistributionDiscreteUniform(values: [5.0, 7, 11]))
		let input = SimulationInput(name: "pick", distribution: list)
		let closure = try #require(input.quantile)
		let probabilities: [Double] = [0.1, 0.5, 0.9]
		let expected: [Double] = [5, 7, 11]
		let got: [Double] = probabilities.map { closure($0) }
		let agrees: Bool = Self.bitIdentical(got, expected)
		#expect(agrees, "quasi-random quantile gave \(got)")
	}

	@Test("Latin hypercube and Sobol runs over a value table sample exactly the table",
		  arguments: [SamplingMethod.latinHypercube, SamplingMethod.sobol(scrambled: false)])
	func quasiRandomRunsSampleTheTable(method: SamplingMethod) throws {
		let table = try #require(DistributionDiscrete(values: [10.0, 20, 30, 40], weights: [0.1, 0.2, 0.3, 0.4]))
		var simulation = MonteCarloSimulation(iterations: 256, enableGPU: false, seed: 11) { $0[0] }
		simulation.addInput(SimulationInput(name: "scenario", distribution: table))
		simulation.samplingMethod = method
		let result = try simulation.run()
		let observed: Set<Double> = Set(result.values)
		// The fixture proves it exercises the table: every value appears, and nothing else does.
		#expect(observed == Set([10.0, 20, 30, 40]), "observed \(observed.sorted())")
	}

	// MARK: - quantileValue lands in the support and is monotone

	private static let grid: [Double] = (1...999).map { Double($0) / 1000 }

	private func assertSupportAndMonotone<D: DiscreteDistribution>(
		_ distribution: D, values: [Double]
	) where D.T == Double {
		let support = Set(values)
		var previous: Double = -Double.infinity
		var outside = 0
		var decreases = 0
		for p in Self.grid {
			let value: Double = distribution.quantileValue(p)
			if !support.contains(value) { outside += 1 }
			if value < previous { decreases += 1 }
			previous = value
		}
		#expect(outside == 0, "\(outside) quantile values outside the table")
		#expect(decreases == 0, "\(decreases) decreases")
	}

	@Test("DistributionDiscrete.quantileValue is a member of values and monotone")
	func tableSupportAndMonotone() throws {
		let values: [Double] = [10, 20, 30, 40]
		let table = try #require(DistributionDiscrete(values: values, weights: [0.1, 0.2, 0.3, 0.4]))
		assertSupportAndMonotone(table, values: values)
	}

	@Test("DistributionDiscreteUniform.quantileValue is a member of values and monotone")
	func uniformSupportAndMonotone() throws {
		let values: [Double] = [5, 7, 11]
		let list = try #require(DistributionDiscreteUniform(values: values))
		assertSupportAndMonotone(list, values: values)
	}

	@Test("DistributionCumulativeDiscrete.quantileValue is a member of values and monotone")
	func cumulativeSupportAndMonotone() throws {
		let values: [Int] = [10, 20, 30]
		let table = try #require(DistributionCumulativeDiscrete<Double>(values: values, cumulative: [0.2, 0.7, 1.0]))
		assertSupportAndMonotone(table, values: values.map { Double($0) })
	}

	@Test("Position-based quantile is unchanged on the table types")
	func positionSemanticsUnchanged() throws {
		let table = try #require(DistributionDiscrete(values: [10.0, 20, 30, 40], weights: [0.25, 0.25, 0.25, 0.25]))
		#expect(table.quantile(0.5) == 1)
		#expect(table.quantileValue(0.5) == 20)
	}

	// MARK: - Count types: the value is the count

	@Test("Poisson quantileValue equals the count, in Double")
	func poissonDouble() throws {
		let poisson = try #require(DistributionPoisson<Double>(lambda: 3.5))
		for p in Self.grid {
			let count: Int = poisson.quantile(p)
			let expected: Double = Double(count)
			let value: Double = poisson.quantileValue(p)
			let agrees: Bool = value.bitPattern == expected.bitPattern
			#expect(agrees, "p = \(p)")
		}
	}

	#if canImport(BusinessMathDecimal)
	@Test("Poisson quantileValue equals the count, in RealDecimal128", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func poissonDecimal() throws {
		let poisson = try #require(DistributionPoisson<RealDecimal128>(lambda: RealDecimal128(shortest: 3.5)))
		for p in Self.grid {
			let probability = RealDecimal128(shortest: p)
			let count: Int = poisson.quantile(probability)
			let expected = RealDecimal128(count)
			#expect(poisson.quantileValue(probability) == expected, "p = \(p)")
		}
	}
	#endif
}
