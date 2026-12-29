//
//  ZivDifferential.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-21.
//

import BusinessMathDecimal
import DecimalCore

/// `decimal-sweep ziv <function> <seed> <count> [widen-bits]`: the fast path of one function beside its
/// reference, argument by argument.
///
/// For each argument the command prints one tab-separated line:
///
/// ```
/// function  argument  estimate  fast  units  reference  previous
/// ```
///
/// - `estimate`: the raw 192-bit value and its proved bound (`DecimalFastPath.Estimate.text`), or `-`
///   where the fast path does not apply (outside its range, or an exact case handled before it);
/// - `fast`: the rounding the bound proved, or `-` if it proved none (the reference path answers);
/// - `units`: the half-width of the undecided window, in units of `2^-64` of a last place;
/// - `reference`: the value from `Wide`, 100 digits, rounded once;
/// - `previous`: what the public function returned before the fast paths existed.
///
/// Then one line per region, starting with `# region`, counts its arguments, the ones with an estimate,
/// the ones the bound decided, the estimated ones whose result the rounding test does not handle
/// (`range`: a subnormal or overflowing result, or one outside the table of powers of ten) and the ones
/// the bound left undecided, which is the fallback a caller pays for.
///
/// A last line, starting with `#`, counts the arguments, the ones with an estimate, the ones the bound
/// decided, the decided ones that differ from the reference (there must be none), the arguments whose
/// public result differs from `previous`, and the mean probability that a result is undecided, taken
/// from the window widths.
///
/// The arguments are a fixed list of structured points, then draws from the function's regions: the
/// regions of the accuracy sweep (``SweepCases``), which cover the whole domain, and dense regions over
/// the range the fast path serves. Every draw is from ``SweepDraws``; the stream is labelled
/// `ziv-<function>`. `Scripts/reference-fixtures/check_fast_path.py` reads the output and checks every
/// line against mpmath.
///
/// `widen-bits` weakens every bound by that many bits, which makes the undecided window wide enough to
/// see: the decided results must still equal the reference, and the undecided share must follow the
/// window.
@available(anyAppleOS 26.0, *)
enum ZivDifferential {

	/// Points every run includes: the exact cases, the ends of each range, and the arguments where the
	/// method changes.
	static func structuredPoints(for function: DecimalFastPath.Function) -> [String] {
		switch function {
		case .exp:
			return [
				"0", "1", "-1", "1e-40", "-1e-40", "9.9e-41", "-9.9e-41", "5e-34", "-5e-35", "1e-33", "-1e-34",
				"1.5e-33", "5.000000000000000000000000000000001e-34", "1e-6000", "-1e-6000", "0.5", "-0.5",
				"0.6931471805599453094172321214581766", "2.302585092994045684017991454684364",
				"1.151292546497022842008995727342182", "-1.151292546497022842008995727342182",
				"127.9999999999999999999999999999999", "128", "-128", "709.78", "-745.13", "14149.38", "14149.39",
				"14150", "14150.1", "-14221", "-14221.7", "-14222", "-14222.1", "16383", "16384", "1e10", "-1e10",
				"1e-39", "3e-40", "0.1", "0.01", "0.001", "10", "100", "1000", "10000", "-10", "-100", "-1000"
			]
		case .log:
			return [
				"1", "10", "100", "1e-6176", "9.999999999999999999999999999999999e6144", "1e6144", "1e-6143",
				"1.000000000000000000000000000000001", "0.9999999999999999999999999999999999", "2", "0.5",
				"2.718281828459045235360287471352662", "3.162277660168379331998893544432719",
				"3.162277660168379331998893544432720", "0.3162277660168379331998893544432719",
				"0.3162277660168379331998893544432720", "1.00390625", "0.99609375", "1.003906250000000000000000000000001",
				"0.9960937499999999999999999999999999", "1.0039", "0.9961", "1.5", "0.75", "1.999999999999999999999999999999999",
				"1.25", "3", "7", "0.1", "0.001", "1e30", "1e-30", "123456789", "0.000123456789", "1.1", "0.9"
			]
		case .logGamma:
			return [
				"1", "2", "0.5", "3", "4", "10", "48", "49", "50", "47.99999999999999999999999999999999",
				"48.00000000000000000000000000000001", "1e-30", "1e-100", "1e-116", "1e-150", "1e-200", "1e28", "7.9e28",
				"7.922816251426433759354395033599999e28", "7.922816251426433759354395033600001e28", "1e30", "1e6000",
				"1.000000000000000000000000000000001", "0.9999999999999999999999999999999999",
				"2.000000000000000000000000000000001", "1.999999999999999999999999999999999",
				"1.461632144968362341262659542325721", "1.0000000001", "2.0000000001", "1.00001", "1.99999", "100", "1000",
				"171.5", "1e6", "123456.789", "0.001", "0.999", "-0.5", "-2.5", "0", "1.5", "2.5", "47.5", "48.5", "1e-6143"
			]
		case .erf:
			return [
				"0", "1", "-1", "0.5", "-0.5", "1e-6000", "-1e-6000", "1e-100", "1e-116", "1e-118", "1e-140", "1e-30",
				"6", "-6", "5.999999999999999999999999999999999", "-5.999999999999999999999999999999999", "5.9", "4",
				"3", "2", "0.1", "0.01", "9", "8.73", "1e-10", "0.4769362762044698733814183536431305", "2.5", "5.5"
			]
		case .erfc:
			return [
				"0", "1", "-1", "0.5", "-0.5", "1e-40", "-1e-40", "1e-33", "-1e-34", "6", "-6",
				"5.999999999999999999999999999999999", "-5.999999999999999999999999999999999", "5.9", "5", "4", "3", "2",
				"0.1", "0.4769362762044698733814183536431305", "10", "30", "119.2", "120", "-10", "2.5", "5.5", "1e-10"
			]
		case .sin, .cos, .tan:
			// Zero, tiny and huge arguments, the reduction's thresholds, near multiples of pi/2 and the ends of the domain.
			return [
				"0", "-0", "1", "-1", "0.5", "-0.5", "0.7853981633974483096156608458198757", "0.8", "0.7999999999999999999999999999999999",
				"1.570796326794896619231321691639751", "1.570796326794896619231321691639752", "3.141592653589793238462643383279503",
				"3.141592653589793238462643383279502", "4.712388980384689857694051507091454", "6.283185307179586476925286766559006",
				"355", "-355", "103993", "104348", "1e-100", "1e-116", "1e-117", "1e-150", "1e-6000", "1e-20", "1e11", "1e12",
				"1099511627775", "1099511627776", "1099511627777", "1e20", "1e6144", "2.5", "-2.5", "10", "100", "1000"
			]
		case .atan:
			// Zero, tiny and huge arguments, one and its neighbours, the table's points and its midpoints.
			return [
				"0", "-0", "1", "-1", "0.9999999999999999999999999999999999", "1.000000000000000000000000000000001", "0.5", "2",
				"0.0078125", "0.0078124999999999999999999999999999", "0.0078125000000000000000000000000001", "0.00390625",
				"0.015625", "0.0234375", "0.9921875", "1.0078125", "127", "128", "129", "1e-100", "1e-116", "1e-117", "1e-150",
				"1e-6000", "1e20", "1e100", "1e116", "1e117", "1e150", "1e6144", "3", "-3", "0.1", "10", "1e-20", "1e-40"
			]
		case .gamma:
			// The whole numbers the exact branch takes and its edge, 1 and 2, the shift's edge at 48, tiny and large
			// arguments, the overflow edge and the ceiling, and negative ones (the reflection, which has no fast path).
			return [
				"1", "2", "3", "0.5", "1.5", "2.5", "199", "200", "200.5", "201", "48", "47.99999999999999999999999999999999",
				"48.00000000000000000000000000000001", "1.000000000000000000000000000000001", "0.9999999999999999999999999999999999",
				"2.000000000000000000000000000000001", "1.999999999999999999999999999999999", "1.461632144968362341262659542325721",
				"1e-30", "1e-100", "1e-120", "1e-121", "1e-150", "1e-6000", "100.5", "170.5", "1000.5", "2124.5", "2124.6", "2125",
				"2199.9", "2200", "2200.1", "1e4", "-0.5", "-1.5", "-2.5", "0.1", "3.5", "10.25", "33.75"
			]
		}
	}

	/// The regions drawn from: the accuracy sweep's, then dense ones over the fast path's range.
	static func strata(for function: DecimalFastPath.Function) -> [SweepStratum] {
		let whole: [SweepStratum] = SweepCases.strata(for: function.rawValue)
		let dense: [SweepStratum]
		switch function {
		case .exp:
			dense = [
				SweepStratum(label: "-14222 <= x < 14150, the whole finite range") { [$0.uniform("-14222", "14150")] },
				SweepStratum(label: "|x| < 50") { [$0.uniform("0", "50", sign: .either)] },
				SweepStratum(label: "|x| < 1, down to 1e-39") { [$0.scientific(-39, -1, sign: .either)] },
				SweepStratum(label: "either side of 128, where the bound changes") { [$0.uniform("120", "136", sign: .either)] },
				SweepStratum(label: "|x| near 1e-33, where 1 + x is a tie") { [$0.scientific(-36, -32, sign: .either, significantDigits: nil)] }
			]
		case .log:
			dense = [
				SweepStratum(label: "0.5 <= x < 2") { [$0.uniform("0.5", "2")] },
				SweepStratum(label: "beside 1, 1e-33 to 9e-2") { [$0.beside("1", kLow: 2, kHigh: 33)] },
				SweepStratum(label: "either side of 1 + 2^-8") { [$0.near("1.00390625", sign: .positive)] },
				SweepStratum(label: "either side of 1 - 2^-8") { [$0.near("0.99609375", sign: .positive)] },
				SweepStratum(label: "0.99 <= x < 1.01") { [$0.uniform("0.99", "1.01")] },
				SweepStratum(label: "whole numbers to 1e6") { [String($0.integer(in: 2...1_000_000))] }
			]
		case .logGamma:
			dense = [
				SweepStratum(label: "0 <= x < 48, the shifted range") { [$0.uniform("0", "48")] },
				SweepStratum(label: "either side of 48") { [$0.uniform("47.9", "48.1")] },
				SweepStratum(label: "48 <= x < 1e5") { [$0.uniform("48", "100000")] },
				SweepStratum(label: "1e-30 <= x < 1e29") { [$0.scientific(-30, 28, sign: .positive)] },
				SweepStratum(label: "whole numbers to 1e6") { [String($0.integer(in: 3...1_000_000))] },
				SweepStratum(label: "0.9 <= x < 2.1") { [$0.uniform("0.9", "2.1")] },
				SweepStratum(label: "1e-150 <= x < 1e-30") { [$0.scientific(-150, -31, sign: .positive)] }
			]
		case .erf:
			dense = [
				SweepStratum(label: "|x| < 6") { [$0.uniform("0", "6", sign: .either)] },
				SweepStratum(label: "|x| < 1") { [$0.uniform("0", "1", sign: .either)] },
				SweepStratum(label: "1e-100 <= |x| < 1") { [$0.scientific(-100, -1, sign: .either)] },
				SweepStratum(label: "short decimals") { [$0.scientific(-3, 0, sign: .either, significantDigits: nil)] }
			]
		case .erfc:
			dense = [
				SweepStratum(label: "-6 <= x < 6") { [$0.uniform("-6", "6")] },
				SweepStratum(label: "0 <= x < 3") { [$0.uniform("0", "3")] },
				SweepStratum(label: "3 <= x < 6, where the difference cancels") { [$0.uniform("3", "6")] },
				SweepStratum(label: "short decimals") { [$0.scientific(-3, 0, sign: .either, significantDigits: nil)] }
			]
		case .sin, .cos, .tan:
			dense = [
				SweepStratum(label: "|x| < 8") { [$0.uniform("0", "8", sign: .either)] },
				SweepStratum(label: "|x| < 0.8, unreduced") { [$0.uniform("0", "0.8", sign: .either)] },
				SweepStratum(label: "1e-150 <= |x| < 1e12, by scale") { [$0.scientific(-150, 11, sign: .either)] },
				SweepStratum(label: "1e6 <= |x| < 1.1e12, the large end") { [$0.uniform("1000000", "1100000000000", sign: .either)] },
				SweepStratum(label: "short decimals") { [$0.scientific(-3, 3, sign: .either, significantDigits: nil)] }
			]
		case .atan:
			dense = [
				SweepStratum(label: "|x| < 1") { [$0.uniform("0", "1", sign: .either)] },
				SweepStratum(label: "1 <= |x| < 8") { [$0.uniform("1", "8", sign: .either)] },
				SweepStratum(label: "1e-150 <= |x| < 1e150, by scale") { [$0.scientific(-150, 149, sign: .either)] },
				SweepStratum(label: "short decimals") { [$0.scientific(-3, 3, sign: .either, significantDigits: nil)] }
			]
		case .gamma:
			dense = [
				SweepStratum(label: "0 < x < 48, the shifted range") { [$0.uniform("0", "48")] },
				SweepStratum(label: "48 <= x < 2200") { [$0.uniform("48", "2200")] },
				SweepStratum(label: "0.9 <= x < 2.1") { [$0.uniform("0.9", "2.1")] },
				SweepStratum(label: "1e-120 <= x < 1, by scale") { [$0.scientific(-120, -1, sign: .positive)] },
				SweepStratum(label: "short decimals") { [$0.scientific(-3, 3, sign: .positive, significantDigits: nil)] }
			]
		}
		return whole + dense
	}

	/// One argument and the region it came from: 0 for the structured points, then 1 and up in the
	/// order of ``strata(for:)``.
	struct Argument {
		/// The numeral.
		let text: String
		/// The region's index.
		let region: Int
	}

	/// The arguments of a run: the structured points, then `count` draws, region by region in turn.
	static func arguments(for function: DecimalFastPath.Function, seed: UInt64, count: Int) -> [Argument] {
		var draws = SweepDraws(seed: seed, label: "ziv-" + function.rawValue)
		var all: [Argument] = structuredPoints(for: function).map { Argument(text: draws.canonical($0), region: 0) }
		let regions: [SweepStratum] = strata(for: function)
		guard !regions.isEmpty else { return all }
		for index in 0..<max(count, 0) {
			let region: Int = index % regions.count
			let drawn: [String] = regions[region].draw(&draws)
			if let first = drawn.first { all.append(Argument(text: first, region: region + 1)) }
		}
		return all
	}

	/// What a region's arguments came to.
	struct Tally {
		/// Arguments drawn.
		var arguments: Int = 0
		/// Arguments the fast path estimated.
		var estimated: Int = 0
		/// Estimates whose rounding the bound proved.
		var decided: Int = 0
		/// Estimates whose result the rounding test does not handle.
		var outOfRange: Int = 0
		/// Estimates the bound left undecided.
		var undecided: Int = 0
	}

	/// What the public function returns for `x`, by name.
	static func publicValue(_ function: DecimalFastPath.Function, _ x: RealDecimal128) -> RealDecimal128 {
		switch function {
		case .exp: return RealDecimal128.exp(x)
		case .log: return RealDecimal128.log(x)
		case .logGamma: return RealDecimal128.logGamma(x)
		case .erf: return RealDecimal128.erf(x)
		case .erfc: return RealDecimal128.erfc(x)
		case .sin: return RealDecimal128.sin(x)
		case .cos: return RealDecimal128.cos(x)
		case .tan: return RealDecimal128.tan(x)
		case .atan: return RealDecimal128.atan(x)
		case .gamma: return RealDecimal128.gamma(x)
		}
	}

	/// Whether two results are the same value, with every NaN equal to every other.
	static func same(_ a: Decimal128, _ b: Decimal128) -> Bool {
		if a.isNaN || b.isNaN { return a.isNaN && b.isNaN }
		return a == b
	}

	/// Runs the command; returns the process exit code (1 if a decided result differs from the reference).
	static func run(_ arguments: [String], output: (String) -> Void) -> Int32 {
		let widenGiven: Bool = arguments.count == 4
		guard arguments.count == 3 || widenGiven, let function = DecimalFastPath.Function(rawValue: arguments[0]),
			let seed = UInt64(arguments[1]), let count = Int(arguments[2]), count >= 0 else { return 2 }
		let widen: Int = widenGiven ? (Int(arguments[3]) ?? -1) : 0
		guard widen >= 0 else { return 2 }

		var total: Int = 0
		var estimated: Int = 0
		var decided: Int = 0
		var mismatched: Int = 0
		var changed: Int = 0
		var windowSum: Double = 0
		let unitScale: Double = 0x1p-63
		let labels: [String] = ["structured points"] + strata(for: function).map(\.label)
		var tallies: [Tally] = [Tally](repeating: Tally(), count: labels.count)
		for argument in self.arguments(for: function, seed: seed, count: count) {
			let text: String = argument.text
			guard let x = RealDecimal128(text), argument.region < tallies.count else { return 2 }
			total += 1
			tallies[argument.region].arguments += 1
			let reference: Decimal128 = DecimalFastPath.reference(function, x.raw)
			let previous: Decimal128 = DecimalFastPath.previous(function, x.raw)
			let current: RealDecimal128 = publicValue(function, x)
			if !same(current.raw, previous) { changed += 1 }
			var estimateText: String = "-"
			var fastText: String = "-"
			var units: UInt64 = 0
			if let estimate = DecimalFastPath.estimate(function, x.raw) {
				estimated += 1
				tallies[argument.region].estimated += 1
				estimateText = estimate.text
				let rounded = DecimalFastPath.rounded(estimate, widenedBy: widen)
				units = rounded.units
				windowSum += Double(units) * unitScale
				if let fast = rounded.value {
					decided += 1
					tallies[argument.region].decided += 1
					fastText = RealDecimal128(raw: fast).description
					if !same(fast, reference) { mismatched += 1 }
				} else if units == 0 {
					tallies[argument.region].outOfRange += 1
				} else {
					tallies[argument.region].undecided += 1
				}
			}
			let fields: [String] = [
				function.rawValue, text, estimateText, fastText, String(units),
				RealDecimal128(raw: reference).description, RealDecimal128(raw: previous).description
			]
			output(fields.joined(separator: "\t"))
		}
		for (label, tally) in zip(labels, tallies) {
			output("# region \(label): arguments \(tally.arguments) estimated \(tally.estimated) decided \(tally.decided) "
				+ "range \(tally.outOfRange) undecided \(tally.undecided)")
		}
		let meanWindow: Double = estimated > 0 ? windowSum / Double(estimated) : 0
		output("# \(function.rawValue) arguments \(total) estimated \(estimated) decided \(decided) mismatched \(mismatched) "
			+ "changed \(changed) undecided-probability \(meanWindow)")
		return mismatched == 0 ? 0 : 1
	}

	// MARK: Platform fingerprint

	/// A 64-bit FNV-1a hash, fed whole numbers a byte at a time, least significant first, so the digest
	/// does not depend on the machine's byte order.
	struct Fingerprint {
		/// The running digest.
		private(set) var value: UInt64 = 0xcbf2_9ce4_8422_2325

		/// Feeds the eight bytes of a word.
		mutating func add(_ word: UInt64) {
			var rest: UInt64 = word
			for _ in 0..<8 {
				value = (value ^ (rest & 0xFF)) &* 0x0000_0100_0000_01B3
				rest >>= 8
			}
		}

		/// Feeds the sixteen bytes of a 128-bit pattern.
		mutating func add(_ pattern: UInt128) {
			add(UInt64(truncatingIfNeeded: pattern))
			add(UInt64(truncatingIfNeeded: pattern >> 64))
		}

		/// Feeds the UTF-8 bytes of a numeral, then a zero byte.
		mutating func add(_ text: String) {
			for byte in text.utf8 { value = (value ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
			value = value &* 0x0000_0100_0000_01B3
		}

		/// The digest as sixteen hexadecimal digits.
		var text: String {
			let digits: String = String(value, radix: 16)
			return String(repeating: "0", count: 16 - digits.count) + digits
		}
	}

	/// The four digests of a run, and how many arguments went into them.
	struct Fingerprints: Equatable {
		/// The number of arguments.
		var total: Int
		/// Of the numerals drawn, so a difference in the draws is not mistaken for one in the results.
		var arguments: String
		/// Of each estimate: sign, exponent, the three significand words, decimal shift and bound.
		var estimates: String
		/// Of each rounding the bound proved, with a zero where it proved none.
		var decisions: String
		/// Of the public function's results (every NaN counted as one pattern).
		var results: String
	}

	/// The digests of `function` over the arguments of `ziv <function> <seed> <count>`.
	///
	/// Equal digests on two machines mean the fast path computed the same bits on both, argument by
	/// argument: `FastPathPlatformTests` pins them, so the Linux job compares itself with macOS.
	static func fingerprints(for function: DecimalFastPath.Function, seed: UInt64, count: Int) -> Fingerprints? {
		var drawn = Fingerprint()
		var estimates = Fingerprint()
		var decisions = Fingerprint()
		var results = Fingerprint()
		var total: Int = 0
		for argument in self.arguments(for: function, seed: seed, count: count) {
			guard let x = RealDecimal128(argument.text) else { return nil }
			total += 1
			drawn.add(argument.text)
			if let estimate = DecimalFastPath.estimate(function, x.raw) {
				estimates.add(estimate.text)
				let rounded = DecimalFastPath.rounded(estimate)
				decisions.add(rounded.value?.bitPattern ?? 0)
			}
			let value: Decimal128 = publicValue(function, x).raw
			results.add(value.isNaN ? Decimal128.nan.bitPattern : value.bitPattern)
		}
		return Fingerprints(
			total: total, arguments: drawn.text, estimates: estimates.text, decisions: decisions.text, results: results.text)
	}

	/// `decimal-sweep ziv-hash <function> <seed> <count>`: the digests of a `ziv` run on one line, to compare
	/// two platforms without moving a million lines between them.
	static func hash(_ arguments: [String], output: (String) -> Void) -> Int32 {
		guard arguments.count == 3, let function = DecimalFastPath.Function(rawValue: arguments[0]),
			let seed = UInt64(arguments[1]), let count = Int(arguments[2]), count >= 0,
			let prints = fingerprints(for: function, seed: seed, count: count) else { return 2 }
		output("\(function.rawValue) \(prints.total) arguments \(prints.arguments) estimates \(prints.estimates) "
			+ "decisions \(prints.decisions) public \(prints.results)")
		return 0
	}
}
