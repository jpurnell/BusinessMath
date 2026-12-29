//
//  Rows.swift
//  DecimalBench
//
//  Every row and its input points. One generic builder makes the rows for every measured type, so
//  `Double` and `RealDecimal128` get the same points from the same source line. Each input is a
//  decimal numeral that is a dyadic rational with few digits (k / 2^m), or an integer, so it is
//  exactly representable in both types and the two types are given mathematically identical
//  arguments; `check` proves that for every numeral used (see `Inputs.verifyExact`).
//

import BusinessMath
import Foundation
import Numerics

/// One row: a function, the points it is called at, and how its time is to be read.
struct Row<T> {
	let id: String
	let category: String
	let name: String
	let inputs: String
	/// Operations per call for a chained primitive row (its per-operation time is the call's time,
	/// less the identity row's, over this); 1 for every other row.
	let divisor: Int
	let note: String
	let points: [() -> T]
}

/// The numerals used, for the exactness check.
enum Inputs {
	// Justification: appended only while the rows are built, on the main thread, before any timing.
	nonisolated(unsafe) static var numerals: Set<String> = []

	static func verifyExact() -> [(String, Bool)] {
		numerals.sorted().map { ($0, isDyadicInBoth($0)) }
	}

	/// Whether the numeral is `k / 2^20` for an integer `|k| < 2^53`: then `Double` holds it exactly, and
	/// `RealDecimal128` (which reads the numeral exactly) holds the same number.
	static func isDyadicInBoth(_ s: String) -> Bool {
		#if canImport(BusinessMathDecimal)
		guard let decimal = RealDecimalProbe.scaled(s) else { return false }
		return decimal
		#else
		// Linux variant: no RealDecimal128. Foundation's Decimal reads a numeral of up to 38 digits
		// exactly, which is enough to show the numeral is k / 2^20 with |k| < 2^53 and that Double
		// reads it as that number.
		guard let x = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")), let d = Double(s) else { return false }
		var y = x * Decimal(1 << 20)
		var whole = Decimal()
		NSDecimalRound(&whole, &y, 0, .down)
		guard whole == y, abs(y) < Decimal(1 << 53) else { return false }
		guard let k = Int64(y.description) else { return false }
		return Double(k) / Double(1 << 20) == d
		#endif
	}
}

@inline(__always)
func num<T: BenchReal>(_ s: String) -> T {
	Inputs.numerals.insert(s)
	return T.fromString(s)
}

func nums<T: BenchReal>(_ list: [String]) -> [T] { list.map { num($0) } }

/// Fixed dates, UTC.
enum BenchDates {
	static let calendar: Calendar = {
		var c = Calendar(identifier: .gregorian)
		c.timeZone = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0) ?? TimeZone.current
		return c
	}()
	static func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
		calendar.date(from: DateComponents(year: y, month: m, day: d)) ?? Date(timeIntervalSince1970: 0)
	}
	static let settlement: Date = date(2026, 1, 15)
	static let maturity: Date = date(2036, 1, 15)
	static func offset(days: Int) -> Date {
		calendar.date(byAdding: .day, value: days, to: settlement) ?? settlement
	}
}

// MARK: - Rows

func buildRows<T: BenchReal>(_: T.Type) -> [Row<T>] {
	var rows: [Row<T>] = []
	rows += overheadRows(T.self)
	rows += primitiveRows(T.self)
	rows += elementaryRows(T.self)
	rows += specialRows(T.self)
	rows += distributionRows(T.self)
	rows += financeRows(T.self)
	rows += bulkRows(T.self)
	rows += probeRows(T.self)
	return rows
}

func overheadRows<T: BenchReal>(_: T.Type) -> [Row<T>] {
	let values: [T] = nums(["1.25", "0.375"])
	let points: [() -> T] = values.map { v in { v } }
	return [Row(id: "identity", category: "0 overhead", name: "identity (closure returning its input)",
				inputs: "1.25, 0.375", divisor: 1, note: "call + checksum overhead", points: points)]
}

// MARK: 1. Primitives

/// The chain length of the primitive rows: each call performs this many dependent operations.
let chain = 64

/// A value the optimizer cannot see through, so no seed of a chain is a compile-time constant.
@inline(never)
func opaque<V>(_ value: V) -> V { value }

/// The state a chained row carries from one call to the next. Each call starts from the previous
/// call's result, so successive calls cannot overlap in the processor: the time is the latency of
/// `chain` dependent operations (plus one load and one store), not their throughput.
final class Carry<T> {
	var x: T
	init(_ x: T) { self.x = x }
}

// Generic, never specialized: the same operations as a caller in another module performs them on a
// `Real` it does not know at compile time, which is how BusinessMath's generic functions run for
// `Double` (the library has 58 files with `@inlinable` declarations of several thousand functions; the
// rest are compiled once, generically). The decimal rows go through the same dispatch.
@_semantics("optimize.sil.specialize.generic.never") @inline(never)
func genericAddSub<T: Real>(_ start: T, _ b: T, _ pairs: Int) -> T {
	var x = start
	for _ in 0..<pairs { x = x + b; x = x - b }
	return x
}

@_semantics("optimize.sil.specialize.generic.never") @inline(never)
func genericMul<T: Real>(_ start: T, _ up: T, _ down: T, _ pairs: Int) -> T {
	var x = start
	for _ in 0..<pairs { x = x * up; x = x * down }
	return x
}

@_semantics("optimize.sil.specialize.generic.never") @inline(never)
func genericDiv<T: Real>(_ start: T, _ up: T, _ down: T, _ pairs: Int) -> T {
	var x = start
	for _ in 0..<pairs { x = x / up; x = x / down }
	return x
}

@_semantics("optimize.sil.specialize.generic.never") @inline(never)
func genericCompare<T: Real>(_ values: [T], _ bound: T) -> Int {
	var count = 0
	for value in values where value < bound { count &+= 1 }
	return count
}

@_semantics("optimize.sil.specialize.generic.never") @inline(never)
func genericFromInt<T: Real>(_ integers: [Int], _: T.Type) -> T {
	var x: T = T.zero
	for n in integers { x = x + T(n) }
	return x
}

@_semantics("optimize.sil.specialize.generic.never") @inline(never)
func genericExp<T: Real>(_ x: T) -> T { T.exp(x) }

func primitiveRows<T: BenchReal>(_: T.Type) -> [Row<T>] {
	var rows: [Row<T>] = []
	// Short operands: few digits, and each chain keeps them short in the decimal type.
	let shortA: T = opaque(num("1.25"))
	let shortB: T = opaque(num("0.375"))
	let up: T = opaque(num("2.5"))
	// Not dyadic, so not registered for the exactness check: it keeps the decimal chain short, and a
	// binary multiply costs the same whatever its operands.
	let down: T = opaque(T.fromString("0.4"))
	// Full operands: 34 significant digits in the decimal type, 53 bits in Double, from opaque seeds.
	let one: T = opaque(T(1))
	let three: T = opaque(T(3))
	let seven: T = opaque(T(7))
	let fullA: T = one / three
	let fullB: T = one / seven
	let fullUp: T = one + fullB
	let fullDown: T = one / fullUp
	let minusUp: T = -fullUp
	let pairs = chain / 2

	func chainRow(_ id: String, _ name: String, _ inputs: String, note: String = "", _ body: @escaping () -> T) -> Row<T> {
		Row(id: id, category: "1 primitives", name: name, inputs: inputs, divisor: chain,
			note: "\(chain) dependent operations per call, each call continuing from the last" + (note.isEmpty ? "" : "; " + note),
			points: [body])
	}
	let c1 = Carry(shortA)
	rows.append(chainRow("addsub.short", "add/subtract, short operands", "x0 = 1.25; x = x + 0.375, x = x - 0.375, alternately") {
		var x = c1.x
		for _ in 0..<pairs { x = x + shortB; x = x - shortB }
		c1.x = x
		return x
	})
	let c2 = Carry(fullA)
	rows.append(chainRow("addsub.full", "add/subtract, full-precision operands", "x0 = 1/3; x = x + 1/7, x = x - 1/7, alternately") {
		var x = c2.x
		for _ in 0..<pairs { x = x + fullB; x = x - fullB }
		c2.x = x
		return x
	})
	let c3 = Carry(shortA)
	rows.append(chainRow("mul.short", "multiply, short operands", "x0 = 1.25; alternately * 2.5 and * 0.4") {
		var x = c3.x
		for _ in 0..<pairs { x = x * up; x = x * down }
		c3.x = x
		return x
	})
	let c4 = Carry(fullA)
	rows.append(chainRow("mul.full", "multiply, full-precision operands", "x0 = 1/3; alternately * (1 + 1/7) and * 1/(1 + 1/7)") {
		var x = c4.x
		for _ in 0..<pairs { x = x * fullUp; x = x * fullDown }
		c4.x = x
		return x
	})
	let c5 = Carry(shortA)
	rows.append(chainRow("div.short", "divide, short operands", "x0 = 1.25; alternately / 2.5 and / 0.4") {
		var x = c5.x
		for _ in 0..<pairs { x = x / up; x = x / down }
		c5.x = x
		return x
	})
	let c6 = Carry(fullA)
	rows.append(chainRow("div.full", "divide, full-precision operands", "x0 = 1/3; alternately / (1 + 1/7) and / 1/(1 + 1/7)") {
		var x = c6.x
		for _ in 0..<pairs { x = x / fullUp; x = x / fullDown }
		c6.x = x
		return x
	})
	let c7 = Carry(fullA)
	rows.append(chainRow("fma.full", "fused multiply-add (x.addingProduct(b, c)), full-precision operands",
						 "x0 = 1/3; x = x + (1/7)(1 + 1/7), then x = x + (1/7)(-(1 + 1/7)), alternately") {
		var x = c7.x
		for _ in 0..<pairs { x = x.addingProduct(fullB, fullUp); x = x.addingProduct(fullB, minusUp) }
		c7.x = x
		return x
	})
	let c8 = Carry(fullA)
	rows.append(chainRow("sqrtadd.full", "square root and add, x = sqrt(x + 1/3)", "x0 = 1/3; converges to an irrational fixed point",
						 note: "one sqrt and one add per operation: sqrt alone is this less addsub.full") {
		var x = c8.x
		for _ in 0..<chain { x = T.sqrt(x + fullA) }
		c8.x = x
		return x
	})
	// Comparisons, conversions: independent operations (throughput), 64 per call, from runtime values.
	let comparedText = ["-3.5", "0.125", "7.75", "1.25", "2.5", "-0.0625", "100.5", "0.375",
						"1.375", "-12.25", "3.125", "0.5", "1.25", "64.5", "-1.5", "0.25"]
	let compared: [T] = opaque(nums(comparedText + comparedText + comparedText + comparedText))
	let bound: T = opaque(num("1.25"))
	func independentRow(_ id: String, _ name: String, _ inputs: String, _ body: @escaping () -> T) -> Row<T> {
		Row(id: id, category: "1 primitives", name: name, inputs: inputs, divisor: 64,
			note: "64 independent operations per call (throughput, not latency)", points: [body])
	}
	rows.append(independentRow("compare", "comparison (a < b)", "64 values from -12.25 to 100.5 against 1.25") {
		var count = 0
		for value in compared where value < bound { count &+= 1 }
		return compared[count & 63]
	})
	let integerText = ["0", "1", "-7", "42", "1000", "-65536", "123456789", "9007199254740991",
					   "17", "-250000", "360", "86400", "2147483647", "-1", "1000000007", "31"]
	let integers: [Int] = opaque((integerText + integerText + integerText + integerText).map { Int($0) ?? 0 })
	rows.append(independentRow("fromInt", "conversion from Int (T(n))", "64 runtime integers from -250000 to 2^53 - 1") {
		var hash: UInt64 = 0
		for n in integers { hash &+= T(n).benchHash }
		return compared[Int(hash & 63)]
	})
	let doubleText = ["0.1", "2.5", "1234.5678", "-0.000123", "3.141592653589793", "1e-10", "6.02214076e23", "-42",
					  "0.3333333333333333", "100.25", "7e-5", "99999.99", "-1e6", "0.5", "2.718281828459045", "12"]
	let doubles: [Double] = opaque((doubleText + doubleText + doubleText + doubleText).map { Double($0) ?? 0 })
	rows.append(independentRow("fromDouble", "conversion from Double (Double: identity; decimal: init(shortest:))",
							   "64 runtime Doubles from -1e6 to 6.02e23") {
		var hash: UInt64 = 0
		for d in doubles { hash &+= T.fromDouble(d).benchHash }
		return compared[Int(hash & 63)]
	})
	// The same operations through unspecialized generic code, as the library performs them.
	let g1 = Carry(fullA)
	rows.append(chainRow("addsub.full.generic", "add/subtract, full precision, through unspecialized generic code",
						 "as addsub.full", note: "the cost of one operation inside a BusinessMath generic function") {
		let x = genericAddSub(g1.x, fullB, pairs)
		g1.x = x
		return x
	})
	let g2 = Carry(fullA)
	rows.append(chainRow("mul.full.generic", "multiply, full precision, through unspecialized generic code", "as mul.full") {
		let x = genericMul(g2.x, fullUp, fullDown, pairs)
		g2.x = x
		return x
	})
	let g3 = Carry(fullA)
	rows.append(chainRow("div.full.generic", "divide, full precision, through unspecialized generic code", "as div.full") {
		let x = genericDiv(g3.x, fullUp, fullDown, pairs)
		g3.x = x
		return x
	})
	rows.append(independentRow("compare.generic", "comparison through unspecialized generic code", "as compare") {
		compared[genericCompare(compared, bound) & 63]
	})
	rows.append(independentRow("fromInt.generic", "T(n) and an add per integer, through unspecialized generic code",
							   "as fromInt; one conversion and one add each") {
		genericFromInt(integers, T.self)
	})
	let expArgs: [T] = nums(["-4.5", "-1.25", "-0.375", "0.0625", "0.5", "1.75", "3.125", "6.5"])
	rows.append(Row(id: "exp.generic", category: "1 primitives", name: "T.exp through unspecialized generic code",
					inputs: "the exp row's 8 arguments", divisor: 1, note: "the cost of a function call inside a generic function",
					points: expArgs.map { v in { genericExp(v) } }))
	return rows
}

// MARK: 2. Elementary functions

func elementaryRows<T: BenchReal>(_: T.Type) -> [Row<T>] {
	let signed = ["-3.25", "-1.5", "-0.375", "0.0625", "0.5", "1.25", "2.75", "6.5"]
	func unary(_ id: String, _ list: [String], _ f: @escaping (T) -> T) -> Row<T> {
		let values: [T] = nums(list)
		return Row(id: id, category: "2 elementary", name: id, inputs: list.joined(separator: ", "), divisor: 1,
				   note: "", points: values.map { v in { f(v) } })
	}
	var rows: [Row<T>] = []
	rows.append(unary("exp", ["-4.5", "-1.25", "-0.375", "0.0625", "0.5", "1.75", "3.125", "6.5"]) { T.exp($0) })
	rows.append(unary("log", ["0.0078125", "0.3125", "0.875", "1.0625", "2.5", "17.75", "1000.5", "123456.25"]) { T.log($0) })
	rows.append(unary("expMinusOne", ["-0.375", "-0.0625", "0.0078125", "0.125", "0.25", "0.4375", "0.75", "2.5"]) { T.expMinusOne($0) })
	rows.append(unary("log(onePlus:)", ["-0.5", "-0.0625", "0.0078125", "0.125", "0.25", "0.4375", "1.5", "9.25"]) { T.log(onePlus: $0) })
	rows.append(unary("sin", signed) { T.sin($0) })
	rows.append(unary("cos", signed) { T.cos($0) })
	rows.append(unary("tan", signed) { T.tan($0) })
	rows.append(unary("atan", ["-8.5", "-1.25", "-0.375", "0.0625", "0.5", "1.75", "3.125", "40.5"]) { T.atan($0) })
	rows.append(unary("sinh", signed) { T.sinh($0) })
	rows.append(unary("cosh", signed) { T.cosh($0) })
	rows.append(unary("tanh", signed) { T.tanh($0) })
	rows.append(unary("sqrt (single calls)", ["0.0078125", "0.3125", "2", "2.25", "17.75", "1000.5", "123456.25", "3"]) { T.sqrt($0) })
	let powPairs: [(String, String)] = [("1.0625", "360"), ("2.5", "0.5"), ("1.03125", "12.5"), ("0.875", "-3.25"),
										("10.5", "2.75"), ("1.00390625", "120"), ("7.25", "0.125"), ("3.5", "-0.75")]
	let powPoints: [() -> T] = powPairs.map { pair in
		let x: T = num(pair.0)
		let y: T = num(pair.1)
		return { T.pow(x, y) }
	}
	rows.append(Row(id: "pow", category: "2 elementary", name: "pow(x, y)",
					inputs: powPairs.map { "(\($0.0), \($0.1))" }.joined(separator: ", "), divisor: 1, note: "", points: powPoints))
	return rows
}

// MARK: 3. Special functions

func specialRows<T: BenchReal>(_: T.Type) -> [Row<T>] {
	var rows: [Row<T>] = []
	let cat = "3 special"
	func unary(_ id: String, _ name: String, _ list: [String], _ f: @escaping (T) -> T) -> Row<T> {
		let values: [T] = nums(list)
		return Row(id: id, category: cat, name: name, inputs: list.joined(separator: ", "), divisor: 1,
				   note: "", points: values.map { v in { f(v) } })
	}
	let erfArgs = ["-2.25", "-0.875", "-0.125", "0.0625", "0.5", "1.25", "2.75", "4.5"]
	rows.append(unary("erf", "T.erf", erfArgs) { T.erf($0) })
	rows.append(unary("erfc", "T.erfc", erfArgs) { T.erfc($0) })
	rows.append(unary("normalCDF", "normalCDF(x:)", ["-6.5", "-3.25", "-1.5", "-0.25", "0.5", "1.75", "3", "5.25"]) { normalCDF(x: $0) })
	rows.append(unary("inverseNormalCDF", "inverseNormalCDF(p:)",
					  ["0.0009765625", "0.0078125", "0.0625", "0.3125", "0.5", "0.6875", "0.9375", "0.9990234375"]) { inverseNormalCDF(p: $0) })
	rows.append(unary("logGamma", "T.logGamma", ["0.75", "2.5", "7.25", "15.5", "33.75", "120.5"]) { T.logGamma($0) })
	rows.append(unary("gamma", "T.gamma", ["0.75", "2.5", "7.25", "15.5", "33.75"]) { T.gamma($0) })

	func pairs(_ id: String, _ name: String, _ list: [(String, String)], note: String = "",
			   _ f: @escaping (T, T) -> T) -> Row<T> {
		let points: [() -> T] = list.map { pair in
			let a: T = num(pair.0)
			let b: T = num(pair.1)
			return { f(a, b) }
		}
		return Row(id: id, category: cat, name: name, inputs: list.map { "(\($0.0), \($0.1))" }.joined(separator: ", "),
				   divisor: 1, note: note, points: points)
	}
	let seriesPoints: [(String, String)] = [("2.5", "1.25"), ("5", "3.5"), ("12.5", "8"), ("30", "22.5")]
	let fractionPoints: [(String, String)] = [("2.5", "6"), ("5", "9.5"), ("12.5", "20"), ("30", "42.5")]
	rows.append(pairs("gammaP.series", "regularizedLowerIncompleteGamma P(a, x), x < a + 1 (series)", seriesPoints) {
		regularizedLowerIncompleteGamma(a: $0, x: $1)
	})
	rows.append(pairs("gammaP.fraction", "regularizedLowerIncompleteGamma P(a, x), x >= a + 1 (continued fraction)", fractionPoints) {
		regularizedLowerIncompleteGamma(a: $0, x: $1)
	})
	rows.append(pairs("gammaQ", "regularizedUpperIncompleteGamma Q(a, x), both branches", seriesPoints + fractionPoints) {
		regularizedUpperIncompleteGamma(a: $0, x: $1)
	})
	let betaTriples: [(String, String, String)] = [("0.25", "2.5", "4"), ("0.5", "5", "5"), ("0.75", "10.5", "3"),
												   ("0.125", "1.5", "12"), ("0.875", "20", "6.5")]
	let betaPoints: [() -> T] = betaTriples.map { t in
		let x: T = num(t.0)
		let a: T = num(t.1)
		let b: T = num(t.2)
		return { (try? regularizedIncompleteBeta(x: x, a: a, b: b)) ?? T.nan }
	}
	rows.append(Row(id: "betaI", category: cat, name: "regularizedIncompleteBeta I_x(a, b)",
					inputs: betaTriples.map { "(x \($0.0), a \($0.1), b \($0.2))" }.joined(separator: ", "),
					divisor: 1, note: "", points: betaPoints))
	let inverseGammaPairs: [(String, String)] = [("0.0625", "2.5"), ("0.5", "2.5"), ("0.9375", "2.5"),
												 ("0.0625", "12.5"), ("0.5", "12.5"), ("0.9375", "12.5")]
	rows.append(pairs("inverseGammaP", "inverseRegularizedLowerIncompleteGamma(p:a:)", inverseGammaPairs) { p, a in
		(try? inverseRegularizedLowerIncompleteGamma(p: p, a: a)) ?? T.nan
	})
	let inverseBetaTriples: [(String, String, String)] = [("0.0625", "2.5", "4"), ("0.5", "2.5", "4"), ("0.9375", "2.5", "4"),
														  ("0.0625", "10.5", "3"), ("0.5", "10.5", "3"), ("0.9375", "10.5", "3")]
	let inverseBetaPoints: [() -> T] = inverseBetaTriples.map { t in
		let p: T = num(t.0)
		let a: T = num(t.1)
		let b: T = num(t.2)
		return { (try? inverseRegularizedIncompleteBeta(p: p, a: a, b: b)) ?? T.nan }
	}
	rows.append(Row(id: "inverseBetaI", category: cat, name: "inverseRegularizedIncompleteBeta(p:a:b:)",
					inputs: inverseBetaTriples.map { "(p \($0.0), a \($0.1), b \($0.2))" }.joined(separator: ", "),
					divisor: 1, note: "", points: inverseBetaPoints))
	return rows
}

// MARK: 4. Distributions

func distributionRows<T: BenchReal>(_: T.Type) -> [Row<T>] {
	var rows: [Row<T>] = []
	let cat = "4 distributions"
	let probabilities = ["0.0078125", "0.03125", "0.25", "0.5", "0.875", "0.984375"]
	func row(_ id: String, _ inputs: String, _ points: [() -> T], note: String = "") -> Row<T> {
		Row(id: id, category: cat, name: id, inputs: inputs, divisor: 1, note: note, points: points)
	}
	func over(_ list: [String], _ f: @escaping (T) -> T) -> [() -> T] {
		let values: [T] = nums(list)
		return values.map { v in { f(v) } }
	}
	// Normal(0, 1)
	let normal = DistributionNormal<T>(T.zero, T(1))
	let normalX = ["-2.5", "-1.25", "-0.0625", "0.75", "1.5", "3.25"]
	rows.append(row("Normal(0;1).pdf", normalX.joined(separator: ", "), over(normalX) { normal.pdf($0) }))
	rows.append(row("Normal(0;1).cdf", normalX.joined(separator: ", "), over(normalX) { normal.cdf($0) }))
	rows.append(row("Normal(0;1).quantile", probabilities.joined(separator: ", "), over(probabilities) { normal.quantile($0) }))
	// Student t, 5 and 30 degrees of freedom
	if let t5 = DistributionStudentT<T>(degreesOfFreedom: 5), let t30 = DistributionStudentT<T>(degreesOfFreedom: 30) {
		let tX = ["-2.75", "-1.25", "0.25", "1.5", "3.125"]
		let both: (@escaping (DistributionStudentT<T>, T) -> T) -> [() -> T] = { f in
			over(tX) { f(t5, $0) } + over(tX) { f(t30, $0) }
		}
		let inputs = "df 5 and df 30 at t = " + tX.joined(separator: ", ")
		rows.append(row("StudentT.pdf", inputs, both { $0.pdf($1) }))
		rows.append(row("StudentT.cdf", inputs, both { $0.cdf($1) }))
		rows.append(row("StudentT.quantile", "df 5 and df 30 at p = " + probabilities.joined(separator: ", "),
						over(probabilities) { t5.quantile($0) } + over(probabilities) { t30.quantile($0) }))
	}
	// Chi-squared, 4 and 15 degrees of freedom
	let chi4 = DistributionChiSquared<T>(degreesOfFreedom: 4)
	let chi15 = DistributionChiSquared<T>(degreesOfFreedom: 15)
	let chi4X = ["0.5", "2.25", "4.75", "9.5"]
	let chi15X = ["6.5", "12.25", "18.5", "27.75"]
	let chiInputs = "df 4 at " + chi4X.joined(separator: ", ") + "; df 15 at " + chi15X.joined(separator: ", ")
	rows.append(row("ChiSquared.pdf", chiInputs, over(chi4X) { chi4.pdf($0) } + over(chi15X) { chi15.pdf($0) }))
	rows.append(row("ChiSquared.cdf", chiInputs, over(chi4X) { chi4.cdf($0) } + over(chi15X) { chi15.cdf($0) }))
	rows.append(row("ChiSquared.quantile", "df 4 and df 15 at p = " + probabilities.joined(separator: ", "),
					over(probabilities) { chi4.quantile($0) } + over(probabilities) { chi15.quantile($0) }))
	// Gamma(shape 2.5, scale 1.5)
	if let gamma = DistributionGamma<T>(shape: num("2.5"), scale: num("1.5")) {
		let gx = ["0.75", "2.5", "4.25", "8.5", "14"]
		rows.append(row("Gamma(2.5;1.5).pdf", gx.joined(separator: ", "), over(gx) { gamma.pdf($0) }))
		rows.append(row("Gamma(2.5;1.5).cdf", gx.joined(separator: ", "), over(gx) { gamma.cdf($0) }))
		rows.append(row("Gamma(2.5;1.5).quantile", probabilities.joined(separator: ", "), over(probabilities) { gamma.quantile($0) }))
	}
	// Beta(2.5, 4)
	let beta = DistributionBeta<T>(alpha: num("2.5"), beta: num("4"))
	let bx = ["0.0625", "0.25", "0.4375", "0.625", "0.875"]
	rows.append(row("Beta(2.5;4).pdf", bx.joined(separator: ", "), over(bx) { beta.pdf($0) }))
	rows.append(row("Beta(2.5;4).cdf", bx.joined(separator: ", "), over(bx) { beta.cdf($0) }))
	rows.append(row("Beta(2.5;4).quantile", probabilities.joined(separator: ", "), over(probabilities) { beta.quantile($0) }))
	// Poisson(3.5) and Poisson(20.25)
	if let small = DistributionPoisson<T>(lambda: num("3.5")), let large = DistributionPoisson<T>(lambda: num("20.25")) {
		let smallK = [0, 2, 4, 7]
		let largeK = [12, 18, 22, 30]
		let inputs = "lambda 3.5 at k = 0, 2, 4, 7; lambda 20.25 at k = 12, 18, 22, 30"
		let pmf: [() -> T] = smallK.map { k in { small.pmf(k) } } + largeK.map { k in { large.pmf(k) } }
		let cdf: [() -> T] = smallK.map { k in { small.cdf(k) } } + largeK.map { k in { large.cdf(k) } }
		rows.append(row("Poisson.pmf", inputs, pmf))
		rows.append(row("Poisson.cdf", inputs, cdf))
		rows.append(row("Poisson.quantile", "lambda 3.5 and 20.25 at p = " + probabilities.joined(separator: ", "),
						over(probabilities) { T(small.quantile($0)) } + over(probabilities) { T(large.quantile($0)) },
						note: "returns Int; converted to T for the checksum"))
	}
	// Binomial PMF (the library has no binomial CDF)
	let binomialP: [T] = nums(["0.25", "0.4375"])
	var binomialPoints: [() -> T] = []
	for p in binomialP { for k in [10, 25, 35, 50] { binomialPoints.append({ binomialPMF(n: 60, k: k, p: p) }) } }
	rows.append(row("binomialPMF", "n 60, k = 10, 25, 35, 50, p = 0.25 and 0.4375", binomialPoints))
	// Non-central chi-squared, 10 df; non-central t, 20 df, by region.
	let chiPairs: [(String, String)] = [("8.5", "2.25"), ("15.75", "5.5"), ("30.5", "12.25"), ("45", "20.5")]
	let chiPoints: [() -> T] = chiPairs.map { pair in
		let x: T = num(pair.0)
		let lambda: T = num(pair.1)
		return { (try? nonCentralChiSquaredCDF(x: x, df: 10, lambda: lambda)) ?? T.nan }
	}
	rows.append(row("nonCentralChiSquaredCDF", "df 10, (x, lambda) = " + chiPairs.map { "(\($0.0), \($0.1))" }.joined(separator: ", "), chiPoints))
	let tRight: [(String, String)] = [("0.5", "0.25"), ("1.5", "1.25"), ("2.75", "2"), ("4.25", "3")]
	let tLeft: [(String, String)] = [("-0.5", "0.75"), ("-1.25", "0.5"), ("-2.5", "1.5"), ("-0.25", "2.25")]
	func tPoints(_ list: [(String, String)]) -> [() -> T] {
		list.map { pair in
			let t: T = num(pair.0)
			let delta: T = num(pair.1)
			return { (try? nonCentralTCDF(t: t, df: 20, delta: delta)) ?? T.nan }
		}
	}
	rows.append(row("nonCentralTCDF.right", "df 20, t >= 0, (t, delta) = " + tRight.map { "(\($0.0), \($0.1))" }.joined(separator: ", "), tPoints(tRight)))
	rows.append(row("nonCentralTCDF.left", "df 20, t < 0 < delta, (t, delta) = " + tLeft.map { "(\($0.0), \($0.1))" }.joined(separator: ", "), tPoints(tLeft),
					note: "Phi(delta)/Phi(-delta) > 1.5 at every point, so in tree B both types take the integral"))
	// Phi(delta) / Phi(-delta) <= 1.5 here: tree B answers by the alternating series in Double and by the integral in every other type.
	let tLeftSmall: [(String, String)] = [("-0.5", "0.125"), ("-1.5", "0.0625"), ("-0.25", "0.1875")]
	rows.append(row("nonCentralTCDF.leftSmallDelta", "df 20, t < 0 < delta, delta <= 0.1875, (t, delta) = "
					+ tLeftSmall.map { "(\($0.0), \($0.1))" }.joined(separator: ", "), tPoints(tLeftSmall),
					note: "tree B: Double may take the alternating series, decimal always the integral: NOT the same algorithm"))
	return rows
}

// MARK: 5. Finance

func financeRows<T: BenchReal>(_: T.Type) -> [Row<T>] {
	var rows: [Row<T>] = []
	let cat = "5 finance"
	func row(_ id: String, _ inputs: String, _ points: [() -> T], note: String = "") -> Row<T> {
		Row(id: id, category: cat, name: id, inputs: inputs, divisor: 1, note: note, points: points)
	}
	func flows(_ list: [Int]) -> [T] { list.map { T($0) } }
	// NPV, 20 cash flows
	let npvFlows: [T] = flows([-10_000] + (1...19).map { 600 + 25 * $0 })
	let rates: [T] = nums(["0.03125", "0.0625", "0.09375", "0.125"])
	rows.append(row("npv", "20 flows: -10000 then 625, 650, ..., 1075; rate = 0.03125, 0.0625, 0.09375, 0.125",
					rates.map { r in { npv(discountRate: r, cashFlows: npvFlows) } }))
	// IRR
	let irrSets: [[T]] = [
		flows([-10_000, 2_500, 2_500, 2_500, 2_500, 2_500]),
		flows([-50_000, 4_000, 6_000, 8_000, 10_000, 12_000, 14_000, 16_000]),
		flows([-1_000, 120, 130, 140, 150, 160, 170, 180, 190, 200, 210]),
		flows([-20_000] + (1...19).map { 1_500 + 50 * $0 })
	]
	rows.append(row("irr", "4 integer cash-flow sets of 6, 8, 11 and 20 flows",
					irrSets.map { set in { (try? irr(cashFlows: set)) ?? T.nan } }))
	// XNPV / XIRR: 10 dated flows
	let dayOffsets = [0, 90, 181, 273, 365, 456, 547, 638, 730, 912]
	let dates: [Date] = dayOffsets.map { BenchDates.offset(days: $0) }
	let xFlows: [T] = flows([-10_000, 750, 800, 900, 1_000, 1_100, 1_250, 1_400, 1_600, 3_000])
	let xRates: [T] = nums(["0.0625", "0.09375", "0.125", "0.15625"])
	rows.append(row("xnpv", "10 flows on days 0..912 from 2026-01-15 (UTC); rate = 0.0625, 0.09375, 0.125, 0.15625",
					xRates.map { r in { (try? xnpv(rate: r, dates: dates, cashFlows: xFlows)) ?? T.nan } }))
	let xirrSets: [[T]] = [
		xFlows,
		flows([-25_000, 1_000, 1_000, 1_000, 1_000, 6_000, 6_000, 6_000, 6_000, 6_000]),
		flows([-5_000, 400, 450, 500, 550, 600, 650, 700, 750, 2_500])
	]
	rows.append(row("xirr", "3 sets of 10 flows on the xnpv dates", xirrSets.map { set in { (try? xirr(dates: dates, cashFlows: set)) ?? T.nan } }))
	// Bond price (Excel PRICE) and yield to maturity
	let bondPairs: [(String, String)] = [("0.0625", "0.046875"), ("0.03125", "0.0625"), ("0.078125", "0.078125"), ("0.046875", "0.09375")]
	let bondInputs = "settle 2026-01-15, mature 2036-01-15, semiannual; (coupon, yield) = " + bondPairs.map { "(\($0.0), \($0.1))" }.joined(separator: ", ")
	let pricePoints: [() -> T] = bondPairs.map { pair in
		let rate: T = num(pair.0)
		let yield: T = num(pair.1)
		return { (try? bondPrice(settlement: BenchDates.settlement, maturity: BenchDates.maturity, rate: rate, yield: yield)) ?? T.nan }
	}
	rows.append(row("bondPrice", bondInputs, pricePoints))
	let ytmPoints: [() -> T] = bondPairs.map { pair in
		let coupon: T = num(pair.0)
		let yield: T = num(pair.1)
		let bond = Bond<T>(faceValue: T(1000), couponRate: coupon, maturityDate: BenchDates.maturity,
						   paymentFrequency: .semiAnnual, issueDate: BenchDates.settlement)
		let price: T = bond.price(yield: yield, asOf: BenchDates.settlement)
		return { (try? bond.yieldToMaturity(price: price, asOf: BenchDates.settlement)) ?? T.nan }
	}
	rows.append(row("Bond.yieldToMaturity", "face 1000; price formed in the type at each (coupon, yield), untimed; " + bondInputs, ytmPoints))
	// Annuity payment and periodic rate
	let paymentCases: [(Int, String, Int)] = [(250_000, "0.00390625", 360), (250_000, "0.0078125", 360),
											  (250_000, "0.005859375", 360), (30_000, "0.0068359375", 60)]
	rows.append(row("payment", "(pv, rate, n) = " + paymentCases.map { "(\($0.0), \($0.1), \($0.2))" }.joined(separator: ", "),
					paymentCases.map { c in
						let pv: T = T(c.0)
						let r: T = num(c.1)
						let n = c.2
						return { payment(presentValue: pv, rate: r, periods: n) }
					}))
	let rateCases: [(Int, Int, Int)] = [(360, -1_500, 250_000), (60, -600, 30_000), (120, -1_100, 100_000), (240, -2_000, 300_000)]
	rows.append(row("periodicRate", "(n, pmt, pv) = " + rateCases.map { "(\($0.0), \($0.1), \($0.2))" }.joined(separator: ", "),
					rateCases.map { c in
						let n: T = T(c.0)
						let pmt: T = T(c.1)
						let pv: T = T(c.2)
						return { (try? periodicRate(periods: n, payment: pmt, presentValue: pv)) ?? T.nan }
					}))
	// Loan amortization through the generic functions
	let loanRate: T = num("0.00390625")
	let principal: T = T(250_000)
	rows.append(row("interestPayment", "rate 0.00390625, 360 periods, pv 250000, period = 1, 120, 359",
					[1, 120, 359].map { k in { interestPayment(rate: loanRate, period: k, totalPeriods: 360, presentValue: principal) } }))
	rows.append(row("cumulativeInterest", "rate 0.00390625, 360 periods, pv 250000; periods 1-12, 13-24, 1-360",
					[(1, 12), (13, 24), (1, 360)].map { range in
						{ cumulativeInterest(rate: loanRate, startPeriod: range.0, endPeriod: range.1, totalPeriods: 360, presentValue: principal) }
					}))
	rows.append(row("amortizationSchedule360", "full 360-period schedule: interestPayment + principalPayment per period, summed",
					[{
						var total: T = T.zero
						for k in 1...360 {
							let interest: T = interestPayment(rate: loanRate, period: k, totalPeriods: 360, presentValue: principal)
							let paid: T = principalPayment(rate: loanRate, period: k, totalPeriods: 360, presentValue: principal)
							total += interest
							total += paid
						}
						return total
					}], note: "720 library calls per schedule"))
	return rows
}

// MARK: 6. Bulk

/// 10,000 values `((7919 i mod 10007) - 5000) / 64`: dyadic, so exact in both types.
func bulkValues<T: BenchReal>(_: T.Type) -> [T] {
	let scale: T = T(64)
	return (0..<10_000).map { i in
		let n: Int = (7_919 * i) % 10_007 - 5_000
		return T(n) / scale
	}
}

func bulkRows<T: BenchReal>(_: T.Type) -> [Row<T>] {
	let values: [T] = bulkValues(T.self)
	let cat = "6 bulk"
	let inputs = "10,000 values ((7919 i mod 10007) - 5000) / 64, i = 0..<10000"
	return [
		Row(id: "sum10k", category: cat, name: "sum (reduce(0, +))", inputs: inputs, divisor: 1, note: "plain Swift, no library function",
			points: [{ values.reduce(T.zero, +) }]),
		Row(id: "mean10k", category: cat, name: "mean(_:)", inputs: inputs, divisor: 1, note: "", points: [{ mean(values) }]),
		Row(id: "variance10k", category: cat, name: "variance(_:) (sample)", inputs: inputs, divisor: 1, note: "", points: [{ variance(values) }]),
		Row(id: "stdDev10k", category: cat, name: "stdDev(_:) (sample)", inputs: inputs, divisor: 1, note: "", points: [{ stdDev(values) }])
	]
}
