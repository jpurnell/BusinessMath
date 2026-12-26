//
//  BenchmarkOperations.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-09.
//

import BusinessMath
import BusinessMathDecimal
import Foundation
import Numerics

/// The operations `decimal-sweep bench` times, each on `Double` and on `RealDecimal128`.
enum BenchOp: String, CaseIterable, Sendable {
	/// Loop and checksum only: the overhead every other row contains, subtracted from them.
	case identity
	// Arithmetic
	case add, multiply, divide, sqrt, hypot
	// Computed in 38-digit fixed point
	case exp, expMinusOne, log, logOnePlus, log2, log10, exp10, pow, powInt, root
	case sinh, cosh, tanh, asinh, acosh, atanh
	// Computed in 100 digits
	case expMinusOneLarge, exp2, erf, erfc, gamma, logGamma
	// Trigonometric, computed in 100 digits
	case sin, cos, tan, sinHuge, asin, acos, atan, atan2
	// Whole calculations through the package's own generic functions
	case payment, presentValue, npv, irr, normalCDF, bondPrice
	// Solvers: the special functions under the t, F, chi-squared, beta and gamma families, their
	// inverses, and a yield to maturity recovered from a price
	case incompleteBeta, incompleteGamma, inverseBeta, inverseGamma, bondYield, amortizingYield
	// Distributions: the quantile, the two non-central CDFs and the two discrete mass functions
	case inverseNormal, nonCentralChi2, nonCentralT, hypergeometric, binomial, binomialLarge
	// The non-central t by region: `t >= 0` (terms of one sign), `t < 0 < delta` at ordinary arguments (the alternating series or
	// the integral, by the series' cancellation), and the deep left tail (the integral)
	case nonCentralTRight, nonCentralTLeft, nonCentralTDeep
	// The discrete probabilities: a Poisson at a count of 7 (mean 0.5 to 25) and of 150 (mean 100 to 200), its distribution
	// function, survival and quantile; the geometric, logarithmic and negative binomial
	// (1 + r)^n for r from 0.001 to 0.5: the real-exponent power, the whole-exponent power, and one-word binary powering
	case powReal12, powReal120, powReal360, powWhole12, powWhole120, powWhole360, powSquared12, powSquared120, powSquared360, powTwoWord12, powTwoWord120, powTwoWord360
	// The regularized incomplete gamma at a whole shape of 7 (a chi-squared of 14 degrees of freedom, an Erlang of 7 stages)
	case gammaWhole, gammaHalf
	case poissonPMF, poissonPMFLarge, poissonCDF, poissonSurvival, poissonQuantile, geometricPMF, logarithmicCDF, negativeBinomialPMF
	// Myerson (low -4.15, mode -2.94, high 3.66, probability 0.53, bound -4.42163): construction alone, then construction
	// and one cdf in the middle (`1 + d` above one half, one word) and near the bound (`1 + d` 2e-5 to 0.015, two words)
	case myersonInit, myersonCDF, myersonCDFBoundedEnd, myersonPDFBoundedEnd

	/// The heading the operation is listed under.
	var group: String {
		switch self {
		case .identity: return "overhead"
		case .add, .multiply, .divide, .sqrt, .hypot: return "arithmetic"
		case .exp, .expMinusOne, .log, .logOnePlus, .log2, .log10, .exp10, .pow, .powInt, .root,
			.sinh, .cosh, .tanh, .asinh, .acosh, .atanh:
			return "38-digit kernel functions"
		case .expMinusOneLarge, .exp2, .erf, .erfc, .gamma, .logGamma: return "100-digit functions"
		case .sin, .cos, .tan, .sinHuge, .asin, .acos, .atan, .atan2: return "trigonometric functions (100 digits)"
		case .payment, .presentValue, .npv, .irr, .normalCDF, .bondPrice: return "whole calculations"
		case .incompleteBeta, .incompleteGamma, .inverseBeta, .inverseGamma, .bondYield, .amortizingYield:
			return "solvers and special functions"
		case .inverseNormal, .nonCentralChi2, .nonCentralT, .hypergeometric, .binomial, .binomialLarge,
			.nonCentralTRight, .nonCentralTLeft, .nonCentralTDeep,
			.powReal12, .powReal120, .powReal360, .powWhole12, .powWhole120, .powWhole360, .powSquared12, .powSquared120, .powSquared360, .powTwoWord12, .powTwoWord120, .powTwoWord360,
			.gammaWhole, .gammaHalf,
			.poissonPMF, .poissonPMFLarge, .poissonCDF, .poissonSurvival, .poissonQuantile, .geometricPMF, .logarithmicCDF, .negativeBinomialPMF,
			.myersonInit, .myersonCDF, .myersonCDFBoundedEnd, .myersonPDFBoundedEnd:
			return "distributions"
		}
	}

	/// What the row is called in the table.
	var label: String {
		switch self {
		case .powInt: return "pow(x, 7)"
		case .root: return "root(x, 3)"
		case .logOnePlus: return "log(onePlus:)"
		case .expMinusOneLarge: return "expMinusOne, x >= 0.5"
		case .sinHuge: return "sin, x about 1e20"
		case .npv: return "npv, 20 cash flows"
		case .irr: return "irr, 20 cash flows"
		case .payment: return "payment, 360 periods"
		case .presentValue: return "presentValue, 10 periods"
		case .bondPrice: return "bondPrice, 10 years semiannual"
		case .incompleteBeta: return "incompleteBeta, a, b in 1 to 20"
		case .incompleteGamma: return "incompleteGamma, a in 1 to 50"
		case .inverseBeta: return "inverseBeta, a, b in 1 to 20"
		case .inverseGamma: return "inverseGamma, a in 1 to 50"
		case .bondYield: return "Bond.yieldToMaturity, 10 y semi"
		case .amortizingYield: return "AmortizingBond.yieldToMaturity"
		case .normalCDF: return "normalCDF"
		case .inverseNormal: return "inverseNormalCDF, p in 0.001 to 0.999"
		case .nonCentralChi2: return "nonCentralChiSquaredCDF, df 10"
		case .nonCentralT: return "nonCentralTCDF, df 20"
		case .nonCentralTRight: return "nonCentralTCDF, t 0 to 5"
		case .nonCentralTLeft: return "nonCentralTCDF, t -3 to 0"
		case .nonCentralTDeep: return "nonCentralTCDF, t -30 to -5"
		case .gammaWhole: return "incompleteGamma, a = 7, x 0.5 to 25"
		case .gammaHalf: return "incompleteGamma, a = 7.5, x 0.5 to 25"
		case .poissonPMF: return "poisson(7), mean 0.5 to 25"
		case .poissonPMFLarge: return "poisson(150), mean 100 to 200"
		case .poissonCDF: return "poissonCDF(7), mean 0.5 to 25"
		case .poissonSurvival: return "poissonSurvival(7), mean 0.5 to 25"
		case .poissonQuantile: return "Poisson.quantile, mean 0.5 to 25"
		case .geometricPMF: return "Geometric.pmf(12)"
		case .logarithmicCDF: return "Logarithmic.cdf(12)"
		case .negativeBinomialPMF: return "NegativeBinomial(5).pmf(8)"
		case .hypergeometric: return "hypergeometric, N 1000, n 200"
		case .binomial: return "binomialPMF, n 60, k 25"
		case .binomialLarge: return "binomialPMF, n 1000, k 480 (unfixed code traps)"
		default: return rawValue
		}
	}

	/// The range each drawn argument is uniform on, as numerals.
	///
	/// Every operation is timed at ordinary arguments in the range its function is defined on, not
	/// at the extremes where the decimal functions take longer. `irr` and `npv` draw their cash
	/// flows too: the first of an `irr` row is negative, the rest positive.
	var domains: [(low: String, high: String)] {
		switch self {
		case .identity, .add, .multiply: return [("-10", "10"), ("-10", "10")]
		case .divide: return [("-10", "10"), ("0.5", "4")]
		case .sqrt: return [("0.1", "100")]
		case .hypot: return [("0.1", "10"), ("0.1", "10")]
		case .exp: return [("-5", "5")]
		case .expMinusOne: return [("-0.4", "0.4")]
		case .expMinusOneLarge: return [("0.5", "3")]
		case .log, .log2, .log10: return [("0.1", "100")]
		case .logOnePlus: return [("-0.5", "5")]
		case .exp10, .exp2: return [("-10", "10")]
		case .pow: return [("0.5", "5"), ("-2", "2")]
		case .powInt: return [("0.5", "5")]
		case .root: return [("0.1", "100")]
		case .sinh, .cosh, .tanh: return [("-3", "3")]
		case .asinh: return [("-10", "10")]
		case .acosh: return [("1", "10")]
		case .atanh: return [("-0.9", "0.9")]
		case .erf, .erfc: return [("-3", "3")]
		case .gamma: return [("0.5", "20")]
		case .logGamma: return [("0.5", "50")]
		case .sin, .cos, .tan, .atan: return [("-10", "10")]
		case .sinHuge: return [("100000000000000000000", "1000000000000000000000")]
		case .asin, .acos: return [("-0.9", "0.9")]
		case .atan2: return [("-5", "5"), ("-5", "5")]
		case .payment: return [("1000", "1000000"), ("0.001", "0.01")]
		case .presentValue: return [("1000", "1000000"), ("0.01", "0.12")]
		case .npv: return [("0.01", "0.15")] + [(String, String)](repeating: ("-500", "1500"), count: 20)
		case .irr: return [("-2000", "-1000")] + [(String, String)](repeating: ("50", "300"), count: 19)
		case .normalCDF: return [("-3", "3")]
		case .bondPrice: return [("0.01", "0.10"), ("0.02", "0.08")]
		case .incompleteBeta: return [("0.05", "0.95"), ("1", "20"), ("1", "20")]
		case .incompleteGamma: return [("1", "50"), ("0.2", "2")]
		case .inverseBeta: return [("0.05", "0.95"), ("1", "20"), ("1", "20")]
		case .inverseGamma: return [("0.05", "0.95"), ("1", "50")]
		case .bondYield, .amortizingYield: return [("0.01", "0.10"), ("0.02", "0.08")]
		case .inverseNormal: return [("0.001", "0.999")]
		case .nonCentralChi2: return [("5", "60"), ("1", "40")]
		case .nonCentralT: return [("-3", "5"), ("0", "3")]
		case .nonCentralTRight: return [("0", "5"), ("0", "3")]
		case .nonCentralTLeft: return [("-3", "0"), ("0", "3")]
		case .nonCentralTDeep: return [("-30", "-5"), ("3", "10")]
		case .powReal12, .powReal120, .powReal360, .powWhole12, .powWhole120, .powWhole360, .powSquared12, .powSquared120, .powSquared360, .powTwoWord12, .powTwoWord120, .powTwoWord360: return [("0.001", "0.5")]
		case .poissonPMF, .poissonCDF, .poissonSurvival, .gammaWhole, .gammaHalf: return [("0.5", "25")]
		case .poissonPMFLarge: return [("100", "200")]
		case .poissonQuantile: return [("0.5", "25"), ("0.01", "0.99")]
		case .geometricPMF, .logarithmicCDF, .negativeBinomialPMF: return [("0.05", "0.95")]
		case .hypergeometric: return [("0", "1")]
		case .binomial, .binomialLarge: return [("0.3", "0.7")]
		case .myersonInit, .myersonCDF: return [("-2", "5")]
		case .myersonCDFBoundedEnd, .myersonPDFBoundedEnd: return [("-4.4216", "-4.40")]
		}
	}
}

/// What one timed call is given: up to two drawn numbers, and the rest as a list.
struct BenchRow<T: Sendable>: Sendable {
	/// The first drawn argument.
	var first: T
	/// The second drawn argument, or the first if the operation takes one.
	var second: T
	/// For `npv` the cash flows (the same list in every row); for `irr` this row's cash flows.
	var list: [T]
}

extension Result {
	/// The success value, or `fallback` for a failure.
	func value(orElse fallback: Success) -> Success {
		switch self {
		case .success(let value): return value
		case .failure: return fallback
		}
	}
}

/// A checksum of a result, so the work behind it cannot be deleted by the optimizer.
protocol BenchHashable {
	/// Folds the value's representation to 64 bits.
	var benchHash: UInt64 { get }
	/// Whether the value is a number (not NaN or infinite).
	var benchIsFinite: Bool { get }
}

extension Double: BenchHashable {
	var benchHash: UInt64 { bitPattern }
	var benchIsFinite: Bool { isFinite }
}

@available(anyAppleOS 26.0, *)
extension RealDecimal128: BenchHashable {
	var benchIsFinite: Bool { isFinite }
	var benchHash: UInt64 {
		let bits: UInt128 = raw.bitPattern
		return UInt64(truncatingIfNeeded: bits) ^ UInt64(truncatingIfNeeded: bits >> 64)
	}
}

/// The fixed dates the bond is priced between: 2026-01-15 and 2036-01-15, in UTC.
enum BenchDates {
	/// Settlement.
	static let settlement: Date = date(year: 2026)
	/// Maturity, ten years later.
	static let maturity: Date = date(year: 2036)

	private static func date(year: Int) -> Date {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0) ?? TimeZone.current
		let parts = DateComponents(year: year, month: 1, day: 15)
		return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
	}
}

/// Evaluates an operation on a row: the same generic code for `Double` and for `RealDecimal128`, so
/// the two are compared on one source line, and the package's own functions are called as a user
/// calls them.
@inline(__always)
func benchEvaluate<T: Real & Sendable>(_ op: BenchOp, _ row: BenchRow<T>) -> T {
	let a: T = row.first
	let b: T = row.second
	switch op {
	case .identity: return a
	case .add: return a + b
	case .multiply: return a * b
	case .divide: return b == T.zero ? a : a / b
	case .sqrt: return T.sqrt(a)
	case .hypot: return T.hypot(a, b)
	case .exp: return T.exp(a)
	case .expMinusOne, .expMinusOneLarge: return T.expMinusOne(a)
	case .log: return T.log(a)
	case .logOnePlus: return T.log(onePlus: a)
	case .log2: return T.log2(a)
	case .log10: return T.log10(a)
	case .exp10: return T.exp10(a)
	case .exp2: return T.exp2(a)
	case .pow: return T.pow(a, b)
	case .powInt: return T.pow(a, 7)
	case .root: return T.root(a, 3)
	case .sinh: return T.sinh(a)
	case .cosh: return T.cosh(a)
	case .tanh: return T.tanh(a)
	case .asinh: return T.asinh(a)
	case .acosh: return T.acosh(a)
	case .atanh: return T.atanh(a)
	case .erf: return T.erf(a)
	case .erfc: return T.erfc(a)
	case .gamma: return T.gamma(a)
	case .logGamma: return T.logGamma(a)
	case .sin, .sinHuge: return T.sin(a)
	case .cos: return T.cos(a)
	case .tan: return T.tan(a)
	case .asin: return T.asin(a)
	case .acos: return T.acos(a)
	case .atan: return T.atan(a)
	case .atan2: return T.atan2(y: a, x: b)
	case .payment: return payment(presentValue: a, rate: b, periods: 360)
	case .presentValue: return presentValue(futureValue: a, rate: b, periods: 10)
	case .npv: return npv(discountRate: a, cashFlows: row.list)
	case .irr:
		// A throw becomes NaN here and is counted by the benchmark as a non-finite result, which it prints.
		return Result { try irr(cashFlows: row.list) }.value(orElse: T.nan)
	case .normalCDF: return normalCDF(x: a)
	case .incompleteBeta:
		// `a` is the second drawn numeral, `b` the third; `x` the first.
		let shapeB: T = row.list.first ?? T(1)
		return Result { try regularizedIncompleteBeta(x: a, a: b, b: shapeB) }.value(orElse: T.nan)
	case .incompleteGamma:
		// The first numeral is the shape `a`; the second, a fraction of it, is the limit `x`.
		let limit: T = a * b
		return regularizedLowerIncompleteGamma(a: a, x: limit)
	case .inverseBeta:
		let shapeB: T = row.list.first ?? T(1)
		return Result { try inverseRegularizedIncompleteBeta(p: a, a: b, b: shapeB) }.value(orElse: T.nan)
	case .inverseGamma:
		return Result { try inverseRegularizedLowerIncompleteGamma(p: a, a: b) }.value(orElse: T.nan)
	case .bondYield:
		// Price at the drawn yield `a` (coupon `b`), then ask the bond for the yield back.
		let bond = Bond<T>(faceValue: T(1000), couponRate: b, maturityDate: BenchDates.maturity,
						   paymentFrequency: .semiAnnual, issueDate: BenchDates.settlement)
		let price: T = bond.price(yield: a, asOf: BenchDates.settlement)
		return Result { try bond.yieldToMaturity(price: price, asOf: BenchDates.settlement) }.value(orElse: T.nan)
	case .amortizingYield:
		let bond = AmortizingBond<T>(faceValue: T(1000), couponRate: b, maturityDate: BenchDates.maturity,
									 paymentFrequency: .semiAnnual, issueDate: BenchDates.settlement,
									 amortizationSchedule: benchAmortization(T.self))
		let price: T = bond.price(yield: a, asOf: BenchDates.settlement)
		return Result { try bond.yieldToMaturity(price: price, asOf: BenchDates.settlement) }.value(orElse: T.nan)
	case .inverseNormal: return inverseNormalCDF(p: a)
	case .nonCentralChi2:
		// `a` is the statistic, `b` the non-centrality; ten degrees of freedom.
		return Result { try nonCentralChiSquaredCDF(x: a, df: 10, lambda: b) }.value(orElse: T.nan)
	case .nonCentralT, .nonCentralTRight, .nonCentralTLeft, .nonCentralTDeep:
		// `a` is the statistic, `b` the non-centrality; twenty degrees of freedom.
		return Result { try nonCentralTCDF(t: a, df: 20, delta: b) }.value(orElse: T.nan)
	case .powReal12: return T.pow(T(1) + a, T(12))
	case .powWhole12: return T.pow(T(1) + a, 12)
	case .powSquared12: return benchSquaring(T(1) + a, 12)
	case .powReal120: return T.pow(T(1) + a, T(120))
	case .powWhole120: return T.pow(T(1) + a, 120)
	case .powSquared120: return benchSquaring(T(1) + a, 120)
	case .powReal360: return T.pow(T(1) + a, T(360))
	case .powWhole360: return T.pow(T(1) + a, 360)
	case .powSquared360: return benchSquaring(T(1) + a, 360)
	case .powTwoWord12: return benchTwoWordPower(T(1) + a, 12)
	case .powTwoWord120: return benchTwoWordPower(T(1) + a, 120)
	case .powTwoWord360: return benchTwoWordPower(T(1) + a, 360)
	case .gammaWhole: return regularizedLowerIncompleteGamma(a: T(7), x: a)
	case .gammaHalf: return regularizedLowerIncompleteGamma(a: T(15) / T(2), x: a)
	case .poissonPMF: return poisson(7, µ: a)
	case .poissonPMFLarge: return poisson(150, µ: a)
	case .poissonCDF: return poissonCDF(T(7), µ: a)
	case .poissonSurvival: return Result { try poissonSurvival(k: 7, lambda: a) }.value(orElse: T.nan)
	case .poissonQuantile: return T(DistributionPoisson<T>(lambda: a)?.quantile(b) ?? -1)
	case .geometricPMF: return DistributionGeometric<T>(a)?.pmf(12) ?? T.nan
	case .logarithmicCDF: return DistributionLogarithmic<T>(p: a)?.cdf(12) ?? T.nan
	case .negativeBinomialPMF: return DistributionNegativeBinomial<T>(successes: 5, p: a)?.pmf(8) ?? T.nan
	case .hypergeometric:
		// A fixed population; the drawn number is added as zero times itself so the row varies in nothing the function reads.
		let probability: T = hypergeometric(total: 1000, r: 300, n: 200, x: 60)
		return probability + a * T.zero
	case .binomial: return binomialPMF(n: 60, k: 25, p: a)
	case .binomialLarge: return binomialPMF(n: 1000, k: 480, p: a)
	case .myersonInit, .myersonCDF, .myersonCDFBoundedEnd, .myersonPDFBoundedEnd:
		return benchMyerson(op, a)
	case .bondPrice:
		return Result {
			try bondPrice(settlement: BenchDates.settlement, maturity: BenchDates.maturity, rate: b, yield: a)
		}.value(orElse: T.nan)
	}
}

/// The Myerson rows of ``benchEvaluate(_:_:)``: a fixed elicitation built on every call (its construction is
/// `myersonInit`, to subtract), and the drawn argument `x`.
@inline(__always)
func benchMyerson<T: Real & Sendable>(_ op: BenchOp, _ x: T) -> T {
	let low: T = T(-415) / T(100)
	let mode: T = T(-294) / T(100)
	let high: T = T(366) / T(100)
	let probability: T = T(53) / T(100)
	guard let distribution = DistributionMyerson(low: low, mode: mode, high: high, probability: probability) else { return T.nan }
	switch op {
	case .myersonPDFBoundedEnd: return distribution.pdf(x)
	case .myersonCDF, .myersonCDFBoundedEnd: return distribution.cdf(x)
	default: return distribution.asymmetry + x * T.zero
	}
}

/// Ten equal principal payments of 100, one on each anniversary of the bench settlement date.
func benchAmortization<T: Real & Sendable>(_: T.Type) -> [AmortizationPayment<T>] {
	var calendar = Calendar(identifier: .gregorian)
	calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0) ?? TimeZone.current
	var payments: [AmortizationPayment<T>] = []
	for year in 1...10 {
		guard let date = calendar.date(byAdding: .year, value: year, to: BenchDates.settlement) else { continue }
		payments.append(AmortizationPayment(date: date, principalAmount: T(100)))
	}
	return payments
}

/// `base^n` for a whole `n >= 0` by binary powering in the working type.
@inline(__always)
func benchSquaring<T: Real>(_ base: T, _ n: Int) -> T {
	var result: T = 1
	var power: T = base
	var remaining = n
	while remaining > 0 {
		if remaining & 1 == 1 { result *= power }
		remaining >>= 1
		if remaining > 0 { power *= power }
	}
	return result
}

/// `x * y` with nothing lost, as the library's two-word arithmetic forms it: Dekker's product in a binary type, one fused
/// multiply-add in any other.
@inline(__always)
func benchExactProduct<T: Real>(_ x: T, _ y: T) -> (high: T, low: T) {
	let product: T = x * y
	guard T.radix == 2 else { return (product, (-product).addingProduct(x, y)) }
	let splitter: T = T(134_217_729)
	let scaledX: T = splitter * x
	let highX: T = scaledX - (scaledX - x)
	let lowX: T = x - highX
	let scaledY: T = splitter * y
	let highY: T = scaledY - (scaledY - y)
	let lowY: T = y - highY
	let first: T = highX * highY - product
	let second: T = first + highX * lowY
	let third: T = second + lowX * highY
	return (product, third + lowX * lowY)
}

/// `base^n` for a whole `n >= 0` by binary powering in two words of the working type, rounded to one at the end.
@inline(__always)
func benchTwoWordPower<T: Real>(_ base: T, _ n: Int) -> T {
	var resultHigh: T = 1
	var resultLow: T = 0
	var powerHigh: T = base
	var powerLow: T = 0
	var remaining = n
	while remaining > 0 {
		if remaining & 1 == 1 {
			let head = benchExactProduct(resultHigh, powerHigh)
			let cross: T = resultHigh * powerLow + resultLow * powerHigh
			let low: T = head.low + cross
			let sum: T = head.high + low
			resultLow = low - (sum - head.high)
			resultHigh = sum
		}
		remaining >>= 1
		if remaining > 0 {
			let head = benchExactProduct(powerHigh, powerHigh)
			let cross: T = 2 * (powerHigh * powerLow)
			let low: T = head.low + cross
			let sum: T = head.high + low
			powerLow = low - (sum - head.high)
			powerHigh = sum
		}
	}
	return resultHigh
}
