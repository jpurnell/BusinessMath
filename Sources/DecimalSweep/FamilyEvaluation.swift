//
//  FamilyEvaluation.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-12.
//

import BusinessMath
import BusinessMathDecimal
import Foundation
import Numerics

/// A case's parameters read in one number type.
struct FamilyParams<T: Real & Sendable> {
	/// The drawn parameters by name.
	let values: [String: FamilyValue]
	/// Reads a decimal numeral in `T`.
	let convert: (String) -> T?

	/// The numeral parameter `name`.
	func number(_ name: String) -> T? {
		guard case .number(let numeral)? = values[name] else { return nil }
		return convert(numeral)
	}

	/// The integer parameter `name`.
	func integer(_ name: String) -> Int? {
		guard case .integer(let value)? = values[name] else { return nil }
		return value
	}

	/// The list of numerals `name`.
	func numbers(_ name: String) -> [T]? {
		guard case .numbers(let numerals)? = values[name] else { return nil }
		var list: [T] = []
		for numeral in numerals {
			guard let value = convert(numeral) else { return nil }
			list.append(value)
		}
		return list
	}

	/// The list of integers `name`.
	func integers(_ name: String) -> [Int]? {
		guard case .integers(let list)? = values[name] else { return nil }
		return list
	}

	/// The boundedness `name`.
	func boundedness(_ name: String) -> MetalogBoundedness<T>? {
		guard case .bounds(let kind, let numerals)? = values[name] else { return nil }
		var bounds: [T] = []
		for numeral in numerals {
			guard let value = convert(numeral) else { return nil }
			bounds.append(value)
		}
		switch (kind, bounds.count) {
		case ("unbounded", 0): return .unbounded
		case ("below", 1): return .boundedBelow(lower: bounds[0])
		case ("above", 1): return .boundedAbove(upper: bounds[0])
		case ("bounded", 2): return .bounded(lower: bounds[0], upper: bounds[1])
		default: return nil
		}
	}

	/// The parameters as words `name=value`, each value in `T` as `shown` prints it; `nil` when a numeral does not read.
	func words(_ draw: FamilyDraw, shown: (T) -> String) -> [String]? {
		var words: [String] = []
		for parameter in draw.parameters {
			switch parameter.value {
			case .number(let numeral):
				guard let value = convert(numeral) else { return nil }
				words.append(parameter.name + "=" + shown(value))
			case .numbers(let numerals):
				var parts: [String] = []
				for numeral in numerals {
					guard let value = convert(numeral) else { return nil }
					parts.append(shown(value))
				}
				words.append(parameter.name + "=" + parts.joined(separator: ","))
			case .bounds(let kind, let numerals):
				var parts: [String] = [kind]
				for numeral in numerals {
					guard let value = convert(numeral) else { return nil }
					parts.append(shown(value))
				}
				words.append(parameter.name + "=" + parts.joined(separator: ":"))
			case .integer, .integers:
				words.append(parameter.name + "=" + parameter.value.text)
			}
		}
		return words
	}
}

/// What building a family's distribution gave.
enum FamilyBuild<T: Real & Sendable> {
	/// A continuous distribution.
	case continuous(any ContinuousDistribution<T>)
	/// A discrete distribution.
	case discrete(any DiscreteDistribution<T>)
	/// The initialiser returned `nil` or threw.
	case refused
	/// A parameter was missing or did not read.
	case malformed

	/// Whether a distribution was built.
	var isBuilt: Bool {
		switch self {
		case .continuous, .discrete: return true
		case .refused, .malformed: return false
		}
	}
}

@available(anyAppleOS 26.0, *)
extension FamilyCases {
	/// Builds the distribution for `draw`.
	static func buildResult<T: Real & Sendable>(
		spec: FamilySpec, draw: FamilyDraw, convert: @escaping (String) -> T?
	) -> FamilyBuild<T> {
		var values: [String: FamilyValue] = [:]
		for parameter in draw.parameters { values[parameter.name] = parameter.value }
		let params = FamilyParams<T>(values: values, convert: convert)
		switch spec.kind {
		case .continuous: return continuous(spec.name, params)
		case .discrete: return discrete(spec.name, params)
		case .nonCentralF, .nelsonSiegel: return .malformed
		}
	}

	/// The line of one case: the parameters, the probability, and the results.
	static func evaluate<T: Real & Sendable>(
		spec: FamilySpec, draw: FamilyDraw, convert: @escaping (String) -> T?, shown: (T) -> String
	) -> String {
		var values: [String: FamilyValue] = [:]
		for parameter in draw.parameters { values[parameter.name] = parameter.value }
		let params = FamilyParams<T>(values: values, convert: convert)
		let head: [String] = [spec.name, String(draw.region), String(draw.index), String(draw.parameters.count)]
		guard let words = params.words(draw, shown: shown), let p = convert(draw.probability) else {
			return (head + ["INIT_FAILED"]).joined(separator: " ")
		}
		let probabilityWord: String = shown(p)
		let prefix: [String] = head + words + [probabilityWord]
		let zero: T = 0
		let one: T = 1
		guard p > zero, p < one else {
			return (prefix + Array(repeating: "SKIP", count: 4)).joined(separator: " ")
		}
		func word(_ value: T) -> String {
			if value.isNaN { return "ERROR" }
			if value.isFinite { return shown(value) }
			return value < zero ? "-INF" : "INF"
		}
		let results: [String]
		switch spec.kind {
		case .continuous:
			guard case .continuous(let distribution) = continuous(spec.name, params) else {
				return (prefix + Array(repeating: refusalWord(continuous(spec.name, params)), count: 4)).joined(separator: " ")
			}
			let q: T = distribution.quantile(p)
			if q.isFinite {
				results = [shown(q), word(distribution.pdf(q)), word(distribution.cdf(q)), shown(q)]
			} else {
				results = ["NOARG", "NOARG", "NOARG", word(q)]
			}
		case .discrete:
			guard case .discrete(let distribution) = discrete(spec.name, params) else {
				return (prefix + Array(repeating: refusalWord(discrete(spec.name, params)), count: 4)).joined(separator: " ")
			}
			let k: Int = distribution.quantile(p)
			if distribution.quantileResult(p).isOverflow {
				results = ["NOARG", "NOARG", "NOARG", "INF"]
			} else {
				results = [String(k), word(distribution.pmf(k)), word(distribution.cdf(k)), String(k)]
			}
		case .nonCentralF:
			results = nonCentralF(params, p: p, word: word)
		case .nelsonSiegel:
			results = nelsonSiegel(params, word: word)
		}
		return (prefix + results).joined(separator: " ")
	}

	/// The word for a build that gave no distribution.
	private static func refusalWord<T: Real & Sendable>(_ build: FamilyBuild<T>) -> String {
		switch build {
		case .malformed: return "INIT_FAILED"
		default: return "REFUSED"
		}
	}

	/// `x`, no density, the non-central F distribution function at `x`, no quantile.
	private static func nonCentralF<T: Real & Sendable>(_ params: FamilyParams<T>, p: T, word: (T) -> String) -> [String] {
		guard let first = params.integer("df1"), let second = params.integer("df2"), let lambda = params.number("lambda"),
			let factor = params.number("factor") else { return Array(repeating: "INIT_FAILED", count: 4) }
		let central = DistributionF<T>(df1: first, df2: second)
		let q: T = central.quantile(p)
		let shift: T = lambda / T(first)
		let stretch: T = 1 + shift
		let moved: T = q * stretch
		let x: T = moved * factor
		guard x.isFinite else { return ["NOARG", "NOARG", "NOARG", "NOARG"] }
		switch Result(catching: { try nonCentralFCDF(f: x, df1: first, df2: second, lambda: lambda) }) {
		case .success(let value): return [word(x), "NA", word(value), "NA"]
		case .failure: return [word(x), "NA", "ERROR", "NA"]
		}
	}

	/// `tau`, the yield, the forward rate and the bond's price.
	private static func nelsonSiegel<T: Real & Sendable>(_ params: FamilyParams<T>, word: (T) -> String) -> [String] {
		guard let beta0 = params.number("beta0"), let beta1 = params.number("beta1"), let beta2 = params.number("beta2"),
			let lambda = params.number("lambda"), let tau = params.number("tau"), let years = params.integer("years"),
			let frequency = params.integer("frequency"), let coupon = params.number("coupon") else {
			return Array(repeating: "INIT_FAILED", count: 4)
		}
		let curve = NelsonSiegelYieldCurve(parameters: NelsonSiegelParameters(beta0: beta0, beta1: beta1, beta2: beta2, lambda: lambda))
		let bond = BondMarketData<T>(maturity: T(years), couponRate: coupon, faceValue: T(100), marketPrice: T(100), frequency: frequency)
		return [word(tau), word(curve.yield(maturity: tau)), word(curve.forwardRate(maturity: tau)), word(curve.price(bond: bond))]
	}

	// MARK: Builders

	/// A continuous distribution as a build result.
	private static func box<T: Real & Sendable, D: ContinuousDistribution<T>>(_ built: D?) -> FamilyBuild<T> {
		guard let distribution = built else { return .refused }
		let boxed: any ContinuousDistribution<T> = distribution
		return FamilyBuild<T>.continuous(boxed)
	}

	/// A discrete distribution as a build result.
	private static func boxDiscrete<T: Real & Sendable, D: DiscreteDistribution<T>>(_ built: D?) -> FamilyBuild<T> {
		guard let distribution = built else { return .refused }
		let boxed: any DiscreteDistribution<T> = distribution
		return FamilyBuild<T>.discrete(boxed)
	}

	/// The continuous family `name` at `p`.
	private static func continuous<T: Real & Sendable>(_ name: String, _ p: FamilyParams<T>) -> FamilyBuild<T> {
		switch name {
		case "Cauchy", "Laplace", "Levy", "MaxExtreme", "MinExtreme", "HypSecant", "Normal", "Logistic":
			return locationScaleFamily(name, p)
		case "Burr12", "Dagum":
			guard let location = p.number("location"), let scale = p.number("scale"), let shape1 = p.number("shape1"),
				let shape2 = p.number("shape2") else { return .malformed }
			if name == "Burr12" {
				return box(DistributionBurr12(location: location, scale: scale, shape1: shape1, shape2: shape2))
			}
			return box(DistributionDagum(location: location, scale: scale, shape1: shape1, shape2: shape2))
		case "LogLogistic", "Frechet", "FatigueLife":
			guard let location = p.number("location"), let scale = p.number("scale"), let shape = p.number("shape") else { return .malformed }
			switch name {
			case "LogLogistic": return box(DistributionLogLogistic(location: location, scale: scale, shape: shape))
			case "Frechet": return box(DistributionFrechet(location: location, scale: scale, shape: shape))
			default: return box(DistributionFatigueLife(location: location, scale: scale, shape: shape))
			}
		case "Reciprocal":
			guard let low = p.number("min"), let high = p.number("max") else { return .malformed }
			return box(DistributionReciprocal(min: low, max: high))
		case "Pareto2", "Pareto":
			guard let scale = p.number("scale"), let shape = p.number("shape") else { return .malformed }
			if name == "Pareto" { return box(DistributionPareto(scale: scale, shape: shape)) }
			return box(DistributionPareto2(scale: scale, shape: shape))
		case "InverseGaussian":
			guard let mu = p.number("mu"), let lambda = p.number("lambda") else { return .malformed }
			return box(DistributionInverseGaussian(mu: mu, lambda: lambda))
		case "JohnsonSB":
			guard let shape1 = p.number("shape1"), let shape2 = p.number("shape2"), let low = p.number("min"),
				let high = p.number("max") else { return .malformed }
			return box(DistributionJohnsonSB(shape1: shape1, shape2: shape2, min: low, max: high))
		case "JohnsonSU":
			guard let shape1 = p.number("shape1"), let shape2 = p.number("shape2"), let location = p.number("location"),
				let scale = p.number("scale") else { return .malformed }
			return box(DistributionJohnsonSU(shape1: shape1, shape2: shape2, location: location, scale: scale))
		case "Erf":
			guard let h = p.number("h") else { return .malformed }
			return box(DistributionErf(h: h))
		case "Erlang":
			guard let stages = p.integer("stages"), let scale = p.number("scale") else { return .malformed }
			return box(DistributionErlang(stages: stages, scale: scale))
		case "Pearson5":
			guard let alpha = p.number("alpha"), let beta = p.number("beta") else { return .malformed }
			return box(DistributionPearson5(alpha: alpha, beta: beta))
		case "Pearson6":
			guard let alpha1 = p.number("alpha1"), let alpha2 = p.number("alpha2"), let beta = p.number("beta") else { return .malformed }
			return box(DistributionPearson6(alpha1: alpha1, alpha2: alpha2, beta: beta))
		case "BetaGeneralised":
			guard let shape1 = p.number("shape1"), let shape2 = p.number("shape2"), let low = p.number("min"),
				let high = p.number("max") else { return .malformed }
			return box(DistributionBetaGeneralised(shape1: shape1, shape2: shape2, min: low, max: high))
		case "BetaSubjective":
			guard let low = p.number("min"), let likely = p.number("likely"), let mean = p.number("mean"),
				let high = p.number("max") else { return .malformed }
			return box(DistributionBetaSubjective(min: low, likely: likely, mean: mean, max: high))
		case "Myerson":
			guard let low = p.number("low"), let mode = p.number("mode"), let high = p.number("high"),
				let probability = p.number("probability") else { return .malformed }
			guard let built = DistributionMyerson(low: low, mode: mode, high: high, probability: probability) else { return .refused }
			return box(built)
		case "ChiSquared", "StudentT":
			guard let df = p.number("degreesOfFreedom") else { return .malformed }
			if name == "ChiSquared" {
				guard let built = DistributionChiSquared(realDegreesOfFreedom: df) else { return .refused }
				return box(built)
			}
			guard let built = DistributionStudentT(degreesOfFreedom: df) else { return .refused }
			return box(built)
		case "F":
			guard let first = p.integer("df1"), let second = p.integer("df2") else { return .malformed }
			return box(DistributionF<T>(df1: first, df2: second))
		case "T":
			guard let df = p.integer("degreesOfFreedom") else { return .malformed }
			return box(DistributionT<T>(degreesOfFreedom: df))
		default:
			return continuousSecond(name, p)
		}
	}

	/// The location and scale families, which share a pair of parameters under different names.
	private static func locationScaleFamily<T: Real & Sendable>(_ name: String, _ p: FamilyParams<T>) -> FamilyBuild<T> {
		switch name {
		case "Normal":
			guard let mean = p.number("mean"), let deviation = p.number("stdDev") else { return .malformed }
			return box(DistributionNormal(mean, deviation))
		case "Logistic":
			guard let mean = p.number("mean"), let deviation = p.number("stdDev") else { return .malformed }
			return box(DistributionLogistic(mean, deviation))
		case "HypSecant":
			guard let loc = p.number("loc"), let scale = p.number("scale") else { return .malformed }
			guard let built = DistributionHypSecant(loc: loc, scale: scale) else { return .refused }
			return box(built)
		default:
			guard let location = p.number("location"), let scale = p.number("scale") else { return .malformed }
			switch name {
			case "Cauchy": return box(DistributionCauchy(location: location, scale: scale))
			case "Laplace": return box(DistributionLaplace(location: location, scale: scale))
			case "Levy": return box(DistributionLevy(location: location, scale: scale))
			case "MaxExtreme": return box(DistributionMaxExtreme(location: location, scale: scale))
			default: return box(DistributionMinExtreme(location: location, scale: scale))
			}
		}
	}

	/// The rest of the continuous families.
	private static func continuousSecond<T: Real & Sendable>(_ name: String, _ p: FamilyParams<T>) -> FamilyBuild<T> {
		switch name {
		case "LogNormal":
			guard let mean = p.number("logMean"), let deviation = p.number("logStdDev") else { return .malformed }
			return box(DistributionLogNormal(logMean: mean, logStdDev: deviation))
		case "Exponential":
			guard let lambda = p.number("lambda") else { return .malformed }
			return box(DistributionExponential(lambda))
		case "Gamma":
			guard let shape = p.number("shape"), let scale = p.number("scale") else { return .malformed }
			guard let built = DistributionGamma(shape: shape, scale: scale) else { return .refused }
			return box(built)
		case "Beta":
			guard let alpha = p.number("alpha"), let beta = p.number("beta") else { return .malformed }
			return box(DistributionBeta(alpha: alpha, beta: beta))
		case "Weibull":
			guard let shape = p.number("shape"), let scale = p.number("scale") else { return .malformed }
			return box(DistributionWeibull(shape: shape, scale: scale))
		case "Uniform":
			guard let low = p.number("min"), let high = p.number("max") else { return .malformed }
			return box(DistributionUniform(low, high))
		case "Triangular":
			guard let low = p.number("low"), let high = p.number("high"), let base = p.number("base") else { return .malformed }
			return box(DistributionTriangular(low: low, high: high, base: base))
		case "Pert":
			guard let low = p.number("min"), let likely = p.number("likely"), let high = p.number("max"),
				let lambda = p.number("lambda") else { return .malformed }
			guard let built = DistributionPert(min: low, likely: likely, max: high, lambda: lambda) else { return .refused }
			return box(built)
		case "Rayleigh":
			guard let scale = p.number("scale") else { return .malformed }
			return box(DistributionRayleigh(scale: scale))
		case "Kumaraswamy":
			guard let shape1 = p.number("shape1"), let shape2 = p.number("shape2"), let low = p.number("min"),
				let high = p.number("max") else { return .malformed }
			guard let built = DistributionKumaraswamy(shape1: shape1, shape2: shape2, min: low, max: high) else { return .refused }
			return box(built)
		case "DoubleTriangular":
			guard let low = p.number("min"), let likely = p.number("likely"), let high = p.number("max"),
				let mass = p.number("p") else { return .malformed }
			guard let built = DistributionDoubleTriangular(min: low, likely: likely, max: high, p: mass) else { return .refused }
			return box(built)
		case "Cumul":
			guard let lower = p.number("lower"), let upper = p.number("upper"), let values = p.numbers("values"),
				let probabilities = p.numbers("probabilities") else { return .malformed }
			guard let built = DistributionCumul(lower: lower, upper: upper, values: values, probabilities: probabilities) else { return .refused }
			return box(built)
		case "General":
			guard let lower = p.number("lower"), let upper = p.number("upper"), let values = p.numbers("values"),
				let weights = p.numbers("weights") else { return .malformed }
			guard let built = DistributionGeneral(lower: lower, upper: upper, values: values, weights: weights) else { return .refused }
			return box(built)
		case "Histogram":
			guard let low = p.number("min"), let high = p.number("max"), let weights = p.numbers("weights") else { return .malformed }
			guard let built = DistributionHistogram(min: low, max: high, weights: weights) else { return .refused }
			return box(built)
		case "Metalog":
			guard let coefficients = p.numbers("coefficients"), let boundedness = p.boundedness("boundedness") else { return .malformed }
			switch Result(catching: { try DistributionMetalog(coefficients: coefficients, boundedness: boundedness) }) {
			case .success(let built): return box(built)
			case .failure: return .refused
			}
		case "MomentFit":
			guard let mean = p.number("mean"), let deviation = p.number("standardDeviation"), let skewness = p.number("skewness"),
				let kurtosis = p.number("kurtosis") else { return .malformed }
			switch Result(catching: { try DistributionMomentFit(mean: mean, standardDeviation: deviation, skewness: skewness, kurtosis: kurtosis) }) {
			case .success(let built): return box(built)
			case .failure: return .refused
			}
		default:
			return .malformed
		}
	}

	/// The discrete family `name` at `p`.
	private static func discrete<T: Real & Sendable>(_ name: String, _ p: FamilyParams<T>) -> FamilyBuild<T> {
		switch name {
		case "Poisson":
			guard let lambda = p.number("lambda") else { return .malformed }
			guard let built = DistributionPoisson(lambda: lambda) else { return .refused }
			return boxDiscrete(built)
		case "HyperGeometric":
			guard let draws = p.integer("draws"), let successes = p.integer("successes"), let population = p.integer("population")
			else { return .malformed }
			guard let built = DistributionHyperGeometric<T>(draws: draws, successes: successes, population: population) else { return .refused }
			return boxDiscrete(built)
		case "NegativeBinomial":
			guard let successes = p.integer("successes"), let probability = p.number("p") else { return .malformed }
			guard let built = DistributionNegativeBinomial(successes: successes, p: probability) else { return .refused }
			return boxDiscrete(built)
		case "Logarithmic":
			guard let probability = p.number("p") else { return .malformed }
			guard let built = DistributionLogarithmic(p: probability) else { return .refused }
			return boxDiscrete(built)
		case "Geometric":
			guard let probability = p.number("p") else { return .malformed }
			guard let built = DistributionGeometric(probability) else { return .refused }
			return boxDiscrete(built)
		case "Discrete":
			guard let values = p.numbers("values"), let weights = p.numbers("weights") else { return .malformed }
			guard let built = DistributionDiscrete(values: values, weights: weights) else { return .refused }
			return boxDiscrete(built)
		case "DiscreteUniform":
			guard let values = p.numbers("values") else { return .malformed }
			guard let built = DistributionDiscreteUniform(values: values) else { return .refused }
			return boxDiscrete(built)
		case "CumulativeDiscrete":
			guard let values = p.integers("values"), let cumulative = p.numbers("cumulative") else { return .malformed }
			guard let built = DistributionCumulativeDiscrete<T>(values: values, cumulative: cumulative) else { return .refused }
			return boxDiscrete(built)
		default:
			return .malformed
		}
	}
}
