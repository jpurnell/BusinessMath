#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// `DistributionNegativeBinomial.pmf` against `Fixtures/negativeBinomialPMF.json`
/// (`Scripts/reference-fixtures/generate_negative_binomial_pmf.py`: the definition in mpmath at 100 digits, checked at 70; waits
/// for 1 to 4,000 successes, probabilities from 2^-9 to 1 - 2^-9 that are exactly a `Double`, counts from 0 to 100,000).
///
/// Until 2026-12-25 the probability was `exp(ln C + s ln p + k ln(1 - p))`, three logarithms whose sum is right only to the size of
/// the largest: 12.9 units in the last place of `Double` at `(3, 0.4, 8)`, found by
/// `Scripts/reference-fixtures/check_rerecorded_values.py` in a pinned row, and on this fixture a relative error of 2.7e-10 at
/// `(150, 2^-9, 100000)` in `Double` and 3.7e-28 at `(17, 0.0625, 100000)` in `RealDecimal128`. It is now the step term of the
/// incomplete beta's recurrence (`negativeBinomialProbability`).
@Suite("The negative binomial's probability against a 40-digit reference", .timeLimit(testHangGuard))
struct NegativeBinomialPMFTests {

	struct Case: Decodable {
		let arguments: [String]
		let value: String
		/// `true` where the value is under 1e-290: compared in `RealDecimal128` only.
		let belowDouble: Bool?
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	struct Measurement<T: Real> {
		var worst: T
		var worstArguments: [String]
		var failures: [String]
		var cases: Int
	}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "negativeBinomialPMF", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "negativeBinomialPMF", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	static func measure<T: Real & Sendable>(ceiling: T, skipBelowDouble: Bool, parse: (String) -> T?) throws -> Measurement<T> {
		var measurement = Measurement<T>(worst: T.zero, worstArguments: [], failures: [], cases: 0)
		for item in try fixture().cases {
			if skipBelowDouble, item.belowDouble == true { continue }
			measurement.cases += 1
			guard item.arguments.count == 3, let successes = Int(item.arguments[0]), let p = parse(item.arguments[1]),
				let count = Int(item.arguments[2]), let expected = parse(item.value),
				let distribution = DistributionNegativeBinomial<T>(successes: successes, p: p) else {
				measurement.failures.append("\(item.arguments): unreadable")
				continue
			}
			let got: T = distribution.pmf(count)
			let gap: T = got - expected
			guard !gap.isNaN else {
				measurement.failures.append("\(item.arguments): answered \(got)")
				continue
			}
			let relative: T = abs(gap) / abs(expected)
			if relative > measurement.worst {
				measurement.worst = relative
				measurement.worstArguments = item.arguments
			}
			if !(relative <= ceiling) { measurement.failures.append("\(item.arguments): \(relative)") }
		}
		return measurement
	}

	/// The largest relative error allowed in `Double`: twice the 1.58e-16 measured at `(1, 0.25, 300)` on arm64 macOS.
	static let doubleCeiling: Double = 3.2e-16

	/// The largest relative error allowed in `RealDecimal128`: twice the 9.73e-34 measured at `(2, 0.40625, 20)`.
	static let decimalCeiling: String = "2e-33"

	@Test("Double: every case within its ceiling of mpmath")
	func doubleCases() throws {
		let measured = try Self.measure(ceiling: Self.doubleCeiling, skipBelowDouble: true, parse: { Double($0) })
		#expect(measured.cases == 354, "\(measured.cases) Double cases")
		#expect(measured.failures.isEmpty, "\(measured.failures.count) over the ceiling, worst \(measured.worst) at \(measured.worstArguments)")
		guard measured.worst > 0 else { return }
		let floor: Double = Self.doubleCeiling / 10
		#expect(measured.worst >= floor, "worst \(measured.worst) at \(measured.worstArguments) is far below its ceiling")
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: every case within its ceiling of mpmath")
	@available(anyAppleOS 26.0, *)
	func decimalCases() throws {
		let ceiling: RealDecimal128 = try #require(RealDecimal128(Self.decimalCeiling))
		let measured = try Self.measure(ceiling: ceiling, skipBelowDouble: false, parse: { RealDecimal128($0) })
		#expect(measured.cases == 435, "\(measured.cases) decimal cases")
		#expect(measured.failures.isEmpty, "\(measured.failures.count) over the ceiling, worst \(measured.worst) at \(measured.worstArguments)")
		guard measured.worst > 0 else { return }
		let floor: RealDecimal128 = ceiling / 10
		#expect(measured.worst >= floor, "worst \(measured.worst) at \(measured.worstArguments) is far below its ceiling")
	}
	#endif
}
