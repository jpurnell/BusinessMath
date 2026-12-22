#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Testing
import TestSupport
@testable import BusinessMath

/// `DistributionMyerson` near its bounded end: what the inputs' conditioning would cost, and what the library now does instead
/// (`project/plans/DECIMAL_READINESS.md`, "Myerson").
///
/// The family sweep reported 23.4 to 23.5 digits. The experiment (`Scripts/reference-fixtures/generate_myerson_conditioning.py`,
/// mpmath at 120 digits, `Fixtures/myersonConditioning.json`) holds for each case the exact `F(x)` and `f(x)` and the
/// **condition number** `kappa`: the sum over the five inputs `x, low, mode, high, probability` of `|d ln F / d ln input|`.
/// Rounding each input, or an intermediate that is a function of them, to the type's precision `u` costs about `kappa * u`.
///
/// | Row | `1 + d` | `kappa` (cdf) | `kappa * 5e-35` | Single-word `1 + d` | Two-word `1 + d` |
/// |---|---|---|---|---|---|
/// | sweep case 382, the worst row | 1.8e-10 | 1.9e11 | 9.4e-24 | 3.8e-24 | 3.6e-32 |
///
/// The inputs are exact numerals, so only the intermediates were rounded: `1 + d` above all, formed from a rounded `d`. Since
/// 2026-12-22 it is formed in two words from the exact differences of the inputs, and what is left is the rounding of the
/// standard score `s = z ln(1 + d)/ln b` (a few units: `z`, two logarithms, two products) times the normal cdf's condition
/// number `|s phi(s)/Phi(s)|`, about `1 + s^2`. The fixture records `s`; ``twoWordInnerReachesThePrecision()`` and
/// ``doubleTwoWordInner()`` hold every case to `slack * (1 + s^2) * u`, whatever `1 + d` is. The `kappa` test stays as it was:
/// it is the looser of the two.
@Suite("Myerson conditioning near the bounded end", .timeLimit(testHangGuard))
struct MyersonConditioningTests {

	struct Case: Decodable {
		let note: String
		let inner: String
		let parameters: [String: String]
		let argument: String
		let cdf: String
		let pdf: String
		let kappaCDF: String
		let kappaPDF: String
		let standardScore: String
		let double: DoubleCase
	}

	/// The case at the nearest `Double` of each numeral, with the oracle at those exact binary values.
	struct DoubleCase: Decodable {
		let argument: String
		let parameters: [String: String]
		let cdf: String
		let pdf: String
		let standardScore: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "myersonConditioning", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "myersonConditioning", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	#if canImport(BusinessMathDecimal)
	/// The multiple of `kappa * u` a case may show: the worst of the eight cases (cdf and pdf) measures 1.49, so 4 leaves
	/// room for a different rounding and not for a lost digit; at 1 the test fails (checked).
	static let slack = "4"

	@Test("RealDecimal128: cdf and pdf are within the conditioning of the inputs")
	@available(anyAppleOS 26.0, *)
	func errorsFollowConditioning() throws {
		typealias D = RealDecimal128
		let fixture = try Self.fixture()
		#expect(fixture.cases.count == 8, "\(fixture.cases.count) cases")
		let unit = try #require(D("5e-35"))
		let slack = try #require(D(Self.slack))
		for item in fixture.cases {
			let p = item.parameters
			let low = try #require(p["low"].flatMap { D($0) })
			let mode = try #require(p["mode"].flatMap { D($0) })
			let high = try #require(p["high"].flatMap { D($0) })
			let probability = try #require(p["probability"].flatMap { D($0) })
			let x = try #require(D(item.argument))
			let distribution = try #require(DistributionMyerson<D>(low: low, mode: mode, high: high, probability: probability))
			let kappaPDF = try #require(D(item.kappaPDF))
			let expectedPDF = try #require(D(item.pdf))
			let pdfError: D = abs(distribution.pdf(x) - expectedPDF) / expectedPDF
			let pdfBudget: D = kappaPDF * unit
			#expect(pdfError <= slack * pdfBudget, "pdf \(item.note) at 1+d = \(item.inner): error \(pdfError), kappa*u \(pdfBudget)")
			// A cdf that tends to one has no relative error worth comparing and a condition number of zero.
			guard let kappaCDF = D(item.kappaCDF), kappaCDF > 1, let expectedCDF = D(item.cdf), expectedCDF < D("0.5") ?? 0 else { continue }
			let cdfError: D = abs(distribution.cdf(x) - expectedCDF) / expectedCDF
			let cdfBudget: D = kappaCDF * unit
			#expect(cdfError <= slack * cdfBudget, "cdf \(item.note) at 1+d = \(item.inner): error \(cdfError), kappa*u \(cdfBudget)")
		}
	}

	/// The multiple of `(1 + s^2) * u` a case may show with `1 + d` in two words, `u = 5e-34` (half a unit in the last place of
	/// a decimal significand that starts with a nine, the largest relative rounding of the type). Measured 2026-12-22 over the
	/// eight cases, cdf and pdf: worst 1.8 (case 382 at `1 + d` = 1e-4), at `s` from 0.29 to 53. The single-word `1 + d` fails
	/// it at every `1 + d` of 1e-4 or less, by 60 times at 1e-4 up to 2e7 times at 1e-10 (checked).
	static let twoWordSlack = "8"

	@Test("RealDecimal128: with 1 + d in two words, cdf and pdf are within the rounding of the standard score")
	@available(anyAppleOS 26.0, *)
	func twoWordInnerReachesThePrecision() throws {
		typealias D = RealDecimal128
		let fixture = try Self.fixture()
		let unit = try #require(D("5e-34"))
		let slack = try #require(D(Self.twoWordSlack))
		for item in fixture.cases {
			let p = item.parameters
			let low = try #require(p["low"].flatMap { D($0) })
			let mode = try #require(p["mode"].flatMap { D($0) })
			let high = try #require(p["high"].flatMap { D($0) })
			let probability = try #require(p["probability"].flatMap { D($0) })
			let x = try #require(D(item.argument))
			let score = try #require(D(item.standardScore))
			let distribution = try #require(DistributionMyerson<D>(low: low, mode: mode, high: high, probability: probability))
			let squared: D = score * score
			let amplification: D = 1 + squared
			let budget: D = amplification * unit
			let ceiling: D = slack * budget
			let expectedPDF = try #require(D(item.pdf))
			let pdfError: D = abs(distribution.pdf(x) - expectedPDF) / expectedPDF
			#expect(pdfError <= ceiling, "pdf \(item.note) at 1+d = \(item.inner): error \(pdfError), (1+s^2)u \(budget)")
			guard let expectedCDF = D(item.cdf), expectedCDF < D("0.5") ?? 0 else { continue }
			let cdfError: D = abs(distribution.cdf(x) - expectedCDF) / expectedCDF
			#expect(cdfError <= ceiling, "cdf \(item.note) at 1+d = \(item.inner): error \(cdfError), (1+s^2)u \(budget)")
		}
	}
	#endif

	/// The same rule in `Double`, each case at the nearest `Double` of its numerals and the oracle at those exact values:
	/// `slack * (1 + s^2) * 2^-53`. Measured 2026-12-22: worst 3.1 (case 382 at `1 + d` = 1e-6). The single-word `1 + d` was
	/// 3.6e-8 relative at the sweep's row against a ceiling of 8.1e-14, and fails every `1 + d` of 1e-2 or less (checked).
	static let doubleSlack = 8.0

	@Test("Double: with 1 + d in two words, cdf and pdf are within the rounding of the standard score")
	func doubleTwoWordInner() throws {
		let fixture = try Self.fixture()
		var compared: [String] = []
		for item in fixture.cases {
			let block = item.double
			// Case 407 at 1 + d = 1e-10 has a density of 4e-609 and a cdf of 9e-621 at the `Double` inputs: below `Double`'s
			// range, so there is nothing to compare (the decimal test covers it).
			guard let expectedValue = Double(block.pdf), expectedValue.isNormal else { continue }
			compared.append(item.inner)
			let p = block.parameters
			let low = try #require(p["low"].flatMap { Double($0) })
			let mode = try #require(p["mode"].flatMap { Double($0) })
			let high = try #require(p["high"].flatMap { Double($0) })
			let probability = try #require(p["probability"].flatMap { Double($0) })
			let x = try #require(Double(block.argument))
			let distribution = try #require(DistributionMyerson<Double>(low: low, mode: mode, high: high, probability: probability))
			let score = try #require(Double(block.standardScore))
			let squared: Double = score * score
			let budget: Double = (1 + squared) * Double.ulpOfOne / 2
			let ceiling: Double = Self.doubleSlack * budget
			let pdfError: Double = abs(distribution.pdf(x) - expectedValue) / expectedValue
			#expect(pdfError <= ceiling, "pdf \(item.note) at 1+d = \(item.inner): error \(pdfError), (1+s^2)u \(budget)")
			guard let expectedCDF = Double(block.cdf), expectedCDF < 0.5 else { continue }
			let cdfError: Double = abs(distribution.cdf(x) - expectedCDF) / expectedCDF
			#expect(cdfError <= ceiling, "cdf \(item.note) at 1+d = \(item.inner): error \(cdfError), (1+s^2)u \(budget)")
		}
		#expect(compared == ["sweep", "1e-8", "1e-6", "1e-4", "1e-2", "0.5", "1e-10"], "compared \(compared)")
	}
}
