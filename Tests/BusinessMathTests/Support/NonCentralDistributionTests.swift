#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// The non-central chi-squared and t CDFs without their approximations: continuity where an approximation used to
/// take over, the limits, extreme parameters and refusal of invalid ones. The accuracy over drawn arguments is
/// `DistributionAccuracyTests`.
@Suite("Non-central chi-squared and t: no approximation thresholds")
struct NonCentralDistributionTests {

	@Test("The chi-squared CDF is continuous across lambda = 100, where a normal approximation used to take over")
	func chiSquaredContinuousAtOneHundred() throws {
		// Near the mean of the distribution (df + lambda = 103) the old normal approximation was off by about 1e-3.
		let below: Double = try nonCentralChiSquaredCDF(x: 103, df: 3, lambda: 100)
		let above: Double = try nonCentralChiSquaredCDF(x: 103, df: 3, lambda: 100.000001)
		let gap: Double = abs(below - above)
		#expect(gap < 1e-7, "P(100) = \(below), P(100.000001) = \(above)")
		#expect(below > 0.5 && below < 0.6, "the CDF at the mean is a little above one half: \(below)")
	}

	@Test("The t CDF is continuous across 200 degrees of freedom, where a normal approximation used to take over")
	func studentContinuousAtTwoHundred() throws {
		let at200: Double = try nonCentralTCDF(t: 2, df: 200, delta: 1.5)
		let at201: Double = try nonCentralTCDF(t: 2, df: 201, delta: 1.5)
		let gap: Double = abs(at200 - at201)
		// One degree of freedom out of 200 moves the CDF by about 1e-5 here; the approximation's seam was 1e-3.
		#expect(gap < 3e-5, "P(200) = \(at200), P(201) = \(at201)")
	}

	@Test("A non-centrality near zero gives the central distribution")
	func smallNonCentralityIsCentral() throws {
		let chi: Double = try nonCentralChiSquaredCDF(x: 7, df: 5, lambda: 1e-12)
		let central: Double = try chiSquaredCDF(x: 7, df: 5)
		let chiGap: Double = abs(chi - central)
		#expect(chiGap < 1e-11, "\(chi) against \(central)")
		for t in [-3.0, -0.5, 0.7, 4.0] {
			let student: Double = try nonCentralTCDF(t: t, df: 9, delta: 1e-12)
			let reference: Double = try tCDF(t: t, df: 9)
			let gap: Double = abs(student - reference)
			#expect(gap < 1e-11, "t = \(t): \(student) against \(reference)")
		}
	}

	@Test("The t CDF reflects: P(T <= t; delta) + P(T <= -t; -delta) = 1")
	func studentReflects() throws {
		for (t, df, delta) in [(1.3, 7, 0.8), (-2.2, 40, 1.9), (0.4, 300, -2.5), (6.0, 12, 5.0)] {
			let direct: Double = try nonCentralTCDF(t: t, df: df, delta: delta)
			let mirrored: Double = try nonCentralTCDF(t: -t, df: df, delta: -delta)
			let gap: Double = abs(direct + mirrored - 1)
			// The side with t < 0 and delta > 0 alternates in sign and keeps the absolute accuracy of Double times the
			// size of its terms, about 1e-14 here; see ``nonCentralTCDF(t:df:delta:)``.
			#expect(gap < 1e-13, "t = \(t), df = \(df), delta = \(delta): \(direct) + \(mirrored)")
		}
	}

	@Test("Extreme parameters return a probability instead of an approximation or an error")
	func extremeParameters() throws {
		// lambda = 2e6: the mean is 1,000,003 and the CDF there is a little above one half.
		let large: Double = try nonCentralChiSquaredCDF(x: 2_000_003, df: 3, lambda: 2_000_000)
		#expect(large > 0.5 && large < 0.52, "\(large)")
		// delta = 30 with a mid-range statistic.
		let far: Double = try nonCentralTCDF(t: 31, df: 20, delta: 30)
		#expect(far > 0.4 && far < 0.7, "\(far)")
		// A million degrees of freedom is the normal limit: P(T <= 1.5; 1) is Phi(0.5) = 0.69146...
		let limit: Double = try nonCentralTCDF(t: 1.5, df: 1_000_000, delta: 1)
		#expect(limit > 0.6914 && limit < 0.6916, "\(limit)")
	}

	@Test("Statistic at the ends: zero, and infinity")
	func ends() throws {
		let zero: Double = try nonCentralChiSquaredCDF(x: 0, df: 4, lambda: 30)
		let infinite: Double = try nonCentralChiSquaredCDF(x: .infinity, df: 4, lambda: 30)
		let low: Double = try nonCentralTCDF(t: -.infinity, df: 4, delta: 2)
		let high: Double = try nonCentralTCDF(t: .infinity, df: 4, delta: 2)
		#expect(zero.isEqual(to: 0) && infinite.isEqual(to: 1) && low.isEqual(to: 0) && high.isEqual(to: 1))
	}

	@Test("Invalid parameters are refused")
	func refusals() {
		#expect(throws: BusinessMathError.self) { _ = try nonCentralChiSquaredCDF(x: -1, df: 3, lambda: 2) }
		#expect(throws: BusinessMathError.self) { _ = try nonCentralChiSquaredCDF(x: 1, df: 0, lambda: 2) }
		#expect(throws: BusinessMathError.self) { _ = try nonCentralChiSquaredCDF(x: 1, df: 3, lambda: -2) }
		#expect(throws: BusinessMathError.self) { _ = try nonCentralChiSquaredCDF(x: 1, df: 3, lambda: .infinity) }
		#expect(throws: BusinessMathError.self) { _ = try nonCentralTCDF(t: 1, df: 0, delta: 1) }
		#expect(throws: BusinessMathError.self) { _ = try nonCentralTCDF(t: .nan, df: 3, delta: 1) }
		#expect(throws: BusinessMathError.self) { _ = try nonCentralTCDF(t: 1, df: 3, delta: .infinity) }
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: the t CDF reflects to 28 digits, and the chi-squared CDF is continuous at lambda = 100")
	@available(anyAppleOS 26.0, *)
	func decimalLimits() throws {
		let ceiling: RealDecimal128 = try #require(RealDecimal128("1e-28"))
		let t: RealDecimal128 = try #require(RealDecimal128("1.3"))
		let delta: RealDecimal128 = try #require(RealDecimal128("0.8"))
		let direct: RealDecimal128 = try nonCentralTCDF(t: t, df: 7, delta: delta)
		let mirrored: RealDecimal128 = try nonCentralTCDF(t: -t, df: 7, delta: -delta)
		let reflected: RealDecimal128 = direct + mirrored - 1
		#expect(abs(reflected) < ceiling, "\(direct) + \(mirrored)")
		let x: RealDecimal128 = 103
		let lambda: RealDecimal128 = 100
		let nudged: RealDecimal128 = try #require(RealDecimal128("100.000000000001"))
		let below: RealDecimal128 = try nonCentralChiSquaredCDF(x: x, df: 3, lambda: lambda)
		let above: RealDecimal128 = try nonCentralChiSquaredCDF(x: x, df: 3, lambda: nudged)
		let gap: RealDecimal128 = below - above
		let looser: RealDecimal128 = try #require(RealDecimal128("1e-11"))
		#expect(abs(gap) < looser, "\(below) against \(above)")
	}
	#endif
}
