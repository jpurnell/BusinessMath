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

	struct CDFCase: Decodable {
		let note: String
		let precision: String
		let beta: String
		let alpha1: String
		let alpha2: String
		let x: String
		let cdf: String
		let survival: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
		let cdfCases: [CDFCase]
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

	/// `|got - expected|` in units of `T.ulpOfOne`. The survival `1 - cdf` is judged this way and not relatively: the cdf is
	/// a number near one, which holds an absolute error of an epsilon whatever the survival is, so a survival of `1e-14`
	/// cannot be read from it to better than a relative `epsilon / 1e-14`.
	static func ulpError<T: Real>(got: T, expected: T) -> T {
		guard got.isFinite, T.ulpOfOne > 0 else { return T.infinity }
		let gap: T = got - expected
		let size: T = abs(gap)
		return size / T.ulpOfOne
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

	/// The worst relative error of the cdf and of the survival `1 - cdf` over the `Double` cdf cases, with the case.
	static func doubleCDFErrors(_ fixture: Fixture) -> [(note: String, x: String, cdf: Double, survival: Double)] {
		var errors: [(note: String, x: String, cdf: Double, survival: Double)] = []
		for item in fixture.cdfCases where item.precision == "double" {
			guard let beta = Double(item.beta), let a1 = Double(item.alpha1), let a2 = Double(item.alpha2),
				let x = Double(item.x), let cdf = Double(item.cdf), let survival = Double(item.survival),
				let distribution = DistributionPearson6<Double>(alpha1: a1, alpha2: a2, beta: beta) else {
				errors.append((item.note, item.x, Double.infinity, Double.infinity))
				continue
			}
			let got: Double = distribution.cdf(x)
			let gotSurvival: Double = 1 - got
			errors.append((item.note, item.x, relativeError(got: got, expected: cdf),
						   ulpError(got: gotSurvival, expected: survival)))
		}
		return errors
	}

	@Test("Double: the upper-tail cdf and its survival 1 - cdf are within the measured ceilings")
	func doubleUpperTailCDF() throws {
		let fixture = try Self.fixture()
		let errors = Self.doubleCDFErrors(fixture)
		#expect(errors.count >= 12, "\(errors.count) Double cdf cases")
		// Measured after the fix: worst cdf relative error 9.6e-16 (the cdf is a number near one: a few epsilons), worst
		// survival `1 - cdf` error 1.5 epsilons. Before it, the cdf was returned as 1 wherever `y / (1 + y)` rounded to
		// one: a survival of zero where it is 1e-8 (x = 1e100, 1e170) and a cdf relative error of 8.6e-2 at x = 1e20.
		let cdfCeiling: Double = 1.2e-15
		let survivalCeiling: Double = 2
		for item in errors {
			#expect(item.cdf <= cdfCeiling, "\(item.note) x = \(item.x): cdf relative error \(item.cdf)")
			#expect(item.survival <= survivalCeiling, "\(item.note) x = \(item.x): survival error in epsilons \(item.survival)")
		}
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: the upper-tail cdf and its survival 1 - cdf are within the measured ceilings")
	@available(anyAppleOS 26.0, *)
	func decimalUpperTailCDF() throws {
		typealias D = RealDecimal128
		let fixture = try Self.fixture()
		var checked = 0
		// Measured after the fix: worst cdf relative error 6.8e-34, worst survival `1 - cdf` error 1.25 epsilons. Before it,
		// the cdf was 1 for `y` beyond 1e34: a survival of zero where it is 1e-8 (x = 1e100, 1e170), and a cdf relative
		// error of 7.5e-3 at x = 1e40.
		let cdfCeiling: D = try #require(D("1e-33"))
		let survivalCeiling: D = try #require(D("2"))
		for item in fixture.cdfCases where item.precision == "decimal" {
			let beta = try #require(D(item.beta)), a1 = try #require(D(item.alpha1)), a2 = try #require(D(item.alpha2))
			let x = try #require(D(item.x)), cdf = try #require(D(item.cdf)), survival = try #require(D(item.survival))
			let distribution = try #require(DistributionPearson6<D>(alpha1: a1, alpha2: a2, beta: beta))
			let got: D = distribution.cdf(x)
			let gotSurvival: D = 1 - got
			let cdfError: D = Self.relativeError(got: got, expected: cdf)
			let survivalError: D = Self.ulpError(got: gotSurvival, expected: survival)
			#expect(cdfError <= cdfCeiling, "\(item.note) x = \(item.x): cdf relative error \(cdfError)")
			#expect(survivalError <= survivalCeiling, "\(item.note) x = \(item.x): survival error in epsilons \(survivalError)")
			checked += 1
		}
		#expect(checked >= 12, "\(checked) decimal cdf cases")
	}
	#endif
}
