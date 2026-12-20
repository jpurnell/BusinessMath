#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// Quantiles whose root is a tiny *normal* number (1e-300 to 1e-3088) in `RealDecimal128`, against `Fixtures/tinyNormalRoots.json`
/// (`Scripts/reference-fixtures/generate_tiny_normal_roots.py`: mpmath at 50 digits, a fixed parameter set, nothing drawn).
///
/// The inverse incomplete gamma and beta used to bisect from the distribution's mean to such a root, one halving per bit of the
/// distance, so a root of 1e-3000 took minutes. These cases assert the answer, and the suite's `testHangGuard` limit is the bound on the
/// clock: the set takes about two seconds in a debug build, where a single case did not finish in five minutes on the old code. (A
/// wall-clock assertion on the elapsed time is not made: the quality gate's `temporal-wall-clock-assertion` rule rejects it, as a test
/// that flakes under load.)
@Suite("Quantiles at a tiny normal root", .timeLimit(testHangGuard))
struct TinyNormalRootTests {

	struct Case: Decodable {
		let family: String
		let parameters: [String: String]
		let p: String
		let value: String
		let log10: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "tinyNormalRoots", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "tinyNormalRoots", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	#if canImport(BusinessMathDecimal)
	@available(anyAppleOS 26.0, *)
	static func quantile(_ item: Case) -> RealDecimal128? {
		typealias D = RealDecimal128
		guard let p = D(item.p) else { return nil }
		func n(_ key: String) -> D? { item.parameters[key].flatMap { D($0) } }
		switch item.family {
		case "Gamma":
			guard let shape = n("shape"), let scale = n("scale") else { return nil }
			return DistributionGamma(shape: shape, scale: scale)?.quantile(p)
		case "ChiSquared":
			guard let df = n("degreesOfFreedom") else { return nil }
			return DistributionChiSquared(realDegreesOfFreedom: df)?.quantile(p)
		case "Beta":
			guard let alpha = n("alpha"), let beta = n("beta") else { return nil }
			return DistributionBeta(alpha: alpha, beta: beta).quantile(p)
		default:
			return nil
		}
	}

	@Test("RealDecimal128: roots at 1e-300, 1e-3000 and 1e-6000 are right to 25 digits")
	@available(anyAppleOS 26.0, *)
	func tinyRoots() throws {
		typealias D = RealDecimal128
		let tolerance: D = try #require(D("1e-25"))
		let cases = try Self.fixture().cases
		#expect(cases.count == 21)
		var failed: [String] = []
		for item in cases {
			let label = "\(item.family) \(item.parameters) p = \(item.p) (1e\(item.log10))"
			guard let exact = D(item.value), let number = Self.quantile(item) else {
				failed.append("\(label): the case did not build")
				continue
			}
			let gap: D = number - exact
			let bound: D = tolerance * abs(exact)
			if !(abs(gap) <= bound) { failed.append("\(label): quantile \(number) against \(item.value)") }
		}
		#expect(failed.isEmpty, "\(failed.count) of the cases disagree:\n\(failed.joined(separator: "\n"))")
	}
	#endif
}
