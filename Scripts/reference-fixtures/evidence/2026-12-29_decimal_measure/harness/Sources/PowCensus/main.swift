//
//  main.swift
//  PowCensus
//
//  Added 2026-12-31 after the re-review (a trap in exactThirtyFiveDigits/exactWholeRounding): a census of traps in the
//  public pow, both overloads, and in the decimal time-value functions that take wholePower. Public API only.
//
//    PowCensus run <seed> <end> <start> <out>     draw inputs 0..<end (SwiftDeterminism, label "census"), evaluate those
//                                                 from index <start>, appending `index` + results to <out>, each line
//                                                 written as soon as it is computed, so a trap leaves the last index
//                                                 in the file
//    PowCensus input <seed> <count> <index>       print input <index> (to name a trapping input)
//
//  Classes (by index mod 12): coefficients 2^a·5^b·10^c, powers of two and five past the reciprocal limit, random
//  coefficients over the whole exponent range, subnormal and overflow-range bases, negative bases, and exponents
//  that are Int.min, Int.max, ±2^40±1, random 64-bit, whole past Int, fractional a/b with large a and b, tiny and
//  huge. A trap ends the process; the driver (census.sh) records it and resumes at the next index.
//

import BusinessMath
import BusinessMathDecimal
import DecimalCore
import Foundation
import SwiftDeterminism

struct Draws {
	var generator: Xoshiro256StarStar
	init(seed: UInt64) { generator = DeterministicContext.fixed(seed: seed).makeGenerator(for: "census") }
	mutating func below(_ bound: UInt64) -> UInt64 { bound == 0 ? 0 : generator.uniform(below: bound) }
	mutating func integer(_ low: Int, _ high: Int) -> Int { low + Int(below(UInt64(high - low + 1))) }
	mutating func coefficient(digits: Int) -> UInt128 {
		var value: UInt128 = UInt128(1 + below(9))
		for _ in 1..<max(digits, 1) { value = value * 10 + UInt128(below(10)) }
		return value
	}
	mutating func word() -> UInt64 { below(UInt64.max) }
}

func make(_ negative: Bool, _ c: UInt128, _ e: Int) -> Decimal128 {
	Decimal128(sign: negative ? .minus : .plus, exponentBitPattern: UInt(e + 6176), significandBitPattern: c)
}

func text(_ x: Decimal128) -> String {
	if x.isNaN { return "nan" }
	if x.isInfinite { return x.sign == .minus ? "-inf" : "inf" }
	return "\(x.sign == .minus ? "-" : "+"):\(x.significandBitPattern):\(Int(x.exponentBitPattern) - 6176)"
}

let tenTo34: UInt128 = 10_000_000_000_000_000_000_000_000_000_000_000

/// A coefficient 2^a·5^b·10^c below 10^34.
func smooth(_ d: inout Draws) -> UInt128 {
	var c: UInt128 = 1
	let a: Int = d.integer(0, 112)
	let b: Int = d.integer(0, 48)
	let z: Int = d.integer(0, 33)
	for _ in 0..<a { let next = c.multipliedReportingOverflow(by: 2); if next.overflow || next.partialValue >= tenTo34 { break }; c = next.partialValue }
	for _ in 0..<b { let next = c.multipliedReportingOverflow(by: 5); if next.overflow || next.partialValue >= tenTo34 { break }; c = next.partialValue }
	for _ in 0..<z { let next = c.multipliedReportingOverflow(by: 10); if next.overflow || next.partialValue >= tenTo34 { break }; c = next.partialValue }
	return c
}

/// A whole number as its encoding (no conversion from Int that could itself trap at Int.min).
func whole(_ n: Int) -> Decimal128 { make(n < 0, UInt128(n.magnitude), 0) }

/// An exponent: an Int, a whole Decimal128 past Int, a fraction, or tiny/huge.
func exponent(_ d: inout Draws) -> Decimal128 {
	switch d.below(10) {
	case 0: return whole([Int.min, Int.max, Int.min + 1, Int.max - 1, -2, -3, 2, 3][Int(d.below(8))])
	case 1: return whole(Int(bitPattern: UInt(d.word())))
	case 2: return whole(d.integer(-(1 << 41), 1 << 41))
	case 3: return whole(d.integer(-300, 300))
	case 4: return make(d.below(2) == 1, d.coefficient(digits: d.integer(20, 34)), d.integer(0, 3))
	case 5:
		// a/b with b = 2^i 5^j up to 10^20 and a up to 34 digits
		let places: Int = d.integer(1, 40)
		return make(d.below(2) == 1, d.coefficient(digits: d.integer(1, 34)), -places)
	case 6: return make(d.below(2) == 1, d.coefficient(digits: d.integer(1, 34)), d.integer(-6176, -40))
	case 7: return make(d.below(2) == 1, d.coefficient(digits: d.integer(1, 34)), d.integer(20, 6111))
	case 8: return make(d.below(2) == 1, smooth(&d), -d.integer(0, 40))
	default: return whole(d.integer(-120, 120))
	}
}

func draw(_ index: Int, _ d: inout Draws) -> (Decimal128, Decimal128) {
	let negative: Bool = d.below(4) == 0
	let x: Decimal128
	switch index % 12 {
	case 0, 1, 2:
		x = make(negative, smooth(&d), d.integer(-6176, 6111))
	case 3:
		// 2^k and 5^k alone, every k, any exponent (the class that trapped)
		var c: UInt128 = 1
		let five: Bool = d.below(2) == 1
		for _ in 0..<d.integer(0, five ? 48 : 112) { c *= five ? 5 : 2 }
		x = make(negative, c, d.integer(-6176, 6111))
	case 4:
		x = make(negative, smooth(&d), d.integer(-60, 60))
	case 5, 6:
		x = make(negative, d.coefficient(digits: d.integer(1, 34)), d.integer(-6176, 6111))
	case 7:
		x = make(negative, d.coefficient(digits: d.integer(1, 34)), d.integer(-6176, -6100))
	case 8:
		x = make(negative, d.coefficient(digits: d.integer(1, 34)), d.integer(6050, 6111))
	case 9:
		let k: Int = d.integer(1, 33)
		let m: Decimal128 = make(false, d.coefficient(digits: d.integer(1, 34 - k)), -k - 1)
		x = negative ? -(1 + m) : (d.below(2) == 1 ? 1 + m : 1 - m)
	case 10:
		x = make(negative, d.coefficient(digits: d.integer(1, 34)), d.integer(-40, 40))
	default:
		x = make(negative, UInt128(d.integer(1, 999)), d.integer(-6176, 6111))
	}
	return (x, exponent(&d))
}

func evaluate(_ x: Decimal128, _ y: Decimal128) -> String {
	let r: RealDecimal128 = RealDecimal128.pow(RealDecimal128(raw: x), RealDecimal128(raw: y))
	var whole: String = "-"
	var money: String = "-"
	if y.isFinite, y == y.rounded(.towardZero), let n = Int(exactly: y) {
		whole = text(RealDecimal128.pow(RealDecimal128(raw: x), n).raw)
		// The decimal time-value paths that take wholePower, with 1 + r = x: future value (n), present value (n) and
		// the annuity present value (wholePower(1 + r, -n)), for a moderate positive n.
		if n > 0, n <= 1_000_000, x.isFinite, !x.isZero {
			let rate: RealDecimal128 = RealDecimal128(raw: x) - 1
			let f: RealDecimal128 = futureValue(presentValue: RealDecimal128(1), rate: rate, periods: n)
			let p: RealDecimal128 = presentValueAnnuity(payment: RealDecimal128(1), rate: rate, periods: n)
			money = "\(text(f.raw))|\(text(p.raw))"
		}
	}
	return "\(text(r.raw))\t\(whole)\t\(money)"
}

let args = CommandLine.arguments
if #available(anyAppleOS 26.0, *) {
	if args.count == 6, args[1] == "run", let seed = UInt64(args[2]), let count = Int(args[3]), let start = Int(args[4]) {
		guard let handle = FileHandle(forWritingAtPath: args[5]) ?? {
			FileManager.default.createFile(atPath: args[5], contents: nil)
			return FileHandle(forWritingAtPath: args[5])
		}() else { exit(1) }
		handle.seekToEndOfFile()
		var d = Draws(seed: seed)
		for index in 0..<count {
			let (x, y) = draw(index, &d)
			guard index >= start else { continue }
			let line: String = "\(index)\t\(text(x))\t\(text(y))\t\(evaluate(x, y))\n"
			handle.write(Data(line.utf8))
		}
		exit(0)
	} else if args.count == 5, args[1] == "input", let seed = UInt64(args[2]), let count = Int(args[3]), let target = Int(args[4]) {
		var d = Draws(seed: seed)
		for index in 0..<count {
			let (x, y) = draw(index, &d)
			if index == target {
				print("\(text(x)) \(text(y))")
				exit(0)
			}
		}
		exit(1)
	}
}
print("usage: PowCensus run <seed> <end> <start> <out> | input <seed> <end> <index>")
exit(2)
