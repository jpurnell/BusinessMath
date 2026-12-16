import Foundation
import Numerics
import Testing
import TestSupport  // testHangGuard — turns a would-be hang into a failure
@testable import BusinessMath
#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif

/// The metalog's density and distribution function beside a support bound and far in a tail.
///
/// The seeded family sweep found the bounded metalog losing them within about 1e-26 of a bound: the distribution function
/// bisected on the probability and compared `quantile(p)` with `x`, and that quantile rounds onto the type's grid at the
/// bound (a distance of 4e-4 at 1e-27 from it, in a 34-digit type) and a probability near one has an absolute resolution
/// of 1e-34 against a tail of 1e-26.
///
/// The fixture `metalogBounds.json` is from `Scripts/reference-fixtures/generate_metalog_bounds.py` (seed 20261216, the
/// draw server of `decimal-sweep`): five parameter sets, arguments at every decade from 1e-3 to 1e-30 beside each bound
/// and at the quantile of every tail probability from 1e-3 to 1e-30, mpmath's value at 40 digits, in `RealDecimal128` and
/// in `Double` (the oracle is evaluated at the exact `Double` coefficients and argument).
@Suite("The metalog keeps its digits beside a bound and in a tail")
struct MetalogBoundsTests {

	struct Case: Decodable {
		let type: String
		let set: String
		let kind: String
		let id: String
		let coefficients: String
		let boundedness: String
		let argument: String
		let pdf: String
		let cdf: String
	}

	struct Fixture: Decodable {
		let reference: String
		let doubleCollapsed: Int
		let decimalOnBound: Int
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "metalogBounds", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "metalogBounds", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	static func metalog<T: Real & Sendable>(_ item: Case, _ parse: (String) -> T?) -> DistributionMetalog<T>? {
		let coefficients: [T] = item.coefficients.split(separator: ",").compactMap { parse(String($0)) }
		let parts: [String] = item.boundedness.split(separator: ":").map { String($0) }
		let boundedness: MetalogBoundedness<T>
		switch parts.first {
		case "unbounded": boundedness = .unbounded
		case "below":
			guard parts.count == 2, let lower = parse(parts[1]) else { return nil }
			boundedness = .boundedBelow(lower: lower)
		case "above":
			guard parts.count == 2, let upper = parse(parts[1]) else { return nil }
			boundedness = .boundedAbove(upper: upper)
		case "bounded":
			guard parts.count == 3, let lower = parse(parts[1]), let upper = parse(parts[2]) else { return nil }
			boundedness = .bounded(lower: lower, upper: upper)
		default: return nil
		}
		switch Result(catching: { try DistributionMetalog(coefficients: coefficients, boundedness: boundedness) }) {
		case .success(let value): return value
		case .failure: return nil
		}
	}

	/// Worst relative error per `function.kind`, over the cases of one type, with the case that produced it.
	static func worst<T: Real & Sendable>(_ kind: String, _ parse: (String) -> T?) throws -> [String: (error: T, cases: Int, id: String)] {
		var rows: [String: (error: T, cases: Int, id: String)] = [:]
		for item in try fixture().cases where item.type == kind {
			let built: DistributionMetalog<T>? = metalog(item, parse)
			let distribution = try #require(built, "\(item.id): cannot build")
			let parsedArgument: T? = parse(item.argument)
			let argument: T = try #require(parsedArgument)
			for function in ["pdf", "cdf"] {
				let expectedText: String = function == "pdf" ? item.pdf : item.cdf
				let parsedValue: T? = parse(expectedText)
				let expected: T = try #require(parsedValue)
				let got: T = function == "pdf" ? distribution.pdf(argument) : distribution.cdf(argument)
				let difference: T = got - expected
				let magnitude: T = abs(expected)
				// Every expected value in the fixture is nonzero.
				let error: T = got.isFinite ? abs(difference) / magnitude : T.infinity
				let key = function + "." + item.kind
				let previous = rows[key]
				if previous == nil || error > (previous?.error ?? 0) || error.isNaN {
					rows[key] = (error, (previous?.cases ?? 0) + 1, item.id)
				} else if let previous {
					rows[key] = (previous.error, previous.cases + 1, previous.id)
				}
			}
		}
		return rows
	}

	/// The ceilings: `function.kind` to the largest relative error allowed, in decimal and in `Double`.
	///
	/// Each is a little above the worst error measured after the fix (the comment, decimal then `Double`); a `Double`
	/// loses two digits to the conditioning of the problem itself (a point 1e-30 from a bound is `z = -69` on the
	/// unbounded scale, and a relative error `e` in `z` is `|z| e` in the probability). Before the fix, the same cases
	/// gave relative errors of 1 (the answer was zero, or a probability at the wrong decade) for the density and the
	/// lower-bound distribution function in both types, and 1e-25 (decimal) and 1.4e-12 (`Double`) for the upper side.
	static let ceilings: [String: (decimal: String, double: String)] = [
		"pdf.nearLower": ("1e-30", "1e-13"), // 2.5e-32, 1.9e-14 (before 1, 1)
		"cdf.nearLower": ("1e-30", "1e-13"), // 2.9e-32, 2.1e-14 (before 1, 1)
		"pdf.nearUpper": ("1e-30", "1e-13"), // 1.8e-32, 1.7e-14 (before 1, 1)
		"cdf.nearUpper": ("1e-30", "1e-13"), // 0, 0 (before 3.4e-26, 8.3e-13)
		"pdf.lowerTail": ("1e-30", "1e-13"), // 2.3e-32, 2.0e-14 (before 1, 1)
		"cdf.lowerTail": ("1e-30", "1e-13"), // 2.5e-32, 2.2e-14 (before 1, 1)
		"pdf.upperTail": ("1e-30", "1e-13"), // 6.1e-32, 2.4e-14 (before 1, 1)
		"cdf.upperTail": ("1e-30", "1e-13") // 0, 0 (before 1.0e-25, 1.4e-12)
	]

	@Test("The fixture covers every set, every decade and both types", .timeLimit(testHangGuard))
	func fixtureCoverage() throws {
		let fixture = try Self.fixture()
		for kind in ["decimal", "double"] {
			let items = fixture.cases.filter { $0.type == kind }
			#expect(Set(items.map { $0.set }).count == 5, "\(kind): sets")
			for set in Set(items.map { $0.set }) {
				let decades = Set(items.filter { $0.set == set }.map { $0.id.split(separator: ".").last.map(String.init) ?? "" })
				if kind == "decimal" { #expect(decades.count == 28, "\(kind) \(set): \(decades.count) decades") }
				#expect(decades.count >= 14, "\(kind) \(set): \(decades.count) decades")
			}
		}
		let decimalCount = fixture.cases.filter { $0.type == "decimal" }.count
		// Sixteen kinds of argument over the five sets, 28 decades each.
		// A decimal argument that rounds onto a bound is counted in the fixture and not written.
		#expect(decimalCount + fixture.decimalOnBound == 16 * 28, "decimal cases: \(decimalCount), on a bound \(fixture.decimalOnBound)")
	}

	@Test("Double: the density and distribution function hold their ceilings beside a bound and in a tail", .timeLimit(testHangGuard))
	func doubleBounds() throws {
		let rows = try Self.worst("double") { Double($0) }
		#expect(Set(rows.keys) == Set(Self.ceilings.keys), "fixture rows and ceilings differ")
		for (key, ceiling) in Self.ceilings {
			guard let row = rows[key] else { continue }
			FileHandle.standardError.write(Data("MEASURED double \(key) \(row.error) at \(row.id) over \(row.cases)\n".utf8))
			let limit: Double = try #require(Double(ceiling.double))
			#expect(row.error <= limit, "\(key): worst relative error \(row.error) at \(row.id) exceeds \(limit)")
		}
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: the density and distribution function hold their ceilings beside a bound and in a tail", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func decimalBounds() throws {
		let rows = try Self.worst("decimal") { RealDecimal128($0) }
		#expect(Set(rows.keys) == Set(Self.ceilings.keys), "fixture rows and ceilings differ")
		for (key, ceiling) in Self.ceilings {
			guard let row = rows[key] else { continue }
			FileHandle.standardError.write(Data("MEASURED decimal \(key) \(row.error) at \(row.id) over \(row.cases)\n".utf8))
			let limit: RealDecimal128 = try #require(RealDecimal128(ceiling.decimal))
			#expect(row.error <= limit, "\(key): worst relative error \(row.error) at \(row.id) exceeds \(limit)")
		}
	}
	#endif
}
