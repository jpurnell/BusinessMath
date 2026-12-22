import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// Quantiles and the inverse incomplete gamma and beta at large shapes, against `Fixtures/largeShapeQuantiles.json`
/// (`Scripts/reference-fixtures/generate_large_shape_quantiles.py`: the root of `F(x) - p` by bisection to 50 digits, not a round trip).
///
/// The saddle-point prefixes changed the cdf these inverses iterate on, so the inverses are measured against the exact root
/// rather than assumed to follow.
@Suite("Quantiles and inverse incomplete functions at large shapes", .timeLimit(testHangGuard))
struct LargeShapeQuantileTests {

	struct Case: Decodable {
		let family: String
		let parameters: [String: String]
		let p: String
		let value: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "largeShapeQuantiles", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "largeShapeQuantiles", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The worst relative error per `family function shape`.
	static func worst() throws -> [String: (error: Double, note: String)] {
		var worst: [String: (error: Double, note: String)] = [:]
		func note(_ key: String, _ got: Double, _ exact: Double, _ item: Case) {
			let gap: Double = got - exact
			let error: Double = got.isFinite ? abs(gap) / abs(exact) : Double.infinity
			if error > (worst[key]?.error ?? -1) { worst[key] = (error, "\(item.parameters) p = \(item.p): \(got) against \(item.value)") }
		}
		for item in try fixture().cases {
			guard let p = Double(item.p), let exact = Double(item.value) else {
				Issue.record("\(item.family) \(item.parameters): the case did not read")
				continue
			}
			let shape: String = ["shape", "degreesOfFreedom", "alpha", "alpha1", "df1"].compactMap { item.parameters[$0] }.first ?? "?"
			guard let distribution = LargeShapeDensityTests.build(item.family, item.parameters, { Double($0) }) else {
				Issue.record("\(item.family) \(item.parameters): the case did not build")
				continue
			}
			note("\(item.family) quantile \(shape)", distribution.quantile(p), exact, item)
			if item.family == "Gamma", let a = Double(shape) {
				do { note("inverseRegularizedLowerIncompleteGamma \(shape)", try inverseRegularizedLowerIncompleteGamma(p: p, a: a), exact, item) } catch {
					Issue.record("inverse gamma \(item.parameters) p = \(item.p) threw \(error)")
				}
			}
			if item.family == "Beta", let a = item.parameters["alpha"].flatMap({ Double($0) }), let b = item.parameters["beta"].flatMap({ Double($0) }) {
				do { note("inverseRegularizedIncompleteBeta \(shape)", try inverseRegularizedIncompleteBeta(p: p, a: a, b: b), exact, item) } catch {
					Issue.record("inverse beta \(item.parameters) p = \(item.p) threw \(error)")
				}
			}
		}
		return worst
	}

	/// The worst relative error per key, measured on 2026-12-19 and rounded up; a key that is absent measured under 1e-15. Measured on
	/// the tree before the incomplete-beta prefix change (the same test, the sources stashed): beta quantile and `inverseRegularizedIncompleteBeta`
	/// 2.2e-14 to 2.7e-14, F 2.9e-14 to 4.0e-14, Pearson VI 2.1e-13, Student *t* 5.9e-13 (df 1000), 6.2e-11 (1e5) and 1.3e-9 (1e6); the gamma and
	/// chi-squared quantiles and `inverseRegularizedLowerIncompleteGamma` were under 1e-15 before and after. What remains for the Student *t*
	/// (4e-12 at df 1e6) is the `1 - x` of its beta root, `x` being within 5e-6 of one.
	static let ceilings: [String: Double] = [
		"StudentT quantile 1000": 2e-15,
		"StudentT quantile 100000": 1.8e-15,
		"StudentT quantile 1000000": 3e-15 // Linux CI measured 2.77e-15 (macOS under 2.2e-15)
	]

	@Test("Double: quantiles and inverse incomplete functions at shapes 500 to 1e6 against the exact root")
	func quantiles() throws {
		let worst = try Self.worst()
		#expect(worst.count >= 20, "\(worst.count) keys")
		for (key, entry) in worst.sorted(by: { $0.key < $1.key }) {
			let ceiling: Double = Self.ceilings[key] ?? 1e-15
			#expect(entry.error <= ceiling, "\(key): worst \(entry.error); \(entry.note)")
		}
	}
}
