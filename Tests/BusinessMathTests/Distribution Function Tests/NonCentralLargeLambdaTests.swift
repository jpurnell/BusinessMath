#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// The non-central F cdf at non-centralities of 600 to 4,000, against `Fixtures/nonCentralLargeLambda.json`
/// (`Scripts/reference-fixtures/generate_noncentral_large_lambda.py`: mpmath's defining Poisson mixture at 120 digits, checked at
/// 80; every argument chosen and exactly a `Double`, nothing drawn).
///
/// The first case (`f = 6, df1 = 3, df2 = 9, lambda = 3000`) failed `DistributionAccuracyTests`' ceiling of 1e-12 on Linux
/// (Starscream, glibc, Swift 6.4.3) with 2.5e-12, and measured 7.0e-13 on macOS. Every weight of the mixture is derived from the
/// Poisson weight at the mode, which was `exp(m ln h - h - lnΓ(m + 1))`: three numbers of size 1e4 there, so the rounding of the
/// exponent, and the last bit of the platform's `lgamma`, came out of `exp` as a relative error of order 1e-12 in every weight and
/// so in the answer. It is now Loader's saddle-point form (``poissonProbability(count:mean:)``), whose exponent is of order one.
///
/// That alone left the case at 6.8e-13 on macOS and the worst at 2.5e-12: the mixture's terms below the top of the window are a
/// recurrence from one term formed directly, and with a second shape too small for Loader's beta density (`df2/2` of 33 and below in
/// `Double`) its `lnB(a, b)` was `lnΓ(a) + lnΓ(b) - lnΓ(a + b)`, two numbers of size `a ln a` (1.6e4 at `a` = 2,400). A trace of
/// `(500, 6, 40, 4000)` against mpmath showed every term off by the same -2.79e-12 from the first, the top-of-window beta right to
/// 1.7e-15 and the weights to 3e-15. That difference is now `logGammaDifferenceAtLargeShape(a:b:)`, of size `b ln a`.
@Suite("Non-central F at large non-centralities against a 40-digit reference", .timeLimit(testHangGuard))
struct NonCentralLargeLambdaTests {

	struct Case: Decodable {
		let arguments: [String]
		let value: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "nonCentralLargeLambda", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "nonCentralLargeLambda", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The relative error of `nonCentralFCDF` in `T` on one case, or a description of why there is none.
	static func relativeError<T: Real>(_ item: Case, parse: (String) -> T?) -> Result<T, Failure> {
		guard item.arguments.count == 4, let f = parse(item.arguments[0]), let df1 = Int(item.arguments[1]),
			let df2 = Int(item.arguments[2]), let lambda = parse(item.arguments[3]), let expected = parse(item.value)
		else { return .failure(Failure(text: "\(item.arguments): the case does not parse")) }
		let got: T
		do {
			got = try nonCentralFCDF(f: f, df1: df1, df2: df2, lambda: lambda)
		} catch {
			return .failure(Failure(text: "\(item.arguments): threw \(error)"))
		}
		let gap: T = got - expected
		let error: T = abs(gap) / abs(expected)
		return .success(error)
	}

	struct Failure: Error {
		let text: String
	}

	/// The largest relative error allowed in `Double`. Measured on 2026-12-22, macOS (arm64) and Linux (Starscream, x86_64, glibc,
	/// Swift 6.4.3) alike, bit for bit: worst 3.6e-14 after the change (`(90, 2, 200, 800)`); before it, worst 1.6e-12 on macOS and
	/// 2.5e-12 on Linux, nine of the twelve cases above 1e-13 on each. A power of ten above what is measured.
	static let doubleCeiling: Double = 1e-13

	/// The largest relative error allowed in `RealDecimal128`. Measured on 2026-12-22, identical on both platforms: worst 5.8e-31
	/// after the change, 1.0e-29 before it (`(6, 3, 9, 3000)`; eight of the twelve above 1e-30).
	static let decimalCeiling: String = "1e-30"

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: every case within 1e-30 of mpmath")
	@available(anyAppleOS 26.0, *)
	func decimalCases() throws {
		let cases = try Self.fixture().cases
		let ceiling: RealDecimal128 = try #require(RealDecimal128(Self.decimalCeiling))
		var failures: [String] = []
		var worst: RealDecimal128 = 0
		for item in cases {
			switch Self.relativeError(item, parse: { RealDecimal128($0) }) {
			case .success(let error):
				if error > worst { worst = error }
				if !(error <= ceiling) { failures.append("\(item.arguments): relative error \(error)") }
			case .failure(let failure):
				failures.append(failure.text)
			}
		}
		#expect(failures.isEmpty, "\(failures)")
		#expect(worst > 0, "every case exact: the fixture cannot tell a weight that moved")
	}
	#endif

	@Test("Double: every case within 1e-13 of mpmath, on every platform")
	func doubleCases() throws {
		let cases = try Self.fixture().cases
		#expect(cases.count == 12)
		#expect(cases.first?.arguments == ["6", "3", "9", "3000"])
		var failures: [String] = []
		var worst: Double = 0
		for item in cases {
			switch Self.relativeError(item, parse: { Double($0) }) {
			case .success(let error):
				worst = Swift.max(worst, error)
				if !(error <= Self.doubleCeiling) { failures.append("\(item.arguments): relative error \(error)") }
			case .failure(let failure):
				failures.append(failure.text)
			}
		}
		#expect(failures.isEmpty, "\(failures)")
		#expect(worst > 0, "every case exact: the fixture cannot tell a weight that moved")
	}
}
