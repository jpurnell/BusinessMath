import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// Three defects found while making the distributions generic, measured in `Double` against the 40-digit reference of
/// `Fixtures/decimalDistributionFamilies.json` (`generate_decimal_distribution_families.py`; the `RealDecimal128`
/// side is `DistributionFamilyDecimalTests`):
///
/// - the inverse Gaussian `cdf` dropped its second term once `2 lambda / mu >= 700`;
/// - `DistributionGeneral.quantile` used a fixed flatness threshold and a cancelling quadratic root;
/// - the non-central F is `DistributionAccuracyTests` ("nonCentralF").
///
/// An error here is a relative error, `|got - expected| / |expected|`, at the argument as the fixture prints it.
@Suite("Inverse Gaussian beyond exp(700), and the piecewise-linear quantile, in Double")
struct DistributionDefectFixTests {

	struct Case: Decodable {
		let family: String
		let parameters: [String: String]
		let function: String
		let argument: String
		let value: String
	}

	struct Fixture: Decodable {
		let cases: [Case]
	}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "decimalDistributionFamilies", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "decimalDistributionFamilies", withExtension: "json")
		let url = try #require(nested ?? flat)
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	static func numbers(_ text: String?) -> [Double] {
		(text ?? "").split(separator: ",").compactMap { Double(String($0)) }
	}

	static func relativeError(_ got: Double, _ expected: Double) -> Double {
		guard expected != 0 else { return abs(got) }
		return abs(got - expected) / abs(expected)
	}

	/// The worst relative error of `family`'s `function` over the cases whose parameters satisfy `where`, and their number.
	static func worst(_ family: String, _ function: String, in fixture: Fixture, where keep: ([String: String]) -> Bool,
					  evaluate: ([String: String], Double) -> Double?) -> (error: Double, cases: Int, failed: Int) {
		var worst: Double = 0
		var cases = 0
		var failed = 0
		for item in fixture.cases where item.family == family && item.function == function && keep(item.parameters) {
			cases += 1
			guard let argument = Double(item.argument), let expected = Double(item.value),
				  let got = evaluate(item.parameters, argument), !got.isNaN else {
				failed += 1
				continue
			}
			worst = Swift.max(worst, relativeError(got, expected))
		}
		return (worst, cases, failed)
	}

	static func inverseGaussian(_ p: [String: String]) -> DistributionInverseGaussian<Double>? {
		guard let mu = p["mu"].flatMap({ Double($0) }), let lambda = p["lambda"].flatMap({ Double($0) }) else { return nil }
		return DistributionInverseGaussian(mu: mu, lambda: lambda)
	}

	static func general(_ p: [String: String]) -> DistributionGeneral<Double>? {
		guard let lower = p["lower"].flatMap({ Double($0) }), let upper = p["upper"].flatMap({ Double($0) }) else { return nil }
		return DistributionGeneral(lower: lower, upper: upper, values: numbers(p["values"]), weights: numbers(p["weights"]))
	}

	@Test("The inverse Gaussian cdf keeps its second term where 2 lambda / mu is 800 and 10,000")
	func inverseGaussianBeyondTheOverflow() throws {
		let fixture = try Self.fixture()
		let large: ([String: String]) -> Bool = { p in
			guard let mu = p["mu"].flatMap({ Double($0) }), let lambda = p["lambda"].flatMap({ Double($0) }) else { return false }
			let exponent: Double = 2 * lambda / mu
			return exponent >= 700
		}
		let cdf = Self.worst("InverseGaussian", "cdf", in: fixture, where: large) { p, x in Self.inverseGaussian(p)?.cdf(x) }
		#expect(cdf.cases >= 12, "\(cdf.cases) cases")
		#expect(cdf.failed == 0)
		#expect(cdf.error <= 1e-13, "worst relative error \(cdf.error)")
		let quantile = Self.worst("InverseGaussian", "quantile", in: fixture, where: large) { p, q in Self.inverseGaussian(p)?.quantile(q) }
		#expect(quantile.failed == 0)
		#expect(quantile.error <= 1e-12, "worst relative error \(quantile.error)")
	}

	@Test("Near x = mu at lambda / mu = 400 the dropped term is a visible fraction of the answer")
	func theDroppedTermIsNotNegligible() throws {
		// The fixture's median case for (mu, lambda) = (1, 400) is near 0.9988; the first term alone is 1% low there.
		let fixture = try Self.fixture()
		var checked = 0
		for item in fixture.cases where item.family == "InverseGaussian" && item.function == "cdf"
			&& item.parameters["lambda"] == "400" {
			guard let x = Double(item.argument), let expected = Double(item.value), x > 0.9, x < 1.1,
				  let distribution = Self.inverseGaussian(item.parameters) else { continue }
			let root: Double = (400 / x).squareRoot()
			let first: Double = normalCDF(x: root * (x - 1))
			let withoutSecond: Double = Self.relativeError(first, expected)
			#expect(withoutSecond > 1e-3, "the first term alone is only \(withoutSecond) off at x = \(x)")
			let full: Double = Self.relativeError(distribution.cdf(x), expected)
			#expect(full <= 1e-13, "x = \(x): \(full)")
			checked += 1
		}
		#expect(checked >= 1)
	}

	@Test("A piecewise-linear density that is nearly flat across a segment inverts without cancelling")
	func generalNearlyFlat() throws {
		let fixture = try Self.fixture()
		let nearlyFlat: ([String: String]) -> Bool = { p in (p["weights"] ?? "").contains("1.0000000001") || (p["weights"] ?? "").contains("2.0000000000000000000000001") }
		let quantile = Self.worst("General", "quantile", in: fixture, where: nearlyFlat) { p, q in Self.general(p)?.quantile(q) }
		#expect(quantile.cases >= 16, "\(quantile.cases) cases")
		#expect(quantile.failed == 0)
		#expect(quantile.error <= 1e-13, "worst relative error \(quantile.error)")
	}

	@Test("The fifth seeded draw of the pin is within one unit in the last place of the oracle")
	func generalPinnedDraw() throws {
		let fixture = try Self.fixture()
		var checked = 0
		for item in fixture.cases where item.family == "General" && item.function == "quantile"
			&& item.argument.hasPrefix("0.72568657717634921") {
			let u = try #require(Double(item.argument))
			let expected = try #require(Double(item.value))
			let distribution = try #require(Self.general(item.parameters))
			let got: Double = distribution.quantile(u)
			let gap: Double = abs(got - expected)
			#expect(gap <= expected.ulp, "\(got) against \(expected)")
			checked += 1
		}
		#expect(checked == 1)
	}
}
