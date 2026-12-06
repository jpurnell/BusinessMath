import Foundation
import Testing
import Numerics
@testable import BusinessMath

/// The triangular sampler once rounded its uniform down to a millionth before using it, so it
/// could return at most about a million distinct values and none finer than 1e-6 of the range.
@Suite("Triangular sampler resolution")
struct TriangularResolutionTests {

	@Test("A uniform finer than a millionth changes the answer, left of the mode")
	func leftOfMode() {
		let seed = 0.1234567
		let drawn: Double = triangularDistribution(low: 0, high: 10, base: 5, seed)
		// Inverse CDF left of the mode: a + sqrt(u (b - a)(c - a)).
		let product = seed * 10 * 5
		let expected = product.squareRoot()
		let gap = abs(drawn - expected)
		#expect(gap < 1e-12, "drew \(drawn), expected \(expected)")
	}

	@Test("A uniform finer than a millionth changes the answer, right of the mode")
	func rightOfMode() {
		let seed = 0.7654321
		let drawn: Double = triangularDistribution(low: 0, high: 10, base: 5, seed)
		// Inverse CDF right of the mode: b - sqrt((1 - u)(b - a)(b - c)).
		let product = (1 - seed) * 10 * 5
		let expected = 10 - product.squareRoot()
		let gap = abs(drawn - expected)
		#expect(gap < 1e-12, "drew \(drawn), expected \(expected)")
	}

	@Test("A uniform below a millionth no longer collapses to the lower bound")
	func belowTheOldGrid() {
		let drawn: Double = triangularDistribution(low: 0, high: 10, base: 5, 4e-7)
		#expect(drawn > 0, "drew \(drawn)")
	}

	@Test("The sampler agrees with the quantile function at the same point")
	func agreesWithQuantile() {
		let distribution = DistributionTriangular(low: 2, high: 9, base: 4)
		let seed = 0.3141592
		let drawn: Double = triangularDistribution(low: 2, high: 9, base: 4, seed)
		let exact = distribution.quantile(seed)
		let gap = abs(drawn - exact)
		#expect(gap < 1e-12, "drew \(drawn), quantile \(exact)")
	}
}
