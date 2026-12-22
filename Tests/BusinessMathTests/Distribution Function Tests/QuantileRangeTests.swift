#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// A quantile whose true value lies outside the range of the type, against `Fixtures/quantileRange.json`
/// (`Scripts/reference-fixtures/generate_quantile_range.py`: mpmath at 50 digits, a fixed parameter set, nothing drawn).
///
/// The quantile is the generalised inverse, the smallest representable `x` with `cdf(x) >= p`. Beyond `greatestFiniteMagnitude` that
/// set is empty and the answer is an infinity (`.overflow`); a positive root that rounds to zero is not answered by zero, since
/// `cdf(0) = 0 < p`, but by the smallest positive number (`.underflow`). Each case here asserts the exact case, then the exact number
/// `quantile` returns for it, and for an in-range neighbour the value against the root.
@Suite("Quantiles outside the range of the type", .timeLimit(testHangGuard))
struct QuantileRangeTests {

	struct Case: Decodable {
		let family: String
		let precision: String
		let parameters: [String: String]
		let p: String
		let kind: String
		let value: String?
		let log10: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "quantileRange", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "quantileRange", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The distribution a case names, or `nil` if its parameters did not read.
	static func build<T: Real & Sendable>(_ item: Case, _ read: (String) -> T?) -> (any ContinuousDistribution<T>)? {
		func n(_ key: String) -> T? { item.parameters[key].flatMap(read) }
		switch item.family {
		case "Gamma":
			guard let shape = n("shape"), let scale = n("scale") else { return nil }
			return DistributionGamma(shape: shape, scale: scale)
		case "ChiSquared":
			guard let df = n("degreesOfFreedom") else { return nil }
			return DistributionChiSquared(realDegreesOfFreedom: df)
		case "Erlang":
			guard let stages = item.parameters["stages"].flatMap({ Int($0) }), let scale = n("scale") else { return nil }
			return DistributionErlang(stages: stages, scale: scale)
		case "Beta":
			guard let alpha = n("alpha"), let beta = n("beta") else { return nil }
			return DistributionBeta(alpha: alpha, beta: beta)
		case "Pearson6":
			guard let alpha1 = n("alpha1"), let alpha2 = n("alpha2"), let beta = n("beta") else { return nil }
			return DistributionPearson6(alpha1: alpha1, alpha2: alpha2, beta: beta)
		case "Burr12":
			guard let location = n("location"), let scale = n("scale"), let shape1 = n("shape1"), let shape2 = n("shape2") else { return nil }
			return DistributionBurr12(location: location, scale: scale, shape1: shape1, shape2: shape2)
		case "F":
			guard let df1 = item.parameters["df1"].flatMap({ Int($0) }), let df2 = item.parameters["df2"].flatMap({ Int($0) }) else { return nil }
			return DistributionF(df1: df1, df2: df2)
		case "Pearson5":
			guard let alpha = n("alpha"), let beta = n("beta") else { return nil }
			return DistributionPearson5(alpha: alpha, beta: beta)
		case "Dagum":
			guard let location = n("location"), let scale = n("scale"), let shape1 = n("shape1"), let shape2 = n("shape2") else { return nil }
			return DistributionDagum(location: location, scale: scale, shape1: shape1, shape2: shape2)
		case "Metalog":
			guard let list = item.parameters["coefficients"], let kind = item.parameters["boundedness"] else { return nil }
			let coefficients: [T] = list.split(separator: ",").compactMap { read(String($0)) }
			guard coefficients.count == list.split(separator: ",").count else { return nil }
			let boundedness: MetalogBoundedness<T> = kind == "unbounded" ? .unbounded : .boundedBelow(lower: 0)
			return try? DistributionMetalog(coefficients: coefficients, boundedness: boundedness)
		default:
			return nil
		}
	}

	/// What a case got, as the failures it produced (empty when it agrees with the fixture).
	static func failures<T: Real & Sendable>(precision: String, tolerance: T, _ read: (String) -> T?) throws -> [String] {
		var failed: [String] = []
		var checked = 0
		for item in try fixture().cases where item.precision == precision {
			let label = "\(item.family) \(item.parameters) p = \(item.p) (1e\(item.log10))"
			guard let p = read(item.p), let distribution = build(item, read) else {
				failed.append("\(label): the case did not build")
				continue
			}
			checked += 1
			let result: QuantileResult<T> = distribution.quantileResult(p)
			let number: T = distribution.quantile(p)
			switch item.kind {
			case "overflowPlus":
				if result != .overflow(sign: .plus) { failed.append("\(label): quantileResult \(result), expected overflow plus") }
				if number != T.infinity { failed.append("\(label): quantile \(number), expected +infinity") }
			case "overflowMinus":
				if result != .overflow(sign: .minus) { failed.append("\(label): quantileResult \(result), expected overflow minus") }
				if number != -T.infinity { failed.append("\(label): quantile \(number), expected -infinity") }
			case "underflow":
				if result != .underflow { failed.append("\(label): quantileResult \(result), expected underflow") }
				if number != T.leastNonzeroMagnitude { failed.append("\(label): quantile \(number), expected the smallest positive number") }
			default:
				guard let text = item.value, let exact = read(text) else {
					failed.append("\(label): the expected value did not read")
					continue
				}
				let gap: T = number - exact
				let relative: T = tolerance * abs(exact)
				let bound: T = Swift.max(relative, 2 * T.leastNonzeroMagnitude) // a subnormal root has fewer digits than the tolerance asks for
				if !(abs(gap) <= bound) { failed.append("\(label): quantile \(number) against \(text)") }
				if result != .value(number) { failed.append("\(label): quantileResult \(result), expected value \(number)") }
			}
		}
		if checked < 70 { failed.append("only \(checked) cases checked") }
		return failed
	}

	@Test("Double: overflow, underflow and in-range quantiles are the case the generalised inverse names")
	func doubleRange() throws {
		let failed = try Self.failures(precision: "double", tolerance: 1e-9) { Double($0) }
		#expect(failed.isEmpty, "\(failed.count) of the cases disagree:\n\(failed.joined(separator: "\n"))")
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: overflow, underflow and in-range quantiles are the case the generalised inverse names")
	@available(anyAppleOS 26.0, *)
	func decimalRange() throws {
		typealias D = RealDecimal128
		let tolerance: D = try #require(D("1e-25"))
		let failed = try Self.failures(precision: "decimal", tolerance: tolerance) { D($0) }
		#expect(failed.isEmpty, "\(failed.count) of the cases disagree:\n\(failed.joined(separator: "\n"))")
	}
	#endif

	// MARK: - The contract around the cases

	@Test("The default quantileResult wraps quantile: a finite value, an infinity as overflow, a NaN as a NaN value")
	func defaultWrapsQuantile() throws {
		let normal = DistributionNormal(0.0, 1.0)
		let median: QuantileResult<Double> = normal.quantileResult(0.5)
		#expect(median == .value(0))
		let top: QuantileResult<Double> = normal.quantileResult(1)
		#expect(top == .overflow(sign: .plus))
		let bottom: QuantileResult<Double> = normal.quantileResult(0)
		#expect(bottom == .overflow(sign: .minus))
		let missing: QuantileResult<Double> = normal.quantileResult(.nan)
		guard case .value(let number) = missing else {
			Issue.record("a NaN probability gave \(missing), expected a value that is NaN")
			return
		}
		#expect(number.isNaN)
	}

	@Test("A zero is the answer at p = 0, the lower end of the support, and not an underflow")
	func zeroAtTheSupportEnd() {
		guard let pearson = DistributionPearson6<Double>(alpha1: 0.005, alpha2: 1, beta: 1) else {
			Issue.record("the distribution did not build")
			return
		}
		let atZero: QuantileResult<Double> = pearson.quantileResult(0)
		#expect(atZero == .value(0))
		#expect(pearson.quantile(0).bitPattern == Double(0).bitPattern)
		let atOne: QuantileResult<Double> = pearson.quantileResult(1)
		#expect(atOne == .overflow(sign: .plus))
		let missing: QuantileResult<Double> = pearson.quantileResult(.nan)
		guard case .value(let number) = missing else {
			Issue.record("a NaN probability gave \(missing)")
			return
		}
		#expect(number.isNaN)
	}

	@Test("saturated is the number quantile returns")
	func saturatedMapping() {
		#expect(QuantileResult<Double>.value(2.5).saturated.bitPattern == Double(2.5).bitPattern)
		#expect(QuantileResult<Double>.overflow(sign: .plus).saturated.bitPattern == Double.infinity.bitPattern)
		#expect(QuantileResult<Double>.overflow(sign: .minus).saturated.bitPattern == (-Double.infinity).bitPattern)
		#expect(QuantileResult<Double>.underflow.saturated.bitPattern == Double.leastNonzeroMagnitude.bitPattern)
	}
}
