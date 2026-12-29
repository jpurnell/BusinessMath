//
//  main.swift
//  DecimalDiff
//
//  Added 2026-12-29 for the special-function speed work (evidence/2026-12-29_decimal_measure). Harness code only.
//
//  The bit-identity check: the same arguments through RealDecimal128's public functions, built once against the
//  library before a change and once after, and the two output files compared byte for byte (`cmp`). Public API only,
//  so one source builds against either tree. Each output line is `argument-bits result-bits` in hex (128-bit
//  patterns), so equality of the files is equality of every result's encoding, not of its value.
//
//    DecimalDiff draw <function> <class> <seed> <count> <out>   arguments drawn by SwiftDeterminism (label
//                                                               "diff:<function>:<class>") from the class's rule
//    DecimalDiff file <function> <in> <out>                     arguments read from a file of numerals, one per line
//                                                               (pow: two per line), each also at +-1, +-2 units in
//                                                               the last place
//
//  Classes (each argument's sign is drawn too):
//    moderate  34-digit coefficient, value in [1e-3, 1e4)
//    all       1 to 34 digits, exponent uniform over the type's whole range (subnormals, huge values included)
//    short     1 to 6 digits, exponent -8 to 6 (powers of ten and short numerals among them)
//    tiny      34 digits, value in [1e-40, 1e-3)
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
}

func make(_ negative: Bool, _ coefficient: UInt128, _ exponent: Int) -> Decimal128 {
	Decimal128(sign: negative ? .minus : .plus, exponentBitPattern: UInt(exponent + 6176), significandBitPattern: coefficient)
}

func draw(_ cls: String, _ d: inout Draws) -> Decimal128? {
	let negative = d.below(2) == 1
	switch cls {
	case "moderate":
		// value = c * 10^e with c of 34 digits: [1e-3, 1e4) is e from -36 to -30.
		return make(negative, d.coefficient(digits: 34), d.integer(-36, -30))
	case "all":
		let digits = d.integer(1, 34)
		return make(negative, d.coefficient(digits: digits), d.integer(-6176, 6111))
	case "short":
		let digits = d.integer(1, 6)
		return make(negative, d.coefficient(digits: digits), d.integer(-8, 6))
	case "tiny":
		return make(negative, d.coefficient(digits: 34), d.integer(-73, -37))
	default:
		return nil
	}
}

func hex(_ x: Decimal128) -> String { String(x.bitPattern, radix: 16) }

func evaluate(_ function: String, _ x: RealDecimal128, _ y: RealDecimal128) -> RealDecimal128? {
	switch function {
	case "sin": return RealDecimal128.sin(x)
	case "cos": return RealDecimal128.cos(x)
	case "tan": return RealDecimal128.tan(x)
	case "atan": return RealDecimal128.atan(x)
	case "exp": return RealDecimal128.exp(x)
	case "log": return RealDecimal128.log(x)
	case "gamma": return RealDecimal128.gamma(x)
	case "logGamma": return RealDecimal128.logGamma(x)
	case "erf": return RealDecimal128.erf(x)
	case "pow": return RealDecimal128.pow(x, y)
	default: return nil
	}
}

/// FNV-1a over the output text, for a short digest beside the file.
struct Digest {
	var value: UInt64 = 0xcbf2_9ce4_8422_2325
	mutating func add(_ text: String) {
		for byte in text.utf8 {
			value ^= UInt64(byte)
			value = value &* 0x0000_0100_0000_01B3
		}
	}
}

func write(_ lines: [String], to path: String) -> Bool {
	FileManager.default.createFile(atPath: path, contents: Data((lines.joined(separator: "\n") + "\n").utf8))
}

let args = Array(CommandLine.arguments.dropFirst())
var exitCode: Int32 = 2
if #available(anyAppleOS 26.0, *) {
	if args.count == 6, args[0] == "draw", let seed = UInt64(args[3]), let count = Int(args[4]) {
		let function = args[1], cls = args[2]
		var d = Draws(seed: seed, label: "diff:\(function):\(cls)")
		var lines: [String] = []
		lines.reserveCapacity(count)
		var digest = Digest()
		var ok = true
		for _ in 0..<count {
			guard let a = draw(cls, &d) else { ok = false; break }
			var b: Decimal128 = 1
			if function == "pow" {
				// y: 1 to 6 digits, exponent -4 to 2, either sign.
				let negative = d.below(2) == 1
				b = make(negative, d.coefficient(digits: d.integer(1, 6)), d.integer(-4, 2))
			}
			guard let r = evaluate(function, RealDecimal128(raw: function == "pow" ? a.magnitude : a), RealDecimal128(raw: b)) else { ok = false; break }
			let line = function == "pow" ? "\(hex(a.magnitude)) \(hex(b)) \(hex(r.raw))" : "\(hex(a)) \(hex(r.raw))"
			digest.add(line)
			lines.append(line)
		}
		if ok, write(lines, to: args[5]) {
			print("\(function) \(cls) seed \(seed) count \(count) digest \(String(digest.value, radix: 16))")
			exitCode = 0
		}
	} else if args.count == 4, args[0] == "file" {
		let function = args[1]
		guard let text = try? String(contentsOfFile: args[2], encoding: .utf8) else { print("cannot read \(args[2])"); exit(1) }
		var lines: [String] = []
		var digest = Digest()
		var ok = true
		for raw in text.split(separator: "\n") where !raw.hasPrefix("#") && !raw.isEmpty {
			let words = raw.split(separator: " ").map(String.init)
			guard let x = Decimal128(words[0]) else { ok = false; print("unparseable \(raw)"); break }
			let y: Decimal128 = words.count > 1 ? (Decimal128(words[1]) ?? Decimal128.nan) : 1
			var neighbours: [Decimal128] = [x]
			var up = x, down = x
			for _ in 0..<2 {
				up = up.nextUp
				down = down.nextDown
				neighbours += [up, down]
			}
			for a in neighbours {
				guard let r = evaluate(function, RealDecimal128(raw: a), RealDecimal128(raw: y)) else { ok = false; break }
				let line = words.count > 1 ? "\(hex(a)) \(hex(y)) \(hex(r.raw))" : "\(hex(a)) \(hex(r.raw))"
				digest.add(line)
				lines.append(line)
			}
		}
		if ok, write(lines, to: args[3]) {
			print("\(function) file \(args[2]) lines \(lines.count) digest \(String(digest.value, radix: 16))")
			exitCode = 0
		}
	} else {
		print("usage: DecimalDiff draw <function> <class> <seed> <count> <out> | file <function> <in> <out>")
	}
}
exit(exitCode)
