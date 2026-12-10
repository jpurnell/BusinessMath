#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// The multivariate normal and log-normal and the Nelson-Siegel curve in `RealDecimal128`, against
/// `Fixtures/decimalModels.json` (`Scripts/reference-fixtures/generate_decimal_models.py`, mpmath at 120 digits, values at 40 significant digits).
///
/// The multivariate samplers consume generator words, so the test feeds them a scripted generator that returns the words listed in the
/// fixture (`WORD_STRIDE * (k + 1) mod 2^64`: chosen, not drawn); the oracle maps each word to the uniform the package does, applies the
/// Box-Muller sine branch, multiplies by the Cholesky factor of the correlation matrix and scales. An error here is relative,
/// `|got - expected| / |expected|`, or absolute where the expected value is zero.
@available(anyAppleOS 26.0, *)
enum DecimalModels {

	typealias D = RealDecimal128

	struct Case: Decodable {
		let model: String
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

	/// A generator that returns the given words in order.
	struct Scripted: RandomNumberGenerator {
		private let words: [UInt64]
		private var position: Int = 0

		init(words: [UInt64]) { self.words = words }

		mutating func next() -> UInt64 {
			guard !words.isEmpty else { return 0 }
			let word: UInt64 = words[position % words.count]
			position += 1
			return word
		}
	}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "decimalModels", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "decimalModels", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	static func numbers(_ text: String?) -> [D]? {
		guard let text else { return nil }
		var out: [D] = []
		for part in text.split(separator: ",") {
			guard let value = D(String(part)) else { return nil }
			out.append(value)
		}
		return out
	}

	static func matrix(_ text: String?) -> [[D]]? {
		guard let text else { return nil }
		var rows: [[D]] = []
		for row in text.split(separator: ";") {
			guard let values = numbers(String(row)) else { return nil }
			rows.append(values)
		}
		return rows
	}

	/// The answer for one case as a list of numbers, or `nil` when the model, the function or a parameter is not understood.
	static func evaluate(_ item: Case) -> [D]? {
		let p = item.parameters
		let indices: [Int] = item.argument.split(separator: ",").compactMap { Int($0) }
		switch item.model {
		case "MVNormal":
			guard let means = numbers(p["means"]), let covariance = matrix(p["covariance"]),
				  let model = Result(catching: { try DistributionMVNormal(means: means, covarianceMatrix: covariance) }).successValue
			else { return nil }
			switch item.function {
			case "sample":
				var generator = Scripted(words: item.argument.split(separator: ",").compactMap { UInt64($0) })
				return model.sample(using: &generator)
			case "correlation": return model.correlationMatrix.flatMap { $0 }
			case "standardDeviations": return model.standardDeviations
			default: return nil
			}
		case "MVLogNormal":
			guard let logMeans = numbers(p["logMeans"]), let scales = numbers(p["logStandardDeviations"]), let correlation = matrix(p["correlation"]),
				  let model = Result(catching: { try DistributionMVLogNormal(logMeans: logMeans, logStandardDeviations: scales, correlationMatrix: correlation) }).successValue
			else { return nil }
			switch item.function {
			case "sample":
				var generator = Scripted(words: item.argument.split(separator: ",").compactMap { UInt64($0) })
				return model.sample(using: &generator)
			case "expectedValues": return model.expectedValues
			case "variances": return model.variances
			case "covariance":
				guard indices.count == 2, let value = model.covariance(indices[0], indices[1]) else { return nil }
				return [value]
			case "impliedValueCorrelation":
				guard indices.count == 2, let value = model.impliedValueCorrelation(indices[0], indices[1]) else { return nil }
				return [value]
			default: return nil
			}
		case "NelsonSiegel":
			guard let beta0 = value(p["beta0"]), let beta1 = value(p["beta1"]), let beta2 = value(p["beta2"]), let lambda = value(p["lambda"])
			else { return nil }
			let curve = NelsonSiegelYieldCurve<D>(parameters: NelsonSiegelParameters(beta0: beta0, beta1: beta1, beta2: beta2, lambda: lambda))
			switch item.function {
			case "yield":
				guard let maturity = D(item.argument) else { return nil }
				return [curve.yield(maturity: maturity)]
			case "forwardRate":
				guard let maturity = D(item.argument) else { return nil }
				return [curve.forwardRate(maturity: maturity)]
			case "price":
				let parts = item.argument.split(separator: ",").map { String($0) }
				guard parts.count == 4, let maturity = D(parts[0]), let coupon = D(parts[1]), let face = D(parts[2]), let frequency = Int(parts[3])
				else { return nil }
				let bond = BondMarketData<D>(maturity: maturity, couponRate: coupon, faceValue: face, marketPrice: 0, frequency: frequency)
				return [curve.price(bond: bond)]
			default: return nil
			}
		default:
			return nil
		}
	}

	static func value(_ text: String?) -> D? {
		guard let text else { return nil }
		return D(text)
	}

	/// The worst error over the entries of one case, or `nil` when it cannot be evaluated or an entry is not a number.
	static func error(_ item: Case) -> D? {
		guard let got = evaluate(item), let expected = numbers(item.value), got.count == expected.count, !got.isEmpty else { return nil }
		var worst: D = 0
		for (a, b) in zip(got, expected) {
			guard !a.isNaN else { return nil }
			let gap: D = a - b
			let size: D = gap < 0 ? -gap : gap
			let magnitude: D = b < 0 ? -b : b
			let measured: D = magnitude > 0 ? size / magnitude : size
			if measured > worst { worst = measured }
		}
		return worst
	}

	static func worst(_ model: String, _ function: String, in fixture: Fixture) -> (error: D, cases: Int, failed: Int) {
		var worst: D = 0
		var cases = 0
		var failed = 0
		for item in fixture.cases where item.model == model && item.function == function {
			cases += 1
			guard let measured = error(item) else {
				failed += 1
				continue
			}
			if measured > worst { worst = measured }
		}
		return (worst, cases, failed)
	}

	/// The largest error each function may show on the fixture, in `RealDecimal128`.
	static let ceilings: [(model: String, function: String, relative: String)] = [
		("MVNormal", "sample", "1e-32"),
		("MVNormal", "correlation", "0"),
		("MVNormal", "standardDeviations", "0"),
		("MVLogNormal", "sample", "1e-33"),
		("MVLogNormal", "expectedValues", "0"),
		("MVLogNormal", "variances", "1e-33"),
		("MVLogNormal", "covariance", "1e-33"),
		("MVLogNormal", "impliedValueCorrelation", "1e-33"),
		("NelsonSiegel", "yield", "1e-33"),
		("NelsonSiegel", "forwardRate", "1e-33"),
		("NelsonSiegel", "price", "1e-33")
	]
}

extension Result {
	/// The success value, or `nil`.
	fileprivate var successValue: Success? {
		switch self {
		case .success(let value): return value
		case .failure: return nil
		}
	}
}

@Suite("Multivariate models and the Nelson-Siegel curve in RealDecimal128 against a 40-digit reference")
struct DecimalModelsTests {
	@Test("Every model function holds its decimal ceiling on every fixture case, and none fails to return")
	@available(anyAppleOS 26.0, *)
	func holdsItsCeilings() throws {
		let fixture = try DecimalModels.fixture()
		var seen: Set<String> = []
		for item in fixture.cases { seen.insert(item.model + "." + item.function) }
		var covered: Set<String> = []
		for ceiling in DecimalModels.ceilings { covered.insert(ceiling.model + "." + ceiling.function) }
		#expect(seen.subtracting(covered) == [], "fixture functions with no ceiling")
		for ceiling in DecimalModels.ceilings {
			let limit: DecimalModels.D = try #require(DecimalModels.D(ceiling.relative))
			let measured = DecimalModels.worst(ceiling.model, ceiling.function, in: fixture)
			#expect(measured.cases >= 2, "\(ceiling.model).\(ceiling.function) has \(measured.cases) cases")
			#expect(measured.failed == 0, "\(ceiling.model).\(ceiling.function): \(measured.failed) cases failed")
			#expect(measured.error <= limit, "\(ceiling.model).\(ceiling.function): worst error \(measured.error) exceeds \(limit)")
		}
	}

	@Test("A decimal ceiling is within two decades of what is measured, unless the measured error is zero")
	@available(anyAppleOS 26.0, *)
	func ceilingsAreNotLoose() throws {
		let fixture = try DecimalModels.fixture()
		for ceiling in DecimalModels.ceilings {
			let limit: DecimalModels.D = try #require(DecimalModels.D(ceiling.relative))
			let measured = DecimalModels.worst(ceiling.model, ceiling.function, in: fixture)
			let floor: DecimalModels.D = limit / 100
			let exact: Bool = measured.error == 0
			#expect(exact || measured.error >= floor, "\(ceiling.model).\(ceiling.function): worst \(measured.error) is far below its ceiling \(limit)")
		}
	}
}
#endif
