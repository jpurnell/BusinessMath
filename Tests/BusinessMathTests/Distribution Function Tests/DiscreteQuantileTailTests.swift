import Foundation
import Numerics
import Testing
import TestSupport  // testHangGuard — turns a would-be hang into a failure
@testable import BusinessMath
#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif

/// The quantile of a count distribution in its upper tail, against mpmath.
///
/// `DistributionNegativeBinomial.quantile` and `DistributionLogarithmic.quantile` scanned upward accumulating the mass and
/// stopped at a ceiling, which they then returned as the answer: one success at `p = 0.002955` and probability
/// `0.9999999999999999999999992` gave 7195 where the answer is 18748. `DistributionPoisson.quantile` stopped at ten standard
/// deviations past the mean, which is not far enough at `1 - 1e-25`. The fixture `discreteQuantileTails.json` (from
/// `Scripts/reference-fixtures/generate_discrete_quantile_tails.py`; nothing is drawn) holds the smallest `k` with
/// `F(k) >= p`, found exactly, at parameters and probabilities chosen by a rule, in `RealDecimal128` and in `Double`.
@Suite("Count quantiles in the upper tail reach the right count, not a ceiling")
struct DiscreteQuantileTailTests {

	struct Case: Decodable {
		let type: String
		let family: String
		let parameters: [String: String]
		let probability: String
		let k: Int
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "discreteQuantileTails", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "discreteQuantileTails", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// Checks every fixture case of one numeric type; returns how many it ran.
	///
	/// A case passes when the quantile is the fixture's `k` and, where the type's own distribution function is cheap
	/// enough to evaluate there and `1 - p` is at least `consistencyFloor`, `cdf(k) >= p > cdf(k - 1)`.
	static func run<T: Real & Sendable>(_ kind: String, family only: String, consistencyFloor: T, _ parse: (String) -> T?) throws -> Int {
		let cases: [Case] = try fixture().cases.filter { $0.type == kind && $0.family == only }
		var ran = 0
		for item in cases {
			let probability: T = try #require(parse(item.probability))
			let label = "\(kind) \(item.family) \(item.parameters) p=\(item.probability)"
			var cdfAt: (Int) -> T = { _ in T.nan }
			var got = -1
			var first = 0
			var checkable = true
			switch item.family {
			case "NegativeBinomial":
				let shapeText: String = try #require(item.parameters["p"])
				let successesText: String = try #require(item.parameters["successes"])
				let shape: T = try #require(parse(shapeText))
				let successes: Int = try #require(Int(successesText))
				let distribution = try #require(DistributionNegativeBinomial<T>(successes: successes, p: shape))
				got = distribution.quantile(probability)
				cdfAt = { distribution.cdf($0) }
			case "Logarithmic":
				let shapeText: String = try #require(item.parameters["p"])
				let shape: T = try #require(parse(shapeText))
				let distribution = try #require(DistributionLogarithmic<T>(p: shape))
				got = distribution.quantile(probability)
				cdfAt = { distribution.cdf($0) }
				first = 1
				// The distribution function is a sum of terms, each a power: not cheap past a few thousand.
				checkable = item.k <= 5_000
			default:
				let rateText: String = try #require(item.parameters["lambda"])
				let rate: T = try #require(parse(rateText))
				let distribution = try #require(DistributionPoisson<T>(lambda: rate))
				got = distribution.quantile(probability)
				cdfAt = { distribution.cdf($0) }
				// `cdf(k)` here sums `k` mass terms, each a `logGamma`: cheap in `Double`, minutes in 34 digits at 1e6.
				checkable = item.k <= 300
			}
			FileHandle.standardError.write(Data("done \(label) -> \(got)\n".utf8))
			#expect(got == item.k, "\(label): got \(got), expected \(item.k)")
			// `cdf(k) >= p` for a `p` within the type's rounding of one compares two numbers that share their digits; the
			// quantile is then checked against the fixture alone (the tail is exact, the distribution function is not).
			let gap: T = 1 - probability
			if checkable && gap >= consistencyFloor {
				let atK: T = cdfAt(got)
				#expect(atK >= probability, "\(label): cdf(\(got)) = \(atK) is below p")
				if got > first {
					let before: T = cdfAt(got - 1)
					#expect(before < probability, "\(label): cdf(\(got - 1)) = \(before) already reaches p")
				}
			}
			ran += 1
		}
		return ran
	}

	@Test("Double: the smallest k with cdf(k) >= p, in every upper tail", .timeLimit(testHangGuard),
		  arguments: [("NegativeBinomial", 24), ("Logarithmic", 16), ("Poisson", 16)])
	func doubleTails(family: String, count: Int) throws {
		let ran = try Self.run("double", family: family, consistencyFloor: 1e-9) { Double($0) }
		#expect(ran == count, "ran \(ran) Double cases")
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: the smallest k with cdf(k) >= p, in every upper tail", .timeLimit(testHangGuard),
		  arguments: [("NegativeBinomial", 30), ("Logarithmic", 20), ("Poisson", 20)])
	@available(anyAppleOS 26.0, *)
	func decimalTails(family: String, count: Int) throws {
		let ran = try Self.run("decimal", family: family, consistencyFloor: 0) { RealDecimal128($0) }
		#expect(ran == count, "ran \(ran) decimal cases")
	}
	#endif

	// MARK: - What the type promises when the answer does not fit, and at the ends

	/// One success at `p = 1e-300`: the median is about `6.9e299` failures, which `Int` cannot hold. The answer is
	/// `Int.max`, "at least this many", and not a trap and not a ceiling that looks like an answer.
	@Test("NegativeBinomial: an answer beyond Int is Int.max, not a trap")
	func negativeBinomialBeyondInt() throws {
		let distribution = try #require(DistributionNegativeBinomial<Double>(successes: 1, p: 1e-300))
		#expect(distribution.quantile(0.5) == Int.max)
		#expect(distribution.quantile(1e-301) == 0, "P(X = 0) = p, so a smaller argument is answered at zero")
	}

	/// No count reaches certainty, so a probability of one or more is `Int.max`, as `DistributionGeometric` answers it
	/// (`Geometric_CleanQuantiles_Unchanged`). It was the search ceiling, mean + 20 deviations + 100.
	@Test("NegativeBinomial and Logarithmic: certainty is unreachable, so the answer is Int.max")
	func certaintyIsUnreachable() throws {
		let negative = try #require(DistributionNegativeBinomial<Double>(successes: 3, p: 0.4))
		let logarithmic = try #require(DistributionLogarithmic<Double>(p: 0.6))
		#expect(negative.quantile(1.0) == Int.max)
		#expect(negative.quantile(2.0) == Int.max)
		#expect(logarithmic.quantile(1.0) == Int.max)
		#expect(logarithmic.quantile(2.0) == Int.max)
		#expect(negative.quantile(Double.nan) == 0, "an unreadable probability keeps the support minimum, as before")
		#expect(logarithmic.quantile(Double.nan) == 1, "an unreadable probability keeps the support minimum, as before")
		#expect(negative.quantile(0) == 0)
		#expect(logarithmic.quantile(0) == 1)
	}
}
