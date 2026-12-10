import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// The metalog in `Double` against the 40-digit reference of `Fixtures/decimalDistributionFamilies.json`
/// (`generate_decimal_distribution_families.py`, family `Metalog`: seven parameter sets, bounded and not, two to six terms).
/// The `RealDecimal128` side is `DistributionFamilyDecimalTests`.
///
/// The ceilings are measured, not chosen, and the second test fails if one is more than two decades above what is measured.
/// Before the density was the closed-form `1 / q'(p)`, its worst error here was **2.7e-7** (a central difference with a fixed
/// `1e-6` step in probability); the `cdf` and `quantile` are at the conditioning of the 8-digit arguments (`0.000001` and the like
/// are not exact in `Double`), which a ceiling of `1e-11` and `1e-10` holds.
@Suite("Metalog in Double against a 40-digit reference")
struct DistributionMetalogAccuracyTests {

	static let ceilings: [(function: String, relative: Double)] = [("pdf", 1e-10), ("cdf", 1e-11), ("quantile", 1e-10)]

	static func metalog(_ p: [String: String]) -> DistributionMetalog<Double>? {
		let coefficients: [Double] = (p["coefficients"] ?? "").split(separator: ",").compactMap { Double(String($0)) }
		let parts: [String] = (p["boundedness"] ?? "").split(separator: ":").map { String($0) }
		let boundedness: MetalogBoundedness<Double>
		switch parts.first {
		case "unbounded": boundedness = .unbounded
		case "below":
			guard parts.count == 2, let lower = Double(parts[1]) else { return nil }
			boundedness = .boundedBelow(lower: lower)
		case "above":
			guard parts.count == 2, let upper = Double(parts[1]) else { return nil }
			boundedness = .boundedAbove(upper: upper)
		case "bounded":
			guard parts.count == 3, let lower = Double(parts[1]), let upper = Double(parts[2]) else { return nil }
			boundedness = .bounded(lower: lower, upper: upper)
		default: return nil
		}
		switch Result(catching: { try DistributionMetalog(coefficients: coefficients, boundedness: boundedness) }) {
		case .success(let value): return value
		case .failure: return nil
		}
	}

	static func worst(_ function: String, in fixture: DistributionDefectFixTests.Fixture) -> (error: Double, cases: Int, failed: Int) {
		DistributionDefectFixTests.worst("Metalog", function, in: fixture, where: { _ in true }) { p, x in
			guard let distribution = metalog(p) else { return nil }
			switch function {
			case "pdf": return distribution.pdf(x)
			case "cdf": return distribution.cdf(x)
			default: return distribution.quantile(x)
			}
		}
	}

	@Test("Every metalog function holds its Double ceiling on every fixture case")
	func holdsItsCeilings() throws {
		let fixture = try DistributionDefectFixTests.fixture()
		for ceiling in Self.ceilings {
			let measured = Self.worst(ceiling.function, in: fixture)
			#expect(measured.cases >= 24, "\(ceiling.function): \(measured.cases) cases")
			#expect(measured.failed == 0, "\(ceiling.function): \(measured.failed) failed")
			#expect(measured.error <= ceiling.relative, "\(ceiling.function): worst relative error \(measured.error)")
		}
	}

	@Test("A Double ceiling is within two decades of what is measured")
	func ceilingsAreNotLoose() throws {
		let fixture = try DistributionDefectFixTests.fixture()
		for ceiling in Self.ceilings {
			let measured = Self.worst(ceiling.function, in: fixture)
			let floor: Double = ceiling.relative / 100
			#expect(measured.error >= floor, "\(ceiling.function): worst \(measured.error) is far below its ceiling \(ceiling.relative)")
		}
	}
}
