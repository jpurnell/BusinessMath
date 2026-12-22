#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// Calibration to bond prices that were generated exactly from known parameters, against `Fixtures/nelsonSiegelCalibration.json`
/// (`Scripts/reference-fixtures/generate_nelson_siegel_calibration.py`: the pricing rule written out in mpmath at 60 digits, prices to 50).
/// The fit has an exact answer, the generating parameters with a residual of zero, so the error of each fitted parameter is
/// `|fitted - generating|` and nothing else.
@Suite("Nelson-Siegel calibration recovers the parameters that generated the prices")
struct NelsonSiegelCalibrationAccuracyTests {

	struct BondCase: Decodable {
		let maturity: String
		let couponRate: String
		let faceValue: String
		let frequency: Int
		let marketPrice: String
	}

	struct Case: Decodable {
		let name: String
		let beta0: String
		let beta1: String
		let beta2: String
		let lambda: String
		let bonds: [BondCase]
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "nelsonSiegelCalibration", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "nelsonSiegelCalibration", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The largest error of a fitted parameter against the generating one, over every case, and how many cases ran.
	static func worstError<T: Real & Sendable & Codable>(_ read: (String) -> T?, tolerance: T) throws -> (worst: T, cases: Int) {
		var worst: T = 0
		var ran = 0
		for item in try fixture().cases {
			guard let b0 = read(item.beta0), let b1 = read(item.beta1), let b2 = read(item.beta2), let lambda = read(item.lambda) else {
				Issue.record("\(item.name): the parameters did not read")
				continue
			}
			var bonds: [BondMarketData<T>] = []
			for bond in item.bonds {
				guard let maturity = read(bond.maturity), let coupon = read(bond.couponRate), let face = read(bond.faceValue), let price = read(bond.marketPrice) else {
					Issue.record("\(item.name): a bond did not read")
					continue
				}
				bonds.append(BondMarketData(maturity: maturity, couponRate: coupon, faceValue: face, marketPrice: price, frequency: bond.frequency))
			}
			let result = try NelsonSiegelYieldCurve<T>.calibrateWithDiagnostics(to: bonds, fixedLambda: lambda, tolerance: tolerance)
			let fitted = result.curve.parameters
			for (got, expected) in [(fitted.beta0, b0), (fitted.beta1, b1), (fitted.beta2, b2)] {
				let error: T = abs(got - expected)
				if !(error <= worst) { worst = error }
			}
			ran += 1
		}
		return (worst, ran)
	}

	@Test("Double: the fitted parameters are the generating parameters to 1e-14 (L-BFGS alone reached 7.8e-10)", .timeLimit(testHangGuard))
	func doubleRecovery() throws {
		let outcome = try Self.worstError({ Double($0) }, tolerance: 1e-6)
		#expect(outcome.cases == 2)
		#expect(outcome.worst < 1e-14, "worst parameter error \(outcome.worst)")
	}

	#if canImport(BusinessMathDecimal)
	@available(anyAppleOS 26.0, *)
	@Test("RealDecimal128: the fitted parameters are the generating parameters to 30 digits", .timeLimit(testHangGuard))
	func decimalRecovery() throws {
		typealias D = RealDecimal128
		let tolerance: D = try #require(D("1e-30"))
		let bound: D = try #require(D("1e-30"))
		let outcome = try Self.worstError({ D($0) }, tolerance: tolerance)
		#expect(outcome.cases == 2)
		#expect(outcome.worst < bound, "worst parameter error \(outcome.worst)")
	}
	#endif
}
