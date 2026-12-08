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

	/// Every call whose answer differs between two discrete distributions.
	private static func discreteDisagreements<A: DiscreteDistribution, B: DiscreteDistribution>(
		_ other: A, _ double: B
	) -> [String] where A.T == NotBinary, B.T == Double {
		var found: [String] = []
		for k in [-5, 0, 1, 2, 3, 7, 20, 1000] {
			if !same(other.pmf(k), double.pmf(k)) { found.append("pmf(\(k))") }
			if !same(other.cdf(k), double.cdf(k)) { found.append("cdf(\(k))") }
		}
		for q in [-1.0, 0, 1e-12, 0.25, 0.5, 0.75, 0.999, 1, 2] where other.quantile(NotBinary(q)) != double.quantile(q) {
			found.append("quantile(\(q))")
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

	@Test("Gamma agrees with Double: whole shape, fractional shape, shape below one, scale form")
	func gamma() throws {
		let whole = Self.disagreements(DistributionGamma(r: 3, λ: NotBinary(2)), DistributionGamma(r: 3, λ: 2.0))
		#expect(whole == [])
		let fractional = Self.disagreements(
			try #require(DistributionGamma(shape: NotBinary(3.7), rate: NotBinary(0.8))),
			try #require(DistributionGamma(shape: 3.7, rate: 0.8)))
		#expect(fractional == [])
		let small = Self.disagreements(
			try #require(DistributionGamma(shape: NotBinary(0.5), rate: NotBinary(1.5))),
			try #require(DistributionGamma(shape: 0.5, rate: 1.5)))
		#expect(small == [])
		let byScale = Self.disagreements(
			try #require(DistributionGamma(shape: NotBinary(2.5), scale: NotBinary(4))),
			try #require(DistributionGamma(shape: 2.5, scale: 4.0)))
		#expect(byScale == [])
	}

	@Test("Beta agrees with Double, including shapes below one and equal to one")
	func beta() {
		let skewed = Self.disagreements(DistributionBeta(alpha: NotBinary(2), beta: NotBinary(5)),
										DistributionBeta(alpha: 2.0, beta: 5.0))
		#expect(skewed == [])
		let uShaped = Self.disagreements(DistributionBeta(alpha: NotBinary(0.5), beta: NotBinary(0.5)),
										 DistributionBeta(alpha: 0.5, beta: 0.5))
		#expect(uShaped == [])
		let flat = Self.disagreements(DistributionBeta(alpha: NotBinary(1), beta: NotBinary(1)),
									  DistributionBeta(alpha: 1.0, beta: 1.0))
		#expect(flat == [])
		let wide = Self.disagreements(DistributionBeta(alpha: NotBinary(20), beta: NotBinary(30)),
									  DistributionBeta(alpha: 20.0, beta: 30.0))
		#expect(wide == [])
	}

	@Test("PERT agrees with Double: central, skewed either way, and a non-default lambda")
	func pert() throws {
		let central = Self.disagreements(
			try #require(DistributionPert(min: NotBinary(0), likely: NotBinary(5), max: NotBinary(10))),
			try #require(DistributionPert(min: 0.0, likely: 5.0, max: 10.0)))
		#expect(central == [])
		let low = Self.disagreements(
			try #require(DistributionPert(min: NotBinary(0), likely: NotBinary(1), max: NotBinary(10))),
			try #require(DistributionPert(min: 0.0, likely: 1.0, max: 10.0)))
		#expect(low == [])
		let high = Self.disagreements(
			try #require(DistributionPert(min: NotBinary(0), likely: NotBinary(9), max: NotBinary(10))),
			try #require(DistributionPert(min: 0.0, likely: 9.0, max: 10.0)))
		#expect(high == [])
		let sharper = Self.disagreements(
			try #require(DistributionPert(min: NotBinary(0), likely: NotBinary(3), max: NotBinary(10), lambda: NotBinary(6))),
			try #require(DistributionPert(min: 0.0, likely: 3.0, max: 10.0, lambda: 6.0)))
		#expect(sharper == [])
	}

	@Test("PERT keeps its shapes and mean in the number type, and refuses what Double refuses")
	func pertShapes() throws {
		let inFloat = try #require(DistributionPert(min: Float(4), likely: Float(6), max: Float(16)))
		let inDouble = try #require(DistributionPert(min: 4.0, likely: 6.0, max: 16.0))
		let floatAlpha: Float = inFloat.alpha
		let floatMean: Float = inFloat.mean
		let alphaGap: Double = abs(Double(floatAlpha) - inDouble.alpha)
		let meanGap: Double = abs(Double(floatMean) - inDouble.mean)
		#expect(alphaGap < 1e-6, "alpha gap \(alphaGap)")
		#expect(meanGap < 1e-6, "mean gap \(meanGap)")
		let reversed = DistributionPert(min: Float(16), likely: Float(6), max: Float(4))
		let badLambda = DistributionPert(min: Float(4), likely: Float(6), max: Float(16), lambda: Float(0))
		#expect(reversed == nil)
		#expect(badLambda == nil)
	}

	@Test("Rayleigh agrees with Double, including a zero scale")
	func rayleigh() {
		let found = Self.disagreements(DistributionRayleigh(scale: NotBinary(2)), DistributionRayleigh(scale: 2.0))
		#expect(found == [])
		let degenerate = Self.disagreements(DistributionRayleigh(scale: NotBinary(0)), DistributionRayleigh(scale: 0.0))
		#expect(degenerate == [])
	}

	@Test("Logistic agrees with Double, from a standard deviation, a variance, or no spread")
	func logistic() {
		let deviation = Self.disagreements(DistributionLogistic(NotBinary(2), NotBinary(3)), DistributionLogistic(2.0, 3.0))
		#expect(deviation == [])
		let variance = Self.disagreements(DistributionLogistic(mean: NotBinary(2), variance: NotBinary(9)),
										  DistributionLogistic(mean: 2.0, variance: 9.0))
		#expect(variance == [])
		let flat = Self.disagreements(DistributionLogistic(NotBinary(2), NotBinary(0)), DistributionLogistic(2.0, 0.0))
		#expect(flat == [])
	}

	@Test("Kumaraswamy agrees with Double, with shapes above, at and below one")
	func kumaraswamy() throws {
		let curved = Self.disagreements(
			try #require(DistributionKumaraswamy(shape1: NotBinary(2), shape2: NotBinary(3), min: NotBinary(0), max: NotBinary(10))),
			try #require(DistributionKumaraswamy(shape1: 2.0, shape2: 3.0, min: 0.0, max: 10.0)))
		#expect(curved == [])
		let flat = Self.disagreements(
			try #require(DistributionKumaraswamy(shape1: NotBinary(1), shape2: NotBinary(1), min: NotBinary(0), max: NotBinary(10))),
			try #require(DistributionKumaraswamy(shape1: 1.0, shape2: 1.0, min: 0.0, max: 10.0)))
		#expect(flat == [])
		let uShaped = Self.disagreements(
			try #require(DistributionKumaraswamy(shape1: NotBinary(0.5), shape2: NotBinary(0.5), min: NotBinary(0), max: NotBinary(10))),
			try #require(DistributionKumaraswamy(shape1: 0.5, shape2: 0.5, min: 0.0, max: 10.0)))
		#expect(uShaped == [])
	}

	@Test("Hyperbolic secant agrees with Double")
	func hyperbolicSecant() throws {
		let found = Self.disagreements(
			try #require(DistributionHypSecant(loc: NotBinary(3), scale: NotBinary(2))),
			try #require(DistributionHypSecant(loc: 3.0, scale: 2.0)))
		#expect(found == [])
	}

	@Test("Double triangular agrees with Double")
	func doubleTriangular() throws {
		let found = Self.disagreements(
			try #require(DistributionDoubleTriangular(min: NotBinary(0), likely: NotBinary(4), max: NotBinary(10), p: NotBinary(0.7))),
			try #require(DistributionDoubleTriangular(min: 0.0, likely: 4.0, max: 10.0, p: 0.7)))
		#expect(found == [])
	}

	@Test("Geometric agrees with Double, including a certain success and a tiny probability")
	func geometric() throws {
		let ordinary = Self.discreteDisagreements(try #require(DistributionGeometric(NotBinary(0.3))),
												  try #require(DistributionGeometric(0.3)))
		#expect(ordinary == [])
		let certain = Self.discreteDisagreements(try #require(DistributionGeometric(NotBinary(1))),
												 try #require(DistributionGeometric(1.0)))
		#expect(certain == [])
		let tiny = Self.discreteDisagreements(try #require(DistributionGeometric(NotBinary(1e-17))),
											  try #require(DistributionGeometric(1e-17)))
		#expect(tiny == [])
	}

	@Test("Float gamma and beta quantiles stay within Float's accuracy of the Double answer")
	func floatAccuracy() throws {
		let gammaFloat = try #require(DistributionGamma(shape: Float(3.7), rate: Float(0.8)))
		let gammaDouble = try #require(DistributionGamma(shape: 3.7, rate: 0.8))
		let betaFloat = DistributionBeta(alpha: Float(2), beta: Float(5))
		let betaDouble = DistributionBeta(alpha: 2.0, beta: 5.0)
		var worst = 0.0
		for p in [0.05, 0.25, 0.5, 0.75, 0.95] {
			let gf: Float = gammaFloat.quantile(Float(p))
			let gd: Double = gammaDouble.quantile(p)
			let bf: Float = betaFloat.quantile(Float(p))
			let bd: Double = betaDouble.quantile(p)
			let gammaGap: Double = abs(Double(gf) - gd) / gd
			let betaGap: Double = abs(Double(bf) - bd) / bd
			worst = max(worst, max(gammaGap, betaGap))
		}
		#expect(worst < 1e-5, "worst relative gap \(worst)")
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
