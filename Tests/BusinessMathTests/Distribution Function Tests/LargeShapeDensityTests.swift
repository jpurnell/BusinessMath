#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// Densities at large shapes, and the chi-squared, gamma and Erlang cdfs and the incomplete gamma in `RealDecimal128` at large
/// shapes, against `Fixtures/largeShapePdf.json` (`Scripts/reference-fixtures/generate_large_shape_pdf.py`, mpmath at 120 digits).
///
/// A density assembled as `exp(a ln x - x - lnΓ(a))` sums terms of size `a ln a` (3e5 at `a` = 15,000) to something of order one, so
/// the rounding of the terms, `a ln a · ε`, is the error of the density. `LargeShapeGammaTests` measured that for the incomplete
/// gamma's prefix; this suite measures it for each density that forms such a sum.
@Suite("Densities and decimal incomplete gamma at large shapes", .timeLimit(testHangGuard))
struct LargeShapeDensityTests {

	struct Case: Decodable {
		let family: String
		let precision: String
		let parameters: [String: String]
		let function: String
		let argument: String
		let value: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "largeShapePdf", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "largeShapePdf", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The shape that names a case in the report (its first parameter).
	static func shape(_ item: Case) -> String {
		let order = ["degreesOfFreedom", "shape", "stages", "alpha", "alpha1", "df1", "a"]
		for key in order {
			if let found = item.parameters[key] { return found }
		}
		return "?"
	}

	static func build<T: Real & Sendable>(_ name: String, _ p: [String: String], _ read: (String) -> T?) -> (any ContinuousDistribution<T>)? {
		func n(_ key: String) -> T? { p[key].flatMap(read) }
		func i(_ key: String) -> Int? { p[key].flatMap { Int($0) } }
		switch name {
		case "ChiSquared":
			guard let df = n("degreesOfFreedom") else { return nil }
			return DistributionChiSquared(realDegreesOfFreedom: df)
		case "Gamma":
			guard let shape = n("shape"), let scale = n("scale") else { return nil }
			return DistributionGamma(shape: shape, scale: scale)
		case "Erlang":
			guard let stages = i("stages"), let scale = n("scale") else { return nil }
			return DistributionErlang(stages: stages, scale: scale)
		case "Pearson5":
			guard let alpha = n("alpha"), let beta = n("beta") else { return nil }
			return DistributionPearson5(alpha: alpha, beta: beta)
		case "Pearson6":
			guard let alpha1 = n("alpha1"), let alpha2 = n("alpha2"), let beta = n("beta") else { return nil }
			return DistributionPearson6(alpha1: alpha1, alpha2: alpha2, beta: beta)
		case "Beta":
			guard let alpha = n("alpha"), let beta = n("beta") else { return nil }
			return DistributionBeta(alpha: alpha, beta: beta)
		case "StudentT":
			guard let df = n("degreesOfFreedom") else { return nil }
			return DistributionStudentT(degreesOfFreedom: df)
		case "T":
			guard let df = i("degreesOfFreedom") else { return nil }
			return DistributionT<T>(degreesOfFreedom: df)
		case "F":
			guard let first = i("df1"), let second = i("df2") else { return nil }
			return DistributionF<T>(df1: first, df2: second)
		default:
			return nil
		}
	}

	/// The worst relative error per `family function shape`, with the case.
	static func worst<T: Real & Sendable>(precision: String, _ read: (String) -> T?) throws -> [String: (error: T, note: String)] {
		var worst: [String: (error: T, note: String)] = [:]
		for item in try fixture().cases where item.precision == precision {
			guard let x = read(item.argument), let exact = read(item.value) else {
				Issue.record("\(item.family) \(item.parameters): the case did not read")
				continue
			}
			let got: T
			if item.family == "IncompleteGamma" {
				guard let a = item.parameters["a"].flatMap(read) else { continue }
				got = item.function == "lower" ? regularizedLowerIncompleteGamma(a: a, x: x) : regularizedUpperIncompleteGamma(a: a, x: x)
			} else {
				guard let distribution = build(item.family, item.parameters, read) else {
					Issue.record("\(item.family) \(item.parameters): the case did not build")
					continue
				}
				got = item.function == "pdf" ? distribution.pdf(x) : distribution.cdf(x)
			}
			let gap: T = got - exact
			let size: T = abs(gap)
			let error: T = got.isFinite ? size / abs(exact) : T.infinity
			let key = "\(item.family) \(item.function) \(Self.shape(item))"
			if worst[key] == nil || error > (worst[key]?.error ?? 0) {
				worst[key] = (error, "\(item.parameters) x = \(item.argument): \(got) against \(item.value)")
			}
		}
		return worst
	}

	/// The worst relative error per key in `Double`, measured on 2026-12-19 and rounded up; a key that is absent measured under 1e-15.
	/// Before the saddle-point forms the same keys measured, at the largest shape of each: chi-squared pdf 1.5e-10 (df 100,000),
	/// gamma and Erlang pdf 7.3e-11 (50,000), Pearson V 5.6e-11, Pearson VI 9.0e-12 (14e-12 at 15,000), beta 3.3e-11 (50,000),
	/// Student *t* 5.5e-10 (df 1e6), T 5.5e-10, F 2.7e-10 (100,000): growing with `a ln a`. The 1e-13 that remains for Pearson V and VI,
	/// beta and F is the density's sensitivity to the rounding of its argument (`(a - 1)/x` times half an ulp of `x`), not the sum.
	static let doubleCeilings: [String: Double] = [
		"Beta pdf 500": 1.6e-13,
		"Beta pdf 5000": 2.3e-14,
		"Beta pdf 50000": 9.2e-14,
		"ChiSquared pdf 1000": 1.3e-14,
		"ChiSquared pdf 100000": 7.5e-15,
		"ChiSquared pdf 30000": 8.4e-15,
		"ChiSquared pdf 5000": 1.5e-14,
		"Erlang pdf 15000": 1.1e-14,
		"Erlang pdf 2500": 1.3e-14,
		"Erlang pdf 500": 1.1e-14,
		"Erlang pdf 50000": 5.4e-15,
		"F pdf 1000": 2.5e-14,
		"F pdf 100000": 1.6e-13,
		"Gamma pdf 15000": 1.1e-14,
		"Gamma pdf 2500": 1.3e-14,
		"Gamma pdf 500": 1.1e-14,
		"Gamma pdf 50000": 5.4e-15,
		"Pearson5 pdf 15000": 6.5e-14,
		"Pearson5 pdf 2500": 2.9e-14,
		"Pearson5 pdf 500": 5.7e-14,
		"Pearson5 pdf 50000": 1.2e-13,
		"Pearson6 pdf 15000": 8.5e-14,
		"Pearson6 pdf 2500": 3.9e-14,
		"Pearson6 pdf 500": 4e-14,
		"Pearson6 pdf 50000": 1.3e-13,
		"StudentT pdf 10000": 2.7e-15,
		"StudentT pdf 100000": 1.5e-15,
		"T pdf 10000": 2.7e-15,
		"T pdf 100000": 1.5e-15
	]

	@Test("Double: every density at shapes 500 to 1e6 holds its measured ceiling")
	func doubleDensities() throws {
		let worst = try Self.worst(precision: "double") { Double($0) }
		#expect(worst.count >= 30, "\(worst.count) keys")
		for (key, entry) in worst.sorted(by: { $0.key < $1.key }) {
			let ceiling: Double = Self.doubleCeilings[key] ?? 1e-15
			#expect(entry.error <= ceiling, "\(key): worst \(entry.error); \(entry.note)")
		}
	}

	#if canImport(BusinessMathDecimal)
	/// The worst relative error per key in `RealDecimal128`. Shapes 500 and 1,000 (df 1000) are below the saddle-point branch's
	/// threshold (about 1,200) and 3,000 and above are on it: the pdf at 3,000 went from 4.4e-30 to 3.6e-33, at 20,000 from 6.4e-29
	/// to 6.3e-33, and at 1,000,000 from 6.0e-27 to 3.7e-33; the cdf at 3,000 from 9.6e-30 to 5.7e-33.
	static let decimalCeilings: [String: String] = [
		"ChiSquared cdf 1000": "2.4e-31",
		"ChiSquared cdf 2000000": "1.1e-31",
		"ChiSquared cdf 40000": "1.3e-32",
		"ChiSquared cdf 6000": "6.3e-33",
		"ChiSquared cdf 600000": "4.5e-32",
		"ChiSquared pdf 1000": "2.8e-31",
		"ChiSquared pdf 2000000": "5.1e-33",
		"ChiSquared pdf 40000": "3.5e-33",
		"ChiSquared pdf 6000": "3.5e-33",
		"ChiSquared pdf 600000": "8.8e-33",
		"Erlang cdf 20000": "1.3e-32",
		"Erlang cdf 3000": "6.3e-33",
		"Erlang cdf 500": "2.4e-31",
		"Erlang pdf 20000": "7e-33",
		"Erlang pdf 3000": "4.1e-33",
		"Erlang pdf 500": "3.4e-31",
		"Gamma cdf 1000000": "1.1e-31",
		"Gamma cdf 20000": "1.3e-32",
		"Gamma cdf 3000": "6.3e-33",
		"Gamma cdf 300000": "4.5e-32",
		"Gamma cdf 500": "2.4e-31",
		"Gamma pdf 1000000": "4.1e-33",
		"Gamma pdf 20000": "7e-33",
		"Gamma pdf 3000": "4.1e-33",
		"Gamma pdf 300000": "5.6e-33",
		"Gamma pdf 500": "3.4e-31",
		"IncompleteGamma lower 1000000": "1.1e-31",
		"IncompleteGamma lower 20000": "1.3e-32",
		"IncompleteGamma lower 3000": "6.3e-33",
		"IncompleteGamma lower 300000": "4.5e-32",
		"IncompleteGamma lower 500": "2.4e-31",
		"IncompleteGamma upper 1000000": "1.1e-31",
		"IncompleteGamma upper 20000": "1.3e-32",
		"IncompleteGamma upper 3000": "3.4e-33",
		"IncompleteGamma upper 300000": "4.5e-32",
		"IncompleteGamma upper 500": "3.5e-31"
	]

	@Test("RealDecimal128: the incomplete gamma, chi-squared, gamma and Erlang at shapes 500 to 1e6, below and above the saddle-point threshold")
	@available(anyAppleOS 26.0, *)
	func decimalLargeShapes() throws {
		typealias D = RealDecimal128
		let worst = try Self.worst(precision: "decimal") { D($0) }
		#expect(worst.count >= 20, "\(worst.count) keys")
		for (key, entry) in worst.sorted(by: { $0.key < $1.key }) {
			let text: String = Self.decimalCeilings[key] ?? "1e-33"
			let ceiling: D = try #require(D(text))
			#expect(entry.error <= ceiling, "\(key): worst \(entry.error); \(entry.note)")
		}
	}
	#endif
}
