//
//  main.swift
//  PowEstimates
//
//  Added 2026-12-31 for Stage B (POW_CORRECTLY_ROUNDED.md). Reads the pow fast path's internals through `@testable
//  import`; build with TESTABLE=1 against the tree after the change.
//
//    PowEstimates <in> <out>
//
//  <in> is PowPublic's output (class, x, y, ...). For every line, each estimate that applies:
//    W  the whole-n estimate (binary powering), for a whole y in Int range with |n| ≤ 2^40
//    G  the general estimate e^(y·ln x), with x taken positive
//  as `kind sign exponent high middle low decimalShift bits decided`, the value being ±(words/2^192)·2^exponent·10^shift
//  and the bound relative 2^-bits. `decided` is 1 if ZivRounding accepts it. Also `L units` for the logarithm's bound.
//

@testable import BusinessMathDecimal
import DecimalCore
import Foundation

func make(_ negative: Bool, _ coefficient: UInt128, _ exponent: Int) -> Decimal128 {
	Decimal128(sign: negative ? .minus : .plus, exponentBitPattern: UInt(exponent + 6176), significandBitPattern: coefficient)
}

func parse(_ word: Substring) -> Decimal128? {
	let fields = word.split(separator: ":")
	guard fields.count == 3, let c = UInt128(String(fields[1])), let e = Int(String(fields[2])) else { return nil }
	return make(fields[0] == "-", c, e)
}

@available(anyAppleOS 26.0, *)
func describe(_ kind: String, _ estimate: DecimalFastPath.Estimate) -> String {
	let v = estimate.value
	guard case .relative(let bits) = estimate.bound else { return "\(kind) absolute" }
	let decided: Bool = ZivRounding.round(v, bound: estimate.bound, decimalShift: estimate.decimalShift) != nil
	return "\(kind) \(v.negative ? "-" : "+") \(v.exponent) \(v.high) \(v.middle) \(v.low) \(estimate.decimalShift) \(bits) \(decided ? 1 : 0)"
}

let args = CommandLine.arguments
guard args.count == 3, let content = try? String(contentsOfFile: args[1], encoding: .utf8) else {
	print("usage: PowEstimates <in> <out>")
	exit(2)
}
var out: [String] = []
if #available(anyAppleOS 26.0, *) {
	for row in content.split(separator: "\n") {
		let words = row.split(separator: "\t")
		guard words.count >= 3, let x = parse(words[1]), let y = parse(words[2]), x.isFinite, y.isFinite,
			  !x.isZero, !y.isZero else { continue }
		var parts: [String] = ["\(words[1])\t\(words[2])"]
		if y == y.rounded(.towardZero), let n = Int(exactly: y), let w = DecimalFastPath.wholePowerEstimate(x, n) {
			parts.append(describe("W", w))
		}
		let magnitude: Decimal128 = x.magnitude
		if magnitude != 1, y.magnitude < DecimalMath.powerHugeExponent, y.magnitude >= DecimalMath.powerTinyExponent,
		   let logarithm = DecimalFastPath.powerLogarithm(magnitude),
		   let g = DecimalFastPath.powerParts(magnitude, y), let estimate = g.estimate {
			parts.append(describe("G", estimate) + " L \(logarithm.units)")
		}
		if parts.count > 1 { out.append(parts.joined(separator: "\t")) }
	}
}
guard FileManager.default.createFile(atPath: args[2], contents: Data((out.joined(separator: "\n") + "\n").utf8)) else { exit(1) }
print("\(out.count) lines")
exit(0)
