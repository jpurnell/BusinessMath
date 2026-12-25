#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// The non-central F, `BetaSubjective`, `Pert` and `Kumaraswamy` at shapes of 300 to 1e6, against `Fixtures/largeShapeFamilies.json`
/// (`Scripts/reference-fixtures/generate_large_shape_families.py`, mpmath at 120 digits; the non-central F's Poisson mixture at 80).
///
/// `LargeShapeDensityTests` and `LargeShapeBetaTests` reach the gamma, beta, F, Student *t* and Pearson families; these four were
/// not measured at a large shape until this suite. The non-central F has a distribution function only.
@Suite("Non-central F, BetaSubjective, Pert and Kumaraswamy at large shapes", .timeLimit(testHangGuard))
struct LargeShapeFamilyTests {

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
		let nested: URL? = Bundle.module.url(forResource: "largeShapeFamilies", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "largeShapeFamilies", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The key's shape: the largest of the family's shape-like parameters (`lambda` for `Pert`).
	static func shape(_ item: Case) -> String {
		let names = ["shape1", "shape2", "df1", "df2", "lambda"]
		var largest = 0
		for name in names {
			if let text = item.parameters[name], let value = Int(text) { largest = max(largest, value) }
		}
		if item.family == "BetaSubjective" { return item.parameters["likely"].map { String($0.prefix(8)) } ?? "?" }
		return "\(largest)"
	}

	static func evaluate<T: Real & Sendable>(_ item: Case, at x: T, _ read: (String) -> T?) throws -> T? {
		let p = item.parameters
		func n(_ key: String) -> T? { p[key].flatMap(read) }
		switch item.family {
		case "Pert":
			guard let low = n("min"), let likely = n("likely"), let high = n("max"), let lambda = n("lambda"),
				let built = DistributionPert(min: low, likely: likely, max: high, lambda: lambda) else { return nil }
			return item.function == "pdf" ? built.pdf(x) : built.cdf(x)
		case "BetaSubjective":
			guard let low = n("min"), let likely = n("likely"), let mean = n("mean"), let high = n("max"),
				let built = DistributionBetaSubjective(min: low, likely: likely, mean: mean, max: high) else { return nil }
			return item.function == "pdf" ? built.pdf(x) : built.cdf(x)
		case "Kumaraswamy":
			guard let first = n("shape1"), let second = n("shape2"), let low = n("min"), let high = n("max"),
				let built = DistributionKumaraswamy(shape1: first, shape2: second, min: low, max: high) else { return nil }
			return item.function == "pdf" ? built.pdf(x) : built.cdf(x)
		case "NonCentralF":
			guard let first = p["df1"].flatMap({ Int($0) }), let second = p["df2"].flatMap({ Int($0) }), let lambda = n("lambda") else { return nil }
			return try nonCentralFCDF(f: x, df1: first, df2: second, lambda: lambda)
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
			do {
				guard let value = try evaluate(item, at: x, read) else {
					Issue.record("\(item.family) \(item.parameters): the case did not build")
					continue
				}
				got = value
			} catch {
				Issue.record("\(item.family) \(item.parameters) x = \(item.argument): threw \(error)")
				continue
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

	/// The worst relative error per key in `Double`, measured on 2026-12-21 and rounded up. Before the argument was held in two words (the
	/// position `(x - min)/width`, the Fisher argument of the non-central F, the log of the Kumaraswamy's position) and the mixture's
	/// terms took the density form, the same keys measured: `Pert` 4.5e-13 at lambda 1e6, non-central F 1.2e-10 (`Double`) and 4.4e-28
	/// (decimal) at (1e5, 5e4, 500), against the 1e-14 to 2e-13 and 3e-31 here. `BetaSubjective`'s remainder is the rounding of its
	/// own shapes (`alpha = (mean - min)(2 likely - min - max)/((likely - mean)(max - min))` divides by a difference of two close
	/// numbers and `beta = alpha (max - mean)/(mean - min)`), which the density then multiplies by `sqrt(a)` times the distance in deviations.
	static let doubleCeilings: [String: Double] = [
		"BetaSubjective cdf 0.004987": 2.5e-14,
		"BetaSubjective cdf 4.545450": 2.2e-13,
		// 1.3e-14 until 2026-12-24, when the incomplete beta's own error happened to offset part of the shapes' rounding. The value
		// returned is now within 0.03 units in the last place of `I_x` at the rounded shapes (5000.000000003886, 3000.000000002332),
		// and that exact value is 1.656e-14 from the reference (mpmath, 60 digits, at x = 5.817014358864897).
		"BetaSubjective cdf 6.250312": 1.7e-14,
		"BetaSubjective cdf 7.692311": 6e-13,
		"BetaSubjective pdf 0.004987": 2e-14,
		"BetaSubjective pdf 4.545450": 2.2e-13,
		"BetaSubjective pdf 6.250312": 4e-14,
		"BetaSubjective pdf 7.692311": 6e-13,
		"Kumaraswamy cdf 100000": 1.6e-15,
		"Kumaraswamy cdf 1000000": 7.5e-15,
		"Kumaraswamy cdf 5000": 1.8e-15,
		"Kumaraswamy cdf 700": 2e-15,
		"Kumaraswamy pdf 100000": 2.4e-14,
		"Kumaraswamy pdf 1000000": 3e-14,
		"Kumaraswamy pdf 5000": 1.5e-14,
		"Kumaraswamy pdf 700": 8e-15,
		"NonCentralF cdf 100000": 2e-13, // Linux CI measured 1.77e-13 (macOS 5.8e-14)
		"NonCentralF cdf 1000000": 2e-13,
		"NonCentralF cdf 2000": 3.2e-14,
		"Pert cdf 1000": 4e-15,
		"Pert cdf 100000": 1.6e-14,
		"Pert cdf 1000000": 5e-15,
		"Pert pdf 1000": 6.5e-15,
		"Pert pdf 100000": 1.5e-14,
		"Pert pdf 1000000": 1e-14
	]

	@Test("Double: the four families at shapes up to 1e6 hold their ceilings")
	func doubleFamilies() throws {
		let worst = try Self.worst(precision: "double") { Double($0) }
		#expect(worst.count >= 20, "\(worst.count) keys")
		for (key, entry) in worst.sorted(by: { $0.key < $1.key }) {
			let ceiling: Double = Self.doubleCeilings[key] ?? 1e-15
			#expect(entry.error <= ceiling, "\(key): worst \(entry.error); \(entry.note)")
		}
	}

	/// The `BetaSubjective cdf 6.250312` ceiling was raised from 1.3e-14 to 1.7e-14 on 2026-12-24: what is left there is the rounding
	/// of the distribution's own shapes, which this function does not form. This holds the part it does form: at those rounded
	/// shapes (5000.000000003886 and 3000.000000002332, read back here from the same arithmetic) the value returned is within a
	/// tenth of a unit in the last place of the incomplete beta itself (mpmath at 80 digits, the position `x / 10` exact:
	/// 1.43535555709767673453784570134881e-15, held as the nearest `Double` and the rest). A regression in the incomplete beta
	/// cannot hide under the raised ceiling.
	@Test("Double: BetaSubjective at the raised ceiling's case is within 0.1 units of the incomplete beta at its own shapes")
	func betaSubjectiveAtItsRoundedShapes() throws {
		let built = try #require(DistributionBetaSubjective<Double>(min: 0, likely: 6.250312578144536, mean: 6.25, max: 10))
		let got: Double = built.cdf(5.817014358864897)
		let referenceHigh: Double = 1.4353555570976767e-15
		let referenceLow: Double = 8.57831849702457e-33
		let offLeading: Double = got - referenceHigh
		let gap: Double = offLeading - referenceLow
		let units: Double = abs(gap) / referenceHigh.ulp
		#expect(units < 0.1, "\(got) is \(units) units in the last place from the incomplete beta at the rounded shapes")
	}

	#if canImport(BusinessMathDecimal)
	static let decimalCeilings: [String: String] = [
		"BetaSubjective cdf 0.004987": "6e-32",
		"BetaSubjective cdf 4.545450": "9e-32",
		"BetaSubjective cdf 6.250312": "3.3e-32",
		"BetaSubjective cdf 7.692311": "3.2e-31",
		"BetaSubjective pdf 0.004987": "6e-32",
		"BetaSubjective pdf 4.545450": "1.2e-31",
		"BetaSubjective pdf 6.250312": "3.2e-32",
		"BetaSubjective pdf 7.692311": "3e-31",
		"Kumaraswamy cdf 100000": "4e-33",
		"Kumaraswamy cdf 1000000": "5e-33",
		"Kumaraswamy cdf 5000": "5e-33",
		"Kumaraswamy cdf 700": "1.7e-33",
		"Kumaraswamy pdf 100000": "8.7e-33",
		"Kumaraswamy pdf 1000000": "1.5e-32",
		"Kumaraswamy pdf 5000": "2.4e-32",
		"Kumaraswamy pdf 700": "5.1e-33",
		"NonCentralF cdf 100000": "3.8e-31",
		"NonCentralF cdf 1000000": "3.3e-31",
		"NonCentralF cdf 2000": "8.1e-31",
		"Pert cdf 1000": "3.2e-33",
		"Pert cdf 100000": "5.8e-33",
		"Pert cdf 1000000": "4.4e-33",
		"Pert pdf 1000": "3.4e-33",
		"Pert pdf 100000": "5.7e-33",
		"Pert pdf 1000000": "3.4e-33"
	]

	@Test("RealDecimal128: the four families at shapes up to 1e6 hold their ceilings")
	@available(anyAppleOS 26.0, *)
	func decimalFamilies() throws {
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
