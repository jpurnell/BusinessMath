//
//  FamilyCases.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-12.
//

import BusinessMath
import BusinessMathDecimal
import Foundation
import Numerics

/// One drawn parameter's value, kept as the numerals the draw produced so that the decimal and the
/// `Double` evaluation read exactly the same text.
enum FamilyValue: Equatable, Sendable {
	/// A decimal numeral.
	case number(String)
	/// A plain integer (degrees of freedom, a count of stages).
	case integer(Int)
	/// A list of decimal numerals (the weights of a table).
	case numbers([String])
	/// A list of plain integers.
	case integers([Int])
	/// A metalog's boundedness: `unbounded`, `below`, `above` or `bounded`, and its bounds.
	case bounds(String, [String])

	/// The value as the text of a draw, for the argument listing (a decimal numeral for every case).
	var text: String {
		switch self {
		case .number(let numeral): return numeral
		case .integer(let value): return String(value)
		case .numbers(let numerals): return numerals.joined(separator: ",")
		case .integers(let values): return values.map { String($0) }.joined(separator: ",")
		case .bounds(let kind, let numerals): return ([kind] + numerals).joined(separator: ":")
		}
	}
}

/// A named drawn parameter.
struct FamilyParameter: Equatable, Sendable {
	/// The key the oracle script looks the parameter up by (the initialiser's label, or the generator's name).
	let name: String
	/// The drawn value.
	let value: FamilyValue
}

/// One case of a family sweep: the parameters, and the probability from which the evaluation argument comes.
struct FamilyDraw: Equatable, Sendable {
	/// The region, 0 to 4.
	let region: Int
	/// The case's position in the sweep.
	let index: Int
	/// The drawn parameters.
	let parameters: [FamilyParameter]
	/// The probability drawn, as a decimal numeral in (0, 1).
	let probability: String

	/// The numeral of the parameter called `name`, or an empty string when there is none.
	func number(_ name: String) -> String {
		for parameter in parameters where parameter.name == name {
			if case .number(let numeral) = parameter.value { return numeral }
		}
		return ""
	}

	/// The case as one line of text, parameters and probability, without evaluating anything.
	var argumentLine: String {
		let words: [String] = parameters.map { $0.name + "=" + $0.value.text }
		return ([String(region), String(index)] + words + [probability]).joined(separator: " ")
	}
}

/// What a family's case evaluates.
enum FamilyKind: Sendable {
	/// A density, distribution function and quantile.
	case continuous
	/// A mass function, distribution function and quantile on the integers.
	case discrete
	/// The non-central F distribution function.
	case nonCentralF
	/// The Nelson-Siegel curve's yield, forward rate and bond price.
	case nelsonSiegel
}

/// One family of the sweep: its kind, how many consecutive cases share a parameter set, and how its
/// parameters are drawn in each region.
@available(anyAppleOS 26.0, *)
struct FamilySpec: Sendable {
	/// The family's name, the type's name without `Distribution`.
	let name: String
	/// What it evaluates.
	let kind: FamilyKind
	/// How many consecutive cases of a region share one drawn parameter set (a fit that costs seconds is drawn once for several cases).
	let reuse: Int
	/// The labels of the five regions.
	let labels: [String]
	/// Draws a parameter set for a region.
	let draw: @Sendable (inout SweepDraws, Int) -> [FamilyParameter]
}

/// The accuracy sweep of the distribution families (and the non-central F, and the Nelson-Siegel curve).
///
/// Every family has five regions of the same shape, a hundred cases each in the canonical run:
///
/// 0. central parameters, a probability in `[0.001, 0.999)`;
/// 1. central parameters, the lower tail, `p = d e-k`, `k` from 3 to 25;
/// 2. central parameters, the upper tail, `p = 1 - d e-k`, `k` from 3 to 25;
/// 3. extreme small shape or scale parameters (named in the region's label), `p` central or either tail;
/// 4. extreme large shape or scale parameters, likewise.
///
/// A case draws a parameter set and a probability `p`. The argument of the density and distribution
/// function is the family's own quantile of `p`, so the argument sits where the family puts mass: in the
/// tail of region 1 it is a point of probability `p`, near the support boundary for a bounded family. The
/// oracle evaluates every function at the exact numeral printed, so a wrong quantile moves where the
/// others are measured and is itself measured; nothing is compared with a round trip.
///
/// A line is `Name region index nparams key=value... p x f F Q`: the probability, the argument, the
/// density (or mass), the distribution function and the quantile. Integer parameters are plain integers;
/// the other parameters, and every result, are decimal numerals or, for `Double`, `d` and the hexadecimal of the
/// 64-bit pattern. A result is `ERROR` for NaN and `INF` for an infinity; `NOARG` when the quantile gave no usable
/// argument; `SKIP` when `p` is not in (0, 1) in the type; `REFUSED` when the initialiser returned `nil` or
/// threw; `INIT_FAILED` when a parameter did not parse.
///
/// Multivariate distributions (the multivariate normal and log-normal, correlated normals) are not here: their
/// functions are vector-valued and a case would need a covariance matrix as its parameter.
@available(anyAppleOS 26.0, *)
enum FamilyCases {
	/// The suffix that asks for a name's evaluation in `Double`.
	static let doubleSuffix = "Double"

	/// The families, in the order the tables list them.
	static var familyNames: [String] { specs.map(\.name) }

	/// `name` without the `Double` suffix.
	static func baseName(_ name: String) -> String {
		name.hasSuffix(doubleSuffix) && familyNames.contains(String(name.dropLast(doubleSuffix.count)))
			? String(name.dropLast(doubleSuffix.count)) : name
	}

	/// Whether `name`, with or without the `Double` suffix, is a family.
	static func isKnown(_ name: String) -> Bool {
		familyNames.contains(baseName(name))
	}

	/// The five region labels of a family; empty for an unknown name.
	static func regions(for name: String) -> [String] {
		specs.first(where: { $0.name == baseName(name) })?.labels ?? []
	}

	/// The cases a sweep evaluates, drawn and not evaluated.
	///
	/// - Parameters:
	///   - family: A family name; a `Double` suffix is ignored (the draws are the same).
	///   - seed: The master seed; the stream is labelled with the family's name.
	///   - perRegion: Cases per region; case `i` is in region `i / perRegion`.
	/// - Returns: The cases, or `nil` for an unknown name or a negative count.
	static func drawn(family: String, seed: UInt64, perRegion: Int) -> [FamilyDraw]? {
		guard perRegion >= 0, let spec = specs.first(where: { $0.name == baseName(family) }) else { return nil }
		var draws = SweepDraws(seed: seed, label: "family:" + spec.name)
		var cases: [FamilyDraw] = []
		cases.reserveCapacity(perRegion * 5)
		var current: [FamilyParameter] = []
		for region in 0..<5 {
			for offset in 0..<perRegion {
				if offset % max(spec.reuse, 1) == 0 { current = spec.draw(&draws, region) }
				let probability = draws.familyProbability(region: region)
				cases.append(FamilyDraw(
					region: region, index: region * perRegion + offset, parameters: current, probability: probability))
			}
		}
		return cases
	}

	/// The evaluated lines of a sweep, from case `from` on (every case is still drawn, so a line is the one the full sweep prints).
	///
	/// - Returns: The lines, or `nil` for an unknown name.
	static func lines(family: String, seed: UInt64, perRegion: Int, from: Int = 0) -> [String]? {
		var lines: [String] = []
		guard forEachLine(family: family, seed: seed, perRegion: perRegion, from: from, { lines.append($0) }) else { return nil }
		return lines
	}

	/// Hands each evaluated line to `body` as soon as it is computed, so a process that dies on a case has printed every line before it.
	///
	/// - Returns: `false` for an unknown name.
	static func forEachLine(family: String, seed: UInt64, perRegion: Int, from: Int = 0, _ body: (String) -> Void) -> Bool {
		guard let cases = drawn(family: family, seed: seed, perRegion: perRegion),
			let spec = specs.first(where: { $0.name == baseName(family) }) else { return false }
		let inDouble = baseName(family) != family
		for draw in cases where draw.index >= from {
			body(line(spec: spec, draw: draw, inDouble: inDouble))
		}
		return true
	}

	/// The evaluated line of one case.
	static func line(spec: FamilySpec, draw: FamilyDraw, inDouble: Bool) -> String {
		if inDouble {
			return evaluate(
				spec: spec, draw: draw,
				convert: { text in RealDecimal128(text)?.doubleValue },
				shown: { "d" + String($0.bitPattern, radix: 16) })
		}
		return evaluate(spec: spec, draw: draw, convert: { RealDecimal128($0) }, shown: { $0.description })
	}

	/// Whether the library builds the distribution for `draw` (for the kinds that have one to build).
	static func builds(_ draw: FamilyDraw, family: String, inDouble: Bool) -> Bool {
		guard let spec = specs.first(where: { $0.name == baseName(family) }) else { return false }
		switch spec.kind {
		case .nonCentralF, .nelsonSiegel: return true
		case .continuous, .discrete:
			if inDouble {
				return buildResult(spec: spec, draw: draw, convert: { RealDecimal128($0)?.doubleValue }).isBuilt
			}
			return buildResult(spec: spec, draw: draw, convert: { RealDecimal128($0) }).isBuilt
		}
	}
}

@available(anyAppleOS 26.0, *)
extension SweepDraws {
	/// The probability of a case: region 0 central, 1 the lower tail, 2 the upper tail, and in regions 3 and 4 any of the
	/// three (decided by one draw, `0` to `2`, before the numeral).
	mutating func familyProbability(region: Int) -> String {
		switch region {
		case 0: return uniform("0.001", "0.999")
		case 1: return tiny(kLow: 3, kHigh: 25)
		case 2: return underOne(kLow: 3, kHigh: 25)
		default:
			let selector = integer(in: 0...2)
			if selector == 1 { return tiny(kLow: 3, kHigh: 25) }
			if selector == 2 { return underOne(kLow: 3, kHigh: 25) }
			return uniform("0.001", "0.999")
		}
	}

	/// `[min, min + width]`: `min` uniform on `low`, `width` uniform on `span`. Draw order: min, width.
	mutating func interval(low: (String, String), span: (String, String)) -> (String, String) {
		let lower = uniform(low.0, low.1, sign: .positive)
		let width = uniform(span.0, span.1, sign: .positive)
		return (lower, decimalSum(lower, width))
	}

	/// `count` numerals uniform on `[low, high)`, in increasing order.
	mutating func sortedUniform(count: Int, low: String, high: String) -> [String] {
		var values: [RealDecimal128] = []
		for _ in 0..<max(count, 0) {
			let numeral = uniform(low, high)
			values.append(RealDecimal128(numeral) ?? 0)
		}
		values.sort()
		return values.map { $0.description }
	}

	/// `count` numerals uniform on `[low, high)`, in the order drawn.
	mutating func uniformList(count: Int, low: String, high: String) -> [String] {
		var values: [String] = []
		for _ in 0..<max(count, 0) { values.append(uniform(low, high)) }
		return values
	}

	/// A numeral `d.dddddde<k>` with `k` on `exponents`, six digits: the extreme scales and shapes.
	mutating func magnitude(_ exponents: ClosedRange<Int>) -> String {
		scientific(exponents.lowerBound, exponents.upperBound, sign: .positive, significantDigits: 6)
	}
}

/// `a + b` as a numeral; `0` for a numeral that does not parse.
@available(anyAppleOS 26.0, *)
func decimalSum(_ first: String, _ second: String) -> String {
	let left: RealDecimal128 = RealDecimal128(first) ?? 0
	let right: RealDecimal128 = RealDecimal128(second) ?? 0
	let total: RealDecimal128 = left + right
	return total.description
}

/// `a * b` as a numeral; `0` for a numeral that does not parse.
@available(anyAppleOS 26.0, *)
func decimalProduct(_ first: String, _ second: String) -> String {
	let left: RealDecimal128 = RealDecimal128(first) ?? 0
	let right: RealDecimal128 = RealDecimal128(second) ?? 0
	let product: RealDecimal128 = left * right
	return product.description
}
