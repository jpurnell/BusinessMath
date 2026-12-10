//
//  SweepCases.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-09.
//

import BusinessMathDecimal

/// How a drawn numeral is signed.
enum SweepSign {
	/// Always positive.
	case positive
	/// Always negative.
	case negative
	/// Positive or negative with equal probability, decided by one ``SweepDraws/coin()``.
	case either
}

/// One region of a function's argument space, and how to draw an argument from it.
///
/// A sweep splits its count evenly across a function's strata in order, so every region is
/// sampled however many cases are asked for.
struct SweepStratum {
	/// Names the region for people reading the table.
	let label: String
	/// Draws the argument numerals, one string per argument.
	let draw: (inout SweepDraws) -> [String]
}

@available(anyAppleOS 26.0, *)
extension SweepDraws {
	/// The value `text` reads as, written back as the numeral the function will actually see.
	///
	/// A numeral below the type's subnormal threshold or with too many digits is rounded on
	/// reading; writing back the rounded value keeps the argument the reference computes on
	/// identical to the one the function received.
	func canonical(_ text: String) -> String {
		RealDecimal128(text)?.description ?? text
	}

	/// Applies `sign` to a magnitude numeral, drawing a coin only for `.either`.
	mutating func signed(_ text: String, _ sign: SweepSign) -> String {
		switch sign {
		case .positive: return text
		case .negative: return "-" + text
		case .either: return coin() ? "-" + text : text
		}
	}

	/// A numeral `d.ddd...e<exp>` with a decimal exponent uniform on `low...high`.
	///
	/// Draw order: the digits, then the exponent, then (for `.either`) the sign.
	///
	/// - Parameters:
	///   - low: Smallest exponent.
	///   - high: Largest exponent.
	///   - sign: How the result is signed.
	///   - significantDigits: The digit count; `nil` draws it uniformly from 1 to 6 first.
	mutating func scientific(
		_ low: Int, _ high: Int,
		sign: SweepSign,
		significantDigits: Int? = 34
	) -> String {
		let count = significantDigits ?? integer(in: 1...6)
		let body = digits(count)
		let exponent = integer(in: low...high)
		let lead = String(body.prefix(1))
		let rest = String(body.dropFirst())
		let text = lead + "." + (rest.isEmpty ? "0" : rest) + "e" + String(exponent)
		return canonical(signed(text, sign))
	}

	/// A 34-digit value uniform on the interval `[low, high)`, to 34 decimal places of the
	/// interval's width: `low + (high - low) * u` with `u = 0.d1...d34`, rounded once to 34
	/// digits. The sign, for `.either`, is applied last.
	mutating func uniform(_ low: String, _ high: String, sign: SweepSign = .positive) -> String {
		let fractionText = "0." + fraction(digits: 34)
		guard let lo = RealDecimal128(low), let hi = RealDecimal128(high),
			let unit = RealDecimal128(fractionText) else { return low }
		let width: RealDecimal128 = hi - lo
		let scaled: RealDecimal128 = width * unit
		let value: RealDecimal128 = lo + scaled
		return signed(value.description, sign)
	}

	/// A value within about 1% of `center`, to straddle a point where the implementation
	/// changes method: `center * (1 + k / 10^8)` with `k` uniform on `-10^6...10^6`.
	mutating func near(_ center: String, sign: SweepSign = .either) -> String {
		let step = integer(in: -1_000_000...1_000_000)
		guard let middle = RealDecimal128(center) else { return center }
		let offset: RealDecimal128 = RealDecimal128(step) / 100_000_000
		let factor: RealDecimal128 = 1 + offset
		let value: RealDecimal128 = middle * factor
		return signed(value.description, sign)
	}

	/// A point beside a multiple of `unit`: `k × unit` for `k` uniform on `range` (odd, if asked),
	/// rounded to 34 digits, then moved by `j` units in the last place with `j` uniform on
	/// `-3...3`, and signed by a coin.
	///
	/// With `unit` a 34-digit π/2 or π/4, the product lies within about one unit in the last place
	/// of a true multiple, which is as near as 34 digits can put an argument: the reduced value
	/// loses all but a few of its digits there. Draw order: `k`, then `j`, then the sign.
	mutating func besideMultiple(of unit: String, k range: ClosedRange<Int>, odd: Bool = false) -> String {
		var k = integer(in: range)
		if odd && k % 2 == 0 { k += 1 }
		let j = integer(in: -3...3)
		guard let base = RealDecimal128(unit) else { return unit }
		let product: RealDecimal128 = RealDecimal128(k) * base
		let step: RealDecimal128 = RealDecimal128(j) * product.ulp
		let value: RealDecimal128 = product + step
		return signed(value.description, .either)
	}

	/// `1 - d × 10^-k` with `d` uniform on 1 to 9 and `k` on `kLow...kHigh`: a point just under 1,
	/// as near as 1e-33 (the last of 34 digits), signed by a coin.
	mutating func justUnderOne(kLow: Int, kHigh: Int) -> String {
		let k = integer(in: kLow...kHigh)
		let d = integer(in: 1...9)
		guard let step = RealDecimal128("\(d)e-\(k)") else { return "0.5" }
		let value: RealDecimal128 = 1 - step
		return signed(value.description, .either)
	}

	/// One of `choices`, uniformly.
	mutating func pick(_ choices: [String]) -> String {
		guard !choices.isEmpty else { return "" }
		return choices[integer(in: 0...(choices.count - 1))]
	}

	/// `base + s * d * 10^-k`, with `s` a coin, `d` uniform on 1 to 9 and `k` on `kLow...kHigh`:
	/// a point a few units from `base`, as close as 1e-33 (the 34th digit of a base near 1).
	mutating func beside(_ base: String, kLow: Int, kHigh: Int) -> String {
		let k = integer(in: kLow...kHigh)
		let d = integer(in: 1...9)
		let upward = coin()
		guard let origin = RealDecimal128(base), let step = RealDecimal128("\(d)e-\(k)") else { return base }
		let value: RealDecimal128 = upward ? origin + step : origin - step
		return value.description
	}
}

/// The negative zeros of `log |gamma(x)|`, to 34 digits, found by root-finding at 120 digits.
///
/// The first two are the reflection formula's neighbours of `-2.5` and `-3`; `1` and `2` are the
/// positive zeros, and are swept separately under ``SweepCases/strata(for:)``.
private let logGammaNegativeRoots: [String] = [
	"-2.457024738220800623039454147651180",
	"-2.747682646727412601391488482691500",
	"-3.143580888349980058694358781820228",
	"-3.955294284858597928532797283247208",
	"-4.039361839740536874234577096375355"
]

/// The argument ranges each function is swept over.
@available(anyAppleOS 26.0, *)
enum SweepCases {
	/// The twenty-eight functions, in the order the table lists them.
	static let functionNames: [String] = [
		"exp", "expMinusOne", "log", "logOnePlus", "log10", "log2", "exp10", "pow", "wholePower",
		"root", "sinh", "cosh", "tanh", "asinh", "acosh", "atanh", "erf", "erfc", "gamma", "logGamma",
		"exp2", "sin", "cos", "tan", "asin", "acos", "atan", "atan2"
	]

	/// Whether the function takes two arguments.
	static func arity(of function: String) -> Int {
		["pow", "wholePower", "root", "atan2"].contains(function) ? 2 : 1
	}

	/// The regions of the argument space for `function`; empty for an unknown name.
	///
	/// These are the ranges the project's earlier throwaway sweeps used (`measure.py`,
	/// `measure_special.py`, `verify_mine.py`), plus the points where the implementation changes
	/// method: either side of the reductions by a multiple of ln 10, of sqrt(10), of the series
	/// hand-over of `sinh`, `tanh`, `atanh`; of 6 for `erf` and `erfc`; of 80 for `gamma` and
	/// `logGamma`; and within 1e-33 of the negative integers, of 1 and 2, and of the zeros of
	/// `log |gamma|`.
	static func strata(for function: String) -> [SweepStratum] {
		let ln10Halves: [String] = [
			"1.151292546497022842008995727342182", "3.453877639491068526026987182026546",
			"17.26938819745534263013493591013273", "231.4098018459015912438081411957786",
			"6908.906571528634074895983359780435"
		]
		switch function {
		case "exp":
			return [
				SweepStratum(label: "|x| < 1") { [$0.scientific(-3, 0, sign: .either)] },
				SweepStratum(label: "10 <= |x| < 10^4") { [$0.scientific(1, 3, sign: .either)] },
				SweepStratum(label: "short decimals") { [$0.scientific(-2, 1, sign: .either, significantDigits: nil)] },
				SweepStratum(label: "beside (k + 1/2) ln 10") { draws in
					let center = draws.pick(ln10Halves)
					return [draws.near(center)]
				},
				SweepStratum(label: "|x| < 1e-10") { [$0.scientific(-30, -10, sign: .either)] },
				SweepStratum(label: "overflow and underflow edge") { [$0.uniform("14000", "14200", sign: .either)] }
			]
		case "expMinusOne":
			return [
				SweepStratum(label: "|x| < 0.1") { [$0.scientific(-30, -1, sign: .either)] },
				SweepStratum(label: "1 <= |x| < 100") { [$0.scientific(0, 1, sign: .either)] },
				SweepStratum(label: "beside 1.2") { [$0.near("1.2")] },
				SweepStratum(label: "beside 0.5, where the series gives way to Wide") { [$0.near("0.5")] }
			]
		case "log":
			return [
				SweepStratum(label: "0.1 <= x < 10") { [$0.scientific(-1, 0, sign: .positive)] },
				SweepStratum(label: "1e-30 <= x < 1e31") { [$0.scientific(-30, 30, sign: .positive)] },
				SweepStratum(label: "1e-6000 <= x < 1e6001") { [$0.scientific(-6000, 6000, sign: .positive)] },
				SweepStratum(label: "short decimals") { [$0.scientific(-3, 6, sign: .positive, significantDigits: nil)] },
				SweepStratum(label: "beside sqrt(10)") { [$0.near("3.162277660168379331998893544432719", sign: .positive)] },
				SweepStratum(label: "beside 1/sqrt(10)") { [$0.near("0.3162277660168379331998893544432719", sign: .positive)] },
				SweepStratum(label: "1 + 10^-k") { draws in
					let zeros = String(repeating: "0", count: draws.integer(in: 1...30))
					return [draws.canonical("1." + zeros + "1")]
				},
				SweepStratum(label: "1 - 10^-k") { draws in
					let nines = String(repeating: "9", count: draws.integer(in: 2...31))
					return [draws.canonical("0." + nines)]
				}
			]
		case "logOnePlus":
			return [
				SweepStratum(label: "|x| < 0.1") { [$0.scientific(-30, -1, sign: .either)] },
				SweepStratum(label: "1 <= x < 10^6") { [$0.scientific(0, 5, sign: .positive)] },
				SweepStratum(label: "beside 2.2") { [$0.near("2.2", sign: .positive)] },
				SweepStratum(label: "beside -0.68") { [$0.near("0.68", sign: .negative)] }
			]
		case "log10", "log2":
			return [
				SweepStratum(label: "1e-30 <= x < 1e31") { [$0.scientific(-30, 30, sign: .positive)] },
				SweepStratum(label: "short decimals") { [$0.scientific(-3, 6, sign: .positive, significantDigits: nil)] }
			]
		case "exp10":
			return [
				SweepStratum(label: "|x| < 1000") { [$0.scientific(-3, 2, sign: .either)] },
				SweepStratum(label: "short decimals") { [$0.scientific(-2, 2, sign: .either, significantDigits: nil)] }
			]
		case "pow":
			return [
				SweepStratum(label: "x in [0.1, 100), y in 0.1 to 100") {
					[$0.scientific(-1, 1, sign: .positive), $0.scientific(-1, 1, sign: .either)]
				},
				SweepStratum(label: "short decimals") {
					[$0.scientific(-1, 1, sign: .positive, significantDigits: nil),
					 $0.scientific(-1, 1, sign: .either, significantDigits: nil)]
				},
				SweepStratum(label: "large y") {
					[$0.scientific(-2, 2, sign: .positive), $0.scientific(1, 2, sign: .either)]
				},
				SweepStratum(label: "huge range of x, y below 10") {
					[$0.scientific(-3000, 3000, sign: .positive), $0.scientific(-1, 0, sign: .either)]
				}
			]
		case "wholePower":
			return [
				SweepStratum(label: "x in [1, 10), n 2 to 8") {
					[$0.scientific(0, 0, sign: .positive), String($0.integer(in: 2...8))]
				},
				SweepStratum(label: "1 + short rate, n of 12 to 10950") { draws in
					let rate = draws.integer(in: 1...99_999)
					let tail = String(rate)
					let padded = String(repeating: "0", count: 6 - tail.count) + tail
					let n = draws.pick(["12", "60", "120", "360", "3650", "10950"])
					return ["1." + padded, n]
				},
				SweepStratum(label: "1 + 34-digit rate, n of 12, 360, 10950") { draws in
					let tail = draws.fraction(digits: 30)
					let n = draws.pick(["12", "360", "10950"])
					return [draws.canonical("1.000" + tail), n]
				},
				SweepStratum(label: "x in [0.1, 100), n -400 to 400") {
					[$0.scientific(-1, 1, sign: .either), String($0.integer(in: -400...400))]
				}
			]
		case "root":
			return [
				SweepStratum(label: "34-digit x, n 3 to 12") {
					[$0.scientific(-5, 20, sign: .positive), String($0.integer(in: 3...12))]
				},
				SweepStratum(label: "short x, n 3 to 12") {
					[$0.scientific(0, 6, sign: .positive, significantDigits: nil), String($0.integer(in: 3...12))]
				}
			]
		case "sinh":
			return [
				SweepStratum(label: "|x| < 0.1") { [$0.scientific(-30, -1, sign: .either)] },
				SweepStratum(label: "1 <= |x| < 100") { [$0.scientific(0, 1, sign: .either)] },
				SweepStratum(label: "beside 1.2") { [$0.near("1.2")] }
			]
		case "cosh":
			return [
				SweepStratum(label: "|x| < 100") { [$0.scientific(-3, 1, sign: .either)] },
				SweepStratum(label: "beside 1.2") { [$0.near("1.2")] }
			]
		case "tanh":
			return [
				SweepStratum(label: "|x| < 0.1") { [$0.scientific(-30, -1, sign: .either)] },
				SweepStratum(label: "1 <= |x| < 100") { [$0.scientific(0, 1, sign: .either)] },
				SweepStratum(label: "beside 0.6") { [$0.near("0.6")] }
			]
		case "asinh":
			return [
				SweepStratum(label: "|x| < 10") { [$0.scientific(-30, 0, sign: .either)] },
				SweepStratum(label: "10 <= |x| < 1e31") { [$0.scientific(1, 30, sign: .either)] }
			]
		case "acosh":
			return [
				SweepStratum(label: "1 <= x < 10") { [$0.scientific(0, 0, sign: .positive)] },
				SweepStratum(label: "1 + up to 1e-3") { draws in
					let tail = String(draws.integer(in: 1...1_000_000_000_000))
					let padded = String(repeating: "0", count: 15 - tail.count) + tail
					return [draws.canonical("1." + padded)]
				},
				SweepStratum(label: "10 <= x < 1e31") { [$0.scientific(1, 30, sign: .positive)] }
			]
		case "atanh":
			return [
				SweepStratum(label: "|x| < 0.1") { [$0.scientific(-30, -1, sign: .either)] },
				SweepStratum(label: "0.9 <= x < 1") { draws in
					let tail = String(draws.integer(in: 900_000_000_000...999_999_999_999))
					return [draws.canonical("0." + tail)]
				},
				SweepStratum(label: "beside 0.52") { [$0.near("0.52")] }
			]
		case "erf":
			return [
				SweepStratum(label: "|x| down to 1e-6176") { [$0.scientific(-6176, -1, sign: .either)] },
				SweepStratum(label: "|x| < 9.6") { [$0.uniform("0", "9.6", sign: .either)] },
				SweepStratum(label: "either side of 6") { [$0.uniform("5.5", "6.5", sign: .either)] },
				SweepStratum(label: "beside 8.73, where erf rounds to one") { [$0.near("8.73")] },
				SweepStratum(label: "|x| near 1e-30 to 1e-1") { [$0.scientific(-30, -1, sign: .either)] }
			]
		case "erfc":
			return [
				SweepStratum(label: "-12 <= x < 12") { [$0.uniform("-12", "12")] },
				SweepStratum(label: "0 <= x < 120") { [$0.uniform("0", "120")] },
				SweepStratum(label: "either side of 6") { [$0.uniform("5.9", "6.1")] },
				SweepStratum(label: "|x| < 0.1 down to 1e-40") { [$0.scientific(-40, -1, sign: .either)] },
				SweepStratum(label: "100 <= x < 119.3, toward underflow") { [$0.uniform("100", "119.3")] },
				SweepStratum(label: "beside 119.2, where erfc underflows") { [$0.near("119.2", sign: .positive)] },
				SweepStratum(label: "beside 30") { [$0.near("30", sign: .positive)] },
				SweepStratum(label: "beside -6") { [$0.near("6", sign: .negative)] }
			]
		case "exp2":
			return [
				SweepStratum(label: "|x| < 1") { [$0.scientific(-30, 0, sign: .either)] },
				SweepStratum(label: "-22000 <= x < 20500, to underflow and overflow") { [$0.uniform("-22000", "20500")] },
				SweepStratum(label: "short decimals") { [$0.scientific(-2, 3, sign: .either, significantDigits: nil)] },
				SweepStratum(label: "whole numbers") { [String($0.integer(in: -400...400))] },
				SweepStratum(label: "beside the overflow edge 20409") { [$0.uniform("20400", "20420")] }
			]
		case "sin", "cos", "tan":
			return circularStrata()
		case "asin", "acos":
			return [
				SweepStratum(label: "|x| < 1e-5, down to 1e-6170") { [$0.scientific(-6170, -5, sign: .either)] },
				SweepStratum(label: "|x| < 0.5") { [$0.uniform("0", "0.5", sign: .either)] },
				SweepStratum(label: "0.5 <= |x| < 1") { [$0.uniform("0.5", "1", sign: .either)] },
				SweepStratum(label: "within 1e-33 to 9e-1 of 1, either sign") { [$0.justUnderOne(kLow: 1, kHigh: 33)] },
				SweepStratum(label: "beside 0.0998, where atan's argument passes 0.05") { [$0.near("0.0998")] },
				SweepStratum(label: "beside sqrt(1/2)") { [$0.near("0.7071067811865475244008443621048490")] },
				SweepStratum(label: "short decimals, 0.01 to 9.99, past 1 outside the domain") { [$0.scientific(-2, 0, sign: .either, significantDigits: nil)] }
			]
		case "atan":
			return [
				SweepStratum(label: "|x| < 1e-20, down to 1e-6170") { [$0.scientific(-6170, -20, sign: .either)] },
				SweepStratum(label: "|x| < 1") { [$0.uniform("0", "1", sign: .either)] },
				SweepStratum(label: "1 <= |x| < 100") { [$0.scientific(0, 1, sign: .either)] },
				SweepStratum(label: "100 <= |x| < 1e30") { [$0.scientific(2, 29, sign: .either)] },
				SweepStratum(label: "1e30 <= |x| up to 9.99e6144") { [$0.scientific(30, 6144, sign: .either)] },
				SweepStratum(label: "short decimals") { [$0.scientific(-3, 3, sign: .either, significantDigits: nil)] },
				SweepStratum(label: "beside 1, where the reciprocal is taken") { [$0.near("1")] },
				SweepStratum(label: "beside 0.05 and 0.1, where the halving changes") { draws in
					[draws.near(draws.pick(["0.05", "0.1003", "0.2", "0.4142135623730950488016887242096981"]))]
				}
			]
		case "atan2":
			return [
				SweepStratum(label: "all four quadrants, ordinary") {
					[$0.scientific(-3, 3, sign: .either), $0.scientific(-3, 3, sign: .either)]
				},
				SweepStratum(label: "ratios from 1e-12000 to 1e12000") {
					[$0.scientific(-6000, 6000, sign: .either), $0.scientific(-6000, 6000, sign: .either)]
				},
				SweepStratum(label: "same magnitude") {
					[$0.scientific(0, 0, sign: .either), $0.scientific(0, 0, sign: .either)]
				},
				SweepStratum(label: "y beside x") { draws in
					let x = draws.scientific(-5, 5, sign: .either)
					return [draws.near(x, sign: .positive), x]
				},
				SweepStratum(label: "y tiny, x ordinary") {
					[$0.scientific(-6170, -100, sign: .either), $0.scientific(0, 3, sign: .either)]
				},
				SweepStratum(label: "y ordinary, x tiny") {
					[$0.scientific(0, 3, sign: .either), $0.scientific(-6170, -100, sign: .either)]
				},
				SweepStratum(label: "short decimals") {
					[$0.scientific(-2, 2, sign: .either, significantDigits: nil),
					 $0.scientific(-2, 2, sign: .either, significantDigits: nil)]
				}
			]
		case "gamma":
			return gammaStrata(logarithm: false)
		case "logGamma":
			return gammaStrata(logarithm: true)
		default:
			return []
		}
	}

	/// π/2 to 34 digits.
	private static let halfPiNumeral = "1.570796326794896619231321691639751"
	/// π/4 to 34 digits.
	private static let quarterPiNumeral = "0.7853981633974483096156608458198757"

	/// The regions shared by `sin`, `cos` and `tan`: the thresholds of the method are the
	/// reduction's cut-off at 0.5, the odd multiples of π/4 where the nearest quarter turn
	/// changes, and the multiples of π/2 where the reduced value loses its digits.
	private static func circularStrata() -> [SweepStratum] {
		[
			SweepStratum(label: "|x| < 1e-20, down to 1e-6170") { [$0.scientific(-6170, -20, sign: .either)] },
			SweepStratum(label: "|x| < 0.5") { [$0.scientific(-20, -1, sign: .either)] },
			SweepStratum(label: "0.5 <= |x| < 10") { [$0.uniform("0.5", "10", sign: .either)] },
			SweepStratum(label: "10 <= |x| < 1e6") { [$0.scientific(1, 5, sign: .either)] },
			SweepStratum(label: "1e6 <= |x| < 1e300") { [$0.scientific(6, 299, sign: .either)] },
			SweepStratum(label: "1e300 <= |x| up to 9.99e6144") { [$0.scientific(300, 6144, sign: .either)] },
			SweepStratum(label: "short decimals") { [$0.scientific(-2, 3, sign: .either, significantDigits: nil)] },
			SweepStratum(label: "beside 0.5, where the reduction starts") { [$0.near("0.5")] },
			SweepStratum(label: "beside an odd multiple of pi/4") {
				[$0.besideMultiple(of: quarterPiNumeral, k: 1...999, odd: true)]
			},
			SweepStratum(label: "beside a multiple of pi/2, k up to 1000") {
				[$0.besideMultiple(of: halfPiNumeral, k: 1...1000)]
			},
			SweepStratum(label: "beside a multiple of pi/2, k up to 1e8") {
				[$0.besideMultiple(of: halfPiNumeral, k: 1...100_000_000)]
			}
		]
	}

	/// The regions shared by `gamma` and `logGamma`, and those only `logGamma` has.
	private static func gammaStrata(logarithm: Bool) -> [SweepStratum] {
		var strata: [SweepStratum] = [
			SweepStratum(label: "0 <= x < 1") { [$0.uniform("0", "1")] },
			SweepStratum(label: "1 <= x < 80") { [$0.uniform("1", "80")] },
			SweepStratum(label: "-1 <= x < 0") { [$0.uniform("-1", "0")] },
			SweepStratum(label: "-80 <= x < 0") { [$0.uniform("-80", "0")] },
			SweepStratum(label: "-2200 <= x < -80") { [$0.uniform("-2200", "-80")] },
			SweepStratum(label: "|x| down to 1e-6143") { [$0.scientific(-6143, -1, sign: .positive)] },
			SweepStratum(label: "beside a negative integer, 1e-33 to 9e-2") { draws in
				let n = draws.integer(in: 1...2100)
				return [draws.beside("-\(n)", kLow: 2, kHigh: 33)]
			},
			SweepStratum(label: "beside 1") { [$0.beside("1", kLow: 2, kHigh: 33)] },
			SweepStratum(label: "beside 2") { [$0.beside("2", kLow: 2, kHigh: 33)] },
			SweepStratum(label: "-3 <= x < 3") { [$0.uniform("-0.999", "3")] },
			SweepStratum(label: "3 <= x < 200") { [$0.uniform("3", "200")] },
			SweepStratum(label: "either side of 80") { [$0.uniform("79.9", "80.1")] },
			SweepStratum(label: "beside 80, either sign") { [$0.near("80")] },
			SweepStratum(label: "integers 1 to 220") { [String($0.integer(in: 1...220))] },
			SweepStratum(label: "half-integers") { [String($0.integer(in: 1...400)) + ".5"] }
		]
		if logarithm {
			strata += [
				SweepStratum(label: "200 <= x < 5000") { [$0.uniform("200", "5000")] },
				SweepStratum(label: "1e3 <= x < 1e6140") { [$0.scientific(3, 6139, sign: .positive)] },
				SweepStratum(label: "2124 <= x < 1e6") { [$0.uniform("2124", "1000000")] },
				SweepStratum(label: "-6000 <= x < 0") { [$0.uniform("-6000", "0")] },
				SweepStratum(label: "1e40 <= x < 1e61") { [$0.scientific(40, 60, sign: .positive)] },
				SweepStratum(label: "-3 <= x < -2") { [$0.uniform("-3", "-2")] },
				SweepStratum(label: "beside a zero of log |gamma| below 0") { draws in
					let root = draws.pick(logGammaNegativeRoots)
					return [draws.beside(root, kLow: 0, kHigh: 36)]
				}
			]
		} else {
			strata += [
				SweepStratum(label: "80 <= x < 2124.6, toward overflow") { [$0.uniform("80", "2124.6")] },
				SweepStratum(label: "2124.4 <= x < 2124.7, at the overflow edge") { [$0.uniform("2124.4", "2124.7")] },
				SweepStratum(label: "-5100 <= x < -2100, toward underflow") { [$0.uniform("-5100", "-2100")] }
			]
		}
		return strata
	}

	/// Draws `count` cases for `function` and evaluates each, as `function argument... result`
	/// lines.
	///
	/// Case `i` comes from stratum `i mod strata.count`, so each region gets an equal share.
	///
	/// - Parameters:
	///   - function: One of ``functionNames``.
	///   - seed: The master seed.
	///   - count: The number of cases.
	/// - Returns: One line per case, or `nil` if the function is unknown.
	static func lines(function: String, seed: UInt64, count: Int) -> [String]? {
		let regions = strata(for: function)
		guard !regions.isEmpty else { return nil }
		var draws = SweepDraws(seed: seed, label: function)
		var lines: [String] = []
		lines.reserveCapacity(max(count, 0))
		for index in 0..<max(count, 0) {
			let region = regions[index % regions.count]
			let arguments = region.draw(&draws)
			guard let result = evaluate(function: function, arguments: arguments) else { return nil }
			lines.append(([function] + arguments + [result]).joined(separator: " "))
		}
		return lines
	}

	/// The function's value at the arguments, as the type prints it, or `nil` if the name or
	/// the arguments are not valid.
	static func evaluate(function: String, arguments: [String]) -> String? {
		guard arguments.count == arity(of: function), let first = arguments.first,
			let x = RealDecimal128(first) else { return nil }
		let result: RealDecimal128
		switch function {
		case "exp": result = RealDecimal128.exp(x)
		case "expMinusOne": result = RealDecimal128.expMinusOne(x)
		case "log": result = RealDecimal128.log(x)
		case "logOnePlus": result = RealDecimal128.log(onePlus: x)
		case "log10": result = RealDecimal128.log10(x)
		case "log2": result = RealDecimal128.log2(x)
		case "exp10": result = RealDecimal128.exp10(x)
		case "sinh": result = RealDecimal128.sinh(x)
		case "cosh": result = RealDecimal128.cosh(x)
		case "tanh": result = RealDecimal128.tanh(x)
		case "asinh": result = RealDecimal128.asinh(x)
		case "acosh": result = RealDecimal128.acosh(x)
		case "atanh": result = RealDecimal128.atanh(x)
		case "exp2": result = RealDecimal128.exp2(x)
		case "sin": result = RealDecimal128.sin(x)
		case "cos": result = RealDecimal128.cos(x)
		case "tan": result = RealDecimal128.tan(x)
		case "asin": result = RealDecimal128.asin(x)
		case "acos": result = RealDecimal128.acos(x)
		case "atan": result = RealDecimal128.atan(x)
		case "atan2":
			// The first argument is the y coordinate, the second the x coordinate.
			guard let horizontal = RealDecimal128(arguments[1]) else { return nil }
			result = RealDecimal128.atan2(y: x, x: horizontal)
		case "erf": result = RealDecimal128.erf(x)
		case "erfc": result = RealDecimal128.erfc(x)
		case "gamma": result = RealDecimal128.gamma(x)
		case "logGamma": result = RealDecimal128.logGamma(x)
		case "pow":
			guard let y = RealDecimal128(arguments[1]) else { return nil }
			result = RealDecimal128.pow(x, y)
		case "wholePower":
			guard let n = Int(arguments[1]) else { return nil }
			result = RealDecimal128.pow(x, n)
		case "root":
			guard let n = Int(arguments[1]) else { return nil }
			result = RealDecimal128.root(x, n)
		default:
			return nil
		}
		return result.description
	}
}
