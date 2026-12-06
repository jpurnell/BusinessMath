import Foundation
import Testing
import Numerics
@testable import BusinessMath

/// `DistributionNormal` and `DistributionLogNormal` over a number type other than `Double`.
///
/// `NotBinary` forwards to `Double`, so every answer must equal the `Double` type's answer
/// bit for bit. `Float` shows the types compute in their own precision.
@Suite("Generic normal and log-normal distributions")
struct NotBinaryDistributionTests {

	private static let points: [Double] = [-3, 0, 0.5, 1, 3.5, 10]
	private static let probabilities: [Double] = [0.001, 0.25, 0.5, 0.75, 0.999]

	private static func same(_ other: NotBinary, _ double: Double) -> Bool {
		other.value.bitPattern == double.bitPattern
	}

	/// Every call whose answer differs between the two distributions.
	private static func disagreements<A: ContinuousDistribution, B: ContinuousDistribution>(
		_ other: A, _ double: B
	) -> [String] where A.T == NotBinary, B.T == Double {
		var found: [String] = []
		for x in points {
			if !same(other.pdf(NotBinary(x)), double.pdf(x)) { found.append("pdf(\(x))") }
			if !same(other.cdf(NotBinary(x)), double.cdf(x)) { found.append("cdf(\(x))") }
		}
		for p in probabilities where !same(other.quantile(NotBinary(p)), double.quantile(p)) {
			found.append("quantile(\(p))")
		}
		var first = DeterministicRNG(seed: 42)
		var second = DeterministicRNG(seed: 42)
		for index in 0..<50 {
			let drawn: NotBinary = other.next(using: &first)
			let expected: Double = double.next(using: &second)
			if !same(drawn, expected) { found.append("draw \(index)") }
		}
		return found
	}

	@Test("Normal agrees with Double, built from a standard deviation or a variance")
	func normal() {
		let mean = NotBinary(2.0)
		let spread = NotBinary(3.0)
		let deviation = Self.disagreements(DistributionNormal(mean, spread), DistributionNormal(2.0, 3.0))
		#expect(deviation == [])
		let variance = Self.disagreements(DistributionNormal(mean: mean, variance: spread),
										  DistributionNormal(mean: 2.0, variance: 3.0))
		#expect(variance == [])
	}

	@Test("Log-normal agrees with Double, built from a standard deviation or a variance")
	func logNormal() {
		let location = NotBinary(0.5)
		let spread = NotBinary(0.4)
		let deviation = Self.disagreements(DistributionLogNormal(location, spread), DistributionLogNormal(0.5, 0.4))
		#expect(deviation == [])
		let variance = Self.disagreements(DistributionLogNormal(logMean: location, logVariance: spread),
										  DistributionLogNormal(logMean: 0.5, logVariance: 0.4))
		#expect(variance == [])
	}

	@Test("Uniform agrees with Double")
	func uniform() {
		let forward = Self.disagreements(DistributionUniform(NotBinary(2), NotBinary(5)), DistributionUniform(2.0, 5.0))
		#expect(forward == [])
		let reversed = Self.disagreements(DistributionUniform(NotBinary(5), NotBinary(2)), DistributionUniform(5.0, 2.0))
		#expect(reversed == [])
	}

	@Test("Triangular agrees with Double, with the mode inside and at either end")
	func triangular() {
		let inside = Self.disagreements(
			DistributionTriangular(low: NotBinary(2), high: NotBinary(9), base: NotBinary(4)),
			DistributionTriangular(low: 2.0, high: 9.0, base: 4.0))
		#expect(inside == [])
		let atLow = Self.disagreements(
			DistributionTriangular(low: NotBinary(2), high: NotBinary(9), base: NotBinary(2)),
			DistributionTriangular(low: 2.0, high: 9.0, base: 2.0))
		#expect(atLow == [])
		let atHigh = Self.disagreements(
			DistributionTriangular(low: NotBinary(2), high: NotBinary(9), base: NotBinary(9)),
			DistributionTriangular(low: 2.0, high: 9.0, base: 9.0))
		#expect(atHigh == [])
	}

	@Test("Exponential agrees with Double")
	func exponential() {
		let found = Self.disagreements(DistributionExponential(NotBinary(2.5)), DistributionExponential(2.5))
		#expect(found == [])
	}

	@Test("Pareto agrees with Double")
	func pareto() {
		let found = Self.disagreements(DistributionPareto(scale: NotBinary(2), shape: NotBinary(1.5)),
									   DistributionPareto(scale: 2.0, shape: 1.5))
		#expect(found == [])
	}

	@Test("Weibull agrees with Double, including shape one")
	func weibull() {
		let curved = Self.disagreements(DistributionWeibull(shape: NotBinary(1.5), scale: NotBinary(2)),
										DistributionWeibull(shape: 1.5, scale: 2.0))
		#expect(curved == [])
		let flat = Self.disagreements(DistributionWeibull(shape: NotBinary(1), scale: NotBinary(2)),
									  DistributionWeibull(shape: 1.0, scale: 2.0))
		#expect(flat == [])
	}

	@Test("A Float distribution answers in Float")
	func float() {
		let mean: Float = 2
		let distribution = DistributionNormal(mean, 3)
		let median: Float = distribution.quantile(0.5)
		let medianBits = median.bitPattern
		let meanBits = mean.bitPattern
		#expect(medianBits == meanBits, "median \(median)")
	}

	@Test("Integer literals alone still give a Double distribution")
	func literals() {
		let distribution = DistributionNormal(0, 1)
		let typed: DistributionNormal<Double> = distribution
		let draw: Double = typed.quantile(0.5)
		let drawBits = draw.bitPattern
		let zeroBits = Double(0).bitPattern
		#expect(drawBits == zeroBits, "median \(draw)")
	}
}
