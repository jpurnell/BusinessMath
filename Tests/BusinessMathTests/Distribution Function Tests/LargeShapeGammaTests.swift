import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// The regularized incomplete gamma at large shapes, through the functions and the three distributions that call it, against
/// `Fixtures/largeShapeGamma.json` (`Scripts/reference-fixtures/generate_large_shape_gamma.py`, mpmath at 120 digits).
///
/// The seeded family sweep put `DistributionChiSquared.cdf` at 10.03 digits in `Double` for 1000 <= df < 1e5. The series and the
/// continued fraction both multiply by the prefix `x^a e^(-x) / Γ(a)`, formed as `exp(a ln x - x - lnΓ(a))`: three terms of size
/// `a ln a` (3e5 at `a` = 15,000) whose sum is of order one, so the rounding of each, `a ln a · ε`, is the error of the prefix.
@Suite("Regularized incomplete gamma at large shapes", .timeLimit(testHangGuard))
struct LargeShapeGammaTests {

	struct Case: Decodable {
		let shape: Int
		let z: Int
		let argument: String
		let lower: String
		let upper: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "largeShapeGamma", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "largeShapeGamma", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	static func relative(_ got: Double, _ exact: Double) -> Double {
		guard got.isFinite else { return Double.infinity }
		let gap: Double = got - exact
		return abs(gap) / abs(exact)
	}

	/// The worst relative error per function and shape.
	static func worst() throws -> [String: Double] {
		var worst: [String: Double] = [:]
		// An error of zero is recorded too: since 2026-12-24 every case of every key is the reference's own `Double` on arm64 macOS,
		// and a key that was only noted when it erred left the table empty.
		func note(_ key: String, _ error: Double) {
			guard let known = worst[key] else {
				worst[key] = error
				return
			}
			if error > known { worst[key] = error }
		}
		for item in try fixture().cases {
			guard let y = Double(item.argument), let lower = Double(item.lower), let upper = Double(item.upper),
				let chi = DistributionChiSquared<Double>(realDegreesOfFreedom: Double(2 * item.shape)),
				let gamma = DistributionGamma<Double>(shape: Double(item.shape), scale: 1),
				let erlang = DistributionErlang<Double>(stages: item.shape, scale: 1) else {
				Issue.record("shape \(item.shape) z \(item.z): the case did not build")
				continue
			}
			let a = Double(item.shape)
			let doubled: Double = 2 * y
			note("lower a=\(item.shape)", relative(regularizedLowerIncompleteGamma(a: a, x: y), lower))
			note("upper a=\(item.shape)", relative(regularizedUpperIncompleteGamma(a: a, x: y), upper))
			note("chiSquared cdf a=\(item.shape)", relative(chi.cdf(doubled), lower))
			note("gamma cdf a=\(item.shape)", relative(gamma.cdf(y), lower))
			note("erlang cdf a=\(item.shape)", relative(erlang.cdf(y), lower))
		}
		return worst
	}

	/// The worst relative error per key, measured on 2026-12-19 and rounded up. Shapes 35 to 100 (added the same day: the range
	/// between the saddle-point threshold of 32 and the 106 the first version of the threshold used) measure 2.8e-15 to 4.2e-14, the
	/// size `a ln a ε` predicts for the direct form too (3e-14 at 70): the saddle-point form is not worse there. Before `logGammaPrefix` the same keys measured
	/// 4.1e-13 (a = 500), 1.7e-12 (2,500), 2.0e-11 (15,000) and 3.9e-11 (50,000) for the lower function and the three cdfs, and 2.7e-13,
	/// 2.4e-12, 1.9e-11 and 2.8e-11 for the upper: growing with `a ln a`, which is the size of the prefix's three terms.
	static let ceilings: [String: Double] = [
		"lower a=35": 5e-15,
		"lower a=50": 3.2e-15,
		"lower a=70": 4.6e-14,
		"lower a=100": 6e-15,
		"chiSquared cdf a=35": 5e-15,
		"chiSquared cdf a=50": 3.2e-15,
		"chiSquared cdf a=70": 4.6e-14,
		"chiSquared cdf a=100": 6e-15,
		"gamma cdf a=35": 5e-15,
		"gamma cdf a=50": 3.2e-15,
		"gamma cdf a=70": 4.6e-14,
		"gamma cdf a=100": 6e-15,
		"erlang cdf a=35": 5e-15,
		"erlang cdf a=50": 3.2e-15,
		"erlang cdf a=70": 4.6e-14,
		"erlang cdf a=100": 6e-15,
		"upper a=35": 5.2e-15,
		"upper a=50": 3.7e-15,
		"upper a=70": 1.4e-14,
		"upper a=100": 9.7e-15,
		"lower a=500": 5e-15,
		"lower a=2500": 1e-14,
		"lower a=15000": 5.5e-15,
		"lower a=50000": 1.5e-14,
		"chiSquared cdf a=500": 5e-15,
		"chiSquared cdf a=2500": 1e-14,
		"chiSquared cdf a=15000": 5.5e-15,
		"chiSquared cdf a=50000": 1.5e-14,
		"gamma cdf a=500": 5e-15,
		"gamma cdf a=2500": 1e-14,
		"gamma cdf a=15000": 5.5e-15,
		"gamma cdf a=50000": 1.5e-14,
		"erlang cdf a=500": 5e-15,
		"erlang cdf a=2500": 1e-14,
		"erlang cdf a=15000": 5.5e-15,
		"erlang cdf a=50000": 1.5e-14,
		"upper a=500": 1.1e-14,
		"upper a=2500": 3e-15,
		"upper a=15000": 4e-15,
		"upper a=50000": 6e-15
	]

	@Test("Double: the lower and upper regularized gamma, and the chi-squared, gamma and Erlang cdfs, at shapes 500 to 50,000")
	func largeShapes() throws {
		let worst = try Self.worst()
		#expect(worst.count == 40, "\(worst.count) keys")
		for (key, error) in worst.sorted(by: { $0.key < $1.key }) {
			let ceiling: Double = Self.ceilings[key] ?? 1e-15
			#expect(error <= ceiling, "\(key): worst \(error)")
		}
	}
}
