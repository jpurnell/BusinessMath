#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// The distribution structs made generic over `Real`, in `RealDecimal128`, against
/// `Fixtures/decimalDistributionFamilies.json`.
///
/// The fixture (from `Scripts/reference-fixtures/generate_decimal_distribution_families.py`) holds mpmath's value
/// at 40 digits for a density or mass, a distribution function and a quantile of each family at named
/// parameters and at arguments chosen by the generator (nothing is drawn). An error here is a relative error,
/// `|got - expected| / |expected|`. This is the fixture-level check; the seeded accuracy sweep of the families is
/// a separate piece of work.
/// The fixture, the builders and the measurement behind ``DistributionFamilyDecimalTests``.
@available(anyAppleOS 26.0, *)
enum DistributionFamilyDecimal {

	typealias D = RealDecimal128

	struct Case: Decodable {
		let family: String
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
		let nested: URL? = Bundle.module.url(forResource: "decimalDistributionFamilies", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "decimalDistributionFamilies", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	// MARK: Builders

	static func value(_ p: [String: String], _ name: String) -> D? {
		guard let text = p[name] else { return nil }
		return D(text)
	}

	/// A comma-separated list of numerals.
	static func list(_ p: [String: String], _ name: String) -> [D]? {
		guard let text = p[name] else { return nil }
		var parsed: [D] = []
		for part in text.split(separator: ",") {
			guard let number = D(String(part)) else { return nil }
			parsed.append(number)
		}
		return parsed
	}

	/// A comma-separated list of integers.
	static func integers(_ p: [String: String], _ name: String) -> [Int]? {
		guard let text = p[name] else { return nil }
		var parsed: [Int] = []
		for part in text.split(separator: ",") {
			guard let number = Int(part) else { return nil }
			parsed.append(number)
		}
		return parsed
	}

	static func count(_ p: [String: String], _ name: String) -> Int? {
		guard let text = p[name] else { return nil }
		return Int(text)
	}

	/// The continuous family `family` at `p`, or `nil` when the name is unknown or a parameter is missing.
	static func continuous(_ family: String, _ p: [String: String]) -> (any ContinuousDistribution<D>)? {
		let location = value(p, "location"), scale = value(p, "scale"), shape = value(p, "shape")
		let shape1 = value(p, "shape1"), shape2 = value(p, "shape2")
		switch family {
		case "Cauchy":
			guard let location, let scale else { return nil }
			return DistributionCauchy(location: location, scale: scale)
		case "Laplace":
			guard let location, let scale else { return nil }
			return DistributionLaplace(location: location, scale: scale)
		case "Levy":
			guard let location, let scale else { return nil }
			return DistributionLevy(location: location, scale: scale)
		case "Burr12":
			guard let location, let scale, let shape1, let shape2 else { return nil }
			return DistributionBurr12(location: location, scale: scale, shape1: shape1, shape2: shape2)
		case "Dagum":
			guard let location, let scale, let shape1, let shape2 else { return nil }
			return DistributionDagum(location: location, scale: scale, shape1: shape1, shape2: shape2)
		case "LogLogistic":
			guard let location, let scale, let shape else { return nil }
			return DistributionLogLogistic(location: location, scale: scale, shape: shape)
		case "Reciprocal":
			guard let low = value(p, "min"), let high = value(p, "max") else { return nil }
			return DistributionReciprocal(min: low, max: high)
		case "Pareto2":
			guard let scale, let shape else { return nil }
			return DistributionPareto2(scale: scale, shape: shape)
		case "MaxExtreme":
			guard let location, let scale else { return nil }
			return DistributionMaxExtreme(location: location, scale: scale)
		case "MinExtreme":
			guard let location, let scale else { return nil }
			return DistributionMinExtreme(location: location, scale: scale)
		case "Frechet":
			guard let location, let scale, let shape else { return nil }
			return DistributionFrechet(location: location, scale: scale, shape: shape)
		case "InverseGaussian":
			guard let mu = value(p, "mu"), let lambda = value(p, "lambda") else { return nil }
			return DistributionInverseGaussian(mu: mu, lambda: lambda)
		case "JohnsonSB":
			guard let shape1, let shape2, let low = value(p, "min"), let high = value(p, "max") else { return nil }
			return DistributionJohnsonSB(shape1: shape1, shape2: shape2, min: low, max: high)
		case "JohnsonSU":
			guard let shape1, let shape2, let location, let scale else { return nil }
			return DistributionJohnsonSU(shape1: shape1, shape2: shape2, location: location, scale: scale)
		case "FatigueLife":
			guard let location, let scale, let shape else { return nil }
			return DistributionFatigueLife(location: location, scale: scale, shape: shape)
		case "Erf":
			guard let h = value(p, "h") else { return nil }
			return DistributionErf(h: h)
		case "Erlang":
			guard let stages = count(p, "stages"), let scale else { return nil }
			return DistributionErlang(stages: stages, scale: scale)
		case "Pearson5":
			guard let alpha = value(p, "alpha"), let beta = value(p, "beta") else { return nil }
			return DistributionPearson5(alpha: alpha, beta: beta)
		case "Pearson6":
			guard let alpha1 = value(p, "alpha1"), let alpha2 = value(p, "alpha2"), let beta = value(p, "beta") else { return nil }
			return DistributionPearson6(alpha1: alpha1, alpha2: alpha2, beta: beta)
		case "BetaGeneralised":
			guard let shape1, let shape2, let low = value(p, "min"), let high = value(p, "max") else { return nil }
			return DistributionBetaGeneralised(shape1: shape1, shape2: shape2, min: low, max: high)
		case "BetaSubjective":
			guard let low = value(p, "min"), let likely = value(p, "likely"), let mean = value(p, "mean"),
				  let high = value(p, "max") else { return nil }
			return DistributionBetaSubjective(min: low, likely: likely, mean: mean, max: high)
		case "Myerson":
			guard let low = value(p, "low"), let mode = value(p, "mode"), let high = value(p, "high"),
				  let probability = value(p, "probability") else { return nil }
			return DistributionMyerson(low: low, mode: mode, high: high, probability: probability)
		case "Cumul":
			guard let lower = value(p, "lower"), let upper = value(p, "upper"), let values = list(p, "values"),
				  let probabilities = list(p, "probabilities") else { return nil }
			return DistributionCumul(lower: lower, upper: upper, values: values, probabilities: probabilities)
		case "General":
			guard let lower = value(p, "lower"), let upper = value(p, "upper"), let values = list(p, "values"),
				  let weights = list(p, "weights") else { return nil }
			return DistributionGeneral(lower: lower, upper: upper, values: values, weights: weights)
		case "Histogram":
			guard let low = value(p, "min"), let high = value(p, "max"), let weights = list(p, "weights") else { return nil }
			return DistributionHistogram(min: low, max: high, weights: weights)
		case "Metalog":
			guard let coefficients = list(p, "coefficients"), let text = p["boundedness"] else { return nil }
			let parts = text.split(separator: ":").map { String($0) }
			let boundedness: MetalogBoundedness<D>
			switch parts.first {
			case "unbounded": boundedness = .unbounded
			case "below":
				guard parts.count == 2, let lower = D(parts[1]) else { return nil }
				boundedness = .boundedBelow(lower: lower)
			case "above":
				guard parts.count == 2, let upper = D(parts[1]) else { return nil }
				boundedness = .boundedAbove(upper: upper)
			case "bounded":
				guard parts.count == 3, let lower = D(parts[1]), let upper = D(parts[2]) else { return nil }
				boundedness = .bounded(lower: lower, upper: upper)
			default: return nil
			}
			// A fixture whose coefficients are refused is a failed case (`nil`), counted by the caller; it is never skipped.
			switch Result(catching: { try DistributionMetalog(coefficients: coefficients, boundedness: boundedness) }) {
			case .success(let metalog): return metalog
			case .failure: return nil
			}
		case "MomentFit":
			guard let mean = value(p, "mean"), let deviation = value(p, "standardDeviation"), let skewness = value(p, "skewness"),
				  let kurtosis = value(p, "kurtosis") else { return nil }
			// A fixture whose moments are refused is a failed case (`nil`), counted by the caller; it is never skipped.
			switch Result(catching: { try DistributionMomentFit(mean: mean, standardDeviation: deviation, skewness: skewness, kurtosis: kurtosis) }) {
			case .success(let fitted): return fitted
			case .failure: return nil
			}
		case "ChiSquared":
			guard let df = value(p, "degreesOfFreedom") else { return nil }
			return DistributionChiSquared(realDegreesOfFreedom: df)
		case "F":
			guard let first = count(p, "df1"), let second = count(p, "df2") else { return nil }
			return DistributionF<D>(df1: first, df2: second)
		case "T":
			guard let df = count(p, "degreesOfFreedom") else { return nil }
			return DistributionT<D>(degreesOfFreedom: df)
		case "StudentT":
			guard let df = value(p, "degreesOfFreedom") else { return nil }
			return DistributionStudentT(degreesOfFreedom: df)
		default:
			return nil
		}
	}

	/// The discrete family `family` at `p`.
	static func discrete(_ family: String, _ p: [String: String]) -> (any DiscreteDistribution<D>)? {
		switch family {
		case "Poisson":
			guard let lambda = value(p, "lambda") else { return nil }
			return DistributionPoisson(lambda: lambda)
		case "HyperGeometric":
			guard let draws = count(p, "draws"), let successes = count(p, "successes"), let population = count(p, "population")
			else { return nil }
			return DistributionHyperGeometric<D>(draws: draws, successes: successes, population: population)
		case "NegativeBinomial":
			guard let successes = count(p, "successes"), let probability = value(p, "p") else { return nil }
			return DistributionNegativeBinomial(successes: successes, p: probability)
		case "Logarithmic":
			guard let probability = value(p, "p") else { return nil }
			return DistributionLogarithmic(p: probability)
		case "Discrete":
			guard let values = list(p, "values"), let weights = list(p, "weights") else { return nil }
			return DistributionDiscrete(values: values, weights: weights)
		case "DiscreteUniform":
			guard let values = list(p, "values") else { return nil }
			return DistributionDiscreteUniform(values: values)
		case "CumulativeDiscrete":
			guard let values = integers(p, "values"), let cumulative = list(p, "cumulative") else { return nil }
			return DistributionCumulativeDiscrete(values: values, cumulative: cumulative)
		default:
			return nil
		}
	}

	// MARK: Evaluation

	/// The answer for one case, or `nil` when the family is unknown, a parameter is missing or the argument does not parse.
	static func evaluate(_ item: Case) -> D? {
		var builds: [String: any ContinuousDistribution<D>] = [:]
		return evaluate(item, builds: &builds)
	}

	/// The answer for one case, building each continuous distribution once per family and parameter set: the moment-fit's shape
	/// solve costs a second or two in decimal and a fixture asks for twenty answers from each fit.
	static func evaluate(_ item: Case, builds: inout [String: any ContinuousDistribution<D>]) -> D? {
		let key: String = item.family + "|" + item.parameters.sorted(by: { $0.key < $1.key }).map { $0.key + "=" + $0.value }.joined(separator: ";")
		let cached: (any ContinuousDistribution<D>)? = builds[key]
		let built: (any ContinuousDistribution<D>)? = cached ?? continuous(item.family, item.parameters)
		if let distribution = built {
			builds[key] = distribution
			guard let argument = D(item.argument) else { return nil }
			switch item.function {
			case "pdf": return distribution.pdf(argument)
			case "cdf": return distribution.cdf(argument)
			case "quantile": return distribution.quantile(argument)
			default: return nil
			}
		}
		if let distribution = discrete(item.family, item.parameters) {
			switch item.function {
			case "pmf":
				guard let k = Int(item.argument) else { return nil }
				return distribution.pmf(k)
			case "cdf":
				guard let k = Int(item.argument) else { return nil }
				return distribution.cdf(k)
			case "quantile":
				guard let p = D(item.argument) else { return nil }
				return D(distribution.quantile(p))
			default: return nil
			}
		}
		return nil
	}

	/// `|got - expected| / |expected|`, or `nil` when the case cannot be evaluated or the answer is not a number.
	static func error(_ item: Case, builds: inout [String: any ContinuousDistribution<D>]) -> D? {
		guard let got = evaluate(item, builds: &builds), !got.isNaN, let expected = D(item.value) else { return nil }
		let gap: D = got - expected
		let size: D = gap < 0 ? -gap : gap
		// An exact zero (the median of a symmetric law) has no relative error; it is held to an absolute one.
		guard expected != 0 else { return size }
		let magnitude: D = expected < 0 ? -expected : expected
		return size / magnitude
	}

	/// The worst relative error, the number of cases and the number that could not be evaluated, for one family and function.
	static func worst(_ family: String, _ function: String, in fixture: Fixture) -> (error: D, cases: Int, failed: Int) {
		var worst: D = 0
		var cases = 0
		var failed = 0
		var builds: [String: any ContinuousDistribution<D>] = [:]
		for item in fixture.cases where item.family == family && item.function == function {
			cases += 1
			guard let measured = error(item, builds: &builds) else {
				failed += 1
				continue
			}
			if measured > worst { worst = measured }
		}
		return (worst, cases, failed)
	}

	/// The largest relative error each family's function may show on the fixture, in `RealDecimal128`: a power of ten
	/// above the error measured (see ``ceilingsAreNotLoose()``). An integer quantile is exact, so its ceiling is zero.
	static let ceilings: [(family: String, function: String, relative: String)] = [
		("Cauchy", "pdf", "1e-33"),
		("Cauchy", "cdf", "1e-32"),
		("Cauchy", "quantile", "1e-31"),
		("Laplace", "pdf", "1e-33"),
		("Laplace", "cdf", "1e-33"),
		("Laplace", "quantile", "1e-33"),
		("Levy", "pdf", "1e-33"),
		("Levy", "cdf", "1e-32"),
		("Levy", "quantile", "1e-32"),
		("Burr12", "pdf", "1e-32"),
		("Burr12", "cdf", "1e-32"),
		("Burr12", "quantile", "1e-33"),
		("Dagum", "pdf", "1e-32"),
		("Dagum", "cdf", "1e-32"),
		("Dagum", "quantile", "1e-33"),
		("LogLogistic", "pdf", "1e-32"),
		("LogLogistic", "cdf", "1e-33"),
		("LogLogistic", "quantile", "1e-32"),
		("Reciprocal", "pdf", "1e-33"),
		("Reciprocal", "cdf", "1e-32"),
		("Reciprocal", "quantile", "1e-32"),
		("Pareto2", "pdf", "1e-32"),
		("Pareto2", "cdf", "1e-33"),
		("Pareto2", "quantile", "1e-32"),
		("MaxExtreme", "pdf", "1e-33"),
		("MaxExtreme", "cdf", "1e-32"),
		("MaxExtreme", "quantile", "1e-32"),
		("MinExtreme", "pdf", "1e-33"),
		("MinExtreme", "cdf", "1e-33"),
		("MinExtreme", "quantile", "1e-33"),
		("Frechet", "pdf", "1e-33"),
		("Frechet", "cdf", "1e-33"),
		("Frechet", "quantile", "1e-32"),
		("InverseGaussian", "pdf", "1e-32"),
		("InverseGaussian", "cdf", "1e-32"),
		("InverseGaussian", "quantile", "1e-31"),
		("JohnsonSB", "pdf", "1e-32"),
		("JohnsonSB", "cdf", "1e-32"),
		("JohnsonSB", "quantile", "1e-32"),
		("JohnsonSU", "pdf", "1e-32"),
		("JohnsonSU", "cdf", "1e-32"),
		("JohnsonSU", "quantile", "1e-31"),
		("FatigueLife", "pdf", "1e-32"),
		("FatigueLife", "cdf", "1e-32"),
		("FatigueLife", "quantile", "1e-32"),
		("Erf", "pdf", "1e-33"),
		("Erf", "cdf", "1e-33"),
		("Erf", "quantile", "1e-33"),
		("Erlang", "pdf", "1e-32"),
		("Erlang", "cdf", "1e-32"),
		("Erlang", "quantile", "1e-32"),
		("Pearson5", "pdf", "1e-32"),
		("Pearson5", "cdf", "1e-32"),
		("Pearson5", "quantile", "1.2e-33"), // 2026-12-25: measured 5.79e-34, twice that; was 1e-31
		("Pearson6", "pdf", "1e-32"),
		("Pearson6", "cdf", "1e-32"),
		("Pearson6", "quantile", "1.1e-33"), // 2026-12-25: measured 5.28e-34, twice that; was 1e-31
		("BetaGeneralised", "pdf", "1e-32"),
		("BetaGeneralised", "cdf", "1e-32"),
		("BetaGeneralised", "quantile", "1e-32"),
		("BetaSubjective", "pdf", "1e-32"),
		("BetaSubjective", "cdf", "1e-32"),
		("BetaSubjective", "quantile", "1e-32"),
		("Myerson", "pdf", "1e-32"),
		("Myerson", "cdf", "1e-32"),
		("Myerson", "quantile", "1e-31"),
		("ChiSquared", "pdf", "1e-32"),
		("ChiSquared", "cdf", "1e-32"),
		("ChiSquared", "quantile", "1e-32"),
		("F", "pdf", "1e-31"),
		("F", "cdf", "8e-34"), // 2026-12-25: measured 4.0e-34, twice that; was 1e-31
		("F", "quantile", "1e-32"),
		("T", "pdf", "1e-32"),
		("T", "cdf", "1e-31"),
		("T", "quantile", "1e-32"),
		("StudentT", "pdf", "1e-32"),
		("StudentT", "cdf", "1e-32"),
		("StudentT", "quantile", "1e-32"),
		("Poisson", "pmf", "1e-33"), // 2026-12-25: measured 0, one unit; was 1e-31
		("Poisson", "cdf", "1e-33"), // 2026-12-25: measured 0, one unit; was 1e-32
		("Poisson", "quantile", "0"),
		("HyperGeometric", "pmf", "2.1e-34"), // 2026-12-25: measured 1.02e-34, twice that; was 1e-30
		("HyperGeometric", "cdf", "3.1e-34"), // 2026-12-25: measured 1.51e-34, twice that; was 1e-31
		("HyperGeometric", "quantile", "0"),
		("NegativeBinomial", "pmf", "1e-33"), // 2026-12-25: measured 0, one unit; was 1e-32
		("NegativeBinomial", "cdf", "1e-33"), // 2026-12-25: measured 0, one unit; was 1e-31
		("NegativeBinomial", "quantile", "0"),
		("Logarithmic", "pmf", "1e-33"),
		("Logarithmic", "cdf", "9.2e-34"), // 2026-12-25: measured 4.58e-34, twice that; was 1e-33
		("Cumul", "pdf", "1e-33"),
		("Cumul", "cdf", "0"),
		("Cumul", "quantile", "1e-33"),
		("General", "pdf", "1e-33"),
		("General", "cdf", "1e-33"),
		("General", "quantile", "1e-32"),
		("Metalog", "pdf", "1e-32"),
		("Metalog", "cdf", "1e-32"),
		("Metalog", "quantile", "1e-32"),
		("MomentFit", "pdf", "1e-31"),
		("MomentFit", "cdf", "1e-31"),
		("MomentFit", "quantile", "1e-31"),
		("Histogram", "pdf", "1e-33"),
		("Histogram", "cdf", "1e-33"),
		("Histogram", "quantile", "0"),
		("Discrete", "pmf", "0"),
		("Discrete", "cdf", "0"),
		("Discrete", "quantile", "0"),
		("DiscreteUniform", "pmf", "0"),
		("DiscreteUniform", "cdf", "1e-33"),
		("DiscreteUniform", "quantile", "0"),
		("CumulativeDiscrete", "pmf", "0"),
		("CumulativeDiscrete", "cdf", "0"),
		("CumulativeDiscrete", "quantile", "0"),
		("Logarithmic", "quantile", "0")
	]
}

@Suite("Distribution families in RealDecimal128 against a 40-digit reference")
struct DistributionFamilyDecimalTests {
	@Test("Every family and function holds its decimal ceiling on every fixture case, and none fails to return")
	@available(anyAppleOS 26.0, *)
	func decimalFamiliesHoldTheirCeilings() throws {
		let fixture = try DistributionFamilyDecimal.fixture()
		var seen: Set<String> = []
		for item in fixture.cases { seen.insert(item.family + "." + item.function) }
		var covered: Set<String> = []
		for ceiling in DistributionFamilyDecimal.ceilings { covered.insert(ceiling.family + "." + ceiling.function) }
		#expect(seen.subtracting(covered) == [], "fixture functions with no ceiling")
		for ceiling in DistributionFamilyDecimal.ceilings {
			let limit: DistributionFamilyDecimal.D = try #require(DistributionFamilyDecimal.D(ceiling.relative))
			let measured = DistributionFamilyDecimal.worst(ceiling.family, ceiling.function, in: fixture)
			#expect(measured.cases >= 6, "\(ceiling.family).\(ceiling.function) has \(measured.cases) cases")
			#expect(measured.failed == 0, "\(ceiling.family).\(ceiling.function): \(measured.failed) cases failed")
			#expect(measured.error <= limit, "\(ceiling.family).\(ceiling.function): worst relative error \(measured.error) exceeds \(limit)")
		}
	}

	@Test("A decimal ceiling is within two decades of what is measured, unless the measured error is zero")
	@available(anyAppleOS 26.0, *)
	func ceilingsAreNotLoose() throws {
		let fixture = try DistributionFamilyDecimal.fixture()
		for ceiling in DistributionFamilyDecimal.ceilings {
			let limit: DistributionFamilyDecimal.D = try #require(DistributionFamilyDecimal.D(ceiling.relative))
			let measured = DistributionFamilyDecimal.worst(ceiling.family, ceiling.function, in: fixture)
			let floor: DistributionFamilyDecimal.D = limit / 100
			let exact: Bool = measured.error == 0
			#expect(exact || measured.error >= floor, "\(ceiling.family).\(ceiling.function): worst \(measured.error) is far below its ceiling \(limit)")
		}
	}
}
#endif
