//
//  SolverCases.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-09.
//

import BusinessMath
import BusinessMathDecimal
import Foundation
import Numerics

/// The solver sweeps: the regularized incomplete beta and gamma, their two inverses, and the
/// yield to maturity of `Bond` and `AmortizingBond`, all in `RealDecimal128`.
///
/// These are kept apart from ``SweepCases`` on purpose. That file's function list is the
/// elementary functions' table, and its draw streams, keyed by function name, must not move.
/// Here each solver has a stream of its own, keyed by its own name, drawn by the rules in
/// ``SweepDraws``, so adding or changing a solver cannot move another's arguments.
///
/// A line is `name argument... result`. The result is the type's printed value, or `ERROR` when
/// the function threw (or returned NaN) so that the oracle can count it as a failure to converge.
///
/// - `incompleteBeta`: `x a b result`.
/// - `incompleteGamma`: `a x result`.
/// - `inverseBeta`: `p a b result` (the `x` with `I_x(a, b) = p`).
/// - `inverseGamma`: `p a result` (the `x` with `P(a, x) = p`).
/// - `bondYield`, `amortizingYield`: `compounding yield price n amount:years... result`. The
///   bond is priced at a drawn `yield`; the sweep then asks the bond for the yield that gives that
///   `price`. `n` cash flows follow, each the amount and the year fraction the bond itself used, so
///   the oracle solves the exact price equation on the same inputs. `compounding` is the number of
///   periods a year in the discount factor: the coupon frequency for `Bond`, 1 for `AmortizingBond`.
@available(anyAppleOS 26.0, *)
enum SolverCases {
	/// The six solvers, in the order the table lists them. Each also answers to its name followed by
	/// `Double` (see ``doubleSuffix``).
	static let functionNames: [String] = [
		"incompleteBeta", "incompleteGamma", "inverseBeta", "inverseGamma", "bondYield", "amortizingYield"
	]

	/// The regions of the argument space for `function`; empty for an unknown name.
	static func strata(for function: String) -> [SweepStratum] {
		switch function {
		case "incompleteBeta":
			return [
				SweepStratum(label: "a, b in [0.1, 10), x uniform") { draws in
					let a = draws.uniform("0.1", "10")
					let b = draws.uniform("0.1", "10")
					return [draws.uniform("0", "1"), a, b]
				},
				SweepStratum(label: "a, b in [10, 200), x within 20% of the mean") { draws in
					let a = draws.uniform("10", "200")
					let b = draws.uniform("10", "200")
					return [draws.nearMean(a, b), a, b]
				},
				SweepStratum(label: "left tail, x = d e-k, k 3 to 12") { draws in
					let a = draws.uniform("1", "20")
					let b = draws.uniform("0.5", "20")
					return [draws.tiny(kLow: 3, kHigh: 12), a, b]
				},
				SweepStratum(label: "right tail, x = 1 - d e-k, k 2 to 12") { draws in
					let a = draws.uniform("0.5", "20")
					let b = draws.uniform("1", "20")
					return [draws.underOne(kLow: 2, kHigh: 12), a, b]
				},
				SweepStratum(label: "Student t shapes: a = nu/2, b = 1/2, x = nu / (nu + t^2)") { draws in
					let nu = draws.integer(in: 1...200)
					let t = draws.uniform("0.1", "40")
					return draws.studentShapes(nu: nu, t: t)
				},
				SweepStratum(label: "a, b in [0.01, 0.5), x uniform") { draws in
					let a = draws.uniform("0.01", "0.5")
					let b = draws.uniform("0.01", "0.5")
					return [draws.uniform("0", "1"), a, b]
				}
			]
		case "incompleteGamma":
			return [
				SweepStratum(label: "a in [0.1, 10), x in (0, 3a)") { draws in
					let a = draws.uniform("0.1", "10")
					return [a, draws.times(a, "0", "3")]
				},
				SweepStratum(label: "a in [10, 200), x within 30% of a") { draws in
					let a = draws.uniform("10", "200")
					return [a, draws.times(a, "0.7", "1.3")]
				},
				SweepStratum(label: "lower tail: a in [0.1, 100), x in [0.01a, 0.3a)") { draws in
					let a = draws.uniform("0.1", "100")
					return [a, draws.times(a, "0.01", "0.3")]
				},
				SweepStratum(label: "upper tail: a in [1, 100), x in [2a, 12a)") { draws in
					let a = draws.uniform("1", "100")
					return [a, draws.times(a, "2", "12")]
				},
				SweepStratum(label: "chi-squared shapes: a = nu/2, x = nu u / 2") { draws in
					let nu = draws.integer(in: 1...200)
					let factor = draws.uniform("0.2", "3")
					return draws.chiSquaredShapes(nu: nu, factor: factor)
				},
				SweepStratum(label: "beside the hand-over x = a + 1") { draws in
					let a = draws.uniform("0.5", "100")
					return [a, draws.nextTo(a)]
				}
			]
		case "inverseBeta":
			return [
				SweepStratum(label: "p in [0.001, 0.999), a, b in [0.2, 20)") { draws in
					let a = draws.uniform("0.2", "20")
					let b = draws.uniform("0.2", "20")
					return [draws.uniform("0.001", "0.999"), a, b]
				},
				SweepStratum(label: "lower tail, p = d e-k, k 3 to 25") { draws in
					let a = draws.uniform("0.2", "20")
					let b = draws.uniform("0.2", "20")
					return [draws.tiny(kLow: 3, kHigh: 25), a, b]
				},
				SweepStratum(label: "upper tail, p = 1 - d e-k, k 3 to 25") { draws in
					let a = draws.uniform("0.2", "20")
					let b = draws.uniform("0.2", "20")
					return [draws.underOne(kLow: 3, kHigh: 25), a, b]
				},
				SweepStratum(label: "Student t shapes: a = nu/2, b = 1/2") { draws in
					let nu = draws.integer(in: 1...100)
					let p = draws.uniform("0.001", "0.999")
					return draws.studentInverse(nu: nu, p: p)
				},
				SweepStratum(label: "a, b in [20, 100), p in [0.001, 0.999)") { draws in
					let a = draws.uniform("20", "100")
					let b = draws.uniform("20", "100")
					return [draws.uniform("0.001", "0.999"), a, b]
				}
			]
		case "inverseGamma":
			return [
				SweepStratum(label: "p in [0.001, 0.999), a in [0.2, 20)") { draws in
					let a = draws.uniform("0.2", "20")
					return [draws.uniform("0.001", "0.999"), a]
				},
				SweepStratum(label: "lower tail, p = d e-k, k 3 to 25") { draws in
					let a = draws.uniform("0.2", "20")
					return [draws.tiny(kLow: 3, kHigh: 25), a]
				},
				SweepStratum(label: "upper tail, p = 1 - d e-k, k 3 to 25") { draws in
					let a = draws.uniform("0.2", "20")
					return [draws.underOne(kLow: 3, kHigh: 25), a]
				},
				SweepStratum(label: "a in [20, 200), p in [0.001, 0.999)") { draws in
					let a = draws.uniform("20", "200")
					return [draws.uniform("0.001", "0.999"), a]
				},
				SweepStratum(label: "small shape a in [0.02, 0.2), lower tail") { draws in
					let a = draws.uniform("0.02", "0.2")
					return [draws.tiny(kLow: 3, kHigh: 12), a]
				}
			]
		case "bondYield", "amortizingYield":
			return [
				SweepStratum(label: "yield in [0.005, 0.12), 2 to 30 years") { draws in
					draws.bondInputs(years: 2...30, yield: ("0.005", "0.12"))
				},
				SweepStratum(label: "short: 1 to 3 years, yield in [0.005, 0.12)") { draws in
					draws.bondInputs(years: 1...3, yield: ("0.005", "0.12"))
				},
				SweepStratum(label: "high yield in [0.12, 0.6), 2 to 15 years") { draws in
					draws.bondInputs(years: 2...15, yield: ("0.12", "0.6"))
				},
				SweepStratum(label: "low yield in [0.0001, 0.005), 5 to 30 years") { draws in
					draws.bondInputs(years: 5...30, yield: ("0.0001", "0.005"))
				}
			]
		default:
			return []
		}
	}

	/// The suffix that asks for the same draws evaluated in `Double`: `incompleteBetaDouble` is
	/// `incompleteBeta` with every argument and result a `Double`, printed as `d` and the
	/// hexadecimal of its 64-bit pattern, so the oracle reads the exact value the function was given.
	static let doubleSuffix = "Double"

	/// Whether `function` names a solver, in either type.
	static func isKnown(_ function: String) -> Bool {
		functionNames.contains(baseName(function))
	}

	/// The solver `function` names, without the `Double` suffix.
	static func baseName(_ function: String) -> String {
		function.hasSuffix(doubleSuffix) ? String(function.dropLast(doubleSuffix.count)) : function
	}

	/// Draws `count` cases for `function` and evaluates each; case `i` comes from stratum
	/// `i mod strata.count`.
	///
	/// A name ending in `Double` draws the same arguments as its base (the stream is keyed by the base
	/// name) and evaluates them in `Double`.
	///
	/// - Returns: One line per case, or `nil` if the name is unknown.
	static func lines(function: String, seed: UInt64, count: Int) -> [String]? {
		let base = baseName(function)
		let inDouble = base != function
		let regions = strata(for: base)
		guard !regions.isEmpty else { return nil }
		var draws = SweepDraws(seed: seed, label: base)
		var lines: [String] = []
		lines.reserveCapacity(max(count, 0))
		for index in 0..<max(count, 0) {
			let region = regions[index % regions.count]
			let arguments = region.draw(&draws)
			let tail = inDouble
				? evaluateDouble(function: base, arguments: arguments)
				: evaluate(function: base, arguments: arguments)
			guard let tail else { return nil }
			lines.append(([function] + tail).joined(separator: " "))
		}
		return lines
	}

	/// The words that follow the name on a line, in `RealDecimal128`: the arguments (with a bond's
	/// price and cash flows), then the result. `nil` if the arguments are not valid.
	static func evaluate(function: String, arguments: [String]) -> [String]? {
		let values = arguments.compactMap { RealDecimal128($0) }
		guard values.count == arguments.count else { return nil }
		return evaluate(function: function, arguments: arguments, values: values, shown: { $0.description })
	}

	/// The same in `Double`: each argument is the nearest `Double` to the drawn numeral.
	static func evaluateDouble(function: String, arguments: [String]) -> [String]? {
		let decimals = arguments.compactMap { RealDecimal128($0) }
		guard decimals.count == arguments.count else { return nil }
		let values: [Double] = decimals.map { $0.doubleValue }
		return evaluate(function: function, arguments: arguments, values: values, shown: { "d" + String($0.bitPattern, radix: 16) })
	}

	/// The evaluation, once for any type. A bond's year count and periods a year are read from the
	/// drawn numerals, which are whole numbers.
	private static func evaluate<T: Real & Sendable>(
		function: String, arguments: [String], values: [T], shown format: (T) -> String
	) -> [String]? {
		let words: [String] = values.map(format)
		switch function {
		case "incompleteBeta":
			guard values.count == 3 else { return nil }
			let result = Result { try regularizedIncompleteBeta(x: values[0], a: values[1], b: values[2]) }
			return words + [shown(result.value(orElse: T.nan), format)]
		case "incompleteGamma":
			guard values.count == 2 else { return nil }
			let result: T = regularizedLowerIncompleteGamma(a: values[0], x: values[1])
			return words + [shown(result, format)]
		case "inverseBeta":
			guard values.count == 3 else { return nil }
			let result = Result { try inverseRegularizedIncompleteBeta(p: values[0], a: values[1], b: values[2]) }
			return words + [shown(result.value(orElse: T.nan), format)]
		case "inverseGamma":
			guard values.count == 2 else { return nil }
			let result = Result { try inverseRegularizedLowerIncompleteGamma(p: values[0], a: values[1]) }
			return words + [shown(result.value(orElse: T.nan), format)]
		case "bondYield", "amortizingYield":
			return bondLine(amortizing: function == "amortizingYield", arguments: arguments, values: values, format: format)
		default:
			return nil
		}
	}

	/// The value as printed, or `ERROR` for a NaN (a throw is turned into a NaN by the caller).
	private static func shown<T: Real>(_ value: T, _ format: (T) -> String) -> String {
		guard !value.isNaN else { return "ERROR" }
		return format(value)
	}

	/// Prices the bond at the drawn yield and asks for the yield back.
	///
	/// - Parameters:
	///   - amortizing: `AmortizingBond` (annual compounding) rather than `Bond`.
	///   - arguments: The drawn numerals; the years and the periods a year are whole numbers read from them.
	///   - values: face, coupon rate, periods a year, years to maturity, yield.
	///   - format: How a value is printed.
	private static func bondLine<T: Real & Sendable>(
		amortizing: Bool, arguments: [String], values: [T], format: (T) -> String
	) -> [String]? {
		guard values.count == 5, arguments.count == 5, let years = Int(arguments[3]), let perYear = Int(arguments[2]),
			years > 0, let frequency = frequency(perYear) else { return nil }
		let face: T = values[0]
		let issue = SolverDates.issue
		guard let maturity = SolverDates.calendar.date(byAdding: .year, value: years, to: issue) else { return nil }
		let yield: T = values[4]
		let price: T
		let flows: [BondCashFlow<T>]
		let dayCount: DayCountConvention
		let recovered: Result<T, any Error>
		if amortizing {
			let installment: T = face / T(years)
			var schedule: [AmortizationPayment<T>] = []
			for year in 1...years {
				guard let date = SolverDates.calendar.date(byAdding: .year, value: year, to: issue) else { return nil }
				schedule.append(AmortizationPayment(date: date, principalAmount: installment))
			}
			// The dates are built by the calendar from a fixed issue date, so construction cannot
			// throw; if it did, the case has no line, as for the calendar failures above.
			let built = Result { try AmortizingBond<T>(
				faceValue: face, couponRate: values[1], maturityDate: maturity, paymentFrequency: frequency,
				issueDate: issue, amortizationSchedule: schedule) }
			guard case .success(let bond) = built else { return nil }
			price = bond.price(yield: yield, asOf: issue)
			flows = bond.cashFlowSchedule(asOf: issue)
			dayCount = bond.dayCount
			recovered = Result { try bond.yieldToMaturity(price: price, asOf: issue) }
		} else {
			let built = Result { try Bond<T>(
				faceValue: face, couponRate: values[1], maturityDate: maturity, paymentFrequency: frequency,
				issueDate: issue) }
			guard case .success(let bond) = built else { return nil }
			price = bond.price(yield: yield, asOf: issue)
			flows = bond.cashFlowSchedule(asOf: issue)
			dayCount = bond.dayCount
			recovered = Result { try bond.yieldToMaturity(price: price, asOf: issue) }
		}
		let compounding = amortizing ? "1" : String(perYear)
		var words: [String] = [compounding, format(yield), format(price), String(flows.count)]
		for flow in flows {
			let fraction: T = dayCount.yearFraction(from: issue, to: flow.date)
			words.append(format(flow.amount) + ":" + format(fraction))
		}
		words.append(shown(recovered.value(orElse: T.nan), format))
		return words
	}

	private static func frequency(_ perYear: Int) -> PaymentFrequency? {
		switch perYear {
		case 1: return .annual
		case 2: return .semiAnnual
		case 4: return .quarterly
		case 12: return .monthly
		default: return nil
		}
	}
}

/// The fixed dates the bond sweeps price between: valuation on the issue date, 2026-01-15 UTC.
enum SolverDates {
	/// A Gregorian calendar in UTC.
	static let calendar: Calendar = {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0) ?? TimeZone.current
		return calendar
	}()

	/// The issue and valuation date.
	static let issue: Date = {
		let parts = DateComponents(year: 2026, month: 1, day: 15)
		return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
	}()
}

@available(anyAppleOS 26.0, *)
extension SweepDraws {
	/// `1 - d e-k`, with `d` uniform on 1 to 9 and `k` on `kLow...kHigh`; always in (0, 1).
	/// Draw order: `k`, then `d`.
	mutating func underOne(kLow: Int, kHigh: Int) -> String {
		let k = integer(in: kLow...kHigh)
		let d = integer(in: 1...9)
		guard let step = RealDecimal128("\(d)e-\(k)") else { return "0.5" }
		let value: RealDecimal128 = 1 - step
		return value.description
	}

	/// `d e-k`, with `d` uniform on 1 to 9 and `k` on `kLow...kHigh`. Draw order: `k`, then `d`.
	mutating func tiny(kLow: Int, kHigh: Int) -> String {
		let k = integer(in: kLow...kHigh)
		let d = integer(in: 1...9)
		return canonical("\(d)e-\(k)")
	}

	/// `a/(a+b) × (1 + u)` with `u` uniform on (-0.2, 0.2): a point near a Beta variate's mean,
	/// held below 0.999 so it stays inside the function's domain (a mean of 0.9 would otherwise
	/// reach 1.08). The clamp draws nothing, so it leaves the stream where it was.
	mutating func nearMean(_ a: String, _ b: String) -> String {
		let spread = uniform("-0.2", "0.2")
		guard let first = RealDecimal128(a), let second = RealDecimal128(b),
			let offset = RealDecimal128(spread) else { return "0.5" }
		let total: RealDecimal128 = first + second
		let mean: RealDecimal128 = first / total
		let factor: RealDecimal128 = 1 + offset
		let value: RealDecimal128 = mean * factor
		let ceiling: RealDecimal128 = RealDecimal128("0.999") ?? 1
		return (value > ceiling ? ceiling : value).description
	}

	/// `base × u` with `u` uniform on `[low, high)`.
	mutating func times(_ base: String, _ low: String, _ high: String) -> String {
		let factor = uniform(low, high)
		guard let origin = RealDecimal128(base), let scale = RealDecimal128(factor) else { return base }
		let value: RealDecimal128 = origin * scale
		return value.description
	}

	/// `base + 1` moved by `near`'s relative offset of up to 1e-2.
	mutating func nextTo(_ base: String) -> String {
		guard let origin = RealDecimal128(base) else { return base }
		let handOver: RealDecimal128 = origin + 1
		return near(handOver.description, sign: .positive)
	}

	/// `[x, a, b]` for a Student t CDF through the beta: `a = nu/2`, `b = 1/2`, `x = nu / (nu + t^2)`.
	func studentShapes(nu: Int, t: String) -> [String] {
		guard let degrees = RealDecimal128(String(nu)), let tValue = RealDecimal128(t) else { return ["0.5", "1", "0.5"] }
		let square: RealDecimal128 = tValue * tValue
		let denominator: RealDecimal128 = degrees + square
		let x: RealDecimal128 = degrees / denominator
		let half: RealDecimal128 = degrees / 2
		return [x.description, half.description, "0.5"]
	}

	/// `[p, a, b]` with `a = nu/2`, `b = 1/2`.
	func studentInverse(nu: Int, p: String) -> [String] {
		guard let degrees = RealDecimal128(String(nu)) else { return [p, "0.5", "0.5"] }
		let half: RealDecimal128 = degrees / 2
		return [p, half.description, "0.5"]
	}

	/// `[a, x]` for a chi-squared CDF through the gamma: `a = nu/2`, `x = nu × factor / 2`.
	func chiSquaredShapes(nu: Int, factor: String) -> [String] {
		guard let degrees = RealDecimal128(String(nu)), let scale = RealDecimal128(factor) else { return ["1", "1"] }
		let half: RealDecimal128 = degrees / 2
		let x: RealDecimal128 = half * scale
		return [half.description, x.description]
	}

	/// A bond's inputs `[face, coupon, perYear, years, yield]`.
	///
	/// Draw order: face (an integer 100 to 10,000), coupon (uniform 0.01 to 0.09), periods a year
	/// (one of 1, 2, 4, 12), years, yield.
	mutating func bondInputs(years: ClosedRange<Int>, yield: (String, String)) -> [String] {
		let face = String(integer(in: 100...10_000))
		let coupon = uniform("0.01", "0.09")
		let perYear = pick(["1", "2", "4", "12"])
		let term = String(integer(in: years))
		let drawnYield = uniform(yield.0, yield.1)
		return [face, coupon, perYear, term, drawnYield]
	}
}
