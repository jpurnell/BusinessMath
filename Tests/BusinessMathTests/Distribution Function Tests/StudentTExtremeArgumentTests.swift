import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// `DistributionStudentT.pdf` and `.cdf` where `t * t` overflows, against `Fixtures/studentTExtremeArguments.json`
/// (`Scripts/reference-fixtures/generate_student_t_extreme_arguments.py`, mpmath at 120 digits, committed).
///
/// Beyond 1.3e154 the square is infinity, so the density was `exp(-infinity) = 0` and the lower tail `I_0 / 2 = 0`, where the
/// true values (`nu` near 0.05 at `t = -1e235`) are 1e-250 and 1e-12. They were invisible to the family sweep until the
/// quantile stopped returning infinity at those points (2026-12-16), and then showed as 0 digits.
@Suite("Student t density and distribution function where t squared overflows", .timeLimit(testHangGuard))
struct StudentTExtremeArgumentTests {

	struct Case: Decodable {
		let degreesOfFreedom: String
		let t: String
		let pdf: String
		let cdf: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "studentTExtremeArguments", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "studentTExtremeArguments", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	@Test("Double: the density and the lower tail at t of 1e150 to 1e300 are the true values, not 0")
	func extremeArguments() throws {
		let fixture = try Self.fixture()
		var worstPDF: Double = 0
		var worstCDF: Double = 0
		var worstNote = ""
		for item in fixture.cases {
			guard let nu = Double(item.degreesOfFreedom), let t = Double(item.t), let pdf = Double(item.pdf),
				let cdf = Double(item.cdf), let distribution = DistributionStudentT<Double>(degreesOfFreedom: nu) else {
				Issue.record("\(item.degreesOfFreedom) \(item.t): the case did not build a distribution")
				continue
			}
			let gotPDF: Double = distribution.pdf(t)
			let gotCDF: Double = distribution.cdf(t)
			let pdfGap: Double = abs(gotPDF - pdf)
			let cdfGap: Double = abs(gotCDF - cdf)
			let pdfError: Double = gotPDF.isFinite ? pdfGap / pdf : Double.infinity
			let cdfError: Double = gotCDF.isFinite ? cdfGap / cdf : Double.infinity
			if pdfError > worstPDF { worstPDF = pdfError; worstNote = "pdf nu \(item.degreesOfFreedom) t \(item.t): \(gotPDF) against \(pdf)" }
			if cdfError > worstCDF { worstCDF = cdfError; worstNote = "cdf nu \(item.degreesOfFreedom) t \(item.t): \(gotCDF) against \(cdf)" }
			// The upper half is the complement of the lower tail, to a few epsilons.
			let upper: Double = distribution.cdf(-t)
			let total: Double = upper + gotCDF
			let closure: Double = abs(total - 1)
			#expect(closure <= 4 * Double.ulpOfOne, "nu \(item.degreesOfFreedom) t \(item.t): cdf(t) + cdf(-t) = \(total)")
		}
		#expect(fixture.cases.count >= 8, "\(fixture.cases.count) cases")
		// Measured after the fix: worst density error 5.4e-14 and worst tail error 1.1e-14 (the logarithm of an argument of 1e200 is 460, carrying 460 epsilons). Before it both were 1.0 (relative error one: the value returned was 0).
		let ceiling: Double = 2e-13
		#expect(worstPDF <= ceiling, "worst density error \(worstPDF) (cdf \(worstCDF)); last: \(worstNote)")
		#expect(worstCDF <= ceiling, "worst tail error \(worstCDF) (density \(worstPDF)); last: \(worstNote)")
	}
}
