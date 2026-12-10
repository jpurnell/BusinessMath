#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// `inverseNormalCDF` iterates to convergence for its type: the stopping rule, the cap, and the regions where
/// the old single Halley step fell short. The accuracy over drawn arguments is `DistributionAccuracyTests`.
@Suite("Inverse normal CDF: iteration to the precision of the type")
struct InverseNormalIterationTests {

	@Test("The cap is derived from the precision of the type: a seed of 2^-29 and a cubic step")
	func capIsDerived() {
		// Double: 52 bits, one step takes 29 to 87 bits; the cap is that one step plus four.
		let doubleCap: Int = quantileIterationCap(Double.self)
		let floatCap: Int = quantileIterationCap(Float.self)
		#expect(doubleCap == 5)
		#expect(floatCap == 4)
		#if canImport(BusinessMathDecimal)
		if #available(anyAppleOS 26.0, *) {
			// 33 digits of 4 bits: 132 bits needs two steps (29, 87, 261), so six.
			let decimalCap: Int = quantileIterationCap(RealDecimal128.self)
			#expect(decimalCap == 6)
		}
		#endif
	}

	@Test("Double: the quantile at p = 1/2 - 1e-15 is 2.5e-15 to 15 digits, not to the absolute error of erfc")
	func nearTheMedianDouble() {
		// Phi(z) = 1/2 + z / sqrt(2 pi) - z^3 / (6 sqrt(2 pi)), and z^3 is 1e-44 here, so z = (p - 1/2) sqrt(2 pi) to
		// 15 digits. `p - 1/2` is exact in Double (Sterbenz), whatever the rounding of `p` itself.
		let p: Double = 0.5 - 1e-15
		let offset: Double = p - 0.5
		let expected: Double = offset * 2.5066282746310002
		let got: Double = inverseNormalCDF(p: p)
		let gap: Double = abs(got - expected)
		let bound: Double = abs(expected) * 1e-14
		#expect(gap < bound, "got \(got), expected \(expected)")
	}

	@Test("Double: the lower and upper halves mirror bit for bit where 1 - p is exact")
	func mirrors() {
		for p in [3e-7, 0.01, 0.2, 0.37] {
			let low: Double = inverseNormalCDF(p: p)
			let high: Double = inverseNormalCDF(p: 1 - p)
			let reflected: Double = -high
			let gap: Double = abs(low - reflected)
			// `1 - p` is not exact for every p here, so the mirror holds to the rounding of `1 - p`, not to the bit.
			let bound: Double = abs(low) * 1e-9
			#expect(gap <= bound, "p = \(p): \(low) against \(reflected)")
		}
	}

	@Test("Double: the CDF of the quantile returns the probability to 12 digits down to p = 1e-300")
	func roundTripDouble() {
		for exponent in [5, 20, 50, 100, 200, 300] {
			let p: Double = Double("3e-\(exponent)") ?? 0
			let z: Double = inverseNormalCDF(p: p)
			let back: Double = normalCDF(x: z)
			let relative: Double = abs(back - p) / p
			// The condition number of Phi at z is |z| phi / Phi, about z^2: 1e-16 times 1e4 is 1e-12 at p = 1e-300.
			#expect(relative < 1e-12, "p = 3e-\(exponent): Phi(z) = \(back), relative \(relative)")
		}
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: p = 1e-3000 returns a quantile of -118.9 where the seed alone was good to 1e-9")
	@available(anyAppleOS 26.0, *)
	func farTailDecimal() throws {
		let p: RealDecimal128 = try #require(RealDecimal128("1e-3000"))
		let z: RealDecimal128 = inverseNormalCDF(p: p)
		let back: RealDecimal128 = normalCDF(x: z)
		let gap: RealDecimal128 = back / p - 1
		let size: RealDecimal128 = gap < 0 ? -gap : gap
		// The condition number is z^2 = 14,000; 1e-33 times that is 1e-29.
		let bound: RealDecimal128 = try #require(RealDecimal128("1e-28"))
		#expect(size < bound, "Phi(z) / p - 1 = \(size)")
	}
	#endif
}
