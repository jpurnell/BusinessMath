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

	private static func agree<A: ContinuousDistribution, B: ContinuousDistribution>(
		_ other: A, _ double: B
	) where A.T == NotBinary, B.T == Double {
		for x in points {
			let density = same(other.pdf(NotBinary(x)), double.pdf(x))
			#expect(density, "pdf(\(x))")
			let cumulative = same(other.cdf(NotBinary(x)), double.cdf(x))
			#expect(cumulative, "cdf(\(x))")
		}
		for p in probabilities {
			let quantile = same(other.quantile(NotBinary(p)), double.quantile(p))
			#expect(quantile, "quantile(\(p))")
		}
		var first = DeterministicRNG(seed: 42)
		var second = DeterministicRNG(seed: 42)
		for index in 0..<50 {
			let drawn: NotBinary = other.next(using: &first)
			let expected: Double = double.next(using: &second)
			let matches = same(drawn, expected)
			#expect(matches, "draw \(index)")
		}
	}

	@Test("Normal agrees with Double, built from a standard deviation or a variance")
	func normal() {
		let mean = NotBinary(2.0)
		let spread = NotBinary(3.0)
		Self.agree(DistributionNormal(mean, spread), DistributionNormal(2.0, 3.0))
		Self.agree(DistributionNormal(mean: mean, variance: spread), DistributionNormal(mean: 2.0, variance: 3.0))
	}

	@Test("Log-normal agrees with Double, built from a standard deviation or a variance")
	func logNormal() {
		let location = NotBinary(0.5)
		let spread = NotBinary(0.4)
		Self.agree(DistributionLogNormal(location, spread), DistributionLogNormal(0.5, 0.4))
		Self.agree(DistributionLogNormal(logMean: location, logVariance: spread),
				   DistributionLogNormal(logMean: 0.5, logVariance: 0.4))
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
