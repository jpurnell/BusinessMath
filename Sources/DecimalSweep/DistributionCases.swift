//
//  DistributionCases.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-09.
//

import BusinessMath
import BusinessMathDecimal
import Foundation
import Numerics

/// The distribution sweeps: the inverse normal CDF, the non-central chi-squared and t CDFs, the
/// hypergeometric mass function and the binomial mass function, each in `RealDecimal128` or, with
/// the suffix `Double`, in `Double` on the same draws.
///
/// Kept apart from ``SweepCases`` and ``SolverCases`` on purpose: their draw streams, keyed by
/// function name, must not move. Each function here draws a stream of its own (see ``SweepDraws``).
///
/// A line is `name argument... result`. Integer arguments (degrees of freedom, counts) are plain
/// integers in both types; every other argument and the result is a decimal numeral, or, for
/// `Double`, `d` and the hexadecimal of the 64-bit pattern. The result is `ERROR` when the function
/// threw or returned NaN.
///
/// - `inverseNormal`: `p result`.
/// - `nonCentralChi2`: `x df lambda result`.
/// - `nonCentralT`: `t df delta result`.
/// - `hypergeometric`: `total r n x result`.
/// - `binomial`: `n k p result`.
@available(anyAppleOS 26.0, *)
enum DistributionCases {
	/// The sweeps, in the order the tables list them: five distribution functions, then the two bond yield
	/// solvers on negative yields (which the solver sweeps in ``SolverCases`` do not draw).
	static let functionNames: [String] = [
		"inverseNormal", "nonCentralChi2", "nonCentralT", "hypergeometric", "binomial",
		"bondYieldNegative", "amortizingYieldNegative"
	]

	/// The regions of the argument space for `function`; empty for an unknown name.
	static func strata(for function: String) -> [SweepStratum] {
		switch function {
		case "inverseNormal":
			return [
				SweepStratum(label: "central, p in [0.001, 0.999)") { draws in [draws.uniform("0.001", "0.999")] },
				SweepStratum(label: "beside the median, p = 1/2 +- d e-k, k 3 to 30") { draws in
					[draws.besideHalf(kLow: 3, kHigh: 30)]
				},
				SweepStratum(label: "lower tail, p = d e-k, k 3 to 30") { draws in [draws.tiny(kLow: 3, kHigh: 30)] },
				SweepStratum(label: "upper tail, p = 1 - d e-k, k 3 to 30") { draws in [draws.underOne(kLow: 3, kHigh: 30)] },
				SweepStratum(label: "deep lower tail, p = d e-k, k 31 to 300") { draws in [draws.tiny(kLow: 31, kHigh: 300)] },
				SweepStratum(label: "past Double's range, p = d e-k, k 301 to 3000") { draws in [draws.tiny(kLow: 301, kHigh: 3000)] }
			]
		case "nonCentralChi2":
			return [
				SweepStratum(label: "lambda in [0.1, 100), df 1 to 50, x within 3 sd of the mean") { draws in
					draws.nonCentralChi(lambda: ("0.1", "100"), df: 1...50, z: ("-3", "3"))
				},
				SweepStratum(label: "lambda in [100, 1000) (was a normal approximation), df 1 to 100, +-4 sd") { draws in
					draws.nonCentralChi(lambda: ("100", "1000"), df: 1...100, z: ("-4", "4"))
				},
				SweepStratum(label: "lambda in [1000, 10000), df 1 to 100, +-4 sd") { draws in
					draws.nonCentralChi(lambda: ("1000", "10000"), df: 1...100, z: ("-4", "4"))
				},
				SweepStratum(label: "left tail: lambda in [1, 200), df 1 to 30, x = 0.02 to 0.3 of the mean") { draws in
					draws.nonCentralChiTail(factor: ("0.02", "0.3"))
				},
				SweepStratum(label: "right tail: lambda in [1, 200), df 1 to 30, x = 2 to 6 means") { draws in
					draws.nonCentralChiTail(factor: ("2", "6"))
				},
				SweepStratum(label: "df in [200, 2000), lambda in [1, 500), +-4 sd") { draws in
					draws.nonCentralChi(lambda: ("1", "500"), df: 200...2000, z: ("-4", "4"))
				}
			]
		case "nonCentralT":
			return [
				SweepStratum(label: "df 1 to 30, delta in [-3, 3), t in [-8, 8)") { draws in
					draws.nonCentralStudent(df: 1...30, delta: ("-3", "3"), t: ("-8", "8"))
				},
				SweepStratum(label: "df 30 to 200, delta in [-10, 10), t in [-12, 12)") { draws in
					draws.nonCentralStudent(df: 30...200, delta: ("-10", "10"), t: ("-12", "12"))
				},
				SweepStratum(label: "df 201 to 2000 (was a normal approximation), delta in [-10, 10), t in [-12, 12)") { draws in
					draws.nonCentralStudent(df: 201...2000, delta: ("-10", "10"), t: ("-12", "12"))
				},
				SweepStratum(label: "large delta in [10, 40), df 5 to 100, t = 0.5 to 1.5 delta") { draws in
					draws.nonCentralStudentLarge()
				},
				SweepStratum(label: "left tail, same sign: delta in [-5, 0), df 2 to 100, t in [-12, -2)") { draws in
					draws.nonCentralStudent(df: 2...100, delta: ("-5", "-0.01"), t: ("-12", "-2"))
				},
				SweepStratum(label: "left tail, opposite sign: delta in [0.5, 5), df 2 to 100, t in [-8, -1)") { draws in
					draws.nonCentralStudent(df: 2...100, delta: ("0.5", "5"), t: ("-8", "-1"))
				},
				SweepStratum(label: "df 2000 to 20000, delta in [-5, 5), t in [-8, 8)") { draws in
					draws.nonCentralStudent(df: 2000...20000, delta: ("-5", "5"), t: ("-8", "8"))
				}
			]
		case "hypergeometric":
			return [
				SweepStratum(label: "population 5 to 60") { draws in draws.hypergeometricPoint(total: 5...60) },
				SweepStratum(label: "population 100 to 2000") { draws in draws.hypergeometricPoint(total: 100...2000) },
				SweepStratum(label: "population 10^4 to 10^5, x within 4 sd of the mean") { draws in
					draws.hypergeometricNearMean(total: 10_000...100_000)
				},
				SweepStratum(label: "end of the support (tiny probabilities), population 100 to 3000") { draws in
					draws.hypergeometricEnd(total: 100...3000)
				},
				SweepStratum(label: "population 10^5 to 10^6, x within 4 sd of the mean") { draws in
					draws.hypergeometricNearMean(total: 100_000...1_000_000)
				}
			]
		case "binomial":
			return [
				SweepStratum(label: "n 1 to 60, p uniform (the Int coefficient fits)") { draws in
					draws.binomialPoint(trials: 1...60)
				},
				SweepStratum(label: "n 61 to 1000, p uniform (the Int coefficient overflows)") { draws in
					draws.binomialPoint(trials: 61...1000)
				},
				SweepStratum(label: "n 1000 to 10^5, k within 4 sd of n p") { draws in draws.binomialNearMean(trials: 1000...100_000) },
				SweepStratum(label: "tail: n 100 to 10^5, k 0 to 20, p in [0.001, 0.5)") { draws in draws.binomialTail() },
				SweepStratum(label: "small p = d e-k, k 3 to 15, n 100 to 10^5, k near n p") { draws in draws.binomialSmallP() }
			]
		case "bondYieldNegative", "amortizingYieldNegative":
			return [
				SweepStratum(label: "yield in [-0.02, -0.0005), 2 to 30 years") { draws in
					draws.bondInputs(years: 2...30, yield: ("-0.02", "-0.0005"))
				},
				SweepStratum(label: "straddling zero: yield in [-0.005, 0.005), 5 to 30 years") { draws in
					draws.bondInputs(years: 5...30, yield: ("-0.005", "0.005"))
				},
				SweepStratum(label: "deeply negative: yield in [-0.3, -0.02), 2 to 15 years") { draws in
					draws.bondInputs(years: 2...15, yield: ("-0.3", "-0.02"))
				}
			]
		default:
			return []
		}
	}

	/// Whether `function` names a distribution sweep, in either type.
	static func isKnown(_ function: String) -> Bool {
		functionNames.contains(baseName(function))
	}

	/// The sweep `function` names, without the `Double` suffix.
	static func baseName(_ function: String) -> String {
		function.hasSuffix(SolverCases.doubleSuffix) ? String(function.dropLast(SolverCases.doubleSuffix.count)) : function
	}

	/// The arguments of `count` cases for `function`, drawn and not evaluated; case `i` comes from
	/// stratum `i mod strata.count`. The draws are the ones ``lines(function:seed:count:only:)`` evaluates.
	///
	/// - Returns: One list of numerals per case, or `nil` if the name is unknown.
	static func drawn(function: String, seed: UInt64, count: Int) -> [[String]]? {
		let base = baseName(function)
		let regions = strata(for: base)
		guard !regions.isEmpty else { return nil }
		var draws = SweepDraws(seed: seed, label: base)
		var cases: [[String]] = []
		cases.reserveCapacity(max(count, 0))
		for index in 0..<max(count, 0) {
			cases.append(regions[index % regions.count].draw(&draws))
		}
		return cases
	}

	/// Draws `count` cases for `function` and evaluates each; case `i` comes from stratum `i mod strata.count`.
	///
	/// - Parameter only: If given, evaluates just that case (every case is still drawn, so the line is
	///   the one the full sweep would print) and returns it alone. A function that traps, as the old
	///   `binomialPMF` did on an overflowing `Int` coefficient, takes down a process that evaluates
	///   many cases; the oracle script uses this to isolate the case that does.
	/// - Returns: One line per case, or `nil` if the name is unknown or `only` is out of range.
	static func lines(function: String, seed: UInt64, count: Int, only: Int? = nil) -> [String]? {
		let base = baseName(function)
		let inDouble = base != function
		guard let cases = drawn(function: base, seed: seed, count: count) else { return nil }
		if let only, only < 0 || only >= count { return nil }
		var lines: [String] = []
		lines.reserveCapacity(cases.count)
		for (index, arguments) in cases.enumerated() {
			if let only, only != index { continue }
			let tail = inDouble ? evaluateDouble(function: base, arguments: arguments) : evaluate(function: base, arguments: arguments)
			guard let tail else { return nil }
			lines.append(([function] + tail).joined(separator: " "))
		}
		return lines
	}

	/// The words that follow the name on a line, in `RealDecimal128`.
	static func evaluate(function: String, arguments: [String]) -> [String]? {
		if let bond = bondSolver(function) { return SolverCases.evaluate(function: bond, arguments: arguments) }
		return evaluate(function: function, arguments: arguments, convert: { RealDecimal128($0) }, shown: { $0.description })
	}

	/// The same in `Double`: each non-integer argument is the nearest `Double` to the drawn numeral.
	static func evaluateDouble(function: String, arguments: [String]) -> [String]? {
		if let bond = bondSolver(function) { return SolverCases.evaluateDouble(function: bond, arguments: arguments) }
		return evaluate(
			function: function, arguments: arguments,
			convert: { text in RealDecimal128(text)?.doubleValue },
			shown: { "d" + String($0.bitPattern, radix: 16) })
	}

	/// The solver sweep in ``SolverCases`` that a negative-yield name evaluates with, or `nil`.
	private static func bondSolver(_ function: String) -> String? {
		switch function {
		case "bondYieldNegative": return "bondYield"
		case "amortizingYieldNegative": return "amortizingYield"
		default: return nil
		}
	}

	/// Which argument positions are integers, printed as plain integers.
	private static func integerPositions(_ function: String) -> Set<Int> {
		switch function {
		case "nonCentralChi2", "nonCentralT": return [1]
		case "hypergeometric": return [0, 1, 2, 3]
		case "binomial": return [0, 1]
		default: return []
		}
	}

	private static func evaluate<T: Real & Sendable>(
		function: String, arguments: [String], convert: (String) -> T?, shown format: (T) -> String
	) -> [String]? {
		let integers = integerPositions(function)
		var values: [T] = []
		var words: [String] = []
		for (index, argument) in arguments.enumerated() {
			if integers.contains(index) {
				guard Int(argument) != nil, let value = convert(argument) else { return nil }
				values.append(value)
				words.append(argument)
			} else {
				guard let value = convert(argument) else { return nil }
				values.append(value)
				words.append(format(value))
			}
		}
		func integer(_ index: Int) -> Int { Int(arguments[index]) ?? 0 }
		let result: T
		switch function {
		case "inverseNormal":
			guard values.count == 1 else { return nil }
			result = inverseNormalCDF(p: values[0])
		case "nonCentralChi2":
			guard values.count == 3 else { return nil }
			result = Result { try nonCentralChiSquaredCDF(x: values[0], df: integer(1), lambda: values[2]) }.value(orElse: T.nan)
		case "nonCentralT":
			guard values.count == 3 else { return nil }
			result = Result { try nonCentralTCDF(t: values[0], df: integer(1), delta: values[2]) }.value(orElse: T.nan)
		case "hypergeometric":
			guard values.count == 4 else { return nil }
			result = hypergeometric(total: integer(0), r: integer(1), n: integer(2), x: integer(3))
		case "binomial":
			guard values.count == 3 else { return nil }
			result = binomialPMF(n: integer(0), k: integer(1), p: values[2])
		default:
			return nil
		}
		return words + [result.isNaN ? "ERROR" : format(result)]
	}
}

/// `value` rounded by `rule`, or `nil` when it is not a finite number small enough for an `Int`.
private func wholeCount(_ value: Double, _ rule: FloatingPointRoundingRule) -> Int? {
	Int(exactly: value.rounded(rule))
}

@available(anyAppleOS 26.0, *)
extension SweepDraws {
	/// `1/2 + s d e-k`, `s` a coin, `d` uniform on 1 to 9 and `k` on `kLow...kHigh`. Draw order: `k`, `d`, `s`.
	mutating func besideHalf(kLow: Int, kHigh: Int) -> String {
		let k = integer(in: kLow...kHigh)
		let d = integer(in: 1...9)
		let upward = coin()
		guard let step = RealDecimal128("\(d)e-\(k)") else { return "0.5" }
		let half: RealDecimal128 = RealDecimal128("0.5") ?? 0
		let value: RealDecimal128 = upward ? half + step : half - step
		return value.description
	}

	/// `[x, df, lambda]` with `x` at `df + lambda + z sd` (floored at a hundredth of the mean).
	/// Draw order: lambda, df, z.
	mutating func nonCentralChi(lambda: (String, String), df: ClosedRange<Int>, z: (String, String)) -> [String] {
		let lambdaText = uniform(lambda.0, lambda.1)
		let degrees = integer(in: df)
		let zText = uniform(z.0, z.1)
		guard let l = RealDecimal128(lambdaText), let zValue = RealDecimal128(zText) else { return ["1", "1", "1"] }
		let k: RealDecimal128 = RealDecimal128(degrees)
		let mean: RealDecimal128 = k + l
		let twice: RealDecimal128 = 2 * l
		let inner: RealDecimal128 = k + twice
		let variance: RealDecimal128 = 2 * inner
		let spread: RealDecimal128 = RealDecimal128.sqrt(variance)
		let offset: RealDecimal128 = zValue * spread
		let point: RealDecimal128 = mean + offset
		let floor: RealDecimal128 = mean / 100
		let x: RealDecimal128 = point > floor ? point : floor
		return [canonical(x.description), String(degrees), lambdaText]
	}

	/// `[x, df, lambda]` with `x` a multiple of the mean `df + lambda`. Draw order: lambda, df, factor.
	mutating func nonCentralChiTail(factor: (String, String)) -> [String] {
		let lambdaText = uniform("1", "200")
		let degrees = integer(in: 1...30)
		let factorText = uniform(factor.0, factor.1)
		guard let l = RealDecimal128(lambdaText), let f = RealDecimal128(factorText) else { return ["1", "1", "1"] }
		let mean: RealDecimal128 = RealDecimal128(degrees) + l
		let x: RealDecimal128 = mean * f
		return [canonical(x.description), String(degrees), lambdaText]
	}

	/// `[t, df, delta]`. Draw order: df, delta, t.
	mutating func nonCentralStudent(df: ClosedRange<Int>, delta: (String, String), t: (String, String)) -> [String] {
		let degrees = integer(in: df)
		let deltaText = uniform(delta.0, delta.1)
		let tText = uniform(t.0, t.1)
		return [tText, String(degrees), deltaText]
	}

	/// `[t, df, delta]` with delta in [10, 40) and `t = delta u`, `u` uniform on [0.5, 1.5). Draw order: df, delta, u.
	mutating func nonCentralStudentLarge() -> [String] {
		let degrees = integer(in: 5...100)
		let deltaText = uniform("10", "40")
		let uText = uniform("0.5", "1.5")
		guard let d = RealDecimal128(deltaText), let u = RealDecimal128(uText) else { return ["1", "5", "10"] }
		let t: RealDecimal128 = d * u
		return [canonical(t.description), String(degrees), deltaText]
	}

	/// `[total, r, n, x]` with `r`, `n` uniform on `0...total` and `x` uniform on the support. Draw order: total, r, n, x.
	mutating func hypergeometricPoint(total range: ClosedRange<Int>) -> [String] {
		let total = integer(in: range)
		let successes = integer(in: 0...total)
		let draws = integer(in: 0...total)
		let low = max(0, draws - (total - successes))
		let high = min(draws, successes)
		let observed = integer(in: low...high)
		return [String(total), String(successes), String(draws), String(observed)]
	}

	/// `[total, r, n, x]` with `x` within 4 standard deviations of the mean `n r / total`.
	/// Draw order: total, r, n, offset.
	mutating func hypergeometricNearMean(total range: ClosedRange<Int>) -> [String] {
		let total = integer(in: range)
		let successes = integer(in: 0...total)
		let draws = integer(in: 0...total)
		let low = max(0, draws - (total - successes))
		let high = min(draws, successes)
		guard total > 0 else { return ["0", "0", "0", "0"] }
		let share: Double = Double(successes) / Double(total)
		let mean: Double = Double(draws) * share
		let finite: Double = Double(total - draws) / Double(max(total - 1, 1))
		let variance: Double = mean * (1 - share) * finite
		// A mean or spread that is not a representable count (never, at these sizes) leaves `x` at the lowest value.
		guard let center = wholeCount(mean, .toNearestOrEven), let spread = wholeCount(variance.squareRoot(), .up) else {
			return [String(total), String(successes), String(draws), String(low)]
		}
		let offset = integer(in: (-4 * spread)...(4 * spread))
		let observed = min(max(center + offset, low), high)
		return [String(total), String(successes), String(draws), String(observed)]
	}

	/// `[total, r, n, x]` with `r`, `n` uniform on `total/10...total/2` and `x` within 3 of an end of the
	/// support. Draw order: total, r, n, end (coin), offset.
	mutating func hypergeometricEnd(total range: ClosedRange<Int>) -> [String] {
		let total = integer(in: range)
		let successes = integer(in: (total / 10)...(total / 2))
		let draws = integer(in: (total / 10)...(total / 2))
		let low = max(0, draws - (total - successes))
		let high = min(draws, successes)
		let top = coin()
		let offset = integer(in: 0...min(3, high - low))
		let observed = top ? high - offset : low + offset
		return [String(total), String(successes), String(draws), String(observed)]
	}

	/// `[n, k, p]` with `k` uniform on `0...n` and `p` uniform on (0, 1). Draw order: n, k, p.
	mutating func binomialPoint(trials range: ClosedRange<Int>) -> [String] {
		let trials = integer(in: range)
		let successes = integer(in: 0...trials)
		let p = uniform("0.001", "0.999")
		return [String(trials), String(successes), p]
	}

	/// `[n, k, p]` with `k` within 4 standard deviations of `n p`. Draw order: n, p, offset.
	mutating func binomialNearMean(trials range: ClosedRange<Int>) -> [String] {
		let trials = integer(in: range)
		let p = uniform("0.01", "0.99")
		let pValue: Double = RealDecimal128(p)?.doubleValue ?? 0.5
		let mean: Double = Double(trials) * pValue
		let variance: Double = mean * (1 - pValue)
		guard let center = wholeCount(mean, .toNearestOrEven), let spread = wholeCount(variance.squareRoot(), .up) else {
			return [String(trials), "0", p]
		}
		let offset = integer(in: (-4 * spread)...(4 * spread))
		let successes = min(max(center + offset, 0), trials)
		return [String(trials), String(successes), p]
	}

	/// `[n, k, p]` with `k` on 0 to 20 and `p` on [0.001, 0.5). Draw order: n, k, p.
	mutating func binomialTail() -> [String] {
		let trials = integer(in: 100...100_000)
		let successes = integer(in: 0...20)
		let p = uniform("0.001", "0.5")
		return [String(trials), String(successes), p]
	}

	/// `[n, k, p]` with `p = d e-k` and `k` within 4 sd of `n p`. Draw order: n, p (k, d), offset.
	mutating func binomialSmallP() -> [String] {
		let trials = integer(in: 100...100_000)
		let p = tiny(kLow: 3, kHigh: 15)
		let pValue: Double = RealDecimal128(p)?.doubleValue ?? 0.001
		let mean: Double = Double(trials) * pValue
		guard let center = wholeCount(mean, .toNearestOrEven), let spread = wholeCount(mean.squareRoot(), .up) else {
			return [String(trials), "0", p]
		}
		let offset = integer(in: (-4 * spread)...(4 * spread))
		let successes = min(max(center + offset, 0), trials)
		return [String(trials), String(successes), p]
	}
}
