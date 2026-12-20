#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// The non-central chi-squared and non-central F cdfs at subnormal and near-overflow arguments, against
/// `Fixtures/subnormalNonCentral.json` (`Scripts/reference-fixtures/generate_subnormal_noncentral.py`, mpmath at 800 digits).
///
/// `nonCentralChiSquaredCDF` formed `x / 2` and handed the rounded value to a Poisson mixture of central cdfs, and
/// `nonCentralFCDF` formed `d1 f / (d1 f + d2)`: both round once their result is below the smallest normal number, the defect
/// `SubnormalArgumentTests` measures for the central distributions. The package has no non-central density.
@Suite("Non-central chi-squared and F cdfs at subnormal and near-overflow arguments", .timeLimit(testHangGuard))
struct SubnormalNonCentralTests {

	struct Case: Decodable {
		let family: String
		let precision: String
		let parameters: [String: String]
		let function: String
		let argument: String
		let kind: String
		let value: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "subnormalNonCentral", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "subnormalNonCentral", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The worst relative error per `family [subnormal|large]` over the `exact` cases; every `underflow` case must answer a
	/// finite number in `[0, floor)`.
	static func worst<T: Real & Sendable>(precision: String, floor: T, _ read: (String) -> T?) throws -> [String: (error: T, note: String)] {
		var worst: [String: (error: T, note: String)] = [:]
		for item in try fixture().cases where item.precision == precision {
			guard let x = read(item.argument), let exact = read(item.value), let lambda = read(item.parameters["lambda"] ?? "") else {
				Issue.record("\(item.family) \(item.parameters): the case did not build")
				continue
			}
			var got: T = T.nan
			do {
				if item.family == "NonCentralChiSquared" {
					guard let df = item.parameters["df"].flatMap({ Int($0) }) else { continue }
					got = try nonCentralChiSquaredCDF(x: x, df: df, lambda: lambda)
				} else {
					guard let first = item.parameters["df1"].flatMap({ Int($0) }),
						let second = item.parameters["df2"].flatMap({ Int($0) }) else { continue }
					got = try nonCentralFCDF(f: x, df1: first, df2: second, lambda: lambda)
				}
			} catch {
				Issue.record("\(item.family) \(item.parameters) x = \(item.argument): threw \(error)")
				continue
			}
			if item.kind == "underflow" {
				let small: Bool = got.isFinite && got >= 0 && got < floor
				#expect(small, "\(item.family) \(item.parameters) x = \(item.argument): \(got) where the true value is \(item.value)")
				continue
			}
			let gap: T = got - exact
			let size: T = abs(gap)
			let error: T = got.isFinite ? size / abs(exact) : T.infinity
			let largeFloor: T = T.greatestFiniteMagnitude.squareRoot().squareRoot()
			let region: String = x < T.leastNormalMagnitude ? " subnormal" : (x > largeFloor ? " large" : "")
			let key = "\(item.family)\(region)"
			if worst[key] == nil || error > (worst[key]?.error ?? 0) {
				worst[key] = (error, "\(item.parameters) x = \(item.argument): \(got) against \(item.value)")
			}
		}
		return worst
	}

	/// The worst relative error per key, measured on 2026-12-19 and rounded up. A key that is absent measured under 1e-15: the
	/// subnormal non-central chi-squared cdf is one `exp` and the central cdf's leading term. Before the fix both `subnormal` keys
	/// measured 1.0 (the answer was 0 for 1.4e-162). The 3e-14 to 6e-14 figures are the mixture's own conditioning at normal `x` (it
	/// does not take the new branch) and the log-form beta at the edge of the normal range; `large` 4.7e-15 is the mixture's sum
	/// falling an ulp short of 1 at 1e100. The decimal 9e-30 is the same mixture's conditioning (four digits under the type's 34).
	static let doubleCeilings: [String: Double] = [
		"NonCentralChiSquared": 3e-14,
		"NonCentralChiSquared large": 5e-15,
		"NonCentralF": 4.5e-14,
		"NonCentralF large": 5e-15,
		"NonCentralF subnormal": 6e-14
	]

	@Test("Double: both cdfs at subnormal, near-normal and near-overflow arguments hold their measured ceiling")
	func doubleFamilies() throws {
		let worst = try Self.worst(precision: "double", floor: 1e-300) { Double($0) }
		#expect(worst.count >= 4, "\(worst.count) keys")
		for (key, entry) in worst.sorted(by: { $0.key < $1.key }) {
			let ceiling: Double = Self.doubleCeilings[key] ?? 1e-15
			#expect(entry.error <= ceiling, "\(key): worst \(entry.error); \(entry.note)")
		}
	}

	#if canImport(BusinessMathDecimal)
	/// The worst relative error per key in `RealDecimal128`.
	static let decimalCeilings: [String: String] = [
		"NonCentralChiSquared": "9e-30",
		"NonCentralF": "1.1e-29"
	]

	@Test("RealDecimal128: the same cdfs at the same magnitudes hold their measured ceiling")
	@available(anyAppleOS 26.0, *)
	func decimalFamilies() throws {
		typealias D = RealDecimal128
		let worst = try Self.worst(precision: "decimal", floor: try #require(D("1e-6000"))) { D($0) }
		#expect(worst.count >= 2, "\(worst.count) keys")
		for (key, entry) in worst.sorted(by: { $0.key < $1.key }) {
			let text: String = Self.decimalCeilings[key] ?? "1e-33"
			let ceiling: D = try #require(D(text))
			#expect(entry.error <= ceiling, "\(key): worst \(entry.error); \(entry.note)")
		}
	}
	#endif
}
