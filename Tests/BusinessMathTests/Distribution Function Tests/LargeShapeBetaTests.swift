#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// The regularized incomplete beta and the distributions built on it (beta, generalised beta, F, Pearson VI, Student *t* and T) at
/// large shapes, against `Fixtures/largeShapeBeta.json` (`Scripts/reference-fixtures/generate_large_shape_beta.py`, the continued
/// fraction of the family sweep's oracle at 120 digits).
///
/// The prefix `x^a (1 - x)^b / B(a, b)` of the incomplete beta was formed as `a ln x + b ln(1 - x) - ln B(a, b)`, three numbers of
/// size `a ln a`; `LargeShapeGammaTests` and `LargeShapeDensityTests` measured the same cancellation for the incomplete gamma and the
/// densities.
@Suite("Incomplete beta and its distributions at large shapes", .timeLimit(testHangGuard))
struct LargeShapeBetaTests {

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
		let nested: URL? = Bundle.module.url(forResource: "largeShapeBeta", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "largeShapeBeta", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The key's shape: the largest of the shape parameters, as an integer.
	static func shape(_ item: Case) -> String {
		let names = ["a", "b", "alpha", "beta", "alpha1", "alpha2", "shape1", "shape2", "df1", "df2", "degreesOfFreedom"]
		var largest = 0
		for name in names {
			if let text = item.parameters[name], name != "beta" || item.family == "Beta", let value = Int(text) { largest = max(largest, value) }
		}
		return "\(largest)"
	}

	static func worst<T: Real & Sendable>(precision: String, _ read: (String) -> T?) throws -> [String: (error: T, note: String)] {
		var worst: [String: (error: T, note: String)] = [:]
		for item in try fixture().cases where item.precision == precision {
			guard let x = read(item.argument), let exact = read(item.value) else {
				Issue.record("\(item.family) \(item.parameters): the case did not read")
				continue
			}
			var got: T = T.nan
			if item.family == "IncompleteBeta" {
				guard let a = item.parameters["a"].flatMap(read), let b = item.parameters["b"].flatMap(read) else { continue }
				do { got = try regularizedIncompleteBeta(x: x, a: a, b: b) } catch {
					Issue.record("IncompleteBeta \(item.parameters) x = \(item.argument): threw \(error)")
					continue
				}
			} else if item.family == "BetaGeneralised" {
				guard let first = item.parameters["shape1"].flatMap(read), let second = item.parameters["shape2"].flatMap(read),
					let low = item.parameters["min"].flatMap(read), let high = item.parameters["max"].flatMap(read),
					let distribution = DistributionBetaGeneralised(shape1: first, shape2: second, min: low, max: high) else { continue }
				got = distribution.cdf(x)
			} else {
				guard let distribution = LargeShapeDensityTests.build(item.family, item.parameters, read) else {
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

	/// The worst relative error per key in `Double`, measured on 2026-12-21 and rounded up; a key that is absent measured under 1e-15.
	/// Before the saddle-point prefix and the asymmetric `logBeta` the same keys measured, at the largest shape of each: the incomplete
	/// beta and the beta and generalised beta cdfs 8.8e-11 (a = 50,000), F 2.8e-10 (d2 = 1e6), Pearson VI 1.5e-11, Student *t* and T
	/// 1.5e-9 (df 1e6). After them (2026-12-19) 1e-13 to 8e-12 remained, which was the answer's sensitivity to the last digit of its
	/// argument and of each coefficient of the continued fraction (`d ln I / dx` is `a/x`: 5e5 at df 1e6 times half an ulp, and the
	/// recurrence's coefficients differ from its fixed point by `1/a`, so each one's rounding is amplified alike). The continued fraction,
	/// its argument and the density's deviances are now carried in two words (`DoubleWord`), and Student *t* and F take `x` and `1 - x`
	/// from exact products and one quotient each: Student *t* cdf at df 1e6 8.0e-12 to 1.6e-15, F cdf at (1e6, 1e5) 5.1e-13 to 4.9e-15,
	/// the beta cdf at a = 50,000 2.5e-13 to 1.3e-14. What is left in the tails is the exponent: `exp` of a sum of order 30 to 55 is
	/// right to `|sum| ε`. The generalised beta and Pearson VI keys take their argument already rounded from `(x - min)/width` and
	/// `1/(1 + y)`, which is the 1e-14 to 2e-13 there.
	static let doubleCeilings: [String: Double] = [
		"Beta cdf 500": 1.1e-14,
		"Beta cdf 5000": 8e-15,
		"Beta cdf 50000": 1.6e-14,
		"BetaGeneralised cdf 500": 1e-14,
		"BetaGeneralised cdf 5000": 3e-14,
		"BetaGeneralised cdf 50000": 2e-13,
		"F cdf 100000": 2.2e-14,
		"F cdf 1000000": 6e-15,
		"F cdf 2000": 2.7e-14,
		"IncompleteBeta lower 500": 1.1e-14,
		"IncompleteBeta lower 5000": 8e-15,
		"IncompleteBeta lower 50000": 1.6e-14,
		// Pearson VI's cdf, since its argument `x / (x + β)` is two words (2026-12-25): measured 1.47e-16, 1.46e-16 and 2.01e-16 on
		// arm64 macOS, and each ceiling is twice that. With the argument rounded to one word they were 2.5e-15, 2e-14 and 2.5e-13.
		"Pearson6 cdf 500": 3e-16,
		"Pearson6 cdf 5000": 3e-16,
		"Pearson6 cdf 50000": 4.1e-16,
		"StudentT cdf 1000": 2.2e-15,
		"StudentT cdf 10000": 3.3e-15,
		"StudentT cdf 100000": 1.5e-15, // Linux CI measured 1.40e-15 (macOS under 1.1e-15): libm exp/log differ
		"StudentT cdf 1000000": 2e-15,
		"T cdf 1000": 2.2e-15,
		"T cdf 10000": 3.3e-15,
		"T cdf 100000": 1.7e-15, // Linux CI measured 1.61e-15 (macOS under 1.1e-15)
		"T cdf 1000000": 2e-15
	]

	@Test("Double: the incomplete beta and the beta, generalised beta, F, Pearson VI, Student t and T cdfs at shapes 500 to 1e6")
	func doubleBeta() throws {
		let worst = try Self.worst(precision: "double") { Double($0) }
		#expect(worst.count >= 20, "\(worst.count) keys")
		for (key, entry) in worst.sorted(by: { $0.key < $1.key }) {
			let ceiling: Double = Self.doubleCeilings[key] ?? 1e-15
			#expect(entry.error <= ceiling, "\(key): worst \(entry.error); \(entry.note)")
		}
	}

	#if canImport(BusinessMathDecimal)
	/// The worst relative error per key in `RealDecimal128`, shapes below the saddle-point threshold (about 1,200: Beta 700, F 2000,
	/// Pearson VI 500, Student *t* 1000) and above it. Before the prefix change the cdfs at 30,000 measured 2.0e-29 (beta), F 5.4e-29
	/// (d = 20,000) and Pearson VI 9.1e-29 (20,000).
	static let decimalCeilings: [String: String] = [
		"Beta cdf 3000": "6e-33",
		"Beta cdf 30000": "3e-33",
		"Beta cdf 700": "7e-33",
		"Beta pdf 3000": "7e-33",
		"Beta pdf 30000": "4.3e-33",
		"Beta pdf 700": "7e-33",
		"F cdf 100000": "8e-33",
		"F cdf 2000": "4.3e-33",
		"F cdf 20000": "4.7e-33",
		"F pdf 100000": "1.5e-32",
		"F pdf 20": "3.2e-33",
		"F pdf 2000": "4.7e-33",
		"F pdf 20000": "1.5e-32",
		"F pdf 30": "7e-33",
		"F pdf 300": "2e-32",
		"F pdf 900": "4.4e-33",
		"F pdf 1000000": "2.2e-32",
		"F cdf 20": "2.2e-33",
		"F cdf 30": "3e-33",
		"F cdf 300": "9.2e-32",
		"F cdf 900": "1.6e-33",
		"F cdf 1000000": "1e-32",
		// Pearson VI's cdf with its argument in two words (2026-12-25): measured 2e-34, 0 and 4e-34, against 1.3e-32, 1.4e-32 and
		// 2.1e-33 before. Each ceiling is twice the measurement, and one unit in the last place of a value near one where it was zero.
		"Pearson6 cdf 20000": "4e-34",
		"Pearson6 cdf 500": "1e-33",
		"Pearson6 cdf 5000": "8e-34",
		"Pearson6 pdf 20000": "7.4e-32",
		"Pearson6 pdf 500": "2.3e-31",
		"Pearson6 pdf 5000": "2.9e-32",
		"StudentT cdf 1000": "1.9e-30",
		"StudentT cdf 10000": "1.6e-33",
		"StudentT cdf 100000": "7.1e-33",
		"StudentT pdf 1000": "3.5e-31",
		"StudentT pdf 10000": "5.8e-33",
		"StudentT pdf 100000": "4.2e-33",
		"T cdf 1000": "1.9e-30",
		"T cdf 10000": "1.6e-33",
		"T cdf 100000": "7.1e-33",
		"T pdf 1000": "3.5e-31",
		"T pdf 10000": "5.8e-33",
		"T pdf 100000": "4.2e-33"
	]

	@Test("RealDecimal128: beta, F, Pearson VI, Student t and T densities and cdfs, below and above the saddle-point threshold")
	@available(anyAppleOS 26.0, *)
	func decimalBeta() throws {
		typealias D = RealDecimal128
		let worst = try Self.worst(precision: "decimal") { D($0) }
		#expect(worst.count >= 10, "\(worst.count) keys")
		for (key, entry) in worst.sorted(by: { $0.key < $1.key }) {
			let text: String = Self.decimalCeilings[key] ?? "1e-33"
			let ceiling: D = try #require(D(text))
			#expect(entry.error <= ceiling, "\(key): worst \(entry.error); \(entry.note)")
		}
	}
	#endif
}
