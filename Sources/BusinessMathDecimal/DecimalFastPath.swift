import DecimalCore

/// The fast paths of `RealDecimal128`: a function computed in ``Float192`` and returned only when its
/// error bound proves the 34-digit rounding (``ZivRounding``), and `nil` otherwise.
///
/// A `nil` is not a failure: it means "the reference path answers", and the reference path is ``Wide``,
/// 100 digits. A fast result is therefore the correctly rounded one whenever the bound stated on its
/// function holds, and the bounds are derived in `Float192Functions.swift` and on each function here.
///
/// The type is `package`, not `internal`, so that `decimal-sweep ziv` (a release build, which cannot use
/// `@testable`) can print each stage: the raw estimate, the rounding decision and the reference value.
/// It is not part of the library's public API.
@available(anyAppleOS 26.0, *)
package enum DecimalFastPath {

	/// The functions that have a fast path.
	package enum Function: String, CaseIterable, Sendable {
		/// `e^x`.
		case exp
		/// The natural logarithm.
		case log
		/// The logarithm of the gamma function, for a positive argument.
		case logGamma
		/// The error function, below 6 in magnitude.
		case erf
		/// The complementary error function, below 6 in magnitude.
		case erfc
		/// The sine, below 2^40 in magnitude (added 2026-12-29; `Float192Trigonometry.swift`).
		case sin
		/// The cosine, below 2^40 in magnitude.
		case cos
		/// The tangent, below 2^40 in magnitude.
		case tan
		/// The inverse tangent.
		case atan
		/// The gamma function, positive arguments below 2,200 that are not whole numbers below 200 (added 2026-12-29;
		/// `exp(logΓ)` from ``Float192Math``).
		case gamma
	}

	/// A computed value, the power of ten taken out of it, and what is proved about its error.
	package struct Estimate: Sendable {
		/// The value, before the decimal shift.
		var value: Float192
		/// The bound on its distance from the exact result.
		var bound: ZivRounding.Bound
		/// The exact result is the estimated quantity times `10^decimalShift`.
		var decimalShift: Int

		/// One line for a sweep: the sign, the binary exponent, the three significand words in
		/// hexadecimal, the decimal shift, then `R β` for a relative bound `2^-β` or `A ρ` for an
		/// absolute bound `2^ρ`. The value is `±(words / 2^192)·2^exponent·10^shift`.
		package var text: String {
			let sign: String = value.negative ? "-" : "+"
			let words: String = [value.high, value.middle, value.low].map { String($0, radix: 16) }.joined(separator: " ")
			let proof: String
			switch bound {
			case .relative(let bits): proof = "R \(bits)"
			case .absolute(let exponent): proof = "A \(exponent)"
			}
			return "\(sign) \(value.exponent) \(words) \(decimalShift) \(proof)"
		}
	}

	// MARK: Estimates

	/// `10^-40`: below it in magnitude, `e^x` is 1 to 34 digits (see `DecimalMath.expReference`).
	static let expTiny: Decimal128 = DecimalMath.scaled(1, -40)
	/// `2^-8`, exactly: the largest `|x − 1|` whose logarithm is taken straight from the series.
	static let logDirect: Decimal128 = DecimalMath.scaled(390_625, -8)

	/// `e^x` for a finite `x` with `10^-40 ≤ |x| < 16384`, as `value × 10^shift`.
	///
	/// **Bound.** Relative `2^-181` for `|x| < 128`, and `2^-175` up to 16384.
	///
	/// With `u = 2^-191`: `x̂` is within `2u|x|` of `x` (``ZivRounding/float(_:)``). `K = round(x / ln 10)`
	/// is chosen from a `Double`, and the code then requires `|t| < 2` for `t = x̂ − K·ln 10`, so whatever
	/// `K` was chosen, `|K|·ln 10 ≤ |x| + 2`. `K·ln 10` is the table constant times a whole number, off by
	/// at most `1.5002u·(|x| + 2)`, and the subtraction is rounded, `u·|t| ≤ 2u`. So `t` is within
	/// `u·(3.5002|x| + 5.01)` of `x − K·ln 10`. Then ``Float192Math/exponential(_:)`` with `|k| ≤ 3` adds
	/// `(164 + 3.12)u`. In all the relative error is at most `u·(3.5002|x| + 172.2)`: `620.3u = 2^-181.7`
	/// below 128, `57519.5u = 2^-175.2` below 16384. The second figure is 0.19 bit under the declared
	/// `2^-175` (the largest error measured is a fifth of the bound), so a change to the reduction has to
	/// redo this sum before it keeps the declaration.
	static func exponentialEstimate(_ x: Decimal128) -> Estimate? {
		guard x.magnitude >= expTiny, let argument = ZivRounding.float(x), argument.exponent <= 14 else { return nil }
		let estimate: Double = (argument.approximation * Float192Math.inverseLn10).rounded()
		guard let power = Int(exactly: estimate) else { return nil }
		var reduced: Float192 = argument
		if power != 0 { reduced = argument.subtracting(Float192Math.signedMultiple(Float192Constants.ln10, power)) }
		guard reduced.isZero || reduced.exponent <= 1, let value = Float192Math.exponential(reduced) else { return nil }
		let bits: Int = argument.exponent <= 7 ? 181 : 175
		return Estimate(value: value, bound: .relative(bits: bits), decimalShift: power)
	}

	/// `ln x` for a positive finite `x` other than 1.
	///
	/// `x = m × 10^E` with `m` in `(1/√10, √10]`, exactly (a change of decimal exponent).
	///
	/// **Bounds**, with `u = 2^-191`:
	///
	/// - `E = 0` and `|m − 1| ≤ 2^-8`: `d = m − 1` is formed exactly in decimal (the code checks the
	///   subtraction was exact), converted (`2u`), and the result is `d̂·P(d̂)`. The conversion moves the
	///   logarithm by at most `2.01u|d|` and the series adds `2.55u|d|`: relative `4.6u/0.996 < 2^-188`.
	/// - `E = 0` otherwise: `m̂` is within `2u`, which moves `ln` by `2u`; ``Float192Math/logarithm(_:)``
	///   with `|k| ≤ 2` adds `8u`. Absolute `10.01u < 2^-187`.
	/// - `E ≠ 0`: the same `10.01u`; `E·ln 10` is off by `1.5u·|E|·ln 10 = 3.4543u|E|`; and the sum
	///   rounds, `u·(2.3026|E| + 1.16)`. With `|E| ≤ 6300`: `36281u < 2^-175`, absolute, on a result of
	///   magnitude at least 1.15.
	static func logarithmEstimate(_ x: Decimal128) -> Estimate? {
		guard x.isFinite, !x.isZero, x.sign == .plus else { return nil }
		let parts = DecimalMath.centred(x)
		if parts.exponent == 0 {
			var flags: DecimalFloatingPointStatusFlags = []
			let difference: Decimal128 = parts.mantissa.subtracting(1, &flags)
			guard !flags.contains(.inexact), !difference.isZero else { return nil }
			if difference.magnitude <= logDirect {
				guard let small = ZivRounding.float(difference),
					  let value = Float192Math.logOnePlusSmall(small) else { return nil }
				return Estimate(value: value, bound: .relative(bits: 188), decimalShift: 0)
			}
		}
		guard let mantissa = ZivRounding.float(parts.mantissa),
			  let logMantissa = Float192Math.logarithm(mantissa) else { return nil }
		if parts.exponent == 0 {
			return Estimate(value: logMantissa.value, bound: .absolute(exponent: -187), decimalShift: 0)
		}
		guard parts.exponent.magnitude <= 6_300 else { return nil }
		let decades: Float192 = Float192Math.signedMultiple(Float192Constants.ln10, parts.exponent)
		return Estimate(value: decades.adding(logMantissa.value), bound: .absolute(exponent: -175), decimalShift: 0)
	}

	/// `log Γ(x)` for a positive finite `x` in the range of ``Float192Math/logGamma(_:)``, other than 1
	/// and 2, where the result is exactly zero.
	static func logGammaEstimate(_ x: Decimal128) -> Estimate? {
		guard x.isFinite, x.sign == .plus, x != 1, x != 2, let argument = ZivRounding.float(x),
			  let result = Float192Math.logGamma(argument) else { return nil }
		return Estimate(value: result.value, bound: result.bound, decimalShift: 0)
	}

	/// `Γ(x)` as `e^(log Γ(x))`, with a decimal shift taken out, for the arguments
	/// ``DecimalMath/gammaTakesShiftedPath(_:)`` admits; `nil` elsewhere or wherever a component declines.
	///
	/// `L̂` is ``Float192Math/logGamma(_:)`` at `x̂` with its own proved bound (absolute `2^-178` below 48, relative
	/// `2^-186` from 48). With `p = round(L̂/ln 10)` (a `Double`; any nearby whole number serves) and
	/// `R = L̂ − p·ln 10` in ``Float192``, the value is ``Float192Math/exponential(_:)`` of `R`, times `10^p` exactly.
	/// Bound: relative `2^-177` below 48, `2^-172` from 48 (GAMMA_FAST_PATH.md). Any other bound from `logGamma`
	/// returns `nil`.
	static func gammaEstimate(_ x: Decimal128) -> Estimate? {
		guard DecimalMath.gammaTakesShiftedPath(x), let argument = ZivRounding.float(x),
			  let logarithm = Float192Math.logGamma(argument) else { return nil }
		let bits: Int
		switch logarithm.bound {
		case .absolute(exponent: -178): bits = 177
		case .relative(bits: 186): bits = 172
		default: return nil
		}
		let power: Double = (logarithm.value.approximation * Float192Math.inverseLn10).rounded()
		guard let p = Int(exactly: power), p.magnitude <= 6_200 else { return nil }
		var reduced: Float192 = logarithm.value
		if p != 0 { reduced = logarithm.value.subtracting(Float192Math.signedMultiple(Float192Constants.ln10, p)) }
		guard reduced.isZero || reduced.exponent <= 1, let value = Float192Math.exponential(reduced) else { return nil }
		return Estimate(value: value, bound: .relative(bits: bits), decimalShift: p)
	}

	/// `erf(x)` for `0 < |x| < 6`: relative `2^-179` (``Float192Math/errorFunction(_:)``; the function is odd).
	static func errorFunctionEstimate(_ x: Decimal128) -> Estimate? {
		guard let argument = ZivRounding.float(x),
			  let magnitude = Float192Math.errorFunction(argument.magnitude) else { return nil }
		let value: Float192 = argument.negative ? magnitude.negated : magnitude
		return Estimate(value: value, bound: .relative(bits: 179), decimalShift: 0)
	}

	/// `erfc(x) = 1 − erf(x)` for `0 < |x| < 6`: absolute `2^-178`.
	///
	/// `erf` is within `2^-179` of itself in relative terms and at most 1, so `2^-179` absolute; the
	/// subtraction from one rounds, at most `2u` on a result below 2. `2^-179 + 2^-190 < 2^-178`. For a
	/// positive `x` the difference cancels (to `2e-17` at 6), and the absolute form of the bound sends
	/// the arguments it cannot decide to the reference path.
	static func complementaryErrorFunctionEstimate(_ x: Decimal128) -> Estimate? {
		guard let argument = ZivRounding.float(x),
			  let magnitude = Float192Math.errorFunction(argument.magnitude) else { return nil }
		let signed: Float192 = argument.negative ? magnitude.negated : magnitude
		return Estimate(value: Float192.one.subtracting(signed), bound: .absolute(exponent: -178), decimalShift: 0)
	}

	// MARK: The package surface

	/// The fast estimate of `function` at `x`, or `nil` where the fast path does not apply.
	package static func estimate(_ function: Function, _ x: Decimal128) -> Estimate? {
		switch function {
		case .exp: return exponentialEstimate(x)
		case .log: return logarithmEstimate(x)
		case .logGamma: return logGammaEstimate(x)
		case .erf: return errorFunctionEstimate(x)
		case .erfc: return complementaryErrorFunctionEstimate(x)
		case .sin: return sineEstimate(x)
		case .cos: return cosineEstimate(x)
		case .tan: return tangentEstimate(x)
		case .atan: return arctangentEstimate(x)
		case .gamma: return gammaEstimate(x)
		}
	}

	/// The rounding of an estimate if its bound proves it, and the half-width of the undecided window in
	/// units of `2^-64` of a last place (``ZivRounding/Decision``).
	///
	/// - Parameters:
	///   - estimate: The estimate to round.
	///   - extra: Bits by which to weaken the bound; zero in production.
	package static func rounded(_ estimate: Estimate, widenedBy extra: Int = 0) -> (value: Decimal128?, units: UInt64) {
		let decision = ZivRounding.decide(
			estimate.value, bound: estimate.bound, decimalShift: estimate.decimalShift, widenedBy: extra)
		return (decision.value, decision.units)
	}

	/// The correctly rounded value of `function` at `x` from the fast path, or `nil` if the reference
	/// path has to answer.
	package static func value(_ function: Function, _ x: Decimal128) -> Decimal128? {
		guard let estimate = estimate(function, x) else { return nil }
		guard let result = ZivRounding.round(estimate.value, bound: estimate.bound, decimalShift: estimate.decimalShift) else {
			return nil
		}
		// A sine or cosine that rounds to ±1 is left to the reference path. Where the reference's cosine series stops
		// before its first term (the argument, or the reduced one, below about 1e-51), its sum is the exact Wide one, and
		// it returns 1 with exponent 0, not the 34-digit 1.000…000 that every decided result carries: the same value in a
		// different encoding. Declining every ±1 covers that case, since a series that stops there rounds to ±1, and costs
		// only arguments within about 1e-17 of where sine or cosine is ±1 (TRIG_FAST_PATH.md, section 5).
		if function == .sin || function == .cos, result.magnitude == 1 { return nil }
		// A gamma whose 34-digit coefficient ends in a zero is left to the reference path. That value has a shorter
		// encoding too, and a ``Wide`` result with fewer than 34 digits rounds to that shorter one. Every encoding the
		// reference can return for a value that has a 34-digit coefficient ending in a nonzero digit is that coefficient,
		// so declining these is complete whatever the reference computes (GAMMA_FAST_PATH.md, section 4). It costs about one
		// argument in ten.
		if function == .gamma, result.significandBitPattern % 10 == 0 { return nil }
		return result
	}

	/// The reference path: the function with no fast path, computed in ``Wide``, 100 digits, and rounded once.
	package static func reference(_ function: Function, _ x: Decimal128) -> Decimal128 {
		switch function {
		case .exp: return DecimalMath.expReference(x)
		case .log: return DecimalMath.logReference(x)
		case .logGamma: return DecimalMath.logGamma(x)
		case .erf: return DecimalMath.erf(x)
		case .erfc: return DecimalMath.erfc(x)
		case .sin: return DecimalMath.sinReference(x)
		case .cos: return DecimalMath.cosReference(x)
		case .tan: return DecimalMath.tanReference(x)
		case .atan: return DecimalMath.atanReference(x)
		case .gamma: return DecimalMath.gammaReference(x)
		}
	}

	/// What the public function returned before the fast paths: the 38-digit fixed-point `exp` and `log`
	/// (within one unit, not correctly rounded), and the reference path for the others.
	package static func previous(_ function: Function, _ x: Decimal128) -> Decimal128 {
		switch function {
		case .exp: return DecimalMath.exp(x)
		case .log: return DecimalMath.log(x)
		case .logGamma, .erf, .erfc, .sin, .cos, .tan, .atan, .gamma: return reference(function, x)
		}
	}
}

@available(anyAppleOS 26.0, *)
extension DecimalMath {

	/// One, with a 34-digit coefficient: the form every rounded result takes.
	static let oneRounded: Decimal128 = Decimal128(
		sign: .plus, exponentBitPattern: UInt(ZivRounding.exponentBias - 33), significandBitPattern: ZivRounding.tenTo33)

	/// `e^x` without the fast path: the special cases and thresholds of ``exp(_:)``, then ``Wide``, 100
	/// digits, rounded once. This is the reference for `exp`; overflow and underflow inside the thresholds
	/// are the rounding's own.
	///
	/// One case is added to those of ``exp(_:)``: for `|x| < 10^-40`, `|e^x − 1| < 2·10^-40`, far inside
	/// half a last place of 1 on either side (`5·10^-34` above, `5·10^-35` below), so the result is 1.
	///
	/// `e^x` is transcendental for every other decimal `x` (Lindemann), so it is never a 34-digit number
	/// or the midpoint of two, and the single rounding at 100 digits is wrong only if the value lies
	/// within about `10^-97` (relative) of such a point.
	static func expReference(_ x: Decimal128) -> Decimal128 {
		if let special = expSpecialCase(x) { return special }
		guard let wide = Wide(x), let value = Wide.exp(wide) else { return Decimal128.nan }
		return value.decimal128()
	}

	/// The results of `e^x` that need no computation, or `nil`.
	static func expSpecialCase(_ x: Decimal128) -> Decimal128? {
		if x.isNaN { return Decimal128.nan }
		if x.isInfinite { return x.sign == .minus ? 0 : Decimal128.infinity }
		if x.isZero { return 1 }
		if x > 14_150 { return Decimal128.infinity }
		if x < -14_222 { return 0 }
		if x.magnitude < DecimalFastPath.expTiny { return oneRounded }
		return nil
	}

	/// `10^-3`: at or below it in magnitude, the reference takes `ln(1 + d)` from its series.
	static let logSeriesLimit: Decimal128 = scaled(1, -3)

	/// `ln(1 + d)` for `0 < |d| ≤ 10^-3` by its Taylor series `d − d²/2 + d³/3 − …` in ``Wide``.
	///
	/// ``Wide/ln(_:)`` is accurate to about `10^-100` in absolute terms, which is `10^-67` of a result
	/// near `10^-33`: not enough where the 34-digit rounding is settled far down, as it is at
	/// `1 ± 10^-33` (the second term is exactly half a last place, and the third, `10^-66` of the
	/// result, breaks the tie). The series is a sum of floating-point terms led by `d` itself, so it
	/// keeps its relative accuracy however small `d` is: about 35 terms, each rounded at 100 digits.
	static func logOnePlusSeries(_ d: Wide) -> Wide {
		var power: Wide = d
		var sum: Wide = d
		var n: UInt32 = 2
		while n < 200 {
			power = power * d
			let term: Wide = power.divided(bySmall: n)
			if term.isZero || term.topExponent < sum.topExponent - (Wide.precision + 3) { break }
			sum = n % 2 == 0 ? sum - term : sum + term
			n += 1
		}
		return sum
	}

	/// `ln x` without the fast path: the special cases of ``log(_:)``, then ``Wide``, 100 digits,
	/// rounded once. This is the reference for `log`.
	///
	/// Within `10^-3` of one the logarithm comes from ``logOnePlusSeries(_:)`` on `x − 1`, which is exact
	/// in decimal there; elsewhere from ``Wide/ln(_:)``, whose absolute `10^-100` is then at least 96
	/// digits of the result.
	static func logReference(_ x: Decimal128) -> Decimal128 {
		if x.isNaN || x.isZero || x.sign == .minus || x.isInfinite || x == 1 { return log(x) }
		var flags: DecimalFloatingPointStatusFlags = []
		let difference: Decimal128 = x.subtracting(1, &flags)
		if !flags.contains(.inexact), difference.magnitude <= logSeriesLimit, let small = Wide(difference) {
			return logOnePlusSeries(small).decimal128()
		}
		guard let wide = Wide(x), let value = Wide.ln(wide) else { return Decimal128.nan }
		return value.decimal128()
	}

	/// `e^x`, correctly rounded: the fast path where it proves its rounding, ``expReference(_:)`` otherwise.
	static func expCorrectlyRounded(_ x: Decimal128) -> Decimal128 {
		if let special = expSpecialCase(x) { return special }
		if let fast = DecimalFastPath.value(.exp, x) { return fast }
		return expReference(x)
	}

	/// The natural logarithm, correctly rounded: the fast path where it proves its rounding,
	/// ``logReference(_:)`` otherwise. The special cases, and `log 1`, are those of ``log(_:)``.
	static func logCorrectlyRounded(_ x: Decimal128) -> Decimal128 {
		if x.isNaN || x.isZero || x.sign == .minus || x.isInfinite || x == 1 { return log(x) }
		if let fast = DecimalFastPath.value(.log, x) { return fast }
		return logReference(x)
	}
}
