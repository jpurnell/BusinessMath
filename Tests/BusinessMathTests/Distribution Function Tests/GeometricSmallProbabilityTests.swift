import Foundation
import Testing
import Numerics
@testable import BusinessMath

/// A success probability small enough that `1 - p` rounds to 1.
///
/// Every path computed `log(1 - p)` or `pow(1 - p, k)`, so the sampler and the quantile
/// answered 1 and the CDF answered 0: ordinary-looking numbers, wrong by seventeen orders
/// of magnitude. Expected values come from `ln(1 - p) = -p` to within `p / 2` relatively,
/// which is far below the tolerances here.
@Suite("Geometric distribution with a very small success probability")
struct GeometricSmallProbabilityTests {

	private static func relativeError(_ value: Double, _ expected: Double) -> Double {
		guard expected != 0 else { return abs(value) }
		let difference: Double = value - expected
		return abs(difference / expected)
	}

	@Test("A Double draw is near -ln(u) / p", arguments: [UInt64(1), 42, 2026])
	func doubleDraw(seed: UInt64) {
		var uniforms = DeterministicRNG(seed: seed)
		let u = openUnitUniform(Double.self, using: &uniforms)
		var generator = DeterministicRNG(seed: seed)
		let p: Double = 1e-17
		let drawn: Double = distributionGeometric(p, using: &generator)
		let expected: Double = -Double.log(u) / p
		let error = Self.relativeError(drawn, expected)
		#expect(error < 1e-12, "drew \(drawn), expected \(expected)")
	}

	@Test("A Float draw is near -ln(u) / p", arguments: [UInt64(1), 42, 2026])
	func floatDraw(seed: UInt64) {
		var uniforms = DeterministicRNG(seed: seed)
		let u = openUnitUniform(Double.self, using: &uniforms)
		var generator = DeterministicRNG(seed: seed)
		let p: Float = 1e-8
		let drawn: Float = distributionGeometric(p, using: &generator)
		let expected: Double = -Double.log(u) / 1e-8
		let error = Self.relativeError(Double(drawn), expected)
		#expect(error < 1e-5, "drew \(drawn), expected \(expected)")
	}

	@Test("The median is ln 2 / p")
	func median() throws {
		let distribution = try #require(DistributionGeometric(1e-17))
		let quantile = distribution.quantile(0.5)
		let expected: Double = Double.log(2) / 1e-17
		let error = Self.relativeError(Double(quantile), expected)
		#expect(error < 1e-12, "got \(quantile), expected \(expected)")
	}

	@Test("A quantile beyond Int saturates instead of trapping")
	func quantileBeyondInt() throws {
		let distribution = try #require(DistributionGeometric(1e-300))
		let quantile = distribution.quantile(0.5)
		#expect(quantile == Int.max)
	}

	@Test("The CDF at 1/p is 1 - 1/e")
	func cumulative() throws {
		let distribution = try #require(DistributionGeometric(1e-17))
		let value = distribution.cdf(100_000_000_000_000_000)
		let expected: Double = 1 - Double.exp(-1)
		let error = Self.relativeError(value, expected)
		#expect(error < 1e-12, "got \(value)")
	}

	@Test("The PMF decays")
	func mass() throws {
		let distribution = try #require(DistributionGeometric(1e-17))
		let value = distribution.pmf(100_000_000_000_000_000)
		let expected: Double = 1e-17 * Double.exp(-1)
		let error = Self.relativeError(value, expected)
		#expect(error < 1e-12, "got \(value)")
	}
}
