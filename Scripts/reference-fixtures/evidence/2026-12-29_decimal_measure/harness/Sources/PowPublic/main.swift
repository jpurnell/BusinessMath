//
//  main.swift
//  PowPublic
//
//  Added 2026-12-31 for Stage B, the correctly rounded pow (POW_CORRECTLY_ROUNDED.md). Public API only, so one source
//  builds against the tree before the change (old pow) and after it.
//
//    PowPublic draw <class> <seed> <count> <out>   arguments drawn by SwiftDeterminism (label "pow:<class>")
//    PowPublic file <in> <out>                     arguments read from a file, one `x y [class]` per line (each
//                                                  `sign:coefficient:exponent` or a numeral)
//
//  Each output line: class, x, y, pow(x, y), and pow(x, n) for a whole y in Int range (else "-"). Every number is
//  written as `sign:coefficient:exponent` (the encoding itself, so two encodings of one value differ), or inf, -inf, nan.
//

import BusinessMathDecimal
import DecimalCore
import Foundation
import SwiftDeterminism

struct Draws {
	var generator: Xoshiro256StarStar
	init(seed: UInt64, label: String) { generator = DeterministicContext.fixed(seed: seed).makeGenerator(for: label) }
	mutating func below(_ bound: UInt64) -> UInt64 { bound == 0 ? 0 : generator.uniform(below: bound) }
	mutating func integer(_ low: Int, _ high: Int) -> Int { low + Int(below(UInt64(high - low + 1))) }
	/// A coefficient of exactly `digits` digits.
	mutating func coefficient(digits: Int) -> UInt128 {
		var value: UInt128 = UInt128(1 + below(9))
		for _ in 1..<max(digits, 1) { value = value * 10 + UInt128(below(10)) }
		return value
	}
	/// A uniform double in [0, 1) from 53 random bits (used only to pick a target exponent, never a result).
	mutating func unit() -> Double { Double(below(1 << 53)) / Double(1 << 53) }
}

func make(_ negative: Bool, _ coefficient: UInt128, _ exponent: Int) -> Decimal128 {
	Decimal128(sign: negative ? .minus : .plus, exponentBitPattern: UInt(exponent + 6176), significandBitPattern: coefficient)
}

func text(_ x: Decimal128) -> String {
	if x.isNaN { return "nan" }
	if x.isInfinite { return x.sign == .minus ? "-inf" : "inf" }
	return "\(x.sign == .minus ? "-" : "+"):\(x.significandBitPattern):\(Int(x.exponentBitPattern) - 6176)"
}

/// A numeral `c × 10^e` for a Double, to `digits` significant digits (input construction only).
func numeral(_ value: Double, digits: Int) -> Decimal128? {
	guard value.isFinite, value != 0 else { return nil }
	let text: String = String(format: "%.\(digits - 1)e", value)
	return RealDecimal128(text)?.raw
}

/// One drawn pair, or nil.
func draw(_ cls: String, _ d: inout Draws) -> (Decimal128, Decimal128)? {
	let one: Decimal128 = 1
	switch cls {
	case "tvmWhole":
		// 1 + r, r of 1 to 8 digits between 1e-9 and 0.5; n from 1 to 1200, a quarter negative.
		let r: Decimal128 = make(false, d.coefficient(digits: d.integer(1, 8)), d.integer(-16, -8))
		guard r < Decimal128(5) / 10 else { return nil }
		let n: Int = d.integer(1, 1200) * (d.below(4) == 0 ? -1 : 1)
		return (one + r, Decimal128(n))
	case "tvmReal":
		let r: Decimal128 = make(false, d.coefficient(digits: d.integer(1, 8)), d.integer(-16, -8))
		guard r < Decimal128(5) / 10 else { return nil }
		let y: Decimal128 = make(d.below(4) == 0, UInt128(d.integer(1_000, 600_000_000)), -6)
		return (one + r, y)
	case "general":
		// x from 1e-6 to 1e6 with 1 to 34 digits; |y| from 1e-3 to 60 with 1 to 34 digits.
		let xd: Int = d.integer(1, 34)
		let x: Decimal128 = make(false, d.coefficient(digits: xd), d.integer(-6, 5) - xd + 1)
		let yd: Int = d.integer(1, 34)
		let y: Decimal128 = make(d.below(2) == 1, d.coefficient(digits: yd), d.integer(-3, 1) - yd + 1)
		return (x, y)
	case "nearOne":
		// x = 1 ± m·10^-k, |y| near 10^k so that y·ln x is moderate.
		let k: Int = d.integer(6, 33)
		let m: Decimal128 = make(false, d.coefficient(digits: d.integer(1, 6)), -k - 5)
		let x: Decimal128 = d.below(2) == 1 ? one + m : one - m
		let yd: Int = d.integer(1, 34)
		let y: Decimal128 = make(d.below(2) == 1, d.coefficient(digits: yd), k + d.integer(-2, 5) - yd + 1)
		return (x, y)
	case "extreme":
		// Any x; y chosen so that y·ln x is near a target in [-14,700, 14,400], with a third of the targets at the
		// overflow edge (ln of 10^6145, 14,149.7) and a third at the edge of the subnormals (14,140 to 14,230 below 0).
		let xd: Int = d.integer(1, 34)
		let coefficient: UInt128 = d.coefficient(digits: xd)
		let exponent: Int = d.integer(-6176, 6111)
		let x: Decimal128 = make(false, coefficient, exponent)
		let lnx: Double = (Double(exponent) + log10(Double(coefficient))) * 2.302585092994046
		guard abs(lnx) > 1e-6 else { return nil }
		let pick: UInt64 = d.below(3)
		let target: Double
		if pick == 0 {
			target = -14_700 + 29_100 * d.unit()
		} else if pick == 1 {
			target = 14_140 + 20 * d.unit()
		} else {
			target = -14_230 + 90 * d.unit()
		}
		guard let y = numeral(target / lnx, digits: d.integer(6, 20)) else { return nil }
		return (x, y)
	case "wholeAll":
		let xd: Int = d.integer(1, 34)
		let x: Decimal128 = make(d.below(4) == 0, d.coefficient(digits: xd), d.integer(-20, 20) - xd + 1)
		return (x, Decimal128(d.integer(-400, 400)))
	case "hugeWhole":
		// Whole exponents past Int (20 to 34 digits, odd and even), with negative bases near one.
		let k: Int = d.integer(19, 33)
		let m: Decimal128 = make(false, d.coefficient(digits: d.integer(1, 4)), -k - 2)
		let x: Decimal128 = d.below(2) == 1 ? one + m : one - m
		let yd: Int = d.integer(20, 34)
		let y: Decimal128 = make(d.below(2) == 1, d.coefficient(digits: yd), 0)
		return (d.below(2) == 1 ? -x : x, y)
	case "fraction":
		// y with a short fractional part (k + 0.5, 0.25, 0.2, 0.125, 0.1, …): the exponents with exact results.
		let fractions: [Decimal128] = [make(false, 5, -1), make(false, 25, -2), make(false, 2, -1), make(false, 125, -3),
									   make(false, 1, -1), make(false, 75, -2), make(false, 4, -1), make(false, 5, -2)]
		let fraction: Decimal128 = fractions[Int(d.below(UInt64(fractions.count)))]
		let y: Decimal128 = Decimal128(d.integer(-6, 6)) + fraction
		let xd: Int = d.integer(1, 34)
		let x: Decimal128 = make(false, d.coefficient(digits: xd), d.integer(-8, 8) - xd + 1)
		return (x, y)
	case "adversarialG":
		// Added after review (2026-12-31): x of 34 digits anywhere in E from -6000 to 6000, and y of 20 to 34 digits
		// with y·ln x spread over [-12, 12] (a fifth of them within 0.01 of zero), where e^(y ln x) is decided with its
		// tightest declarations.
		let coefficient: UInt128 = d.coefficient(digits: 34)
		let exponent: Int = d.integer(-6000, 6000) - 33
		let x: Decimal128 = make(false, coefficient, exponent)
		let lnx: Double = (Double(exponent) + log10(Double(coefficient))) * 2.302585092994046
		guard abs(lnx) > 1e-6 else { return nil }
		let target: Double = d.below(5) == 0 ? (d.unit() - 0.5) * 0.02 : (d.unit() - 0.5) * 24
		guard target != 0, let head = numeral(target / lnx, digits: 17) else { return nil }
		let extra: Int = d.integer(3, 17)
		var c: UInt128 = head.significandBitPattern
		for _ in 0..<extra { c = c * 10 + UInt128(d.below(10)) }
		guard c < 10_000_000_000_000_000_000_000_000_000_000_000 else { return nil }
		let y: Decimal128 = make(head.sign == .minus, c, Int(head.exponentBitPattern) - 6176 - extra)
		return (x, y)
	case "adversarialW":
		// x within 10^-3 of one with 34 digits, n up to 2^20, a quarter negative: long powering chains.
		let k: Int = d.integer(3, 12)
		let m: Decimal128 = make(false, d.coefficient(digits: 34 - k), -33)
		let x: Decimal128 = d.below(2) == 1 ? one + m : one - m
		let n: Int = d.integer(1, 1 << 20) * (d.below(4) == 0 ? -1 : 1)
		return (x, Decimal128(n))
	default:
		return nil
	}
}

/// `sign:coefficient:exponent` (the encoding, exactly), or a numeral.
func parse(_ word: Substring) -> Decimal128? {
	if word == "inf" { return Decimal128.infinity }
	if word == "-inf" { return -Decimal128.infinity }
	if word == "nan" { return Decimal128.nan }
	let fields = word.split(separator: ":")
	if fields.count == 3, let c = UInt128(String(fields[1])), let e = Int(String(fields[2])) {
		return make(fields[0] == "-", c, e)
	}
	return RealDecimal128(String(word))?.raw
}

func line(_ cls: String, _ x: Decimal128, _ y: Decimal128) -> String {
	let real: RealDecimal128 = RealDecimal128.pow(RealDecimal128(raw: x), RealDecimal128(raw: y))
	var whole: String = "-"
	if y.isFinite, y == y.rounded(.towardZero), let n = Int(exactly: y) {
		whole = text(RealDecimal128.pow(RealDecimal128(raw: x), n).raw)
	}
	return "\(cls)\t\(text(x))\t\(text(y))\t\(text(real.raw))\t\(whole)"
}

let args = CommandLine.arguments
var out: [String] = []
if args.count == 6, args[1] == "draw", let seed = UInt64(args[3]), let count = Int(args[4]) {
	var d = Draws(seed: seed, label: "pow:\(args[2])")
	var attempts: Int = 0
	while out.count < count, attempts < count * 20 {
		attempts += 1
		guard let (x, y) = draw(args[2], &d) else { continue }
		out.append(line(args[2], x, y))
	}
	guard FileManager.default.createFile(atPath: args[5], contents: Data((out.joined(separator: "\n") + "\n").utf8)) else { exit(1) }
} else if args.count == 4, args[1] == "file" {
	guard let content = try? String(contentsOfFile: args[2], encoding: .utf8) else { exit(1) }
	for row in content.split(separator: "\n") {
		let words = row.split(separator: " ")
		guard words.count >= 2, let x = parse(words[0]), let y = parse(words[1]) else { continue }
		out.append(line(words.count > 2 ? String(words[2]) : "file", x, y))
	}
	guard FileManager.default.createFile(atPath: args[3], contents: Data((out.joined(separator: "\n") + "\n").utf8)) else { exit(1) }
} else if args.count == 4, args[1] == "specials" {
	// Added 2026-12-31: the special cases against the C library's pow on Double stand-ins (Glibc here). Each line of
	// <in>: x y (as for `file`). Output: x, y, libm's kind (or "-" where y is not a Double exactly), pow(x, y)'s kind,
	// pow(x, n)'s kind (or "-"). For comparison only: nothing in the library calls the C library.
	guard let content = try? String(contentsOfFile: args[2], encoding: .utf8) else { exit(1) }
	func kind(_ v: Double) -> String {
		if v.isNaN { return "nan" }
		if v.isInfinite { return v < 0 ? "inf-" : "inf+" }
		if v == 0 { return v.sign == .minus ? "zero-" : "zero+" }
		return v == 1 ? "one" : "finite"
	}
	func kind(_ v: Decimal128) -> String {
		if v.isNaN { return "nan" }
		if v.isInfinite { return v.sign == .minus ? "inf-" : "inf+" }
		if v.isZero { return v.sign == .minus ? "zero-" : "zero+" }
		return v == 1 ? "one" : "finite"
	}
	func double(_ v: Decimal128) -> Double? {
		if v.isNaN { return Double.nan }
		if v.isInfinite { return v.sign == .minus ? -Double.infinity : Double.infinity }
		if v.isZero { return v.sign == .minus ? -0.0 : 0.0 }
		let d: Double = Double(RealDecimal128(raw: v).description) ?? Double.nan
		// Only a value the Double holds exactly is a fair stand-in (a 34-digit odd y is not).
		return d.isFinite && Decimal128(shortest: d) == v ? d : nil
	}
	for row in content.split(separator: "\n") {
		let words = row.split(separator: " ")
		guard words.count >= 2, let x = parse(words[0]), let y = parse(words[1]) else { continue }
		var libm: String = "-"
		if let dx = double(x), let dy = double(y) { libm = kind(Foundation.pow(dx, dy)) }
		let r: Decimal128 = RealDecimal128.pow(RealDecimal128(raw: x), RealDecimal128(raw: y)).raw
		var whole: String = "-"
		if y.isFinite, y == y.rounded(.towardZero), let n = Int(exactly: y) {
			whole = kind(RealDecimal128.pow(RealDecimal128(raw: x), n).raw)
		}
		out.append("\(words[0])\t\(words[1])\t\(libm)\t\(kind(r))\t\(whole)")
	}
	guard FileManager.default.createFile(atPath: args[3], contents: Data((out.joined(separator: "\n") + "\n").utf8)) else { exit(1) }
} else {
	print("usage: PowPublic draw <class> <seed> <count> <out> | file <in> <out> | specials <in> <out>")
	exit(2)
}
print("\(out.count) lines")
exit(0)
