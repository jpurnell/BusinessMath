#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// A count quantile whose true value lies beyond `Int`, against `Fixtures/discreteQuantileRange.json`
/// (`Scripts/reference-fixtures/generate_discrete_quantile_range.py`: mpmath at 60 digits, a fixed parameter set, nothing drawn).
///
/// The quantile is the generalised inverse, the smallest `k` with `cdf(k) >= p`. Beyond `Int.max` no representable `k` qualifies,
/// and `quantileResult` says `.overflow`; `quantile` then returns `Int.max` as the documented saturation. Where the count fits,
/// `quantileResult` is `.value(k)` with the exact count and `quantile` is the same `k`.
@Suite("Count quantiles beyond the range of Int", .timeLimit(testHangGuard))
struct DiscreteQuantileRangeTests {

	struct Case: Decodable {
		let precision: String
		let family: String
		let parameters: [String: String]
		let p: String
		let kind: String
		let k: String?
		let log10: String?
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "discreteQuantileRange", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "discreteQuantileRange", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	static func build<T: Real & Sendable>(_ item: Case, _ read: (String) -> T?) -> (any DiscreteDistribution<T>)? {
		guard let shape = item.parameters["p"].flatMap(read) else { return nil }
		switch item.family {
		case "NegativeBinomial":
			guard let successes = item.parameters["successes"].flatMap({ Int($0) }) else { return nil }
			return DistributionNegativeBinomial<T>(successes: successes, p: shape)
		case "Geometric":
			return DistributionGeometric<T>(shape)
		case "Logarithmic":
			return DistributionLogarithmic<T>(p: shape)
		default:
			return nil
		}
	}

	static func failures<T: Real & Sendable>(precision: String, _ read: (String) -> T?) throws -> [String] {
		var failed: [String] = []
		var checked = 0
		var overflows = 0
		for item in try fixture().cases where item.precision == precision {
			let label = "\(item.family) \(item.parameters) p = \(item.p) (k = 1e\(item.log10 ?? "?"))"
			guard let probability = read(item.p), let distribution = build(item, read) else {
				failed.append("\(label): the case did not build")
				continue
			}
			checked += 1
			let result: DiscreteQuantileResult = distribution.quantileResult(probability)
			let count: Int = distribution.quantile(probability)
			switch item.kind {
			case "overflow", "beyondDoubleCounting":
				// `beyondDoubleCounting`: the count fits Int but a Double cannot count there (2^53), so it reads as not reached.
				overflows += 1
				if result != .overflow { failed.append("\(label): quantileResult \(result), expected overflow") }
				if count != Int.max { failed.append("\(label): quantile \(count), expected the saturation Int.max") }
			default:
				guard let text = item.k, let exact = Int(text) else {
					failed.append("\(label): the expected count did not read")
					continue
				}
				if result != .value(exact) { failed.append("\(label): quantileResult \(result), expected value \(exact)") }
				if count != exact { failed.append("\(label): quantile \(count), expected \(exact)") }
			}
		}
		if checked < 30 { failed.append("only \(checked) cases checked") }
		if overflows < 10 { failed.append("only \(overflows) overflow cases") }
		return failed
	}

	@Test("Double: an overflowing count is the overflow case, a count that fits is its exact value")
	func doubleRange() throws {
		let failed = try Self.failures(precision: "double") { Double($0) }
		#expect(failed.isEmpty, "\(failed.count) of the cases disagree:\n\(failed.joined(separator: "\n"))")
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: an overflowing count is the overflow case, a count that fits is its exact value")
	@available(anyAppleOS 26.0, *)
	func decimalRange() throws {
		let failed = try Self.failures(precision: "decimal") { RealDecimal128($0) }
		#expect(failed.isEmpty, "\(failed.count) of the cases disagree:\n\(failed.joined(separator: "\n"))")
	}
	#endif

	// MARK: - The contract around the cases

	@Test("A probability of one is an overflow for every unbounded support; zero and NaN are the support minimum, as a value")
	func endsOfTheProbabilityRange() throws {
		let negative = try #require(DistributionNegativeBinomial<Double>(successes: 3, p: 0.4))
		let logarithmic = try #require(DistributionLogarithmic<Double>(p: 0.6))
		let geometric = try #require(DistributionGeometric<Double>(0.3))
		let poisson = try #require(DistributionPoisson<Double>(lambda: 12))
		for probability in [1.0, 2.0] {
			#expect(negative.quantileResult(probability) == .overflow)
			#expect(logarithmic.quantileResult(probability) == .overflow)
			#expect(geometric.quantileResult(probability) == .overflow)
			#expect(poisson.quantileResult(probability) == .overflow)
			#expect(poisson.quantile(probability) == Int.max, "no count reaches certainty, and a ceiling that looks like one is not an answer")
		}
		#expect(negative.quantileResult(0) == .value(0))
		#expect(negative.quantileResult(.nan) == .value(0))
		#expect(logarithmic.quantileResult(0) == .value(1))
		#expect(logarithmic.quantileResult(.nan) == .value(1))
		#expect(geometric.quantileResult(.nan) == .value(1))
		#expect(poisson.quantileResult(0) == .value(0))
		#expect(poisson.quantileResult(.nan) == .value(0))
	}

	@Test("An ordinary quantile is a value equal to quantile")
	func ordinaryValue() throws {
		let negative = try #require(DistributionNegativeBinomial<Double>(successes: 3, p: 0.4))
		#expect(negative.quantileResult(0.5) == .value(negative.quantile(0.5)))
		let poisson = try #require(DistributionPoisson<Double>(lambda: 12))
		#expect(poisson.quantileResult(0.999) == .value(poisson.quantile(0.999)))
		#expect(poisson.quantile(0.999) < 40)
	}

	@Test("The default wraps quantile as a value, so a bounded table type never reports an overflow")
	func defaultWraps() throws {
		let table = try #require(DistributionDiscrete<Double>(values: [1, 5, 9], weights: [0.2, 0.3, 0.5]))
		#expect(table.quantileResult(0.4) == .value(table.quantile(0.4)))
		#expect(table.quantileResult(1) == .value(table.quantile(1)))
		let hyper = try #require(DistributionHyperGeometric<Double>(draws: 10, successes: 20, population: 50))
		#expect(hyper.quantileResult(1) == .value(hyper.quantile(1)))
	}

	@Test("saturated is the number quantile returns")
	func saturatedMapping() {
		#expect(DiscreteQuantileResult.value(7).saturated == 7)
		#expect(DiscreteQuantileResult.overflow.saturated == Int.max)
		#expect(DiscreteQuantileResult.overflow.isOverflow)
		#expect(!DiscreteQuantileResult.value(Int.max).isOverflow, "a count of exactly Int.max is a count")
	}

	// MARK: - The kernels the logarithmic tail stands on

	@Test("E1 against mpmath at 0.5, 1 and 5: the series side and the continued-fraction side")
	func exponentialIntegral() throws {
		// mpmath.e1 at 30 digits: 0.559773594776160811746795939315, 0.219383934395520273677163775460, 0.00114829559127532601110367830414
		let cases: [(Double, Double)] = [(0.5, 0.559773594776160811746795939315), (1, 0.219383934395520273677163775460), (5, 0.00114829559127532601110367830414)]
		for (x, expected) in cases {
			let value: Double = try #require(exponentialIntegralE1(x))
			let gap: Double = abs(value - expected)
			let bound: Double = 1e-13 * expected
			#expect(gap <= bound, "E1(\(x)) = \(value), expected \(expected)")
		}
		let atZero: Double? = exponentialIntegralE1(0.0)
		let atNegative: Double? = exponentialIntegralE1(-1.0)
		#expect(atZero == nil)
		#expect(atNegative == nil)
	}

	@Test("A count above 2^53 is converted exactly, and a count beyond Int is nil")
	func wideInteger() {
		#expect(wideTruncatedInteger(of: 69_314_718_055_994_531.0) == 69_314_718_055_994_528, "a Double holds 6.9e16 only to a multiple of 8")
		#expect(wideTruncatedInteger(of: 1.0e19) == nil)
		#expect(wideTruncatedInteger(of: -5.0) == -5)
		#expect(wideTruncatedInteger(of: Double.nan) == nil)
		#expect(wideTruncatedInteger(of: 9_007_199_254_740_993.0) == 9_007_199_254_740_992)
	}

	// MARK: - Consumers

	@Test("quantileValue does not draw the saturation as a real outcome: an overflow is +infinity")
	func quantileValueOverflow() throws {
		let negative = try #require(DistributionNegativeBinomial<Double>(successes: 1, p: 1e-300))
		let drawn: Double = negative.quantileValue(0.5)
		#expect(drawn.bitPattern == Double.infinity.bitPattern, "got \(drawn); 9.2e18 would be the saturation read as a count")
		let ordinary = try #require(DistributionNegativeBinomial<Double>(successes: 3, p: 0.4))
		let expectedValue: Double = Double(ordinary.quantile(0.5))
		#expect(ordinary.quantileValue(0.5).bitPattern == expectedValue.bitPattern)
	}

	@Test("A compound loss with a frequency beyond Int is not a loop of Int.max steps and not a number")
	func compoundLossBeyondInt() throws {
		let frequency = try #require(DistributionNegativeBinomial<Double>(successes: 1, p: 1e-300))
		let severity = DistributionNormal(10.0, 1.0)
		let model = try CompoundLossModel(frequency: frequency, severity: severity, deductible: 0, limit: 100)
		var generator = SplitMix(seed: 7)
		let aggregate: Double = model.sample(using: &generator)
		#expect(aggregate.isNaN, "the count is beyond Int, so the total cannot be stated")
	}
}


private struct SplitMix: RandomNumberGenerator {
	var state: UInt64
	init(seed: UInt64) { state = seed }
	mutating func next() -> UInt64 {
		state &+= 0x9E37_79B9_7F4A_7C15
		var z = state
		z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
		z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
		return z ^ (z >> 31)
	}
}
