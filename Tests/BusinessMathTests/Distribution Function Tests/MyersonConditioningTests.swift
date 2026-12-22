#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Testing
import TestSupport
@testable import BusinessMath

/// `DistributionMyerson` near its bounded end is **conditioning, measured**: the error of the cdf and pdf there is what
/// a 34-digit type must carry, not a defect (`project/plans/DECIMAL_READINESS.md`, "Myerson").
///
/// The family sweep reported 23.4 to 23.5 digits and the diagnosis was made from the code. This is the experiment
/// (`Scripts/reference-fixtures/generate_myerson_conditioning.py`, mpmath at 120 digits, `Fixtures/myersonConditioning.json`).
/// For each case the fixture holds the exact `F(x)` and `f(x)` and the **condition number** `kappa`: the sum over the five
/// inputs `x, low, mode, high, probability` of `|d ln F / d ln input|`. A computation that rounds each input to the
/// type's precision `u` returns an answer off by about `kappa * u`, however it is written, because the rounded inputs are
/// the inputs of a different problem whose answer is that far from this one's.
///
/// | Row | `1 + d` | `kappa` (cdf) | `kappa * 5e-35` | Measured |
/// |---|---|---|---|---|
/// | sweep case 382, the worst row | 1.8e-10 | 1.9e11 | 9.4e-24 | 3.8e-24 (0.4 of `kappa * u`; the worst of all 8 cases is 1.49 of it) |
///
/// The ceiling of each case is therefore `slack * kappa * u` with `u = 5e-35` (half a unit in the last place of a
/// decimal significand that starts with a one) and `slack` a stated multiple. A run that loses a digit more than the
/// conditioning allows fails; a ceiling is not chosen to fit.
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
	#endif
}
