#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// `DistributionPearson6.quantile` in the upper tail, against `Fixtures/pearson6Tails.json`
/// (`Scripts/reference-fixtures/generate_pearson6_tails.py`, mpmath at 120 digits, committed; the parameter sets are
/// the failing cases of the seeded family sweep).
///
/// The quantile is `beta * z / (1 - z)` for `z = I⁻¹(p; α₁, α₂)`. For `p` within `1e-9` of one, `z` is within rounding
/// of one, so `1 - z` kept 0 digits (infinity when it rounded to zero: 27 of 100 cases with both shapes in
/// `[0.05, 0.3)`) and for shapes near one it kept `1 - z` to a relative error of 1.9e-9. The fix inverts the
/// *complementary* beta, `w = I⁻¹(1 - p; α₂, α₁)`, which is `1 - z` held directly.
@Suite("Pearson VI quantile in the upper tail", .timeLimit(testHangGuard))
struct Pearson6TailTests {

	struct Case: Decodable {
		let note: String
		let precision: String
		let beta: String
		let alpha1: String
		let alpha2: String
		let p: String
		let quantile: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "pearson6Tails", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "pearson6Tails", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The relative error of `got` against `expected`, or infinity when `got` is not a finite number.
	static func relativeError<T: Real>(got: T, expected: T) -> T {
		guard got.isFinite else { return T.infinity }
		let gap: T = got - expected
		let size: T = abs(gap)
		return size / abs(expected)
	}

	static func doubleErrors(_ fixture: Fixture) -> [(note: String, error: Double)] {
		var errors: [(note: String, error: Double)] = []
		for item in fixture.cases where item.precision == "double" {
			guard let beta = Double(item.beta), let a1 = Double(item.alpha1), let a2 = Double(item.alpha2),
				let p = Double(item.p), let expected = Double(item.quantile),
				let distribution = DistributionPearson6<Double>(alpha1: a1, alpha2: a2, beta: beta) else {
				errors.append((item.note, Double.infinity))
				continue
			}
			let got: Double = distribution.quantile(p)
			errors.append((item.note, relativeError(got: got, expected: expected)))
		}
		return errors
	}

	@Test("Double: every fixture quantile is finite and within the measured ceiling")
	func doubleQuantiles() throws {
		let fixture = try Self.fixture()
		let errors = Self.doubleErrors(fixture)
		#expect(errors.count >= 6, "\(errors.count) Double cases")
		// Measured after the fix: worst 5.3e-14 (alpha2 = 0.053: the beta inverse amplifies by 1/alpha2). Before it, four
		// cases were infinite and none of the others was within 1e-9.
		let ceiling: Double = 1e-13
		for item in errors {
			#expect(item.error <= ceiling, "\(item.note): relative error \(item.error)")
		}
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: every fixture quantile is finite and within the measured ceiling")
	@available(anyAppleOS 26.0, *)
	func decimalQuantiles() throws {
		typealias D = RealDecimal128
		let fixture = try Self.fixture()
		var checked = 0
		// Measured after the fix: worst 2.6e-32. Before it, five cases were infinite, one was 6.8e-11 and one 1.9e-9 off.
		let ceiling: D = try #require(D("1e-31"))
		for item in fixture.cases where item.precision == "decimal" {
			let beta = try #require(D(item.beta)), a1 = try #require(D(item.alpha1)), a2 = try #require(D(item.alpha2))
			let p = try #require(D(item.p)), expected = try #require(D(item.quantile))
			let distribution = try #require(DistributionPearson6<D>(alpha1: a1, alpha2: a2, beta: beta))
			let got: D = distribution.quantile(p)
			let error: D = Self.relativeError(got: got, expected: expected)
			#expect(error <= ceiling, "\(item.note): relative error \(error)")
			checked += 1
		}
		#expect(checked >= 10, "\(checked) decimal cases")
	}
	#endif
}
