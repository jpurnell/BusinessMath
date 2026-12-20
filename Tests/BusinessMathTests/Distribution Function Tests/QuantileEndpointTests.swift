import Foundation
import Numerics
import Testing
import TestSupport  // testHangGuard — turns a would-be hang into a failure
@testable import BusinessMath
#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif

/// The quantile at the two ends of the unit interval is the two ends of the support, for every continuous distribution.
///
/// ``ContinuousDistribution/quantile(_:)`` promises that `p = 0` and `p = 1` clamp to the support: the lower bound for 0, the
/// upper bound for 1, and an infinity where the support is unbounded on that side. ``DistributionGamma`` answered `nan` at both
/// ends (the Beta family had the same defect and was fixed first), so this suite checks the whole class.
///
/// **Where the expected values come from.** Each row states the support from the distribution's definition and the parameters
/// written in the row (an exponential is on `[0, inf)`; a Pareto with scale 2 on `[2, inf)`; a beta on `[0, 1]`), never from
/// calling the code under test. A bound of `nil` means the support is unbounded on that side.
///
/// **What is asserted.** `quantile(0)` and `quantile(1)` are those bounds; `quantileResult(0)` and `quantileResult(1)` are
/// `.value(bound)` for a finite bound and `.overflow(sign:)` for an infinite one (the true quantile is infinite, so no representable
/// `x` has `cdf(x) >= p`); a `nan` probability still answers `nan`. Run in `Double` and in `RealDecimal128`.
@Suite("Quantile endpoints are the support ends", .timeLimit(testHangGuard))
struct QuantileEndpointTests {

	/// One distribution with the support its definition states.
	struct Row<T: Real & Sendable>: Sendable {
		let name: String
		/// The lower end of the support, or `nil` when it is unbounded below.
		let lower: T?
		/// The upper end of the support, or `nil` when it is unbounded above.
		let upper: T?
		let quantile: @Sendable (T) -> T
		let quantileResult: @Sendable (T) -> QuantileResult<T>
	}

	/// The names every table must contain, so a failable initialiser that returns `nil` cannot shrink the table silently.
	static let expectedNames: Set<String> = [
		"Normal", "Logistic", "HypSecant", "StudentT", "T", "Erf", "Cauchy", "Laplace", "JohnsonSU", "MaxExtreme", "MinExtreme",
		"Exponential", "Rayleigh", "ChiSquared", "Gamma", "Erlang", "Weibull", "LogNormal", "InverseGaussian", "FatigueLife",
		"Pareto", "Pareto2", "Burr12", "Dagum", "Frechet", "LogLogistic", "Pearson5", "Pearson6", "F", "Levy",
		"Uniform", "Reciprocal", "Triangular", "DoubleTriangular", "Beta", "BetaGeneralised", "BetaSubjective", "Pert",
		"Kumaraswamy", "JohnsonSB", "Cumul", "Histogram", "General", "Myerson", "MetalogUnbounded", "MetalogLowerBounded",
		"MetalogUpperBounded", "MetalogBounded", "MomentFit",
	]

	static func fraction<T: Real & Sendable>(_ n: Int, _ d: Int, as: T.Type) -> T {
		let numerator: T = T(n)
		let denominator: T = T(d)
		return numerator / denominator
	}

	/// Every conformer, with parameters that are neither 0 nor 1 so a dropped location or scale shows.
	static func rows<T: Real & Sendable>(as type: T.Type) -> (rows: [Row<T>], missing: [String]) {
		func f(_ n: Int, _ d: Int = 1) -> T { fraction(n, d, as: T.self) }
		var out: [Row<T>] = []
		var missing: [String] = []
		func add<D: ContinuousDistribution & Sendable>(_ name: String, _ d: D?, lower: T?, upper: T?) where D.T == T {
			guard let d else { missing.append(name); return }
			out.append(Row(name: name, lower: lower, upper: upper, quantile: { d.quantile($0) }, quantileResult: { d.quantileResult($0) }))
		}
		let seven: Int = 7
		// Unbounded both sides.
		add("Normal", DistributionNormal(f(10), f(2)), lower: nil, upper: nil)
		add("Logistic", DistributionLogistic(f(2), f(3)), lower: nil, upper: nil)
		add("HypSecant", DistributionHypSecant(loc: f(3), scale: f(2)), lower: nil, upper: nil)
		add("StudentT", DistributionStudentT<T>(degreesOfFreedom: seven), lower: nil, upper: nil)
		add("T", DistributionT<T>(degreesOfFreedom: seven), lower: nil, upper: nil)
		add("Erf", DistributionErf(h: f(3, 2)), lower: nil, upper: nil)
		add("Cauchy", DistributionCauchy(location: f(2), scale: f(3)), lower: nil, upper: nil)
		add("Laplace", DistributionLaplace(location: f(-1), scale: f(2)), lower: nil, upper: nil)
		add("JohnsonSU", DistributionJohnsonSU(shape1: f(1, 2), shape2: f(3, 2), location: f(2), scale: f(3)), lower: nil, upper: nil)
		add("MaxExtreme", DistributionMaxExtreme(location: f(3), scale: f(2)), lower: nil, upper: nil)
		add("MinExtreme", DistributionMinExtreme(location: f(-2), scale: f(2)), lower: nil, upper: nil)
		add("Myerson", DistributionMyerson(low: f(10), mode: f(20), high: f(35)), lower: nil, upper: nil)
		add("MomentFit", try? DistributionMomentFit(mean: f(0), standardDeviation: f(1), skewness: f(1, 2), kurtosis: f(4)), lower: nil, upper: nil)
		// Metalog: unbounded, semibounded either way, and bounded.
		add("MetalogUnbounded", try? DistributionMetalog(coefficients: [f(1), f(2), f(1, 5)], boundedness: .unbounded), lower: nil, upper: nil)
		add("MetalogLowerBounded", try? DistributionMetalog(coefficients: [f(1, 2), f(1), f(1, 5)], boundedness: .boundedBelow(lower: f(-3))), lower: f(-3), upper: nil)
		add("MetalogUpperBounded", try? DistributionMetalog(coefficients: [f(1, 2), f(1), f(1, 5)], boundedness: .boundedAbove(upper: f(9))), lower: nil, upper: f(9))
		add("MetalogBounded", try? DistributionMetalog(coefficients: [f(1, 2), f(1), f(1, 5)], boundedness: .bounded(lower: f(-3), upper: f(3))), lower: f(-3), upper: f(3))
		// Lower bound 0, unbounded above.
		add("Exponential", DistributionExponential(f(1, 2)), lower: f(0), upper: nil)
		add("Rayleigh", DistributionRayleigh(scale: f(2)), lower: f(0), upper: nil)
		add("ChiSquared", DistributionChiSquared<T>(degreesOfFreedom: 5), lower: f(0), upper: nil)
		add("Gamma", DistributionGamma(shape: f(3), rate: f(1, 2)), lower: f(0), upper: nil)
		add("Erlang", DistributionErlang(stages: 3, scale: f(2)), lower: f(0), upper: nil)
		add("Weibull", DistributionWeibull(shape: f(2), scale: f(3)), lower: f(0), upper: nil)
		add("LogNormal", DistributionLogNormal(f(2, 5), f(1, 2)), lower: f(0), upper: nil)
		add("InverseGaussian", DistributionInverseGaussian(mu: f(2), lambda: f(3)), lower: f(0), upper: nil)
		add("Pareto2", DistributionPareto2(scale: f(2), shape: f(3)), lower: f(0), upper: nil)
		add("Pearson5", DistributionPearson5(alpha: f(3), beta: f(2)), lower: f(0), upper: nil)
		add("Pearson6", DistributionPearson6(alpha1: f(3), alpha2: f(4), beta: f(2)), lower: f(0), upper: nil)
		add("F", DistributionF<T>(df1: 5, df2: 8), lower: f(0), upper: nil)
		// A location-shifted lower bound, unbounded above.
		add("FatigueLife", DistributionFatigueLife(location: f(1), scale: f(2), shape: f(1, 2)), lower: f(1), upper: nil)
		add("Pareto", DistributionPareto(scale: f(2), shape: f(3)), lower: f(2), upper: nil)
		add("Burr12", DistributionBurr12(location: f(1), scale: f(2), shape1: f(3), shape2: f(2)), lower: f(1), upper: nil)
		add("Dagum", DistributionDagum(location: f(1), scale: f(2), shape1: f(3), shape2: f(2)), lower: f(1), upper: nil)
		add("Frechet", DistributionFrechet(location: f(1), scale: f(2), shape: f(3)), lower: f(1), upper: nil)
		add("LogLogistic", DistributionLogLogistic(location: f(1), scale: f(2), shape: f(3)), lower: f(1), upper: nil)
		add("Levy", DistributionLevy(location: f(1), scale: f(2)), lower: f(1), upper: nil)
		// Bounded both sides.
		add("Uniform", DistributionUniform(f(2), f(8)), lower: f(2), upper: f(8))
		add("Reciprocal", DistributionReciprocal(min: f(1), max: f(10)), lower: f(1), upper: f(10))
		add("Triangular", DistributionTriangular(low: f(0), high: f(10), base: f(3)), lower: f(0), upper: f(10))
		add("DoubleTriangular", DistributionDoubleTriangular(min: f(0), likely: f(4), max: f(10), p: f(3, 10)), lower: f(0), upper: f(10))
		add("Beta", DistributionBeta(alpha: f(2), beta: f(5)), lower: f(0), upper: f(1))
		add("BetaGeneralised", DistributionBetaGeneralised(shape1: f(2), shape2: f(3), min: f(10), max: f(20)), lower: f(10), upper: f(20))
		add("BetaSubjective", DistributionBetaSubjective(min: f(0), likely: f(3), mean: f(4), max: f(10)), lower: f(0), upper: f(10))
		add("Pert", DistributionPert(min: f(0), likely: f(3), max: f(10)), lower: f(0), upper: f(10))
		add("Kumaraswamy", DistributionKumaraswamy(shape1: f(2), shape2: f(3), min: f(2), max: f(6)), lower: f(2), upper: f(6))
		add("JohnsonSB", DistributionJohnsonSB(shape1: f(1, 2), shape2: f(3, 2), min: f(0), max: f(10)), lower: f(0), upper: f(10))
		add("Cumul", DistributionCumul(lower: f(0), upper: f(10), values: [f(3), f(6)], probabilities: [f(2, 5), f(7, 10)]), lower: f(0), upper: f(10))
		add("Histogram", DistributionHistogram(min: f(0), max: f(10), weights: [f(1), f(3), f(2), f(4)]), lower: f(0), upper: f(10))
		add("General", DistributionGeneral(lower: f(0), upper: f(10), values: [f(2), f(5), f(8)], weights: [f(1), f(4), f(2)]), lower: f(0), upper: f(10))
		return (out, missing)
	}

	/// Asserts every endpoint of every row; returns the number of rows checked.
	@discardableResult
	static func check<T: Real & Sendable>(_ type: T.Type) -> Int {
		let table = rows(as: type)
		#expect(table.missing.isEmpty, "these distributions did not build: \(table.missing)")
		#expect(Set(table.rows.map(\.name)) == expectedNames.subtracting(table.missing), "the table drifted from the expected names")
		let zero: T = T(0)
		let one: T = T(1)
		for row in table.rows {
			let atZero: T = row.quantile(zero)
			let atOne: T = row.quantile(one)
			let resultZero: QuantileResult<T> = row.quantileResult(zero)
			let resultOne: QuantileResult<T> = row.quantileResult(one)
			let missingProbability: T = row.quantile(T.nan)
			#expect(missingProbability.isNaN, "\(row.name).quantile(nan) = \(missingProbability), expected nan")
			if let lower = row.lower {
				#expect(atZero.isEqual(to: lower), "\(row.name).quantile(0) = \(atZero), expected the lower bound \(lower)")
				#expect(sameValue(resultZero, lower), "\(row.name).quantileResult(0) = \(resultZero), expected .value(\(lower))")
			} else {
				#expect(atZero.isInfinite && atZero.sign == .minus, "\(row.name).quantile(0) = \(atZero), expected -infinity")
				#expect(resultZero == .overflow(sign: .minus), "\(row.name).quantileResult(0) = \(resultZero), expected .overflow(sign: .minus)")
			}
			if let upper = row.upper {
				#expect(atOne.isEqual(to: upper), "\(row.name).quantile(1) = \(atOne), expected the upper bound \(upper)")
				#expect(sameValue(resultOne, upper), "\(row.name).quantileResult(1) = \(resultOne), expected .value(\(upper))")
			} else {
				#expect(atOne.isInfinite && atOne.sign == .plus, "\(row.name).quantile(1) = \(atOne), expected +infinity")
				#expect(resultOne == .overflow(sign: .plus), "\(row.name).quantileResult(1) = \(resultOne), expected .overflow(sign: .plus)")
			}
		}
		return table.rows.count
	}

	/// Whether `result` is `.value(expected)`, compared as numbers rather than with `==` on the payload.
	static func sameValue<T: Real & Sendable>(_ result: QuantileResult<T>, _ expected: T) -> Bool {
		guard case .value(let found) = result else { return false }
		return found.isEqual(to: expected)
	}

	@Test("Double: every continuous distribution answers p = 0 and p = 1 with the ends of its support")
	func doubleEndpoints() {
		let count = Self.check(Double.self)
		#expect(count == Self.expectedNames.count, "only \(count) rows were checked")
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: every continuous distribution answers p = 0 and p = 1 with the ends of its support")
	@available(anyAppleOS 26.0, *)
	func decimalEndpoints() {
		let count = Self.check(RealDecimal128.self)
		#expect(count == Self.expectedNames.count, "only \(count) rows were checked")
	}
	#endif
}
