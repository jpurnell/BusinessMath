//
//  Probe.swift
//  DecimalBench
//
//  Added 2026-12-29 for the decimal cost measurement (evidence/2026-12-29_decimal_measure). Harness code
//  only: the library is not edited. Rows the 2026-12-27 harness lacked:
//
//  - the owner's points: payment at rate 0.005 over 360 periods, P(2.5, 1.667), pow with a fractional
//    exponent, pow with a whole exponent given as a real, and the Int overload of pow;
//  - sqrt chained through unspecialized generic code (sqrtadd.full.generic), so sqrt has a generic row;
//  - two-word arithmetic (DoubleWord) add, multiply and divide, as 64 dependent operations per call, both
//    specialized and through unspecialized generic code. `DoubleWord` is internal to BusinessMath, so its
//    algorithms are copied below, verbatim in substance, from
//    Sources/BusinessMath/Statistics/SpecialFunctions/doubleWordArithmetic.swift at e840487e (the lines are
//    cited on each function). Only the x86_64 path is copied: the `#if arch(arm64)` fused product is compiled
//    out on Starscream, where every timing here was taken. For `RealDecimal128` the same rows run the
//    radix-10 branches (`exactProduct` by `addingProduct`, `divideByThreeDigits`), which is the arithmetic the
//    library's `wholePowerInTwoWords` (payment's power) performs for the decimal type.
//

import BusinessMath
import Foundation
import Numerics

// MARK: - Copy of the two-word arithmetic (doubleWordArithmetic.swift at e840487e)

struct ProbeWord<T: Real> {
	var high: T
	var low: T
}

enum ProbeWordMath {
	/// doubleWordArithmetic.swift:38-45
	@inline(__always)
	static func exactSum<T: Real>(_ x: T, _ y: T) -> ProbeWord<T> {
		let sum: T = x + y
		let virtual: T = sum - x
		let anchor: T = sum - virtual
		let leftError: T = x - anchor
		let rightError: T = y - virtual
		return ProbeWord(high: sum, low: leftError + rightError)
	}

	/// doubleWordArithmetic.swift:222-226
	@inline(__always)
	static func fastSum<T: Real>(_ high: T, _ low: T) -> ProbeWord<T> {
		let sum: T = high + low
		let remainder: T = sum - high
		return ProbeWord(high: sum, low: low - remainder)
	}

	/// doubleWordArithmetic.swift:130-135, with the splitter of `DoubleWordArithmetic<Double>` (134217729,
	/// line 82); for radix 10 the split is never reached (line 157).
	@inline(__always)
	static func split<T: Real>(_ x: T, splitter: T) -> (high: T, low: T) {
		let scaled: T = splitter * x
		let gap: T = scaled - x
		let high: T = scaled - gap
		return (high, x - high)
	}

	/// doubleWordArithmetic.swift:156-169 without the arm64 branch (compiled out on x86_64), and 206-218.
	@inline(__always)
	static func exactProduct<T: Real>(_ x: T, _ y: T, splitter: T) -> ProbeWord<T> {
		guard T.radix == 2 else {
			let product: T = x * y
			let negated: T = -product
			return ProbeWord(high: product, low: negated.addingProduct(x, y))
		}
		let product: T = x * y
		let left = split(x, splitter: splitter)
		let right = split(y, splitter: splitter)
		let highs: T = left.high * right.high
		let first: T = highs - product
		let cross1: T = left.high * right.low
		let cross2: T = left.low * right.high
		let lows: T = left.low * right.low
		let second: T = first + cross1
		let third: T = second + cross2
		return ProbeWord(high: product, low: third + lows)
	}

	/// doubleWordArithmetic.swift:228-236
	@inline(__always)
	static func add<T: Real>(_ x: ProbeWord<T>, _ y: ProbeWord<T>) -> ProbeWord<T> {
		let heads = exactSum(x.high, y.high)
		let tails = exactSum(x.low, y.low)
		let middle: T = heads.low + tails.high
		let first = fastSum(heads.high, middle)
		let last: T = first.low + tails.low
		return fastSum(first.high, last)
	}

	/// doubleWordArithmetic.swift:250-253
	@inline(__always)
	static func subtract<T: Real>(_ x: ProbeWord<T>, _ y: ProbeWord<T>) -> ProbeWord<T> {
		add(x, ProbeWord(high: -y.high, low: -y.low))
	}

	/// doubleWordArithmetic.swift:255-263
	@inline(__always)
	static func multiply<T: Real>(_ x: ProbeWord<T>, _ y: ProbeWord<T>, splitter: T) -> ProbeWord<T> {
		let head = exactProduct(x.high, y.high, splitter: splitter)
		let crossLeft: T = x.high * y.low
		let crossRight: T = x.low * y.high
		let cross: T = crossLeft + crossRight
		let low: T = head.low + cross
		return fastSum(head.high, low)
	}

	/// doubleWordArithmetic.swift:265-271
	@inline(__always)
	static func multiply<T: Real>(_ x: ProbeWord<T>, _ y: T, splitter: T) -> ProbeWord<T> {
		let head = exactProduct(x.high, y, splitter: splitter)
		let cross: T = x.low * y
		let low: T = head.low + cross
		return fastSum(head.high, low)
	}

	/// doubleWordArithmetic.swift:276-280
	@inline(__always)
	static func hasBinary64Format<T: Real>(_: T.Type) -> Bool {
		T.radix == 2 && T.ulpOfOne.exponent == -52 && T.greatestFiniteMagnitude.exponent == 1023
			&& T.leastNormalMagnitude.exponent == -1022
	}

	/// doubleWordArithmetic.swift:294-298, 303-314, 350-359
	@inline(__always)
	static func divide<T: Real>(_ x: ProbeWord<T>, _ y: ProbeWord<T>, splitter: T) -> ProbeWord<T> {
		if hasBinary64Format(T.self) {
			let first: T = x.high / y.high
			let product = multiply(y, first, splitter: splitter)
			let headGap: T = x.high - product.high
			let tailGap: T = x.low - product.low
			let remainder: T = headGap + tailGap
			let second: T = remainder / y.high
			return fastSum(first, second)
		}
		let first: T = x.high / y.high
		let firstTimes = multiply(y, first, splitter: splitter)
		let remainder1 = subtract(x, firstTimes)
		let second: T = remainder1.high / y.high
		let secondTimes = multiply(y, second, splitter: splitter)
		let remainder2 = subtract(remainder1, secondTimes)
		let third: T = remainder2.high / y.high
		let head = fastSum(first, second)
		// add(DoubleWord, T), doubleWordArithmetic.swift:238-243
		let heads = exactSum(head.high, third)
		let middle: T = heads.low + head.low
		return fastSum(heads.high, middle)
	}
}

// Unspecialized: the operations as BusinessMath's generic code performs them for a type it does not know at
// compile time (the library's own two-word code is @inlinable, so whether it is specialized depends on the
// caller; for `RealDecimal128` inside the library's generic functions it is not).
@_semantics("optimize.sil.specialize.generic.never") @inline(never)
func genericWordAdd<T: Real>(_ start: ProbeWord<T>, _ b: ProbeWord<T>, _ pairs: Int) -> ProbeWord<T> {
	var x = start
	for _ in 0..<pairs {
		x = ProbeWordMath.add(x, b)
		x = ProbeWordMath.subtract(x, b)
	}
	return x
}

@_semantics("optimize.sil.specialize.generic.never") @inline(never)
func genericWordMul<T: Real>(_ start: ProbeWord<T>, _ up: ProbeWord<T>, _ down: ProbeWord<T>, _ pairs: Int, _ splitter: T) -> ProbeWord<T> {
	var x = start
	for _ in 0..<pairs {
		x = ProbeWordMath.multiply(x, up, splitter: splitter)
		x = ProbeWordMath.multiply(x, down, splitter: splitter)
	}
	return x
}

@_semantics("optimize.sil.specialize.generic.never") @inline(never)
func genericWordDiv<T: Real>(_ start: ProbeWord<T>, _ up: ProbeWord<T>, _ down: ProbeWord<T>, _ pairs: Int, _ splitter: T) -> ProbeWord<T> {
	var x = start
	for _ in 0..<pairs {
		x = ProbeWordMath.divide(x, up, splitter: splitter)
		x = ProbeWordMath.divide(x, down, splitter: splitter)
	}
	return x
}

@_semantics("optimize.sil.specialize.generic.never") @inline(never)
func genericFMA<T: Real>(_ start: T, _ b: T, _ up: T, _ minusUp: T, _ pairs: Int) -> T {
	var x = start
	for _ in 0..<pairs { x = x.addingProduct(b, up); x = x.addingProduct(b, minusUp) }
	return x
}

@_semantics("optimize.sil.specialize.generic.never") @inline(never)
func genericSqrtAdd<T: Real>(_ start: T, _ addend: T, _ count: Int) -> T {
	var x = start
	for _ in 0..<count { x = T.sqrt(x + addend) }
	return x
}

// MARK: - Rows

func probeRows<T: BenchReal>(_: T.Type) -> [Row<T>] {
	var rows: [Row<T>] = []
	let cat = "7 probe"
	let one: T = opaque(T(1))
	let three: T = opaque(T(3))
	let seven: T = opaque(T(7))
	let fullA: T = one / three
	let fullB: T = one / seven
	let pairs = chain / 2

	let fullUp: T = one + fullB
	let minusUp: T = -fullUp
	let g5 = Carry(fullA)
	rows.append(Row(id: "fma.full.generic", category: cat, name: "x.addingProduct(b, c) through unspecialized generic code",
					inputs: "as fma.full", divisor: chain, note: "64 dependent operations per call",
					points: [{
						let x = genericFMA(g5.x, fullB, fullUp, minusUp, pairs)
						g5.x = x
						return x
					}]))
	let g4 = Carry(fullA)
	rows.append(Row(id: "sqrtadd.full.generic", category: cat, name: "x = sqrt(x + 1/3) through unspecialized generic code",
					inputs: "as sqrtadd.full", divisor: chain, note: "64 dependent operations per call; sqrt alone is this less addsub.full.generic",
					points: [{
						let x = genericSqrtAdd(g4.x, fullA, chain)
						g4.x = x
						return x
					}]))

	// Two-word operands: a full-precision head and the rounding error of forming it.
	// The splitter of DoubleWordArithmetic<Double> (doubleWordArithmetic.swift:82); unused for radix 10.
	let splitter: T = opaque(T(134_217_729))
	func word(_ numerator: T, _ denominator: T) -> ProbeWord<T> {
		let head: T = numerator / denominator
		// numerator - head * denominator, with one rounding, over denominator: the second word of the quotient.
		let residual: T = numerator.addingProduct(-head, denominator)
		return ProbeWord(high: head, low: residual / denominator)
	}
	let wordA: ProbeWord<T> = word(one, three)
	let wordB: ProbeWord<T> = word(one, seven)
	let wordUp: ProbeWord<T> = ProbeWordMath.add(ProbeWord(high: one, low: T.zero), wordB)
	let wordDown: ProbeWord<T> = ProbeWordMath.divide(ProbeWord(high: one, low: T.zero), wordUp, splitter: splitter)

	func wordRow(_ id: String, _ name: String, _ body: @escaping () -> T) -> Row<T> {
		Row(id: id, category: cat, name: name, inputs: "two-word operands near 1/3, 1/7, 1 + 1/7 and its reciprocal",
			divisor: chain, note: "64 dependent two-word operations per call; copy of doubleWordArithmetic.swift (e840487e), x86_64 path",
			points: [body])
	}
	let w1 = Carry<ProbeWord<T>>(wordA)
	rows.append(wordRow("dw.addsub", "two-word add/subtract (add(DW, DW), subtract), specialized") {
		var x = w1.x
		for _ in 0..<pairs { x = ProbeWordMath.add(x, wordB); x = ProbeWordMath.subtract(x, wordB) }
		w1.x = x
		return x.high
	})
	let w2 = Carry<ProbeWord<T>>(wordA)
	rows.append(wordRow("dw.mul", "two-word multiply (multiply(DW, DW)), specialized") {
		var x = w2.x
		for _ in 0..<pairs {
			x = ProbeWordMath.multiply(x, wordUp, splitter: splitter)
			x = ProbeWordMath.multiply(x, wordDown, splitter: splitter)
		}
		w2.x = x
		return x.high
	})
	let w3 = Carry<ProbeWord<T>>(wordA)
	rows.append(wordRow("dw.div", "two-word divide (divide(DW, DW)), specialized") {
		var x = w3.x
		for _ in 0..<pairs {
			x = ProbeWordMath.divide(x, wordUp, splitter: splitter)
			x = ProbeWordMath.divide(x, wordDown, splitter: splitter)
		}
		w3.x = x
		return x.high
	})
	let w4 = Carry<ProbeWord<T>>(wordA)
	rows.append(wordRow("dw.addsub.generic", "two-word add/subtract through unspecialized generic code") {
		let x = genericWordAdd(w4.x, wordB, pairs)
		w4.x = x
		return x.high
	})
	let w5 = Carry<ProbeWord<T>>(wordA)
	rows.append(wordRow("dw.mul.generic", "two-word multiply through unspecialized generic code") {
		let x = genericWordMul(w5.x, wordUp, wordDown, pairs, splitter)
		w5.x = x
		return x.high
	})
	let w6 = Carry<ProbeWord<T>>(wordA)
	rows.append(wordRow("dw.div.generic", "two-word divide through unspecialized generic code") {
		let x = genericWordDiv(w6.x, wordUp, wordDown, pairs, splitter)
		w6.x = x
		return x.high
	})

	// The owner's points.
	let rate: T = T.fromString("0.005")
	let principal: T = T(250_000)
	rows.append(Row(id: "payment.r005n360", category: cat, name: "payment(presentValue: 250000, rate: 0.005, periods: 360)",
					inputs: "(250000, 0.005, 360); 0.005 is exact in decimal and rounded in Double", divisor: 1, note: "",
					points: [{ payment(presentValue: principal, rate: rate, periods: 360) }]))
	let shape: T = num("2.5")
	let argument: T = T.fromString("1.667")
	rows.append(Row(id: "gammaP.a2.5x1.667", category: cat, name: "regularizedLowerIncompleteGamma(a: 2.5, x: 1.667)",
					inputs: "(2.5, 1.667); 1.667 is exact in decimal and rounded in Double", divisor: 1, note: "series branch (x < a + 1)",
					points: [{ regularizedLowerIncompleteGamma(a: shape, x: argument) }]))
	let realPairs: [(String, String)] = [("1.03125", "12.5"), ("0.875", "-3.25"), ("10.5", "2.75"), ("7.25", "0.125"), ("3.5", "-0.75")]
	rows.append(Row(id: "pow.real", category: cat, name: "T.pow(x, y), y not a whole number (and not 1/2)",
					inputs: realPairs.map { "(\($0.0), \($0.1))" }.joined(separator: ", "), divisor: 1, note: "",
					points: realPairs.map { pair in
						let x: T = num(pair.0)
						let y: T = num(pair.1)
						return { T.pow(x, y) }
					}))
	let wholePairs: [(String, String)] = [("1.0625", "360"), ("1.00390625", "120"), ("1.03125", "60"), ("0.875", "-12")]
	rows.append(Row(id: "pow.wholeReal", category: cat, name: "T.pow(x, y), y a whole number given as T",
					inputs: wholePairs.map { "(\($0.0), \($0.1))" }.joined(separator: ", "), divisor: 1, note: "",
					points: wholePairs.map { pair in
						let x: T = num(pair.0)
						let y: T = num(pair.1)
						return { T.pow(x, y) }
					}))
	let intPairs: [(String, Int)] = [("1.0625", 360), ("1.00390625", 120), ("1.03125", 60), ("0.875", -12)]
	rows.append(Row(id: "powInt", category: cat, name: "T.pow(x, n: Int)",
					inputs: intPairs.map { "(\($0.0), \($0.1))" }.joined(separator: ", "), divisor: 1, note: "",
					points: intPairs.map { pair in
						let x: T = num(pair.0)
						let n: Int = pair.1
						return { T.pow(x, n) }
					}))
	return rows
}
