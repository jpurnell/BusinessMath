import DecimalCore

/// The fast path of `sin`, `cos` and `tan`: the function computed in ``Float192`` with a proved error bound, returned
/// only if ``ZivRounding`` shows the bound fixes its rounding to 34 digits. Otherwise the ``Wide`` path answers, as before.
///
/// The derivation of every bound below is in
/// `Scripts/reference-fixtures/evidence/2026-12-29_decimal_measure/TRIG_FAST_PATH.md`. It uses only the contract of
/// ``Float192`` (each operation exact, then rounded toward zero, error below `u = 2^-191`), the documented error of
/// ``ZivRounding/float(_:)`` (`2u`), the table constants' `u/2`, and the facts that
/// `generate_float192_constants.py --check` asserts (truncation and Horner bounds of the two series). In outline:
///
/// - **Domain.** `|x|` converts to ``Float192`` (decimal exponent within the table, ±150) and is below `2^40`. Anything
///   else returns `nil`, and the ``Wide`` path, which reduces with up to 6,900 digits of 2/π, answers.
/// - **Reduction.** `k = round(x·2/π)` from a `Double` (any nearby whole number serves), `r = x − k·(π/2)` in
///   ``Float192``, and `|r| < 0.8` is required. For `k ≥ 1` the computed `r` is within `u·(3.5001|x| + 2.0003)` of the exact
///   `x − kπ/2`, an *absolute* error: near a multiple of π/2 the result is small and the bound, rounded by
///   ``ZivRounding/Bound/absolute(exponent:)``, widens by itself until the test declines.
/// - **Series.** `sin r = r·S(r²)` (22 terms) and `cos r = C(r²)` (23 terms) by Horner's rule: within `3.24u` relative and `3.072u` absolute.
/// - **Bounds.** For `k = 0` (no reduction): relative `2^-188` for `sin` and `cos`, `2^-186` for `tan`. For `k ≥ 1`:
///   absolute `2^(e' − 188)` for `sin` and `cos`, with `e' = max(e, 1)` and `e` the binary exponent of `|x|`; for `tan`, a
///   relative bound formed from the two absolute ones and the computed sine and cosine (see ``tangentEstimate(_:)``).
@available(anyAppleOS 26.0, *)
extension DecimalFastPath {

	/// The largest binary exponent of `|x|` the fast path reduces: `|x| < 2^40`.
	static let trigonometricExponentLimit: Int = 40

	/// The bound on the computed reduced argument, `|r̂| < 0.8`, as a ``Float192`` no larger than 0.8 (4/5 rounded toward
	/// zero), so `|r̂|` below it is below 0.8.
	static let reducedArgumentLimit: Float192 = Float192(UInt64(4)).divided(bySmall: 5)

	/// `|x|` reduced: `r̂`, the quadrant `k mod 4`, whether a multiple was taken out (`k ≥ 1`), and `e' = max(e, 1)`.
	struct TrigonometricReduction {
		var remainder: Float192
		var quadrant: Int
		var reduced: Bool
		var exponent: Int
	}

	/// The reduction of `|x|`, or `nil` outside the domain.
	static func trigonometricReduction(_ x: Decimal128) -> TrigonometricReduction? {
		guard let argument = ZivRounding.float(x.magnitude), argument.exponent <= trigonometricExponentLimit else { return nil }
		let estimate: Double = (argument.approximation * 0.6366197723675814).rounded()
		guard let k = UInt64(exactly: estimate) else { return nil }
		var remainder: Float192 = argument
		if k != 0 { remainder = argument.subtracting(Float192Constants.halfPi.multiplied(bySmall: k)) }
		guard !remainder.magnitudeIsAtLeast(reducedArgumentLimit) else { return nil }
		return TrigonometricReduction(remainder: remainder, quadrant: Int(k % 4), reduced: k != 0,
									  exponent: Swift.max(argument.exponent, 1))
	}

	/// `sin r̂` by its series.
	static func sineOfReduced(_ r: Float192) -> Float192 {
		let square: Float192 = r.multiplied(by: r)
		return r.multiplied(by: Float192Math.polynomial(Float192Constants.sineSeries, at: square))
	}

	/// `cos r̂` by its series.
	static func cosineOfReduced(_ r: Float192) -> Float192 {
		let square: Float192 = r.multiplied(by: r)
		return Float192Math.polynomial(Float192Constants.cosineSeries, at: square)
	}

	/// The bound of a sine or cosine estimate: relative `2^-188` unreduced, absolute `2^(e' − 188)` reduced.
	static func sineCosineBound(_ reduction: TrigonometricReduction) -> ZivRounding.Bound {
		reduction.reduced ? .absolute(exponent: reduction.exponent - 188) : .relative(bits: 188)
	}

	/// `sin x` with its bound, or `nil` outside the domain.
	static func sineEstimate(_ x: Decimal128) -> Estimate? {
		guard let reduction = trigonometricReduction(x) else { return nil }
		let r: Float192 = reduction.remainder
		// sin(kπ/2 + r): sin r, cos r, −sin r, −cos r by quadrant; then the sign of x.
		var value: Float192 = reduction.quadrant % 2 == 0 ? sineOfReduced(r) : cosineOfReduced(r)
		if reduction.quadrant >= 2 { value = value.negated }
		if x.sign == .minus { value = value.negated }
		return Estimate(value: value, bound: sineCosineBound(reduction), decimalShift: 0)
	}

	/// `cos x` with its bound, or `nil` outside the domain.
	static func cosineEstimate(_ x: Decimal128) -> Estimate? {
		guard let reduction = trigonometricReduction(x) else { return nil }
		let r: Float192 = reduction.remainder
		// cos(kπ/2 + r): cos r, −sin r, −cos r, sin r by quadrant; cosine is even.
		var value: Float192 = reduction.quadrant % 2 == 0 ? cosineOfReduced(r) : sineOfReduced(r)
		if reduction.quadrant == 1 || reduction.quadrant == 2 { value = value.negated }
		return Estimate(value: value, bound: sineCosineBound(reduction), decimalShift: 0)
	}

	/// `tan x` with its bound, or `nil` outside the domain or where the bound would be too weak to use.
	///
	/// `tan(kπ/2 + r)` is `sin r / cos r` for even `k` and `−cos r / sin r` for odd. Unreduced, the relative bound is
	/// `2^-186`. Reduced, each of `ŝ`, `ĉ` is within `A = 2^(e' − 188)` of the exact `sin r`, `cos r`; with `m` the smaller
	/// of their binary exponents, the quotient is within `2^-(185 + m − e')` relative, provided `A ≤ 2^(m − 11)`, which
	/// is checked (TRIG_FAST_PATH.md, section 6).
	static func tangentEstimate(_ x: Decimal128) -> Estimate? {
		guard let reduction = trigonometricReduction(x) else { return nil }
		let r: Float192 = reduction.remainder
		let sine: Float192 = sineOfReduced(r)
		let cosine: Float192 = cosineOfReduced(r)
		guard !sine.isZero, !cosine.isZero else { return nil }
		let odd: Bool = reduction.quadrant % 2 == 1
		var value: Float192 = odd ? cosine.multiplied(by: sine.reciprocal()).negated : sine.multiplied(by: cosine.reciprocal())
		if x.sign == .minus { value = value.negated }
		guard reduction.reduced else { return Estimate(value: value, bound: .relative(bits: 186), decimalShift: 0) }
		let smaller: Int = Swift.min(sine.exponent, cosine.exponent)
		guard reduction.exponent - 188 <= smaller - 11 else { return nil }
		return Estimate(value: value, bound: .relative(bits: 185 + smaller - reduction.exponent), decimalShift: 0)
	}

	// MARK: atan

	/// `atan x` with its bound, or `nil` where `|x|` does not convert to ``Float192``.
	///
	/// With `a = |x|` and `w = a` (if `â ≤ 1`) or `w = 1/â` (otherwise), `atan a = atan(c) + atan(z)` with `c = i/64`,
	/// `i = round(64w)`, `z = (w − c)/(1 + wc)` and `|z| < 2^-7` (checked), and for the inverted case `atan a = π/2 −
	/// (atan(c) + atan(z))`. Both identities hold for every `a > 0` and `c ≥ 0`, so which branch the computed `â` picks
	/// does not matter. `atan z = z·A(z²)` with 15 terms. Bound: relative `2^-188` where nothing is added (`i = 0`, not
	/// inverted), absolute `2^-186` otherwise (TRIG_FAST_PATH.md, section 9).
	static func arctangentEstimate(_ x: Decimal128) -> Estimate? {
		guard let argument = ZivRounding.float(x.magnitude) else { return nil }
		let one: Float192 = Float192.one
		let inverted: Bool = argument.magnitudeIsAtLeast(one) && argument != one
		let w: Float192 = inverted ? argument.reciprocal() : argument
		let scaled: Double = (w.approximation * 64).rounded()
		guard let step = Int(exactly: scaled) else { return nil }
		let i: Int = Swift.min(Swift.max(step, 0), 64)
		var z: Float192 = w
		if i != 0 {
			let c: Float192 = Float192(UInt64(i)).scaled(byPowerOfTwo: -6)
			let numerator: Float192 = w.subtracting(c)
			let denominator: Float192 = one.adding(w.multiplied(by: c))
			z = numerator.multiplied(by: denominator.reciprocal())
		}
		guard z.isZero || z.exponent <= -7 else { return nil }
		let series: Float192 = z.multiplied(by: Float192Math.polynomial(Float192Constants.arctangentSeries, at: z.multiplied(by: z)))
		var value: Float192 = i == 0 ? series : Float192Constants.arctangentTable[i].adding(series)
		if inverted { value = Float192Constants.halfPi.subtracting(value) }
		if x.sign == .minus { value = value.negated }
		let unreduced: Bool = i == 0 && !inverted
		return Estimate(value: value, bound: unreduced ? .relative(bits: 188) : .absolute(exponent: -186), decimalShift: 0)
	}
}
