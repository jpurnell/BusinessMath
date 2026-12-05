import Foundation
import Testing
import Numerics
@testable import BusinessMath

/// Seeded sampling with a type that is `Real` but not binary floating point.
///
/// `NotBinary` forwards every operation to `Double`, so each draw must equal the `Double`
/// draw from the same seed, bit for bit. That checks the API accepts such a type and that
/// the uniform reaches it unchanged. It cannot show that a real decimal type is accurate.
@Suite("Sampling without binary floating point")
struct NotBinarySamplingTests {

	/// One sampler, drawn once as `NotBinary` and once as `Double`.
	struct Pair: Sendable, CustomTestStringConvertible {
		let testDescription: String
		let other: @Sendable (inout DeterministicRNG) throws -> NotBinary
		let double: @Sendable (inout DeterministicRNG) throws -> Double
	}

	private static func two() -> NotBinary { NotBinary(2.0) }
	private static func three() -> NotBinary { NotBinary(3.0) }
	private static func small() -> NotBinary { NotBinary(0.4) }

	static let pairs: [Pair] = [
		Pair(testDescription: "openUnitUniform",
			 other: { g in openUnitUniform(NotBinary.self, using: &g) },
			 double: { g in openUnitUniform(Double.self, using: &g) }),
		Pair(testDescription: "boxMullerSeed",
			 other: { g in let p: (z1: NotBinary, z2: NotBinary) = boxMullerSeed(using: &g); return p.z1 },
			 double: { g in let p: (z1: Double, z2: Double) = boxMullerSeed(using: &g); return p.z1 }),
		Pair(testDescription: "boxMullerRadius",
			 other: { g in boxMullerRadius(using: &g) },
			 double: { g in boxMullerRadius(using: &g) }),
		Pair(testDescription: "boxMuller",
			 other: { g in boxMuller(mean: two(), stdDev: three(), 0.25, 0.75) },
			 double: { g in boxMuller(mean: 2.0, stdDev: 3.0, 0.25, 0.75) }),
		Pair(testDescription: "normal",
			 other: { g in distributionNormal(mean: two(), variance: three(), 0.25, 0.75) },
			 double: { g in distributionNormal(mean: 2.0, variance: 3.0, 0.25, 0.75) }),
		Pair(testDescription: "logNormal",
			 other: { g in distributionLogNormal(logMean: small(), logStdDev: small(), 0.25, 0.75) },
			 double: { g in distributionLogNormal(logMean: 0.4, logStdDev: 0.4, 0.25, 0.75) }),
		Pair(testDescription: "uniform",
			 other: { g in distributionUniform(min: two(), max: three(), 0.3) },
			 double: { g in distributionUniform(min: 2.0, max: 3.0, 0.3) }),
		Pair(testDescription: "exponential",
			 other: { g in distributionExponential(λ: two(), using: &g) },
			 double: { g in distributionExponential(λ: 2.0, using: &g) }),
		Pair(testDescription: "gamma, integer shape",
			 other: { g in distributionGamma(r: 3, λ: two(), using: &g) },
			 double: { g in distributionGamma(r: 3, λ: 2.0, using: &g) }),
		Pair(testDescription: "gamma, shape below one",
			 other: { g in gammaVariate(shape: small(), scale: two(), using: &g) },
			 double: { g in gammaVariate(shape: 0.4, scale: 2.0, using: &g) }),
		Pair(testDescription: "beta",
			 other: { g in distributionBeta(alpha: two(), beta: three(), using: &g) },
			 double: { g in distributionBeta(alpha: 2.0, beta: 3.0, using: &g) }),
		Pair(testDescription: "beta, shapes below one",
			 other: { g in distributionBeta(alpha: small(), beta: small(), using: &g) },
			 double: { g in distributionBeta(alpha: 0.4, beta: 0.4, using: &g) }),
		Pair(testDescription: "Student t",
			 other: { g in distributionT(degreesOfFreedom: 5, using: &g) },
			 double: { g in distributionT(degreesOfFreedom: 5, using: &g) }),
		Pair(testDescription: "F",
			 other: { g in distributionF(df1: 4, df2: 9, using: &g) },
			 double: { g in distributionF(df1: 4, df2: 9, using: &g) }),
		Pair(testDescription: "chi squared",
			 other: { g in distributionChiSquared(degreesOfFreedom: 3, using: &g) },
			 double: { g in distributionChiSquared(degreesOfFreedom: 3, using: &g) }),
		Pair(testDescription: "chi squared, throwing",
			 other: { g in try distributionChiSquaredThrowing(degreesOfFreedom: 3, using: &g) },
			 double: { g in try distributionChiSquaredThrowing(degreesOfFreedom: 3, using: &g) }),
		Pair(testDescription: "inverse gamma",
			 other: { g in try sampleInverseGamma(shape: three(), scale: two(), using: &g) },
			 double: { g in try sampleInverseGamma(shape: 3.0, scale: 2.0, using: &g) }),
		Pair(testDescription: "geometric",
			 other: { g in distributionGeometric(small(), using: &g) },
			 double: { g in distributionGeometric(0.4, using: &g) }),
		Pair(testDescription: "logistic",
			 other: { g in distributionLogistic(two(), three(), using: &g) },
			 double: { g in distributionLogistic(2.0, 3.0, using: &g) }),
		Pair(testDescription: "Pareto",
			 other: { g in distributionPareto(scale: two(), shape: three(), using: &g) },
			 double: { g in distributionPareto(scale: 2.0, shape: 3.0, using: &g) }),
		Pair(testDescription: "Rayleigh",
			 other: { g in distributionRayleigh(scale: two(), using: &g) },
			 double: { g in distributionRayleigh(scale: 2.0, using: &g) }),
		Pair(testDescription: "Weibull",
			 other: { g in distributionWeibull(shape: two(), scale: three(), using: &g) },
			 double: { g in distributionWeibull(shape: 2.0, scale: 3.0, using: &g) }),
	]

	@Test("A draw equals the Double draw from the same seed", arguments: pairs)
	func matchesDouble(pair: Pair) throws {
		var first = DeterministicRNG(seed: 42)
		var second = DeterministicRNG(seed: 42)
		for index in 0..<50 {
			let other: NotBinary = try pair.other(&first)
			let double: Double = try pair.double(&second)
			let drawnBits = other.value.bitPattern
			let expectedBits = double.bitPattern
			#expect(drawnBits == expectedBits, "draw \(index): \(other.value) against \(double)")
		}
	}

	/// A distribution of a non-binary type, to reach the default inverse-transform sampler.
	private struct Identity: ContinuousDistribution, Sendable {
		typealias T = NotBinary

		func pdf(_ x: NotBinary) -> NotBinary { NotBinary(1.0) }
		func cdf(_ x: NotBinary) -> NotBinary { x }
		func quantile(_ p: NotBinary) -> NotBinary { p }
	}

	@Test("A non-binary distribution inherits inverse-transform sampling")
	func inheritedSampler() {
		var first = DeterministicRNG(seed: 7)
		var second = DeterministicRNG(seed: 7)
		let distribution = Identity()
		let drawn: NotBinary = distribution.next(using: &first)
		let uniform: Double = Double.openUnitRandom(using: &second)
		let drawnBits = drawn.value.bitPattern
		let expectedBits = uniform.bitPattern
		#expect(drawnBits == expectedBits, "drew \(drawn.value), uniform \(uniform)")
	}
}
