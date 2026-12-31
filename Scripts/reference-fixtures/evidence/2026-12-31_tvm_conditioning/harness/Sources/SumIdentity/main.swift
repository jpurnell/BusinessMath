//
//  main.swift
//  SumIdentity
//
//  Added 2026-12-31 (re-review gap 3). Measurement only.
//
//  `SumIdentity <seed> <arrays> <out>` draws arrays from SwiftDeterminism (`DeterministicContext.fixed(seed:)`, label
//  "sum-identity") and writes, per array: index, class, kahanSum, mean and sumOfSquaredAvgDiff in Double (exact bit
//  patterns, hex) and in RealDecimal128 (descriptions, exact), and the array itself (Double hex patterns; decimal
//  numerals) so a checker can recompute exact sums.
//
//  Classes: "ordinary" (magnitudes 1e-30..1e30, both signs), "wide" (1e-300..1e300), "nearMax" (Double
//  1e305..1.7e308 and decimal 1e6140..9.99e6144, both signs: partial sums overflow often).
//

import BusinessMath
import BusinessMathDecimal
import Foundation
import SwiftDeterminism

struct Draws {
	var g: Xoshiro256StarStar
	init(_ seed: UInt64) { g = DeterministicContext.fixed(seed: seed).makeGenerator(for: "sum-identity") }
	mutating func below(_ n: UInt64) -> UInt64 { g.uniform(below: n) }
	/// A numeral with 9 significant digits and a decimal exponent in [lo, hi].
	mutating func numeral(_ lo: Int, _ hi: Int) -> String {
		var m: String = String(1 + below(9))
		for _ in 1..<9 { m += String(below(10)) }
		let e: Int = lo + Int(below(UInt64(hi - lo + 1)))
		let sign: String = below(2) == 0 ? "-" : ""
		return "\(sign)\(m)E\(e - 8)"
	}
}

let args = CommandLine.arguments
guard args.count == 4, let seed = UInt64(args[1]), let count = Int(args[2]) else {
	print("usage: SumIdentity <seed> <arrays> <out>")
	exit(2)
}

func hex(_ x: Double) -> String { String(x.bitPattern, radix: 16) }

if #available(anyAppleOS 26.0, *) {
	var d = Draws(seed)
	var lines: [String] = []
	let classes: [(String, Int, Int, Int, Int)] = [
		("ordinary", -30, 30, -30, 30), ("wide", -300, 300, -6000, 6000), ("nearMax", 305, 308, 6140, 6144)
	]
	for index in 0..<count {
		let (label, lo, hi, dlo, dhi) = classes[index % classes.count]
		let n: Int = 1 + Int(d.below(64))
		var doubles: [Double] = []
		var decimals: [RealDecimal128] = []
		var decimalText: [String] = []
		for _ in 0..<n {
			let text: String = d.numeral(lo, hi)
			let value: Double = Double(text) ?? .nan
			doubles.append(value.isFinite ? value : 1.7e308)
			let dtext: String = d.numeral(dlo, dhi)
			decimals.append(RealDecimal128(dtext) ?? .nan)
			decimalText.append(dtext)
		}
		let bin: [String] = [hex(kahanSum(doubles)), hex(mean(doubles)), hex(sumOfSquaredAvgDiff(doubles))]
		let dec: [String] = [kahanSum(decimals).description, mean(decimals).description,
							 sumOfSquaredAvgDiff(decimals).description]
		lines.append(([String(index), label] + bin + dec + [doubles.map(hex).joined(separator: ","),
															  decimalText.joined(separator: ",")]).joined(separator: "\t"))
	}
	try? (lines.joined(separator: "\n") + "\n").write(toFile: args[3], atomically: true, encoding: .utf8)
}
