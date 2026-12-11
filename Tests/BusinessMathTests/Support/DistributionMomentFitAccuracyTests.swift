import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// The moment fit in `Double` against the 40-digit reference of `Fixtures/decimalDistributionFamilies.json` (family `MomentFit`:
/// six moment sets covering the unbounded, bounded, lognormal and normal members, a negative skewness and the doc example), whose
/// oracle (`generate_decimal_distribution_families.py`) solves the shape independently in mpmath at 120 digits. The `RealDecimal128`
/// side is `DistributionFamilyDecimalTests`.
///
/// The ceilings are measured, and the second test fails if one is more than two decades above what is measured. Before the shape
/// solve stopped at residuals of `1e-10`, integrated the bounded member by Simpson's rule and took the density as a central
/// difference of the cdf, the worst errors here were
/// **7.4e-10** (pdf), **2.6e-11** (cdf) and **5.4e-11** (quantile). The unbounded and lognormal members' moments are now Johnson's
/// closed-form central moments (no cancellation) and the bounded member's variate is centred through `sinh/cosh` differences, which took the
/// cdf from 6.7e-14 to 3.1e-15 on this fixture (its ceiling is 1e-13).
@Suite("Moment fit in Double against a 40-digit reference")
struct DistributionMomentFitAccuracyTests {

	static let ceilings: [(function: String, relative: Double)] = [("pdf", 1e-13), ("cdf", 1e-13), ("quantile", 1e-11)]

	static func fit(_ p: [String: String]) -> DistributionMomentFit<Double>? {
		guard let mean = p["mean"].flatMap({ Double($0) }), let deviation = p["standardDeviation"].flatMap({ Double($0) }),
			  let skewness = p["skewness"].flatMap({ Double($0) }), let kurtosis = p["kurtosis"].flatMap({ Double($0) }) else { return nil }
		switch Result(catching: { try DistributionMomentFit(mean: mean, standardDeviation: deviation, skewness: skewness, kurtosis: kurtosis) }) {
		case .success(let value): return value
		case .failure: return nil
		}
	}

	static func worst(_ function: String, in fixture: DistributionDefectFixTests.Fixture) -> (error: Double, cases: Int, failed: Int) {
		var built: [String: DistributionMomentFit<Double>] = [:]
		return DistributionDefectFixTests.worst("MomentFit", function, in: fixture, where: { _ in true }) { p, x in
			let key: String = p.sorted(by: { $0.key < $1.key }).map { $0.key + "=" + $0.value }.joined(separator: ";")
			let distribution: DistributionMomentFit<Double>? = built[key] ?? fit(p)
			guard let distribution else { return nil }
			built[key] = distribution
			switch function {
			case "pdf": return distribution.pdf(x)
			case "cdf": return distribution.cdf(x)
			default: return distribution.quantile(x)
			}
		}
	}

	@Test("Every moment-fit function holds its Double ceiling on every fixture case")
	func holdsItsCeilings() throws {
		let fixture = try DistributionDefectFixTests.fixture()
		for ceiling in Self.ceilings {
			let measured = Self.worst(ceiling.function, in: fixture)
			#expect(measured.cases >= 36, "\(ceiling.function): \(measured.cases) cases")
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
