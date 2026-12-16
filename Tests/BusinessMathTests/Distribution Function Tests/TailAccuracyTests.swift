import Foundation
import Numerics
import Testing
import TestSupport  // testHangGuard — turns a would-be hang into a failure
@testable import BusinessMath
#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif

/// Distribution functions that formed `1 - (something near 1)`, or the distance to an upper bound as `1 - (x - min)/width`,
/// at the arguments where the seeded sweep (`sweep_decimal_families.py`, seed 20261212) found them losing their digits.
///
/// The fixture `decimalTailAccuracy.json` (from `Scripts/reference-fixtures/generate_decimal_tail_accuracy.py`; nothing is
/// drawn) holds, for each reproducing input, mpmath's value at 40 digits in `RealDecimal128` and in `Double` (the oracle
/// is evaluated at the exact `Double` parameters). A case passes when the relative error is within the ceiling measured for
/// that function and type after the fix, which is stated beside the ceiling.
@Suite("Tails and upper bounds keep their digits")
struct TailAccuracyTests {

	struct Case: Decodable {
		let type: String
		let name: String
		let family: String
		let function: String
		let parameters: [String: String]
		let argument: String
		let value: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "decimalTailAccuracy", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "decimalTailAccuracy", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The family at the parameters, or `nil` when the name is unknown or a parameter is missing or refused.
	static func build<T: Real & Sendable>(_ family: String, _ p: [String: String], _ parse: (String) -> T?) -> (any ContinuousDistribution<T>)? {
		func value(_ name: String) -> T? { p[name].flatMap(parse) }
		func whole(_ name: String) -> Int? { p[name].flatMap { Int($0) } }
		switch family {
		case "Cauchy":
			guard let location = value("location"), let scale = value("scale") else { return nil }
			return DistributionCauchy(location: location, scale: scale)
		case "Burr12":
			guard let location = value("location"), let scale = value("scale"), let shape1 = value("shape1"),
				  let shape2 = value("shape2") else { return nil }
			return DistributionBurr12(location: location, scale: scale, shape1: shape1, shape2: shape2)
		case "Reciprocal":
			guard let low = value("min"), let high = value("max") else { return nil }
			return DistributionReciprocal(min: low, max: high)
		case "MinExtreme":
			guard let location = value("location"), let scale = value("scale") else { return nil }
			return DistributionMinExtreme(location: location, scale: scale)
		case "JohnsonSB":
			guard let shape1 = value("shape1"), let shape2 = value("shape2"), let low = value("min"), let high = value("max") else { return nil }
			return DistributionJohnsonSB(shape1: shape1, shape2: shape2, min: low, max: high)
		case "Kumaraswamy":
			guard let shape1 = value("shape1"), let shape2 = value("shape2"), let low = value("min"), let high = value("max") else { return nil }
			return DistributionKumaraswamy(shape1: shape1, shape2: shape2, min: low, max: high)
		case "F":
			guard let first = whole("df1"), let second = whole("df2") else { return nil }
			return DistributionF<T>(df1: first, df2: second)
		case "HypSecant":
			guard let loc = value("loc"), let scale = value("scale") else { return nil }
			return DistributionHypSecant(loc: loc, scale: scale)
		case "InverseGaussian":
			guard let mu = value("mu"), let lambda = value("lambda") else { return nil }
			return DistributionInverseGaussian(mu: mu, lambda: lambda)
		case "BetaGeneralised":
			guard let shape1 = value("shape1"), let shape2 = value("shape2"), let low = value("min"), let high = value("max") else { return nil }
			return DistributionBetaGeneralised(shape1: shape1, shape2: shape2, min: low, max: high)
		case "Pert":
			guard let low = value("min"), let likely = value("likely"), let high = value("max"), let weight = value("lambda") else { return nil }
			return DistributionPert(min: low, likely: likely, max: high, lambda: weight)
		case "BetaSubjective":
			guard let low = value("min"), let likely = value("likely"), let mean = value("mean"), let high = value("max") else { return nil }
			return DistributionBetaSubjective(min: low, likely: likely, mean: mean, max: high)
		default:
			return nil
		}
	}

	/// Worst relative error per `Family.function`, over the cases of one type.
	static func worst<T: Real & Sendable>(_ kind: String, _ parse: (String) -> T?) throws -> [String: (error: T, cases: Int, name: String)] {
		var rows: [String: (error: T, cases: Int, name: String)] = [:]
		for item in try fixture().cases where item.type == kind {
			let built: (any ContinuousDistribution<T>)? = build(item.family, item.parameters, parse)
			let parsedArgument: T? = parse(item.argument)
			let parsedValue: T? = parse(item.value)
			let distribution = try #require(built, "\(item.name): cannot build")
			let argument: T = try #require(parsedArgument)
			let expected: T = try #require(parsedValue)
			let got: T
			switch item.function {
			case "pdf": got = distribution.pdf(argument)
			case "cdf": got = distribution.cdf(argument)
			default: got = distribution.quantile(argument)
			}
			let difference: T = got - expected
			let magnitude: T = abs(expected)
			// Every expected value in the fixture is nonzero.
			let error: T = got.isFinite ? abs(difference) / magnitude : T.infinity
			let key = item.family + "." + item.function
			let previous = rows[key]
			if previous == nil || error > (previous?.error ?? 0) || error.isNaN {
				rows[key] = (error, (previous?.cases ?? 0) + 1, item.name)
			} else if let previous {
				rows[key] = (previous.error, previous.cases + 1, previous.name)
			}
		}
		return rows
	}

	/// The ceilings: `Family.function` to the largest relative error allowed, in decimal and in `Double`.
	///
	/// Each is one decade above the worst error measured after the fix, which is the comment beside it (decimal, `Double`);
	/// before the fix the same cases gave, for example, Kumaraswamy `pdf` 0.25 and Cauchy `cdf` 1e-9 in decimal, and 1.0 in
	/// `Double` for Cauchy and Burr XII (the sweep's figures, reproduced by this fixture).
	static let ceilings: [String: (decimal: String, double: String)] = [
		"Cauchy.cdf": ("1e-33", "1e-15"), // measured 0, 1.1e-16 (before 1e-9, 1.0)
		"Burr12.cdf": ("1e-33", "1e-15"), // 0, 3.4e-16 (before 2.2e-8, 1.0)
		"Reciprocal.cdf": ("1e-31", "1e-14"), // 2.0e-32, 1.3e-15 (before 5.4e-8, 0.096)
		"MinExtreme.cdf": ("1e-32", "1e-14"), // 4.6e-33, 3.0e-15 (before 1.3e-27, 5.6e-8)
		"JohnsonSB.pdf": ("1e-33", "1e-15"), // 0, 6.3e-16 (before 0.040, 0.031)
		"JohnsonSB.cdf": ("1e-33", "1e-15"), // 0, 0 (before 4.9e-7, 6.7e-4)
		"Kumaraswamy.pdf": ("1e-32", "1e-14"), // 2.2e-33, 2.2e-15 (before 0.25, 0.12)
		"Kumaraswamy.cdf": ("1e-33", "1e-15"), // 0, 0 (before 3.7e-9, 1.6e-5)
		"Kumaraswamy.quantile": ("1e-33", "1e-15"), // 1.3e-34, 1.4e-16 (before 3.5e-11, 3.7)
		"F.cdf": ("1e-33", "1e-15"), // 0, 0 (before 6.0e-18, 0: a Double rounds 1 - 6e-18 to 1)
		"HypSecant.quantile": ("1e-33", "1e-15"), // 5.1e-34, 2.1e-16 (before 6.0e-11, 0.017)
		"InverseGaussian.quantile": ("1e-33", "1e-15"), // 0, 3.6e-16 (before 2.1e-11, 0.017)
		"BetaGeneralised.pdf": ("1e-32", "1e-14"), // 4.2e-33, 2.5e-15 (before 1.5e-4, 0.028)
		"BetaGeneralised.cdf": ("1e-33", "1e-15"), // 0, 0 (before 1.3e-12, 8.4e-7)
		"Pert.pdf": ("1e-31", "1e-14"), // 1.8e-32, 2.1e-15 (before 1.8e-12, 0.0032)
		"BetaSubjective.pdf": ("1e-31", "1e-14") // 1.6e-32, 6.7e-15 (before 2.4e-13, 2.6e-4)
	]

	@Test("Double: every function holds its ceiling at the sweep's reproducing inputs", .timeLimit(testHangGuard))
	func doubleTails() throws {
		let rows = try Self.worst("double") { Double($0) }
		#expect(Set(rows.keys) == Set(Self.ceilings.keys), "fixture rows and ceilings differ")
		for (key, ceiling) in Self.ceilings {
			guard let row = rows[key] else { continue }
			FileHandle.standardError.write(Data("MEASURED double \(key) \(row.error) at \(row.name)\n".utf8))
			let limit: Double = try #require(Double(ceiling.double))
			#expect(row.error <= limit, "\(key): worst relative error \(row.error) at \(row.name) exceeds \(limit)")
		}
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: every function holds its ceiling at the sweep's reproducing inputs", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func decimalTails() throws {
		let rows = try Self.worst("decimal") { RealDecimal128($0) }
		#expect(Set(rows.keys) == Set(Self.ceilings.keys), "fixture rows and ceilings differ")
		for (key, ceiling) in Self.ceilings {
			guard let row = rows[key] else { continue }
			FileHandle.standardError.write(Data("MEASURED decimal \(key) \(row.error) at \(row.name)\n".utf8))
			let limit: RealDecimal128 = try #require(RealDecimal128(ceiling.decimal))
			#expect(row.error <= limit, "\(key): worst relative error \(row.error) at \(row.name) exceeds \(limit)")
		}
	}
	#endif
}
