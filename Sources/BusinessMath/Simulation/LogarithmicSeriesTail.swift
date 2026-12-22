//
//  LogarithmicSeriesTail.swift
//  BusinessMath
//
//  Created 2026-12-21. The upper tail of the logarithmic distribution at a count too large to sum, for a shape near one.
//

import Foundation
import Numerics

/// The exponential integral `E1(x) = ∫_x^∞ e^{-t}/t dt` for `x > 0`.
///
/// Euler's series `-γ - ln x - Σ (-x)^n / (n·n!)` for `x <= 1`, and the continued fraction `e^{-x} / (x + 1 - 1²/(x + 3 - 2²/(x + 5 - …)))`
/// (modified Lentz) above it. Nothing here is a ceiling: each loop ends on convergence or on a cap that reads as "not computed".
///
/// - Returns: `E1(x)`, or `nil` when `x` is not positive and finite or a series did not converge within its cap.
@usableFromInline
func exponentialIntegralE1<T: Real>(_ x: T) -> T? {
	guard x > 0, x.isFinite else { return nil }
	let tolerance: T = T.ulpOfOne
	let one: T = 1
	if x <= one {
		// γ to two Int64 pieces (36 digits): a decimal type has more than one piece's worth.
		let high: T = T(Int64(577_215_664_901_532_860)) / T(Int64(1_000_000_000_000_000_000))
		let low: T = T(Int64(606_512_090_082_402_431)) / (T(Int64(1_000_000_000_000_000_000)) * T(Int64(1_000_000_000_000_000_000)))
		let euler: T = high + low
		var term: T = 1
		var sum: T = 0
		var n = 1
		while n <= 200 {
			let ratio: T = -x / T(n)
			term = term * ratio
			let piece: T = term / T(n)
			sum = sum + piece
			if piece.magnitude <= tolerance * sum.magnitude { return -euler - T.log(x) - sum }
			n += 1
		}
		return nil
	}
	let tiny: T = T.leastNormalMagnitude
	var fraction: T = x + one
	var c: T = fraction
	var d: T = 0
	var n = 1
	while n <= 10_000 {
		let numerator: T = -T(n) * T(n)
		let denominator: T = x + T(2 * n + 1)
		d = denominator + numerator * d
		if d == 0 { d = tiny }
		d = 1 / d
		c = denominator + numerator / c
		if c == 0 { c = tiny }
		let change: T = c * d
		fraction = fraction * change
		if (change - one).magnitude <= tolerance { return T.exp(-x) / fraction }
		n += 1
	}
	return nil
}

extension DistributionLogarithmic {

	/// `P(X > count)` for a count too large to sum, by the Bernoulli expansion of `1/(1 - e^{-u})`.
	///
	/// With `p = e^{-s}` and `m = count + 1`, `Σ_{i >= m} p^i / i = ∫_s^∞ e^{-m u} / (1 - e^{-u}) du`, and
	/// `1/(1 - e^{-u}) = 1/u + 1/2 + u/12 - u³/720 + …`. Each power integrates to an incomplete gamma, `Γ(n, m·s) / m^n`: the
	/// first is `E1(m·s)` and the rest follow `Γ(n+1, x) = n·Γ(n, x) + xⁿ e^{-x}`. The series is asymptotic and its terms fall by a
	/// factor of about `1/(2π·m)` each, and the expansion in `u` converges as `(s/2π)^n`, so it is used for `p >= 0.99` (`s <= 0.0101`, a ratio of
	/// `1.6e-3` per order and `1e-33` after twelve): beyond the precision of any type here. For a smaller `p` the convergence is too slow
	/// and the continued fraction, which converges there, is used. This is the
	/// regime the continued fraction cannot reach (it converges only below `(m + 1)/(m + 2)`, which a shape near one exceeds
	/// until `m` is about `1/(1 - p)`), and where summing the series term by term costs `count` additions.
	///
	/// - Returns: The tail, or `nil` for a count below 1000 (summed instead) or when `E1` did not converge.
	@usableFromInline
	func largeCountTail(after count: Int) -> T? {
		guard count >= 1000, p >= T(99) / T(100) else { return nil }
		let m: T = T(count) + 1
		// `1 - p` is exact for `p >= 1/2`, so `s = -ln p` keeps the digits that set its scale.
		let complement: T = 1 - p
		let s: T = -T.log(onePlus: -complement)
		let x: T = m * s
		guard s > 0, x.isFinite, let leading = exponentialIntegralE1(x) else { return nil }
		let decay: T = T.exp(-x)
		if decay == 0 { return 0 }
		// β_n = B_n / n! for the even n kept, with their signs.
		let coefficients: [T] = [
			T(1) / T(12),
			-T(1) / T(720),
			T(1) / T(30_240),
			-T(1) / T(1_209_600),
			T(1) / T(47_900_160),
			-T(691) / T(Int64(1_307_674_368_000))
		]
		var sum: T = leading
		var gamma: T = leading           // Γ(n, x), starting at n = 0
		var power: T = 1                 // x^n
		var inverse: T = 1               // 1 / m^n
		var n = 0
		var nextEven = 0
		while n < 12 {
			let advanced: T = T(n) * gamma + power * decay
			gamma = advanced
			power = power * x
			inverse = inverse / m
			n += 1
			if n == 1 {
				sum = sum + gamma * inverse / 2
			} else if n.isMultiple(of: 2) {
				sum = sum + coefficients[nextEven] * gamma * inverse
				nextEven += 1
			}
		}
		return normaliser * sum
	}
}

/// `value` truncated toward zero as an `Int`, exact for every integer a `T` can hold and an `Int` can too.
///
/// ``truncatedInteger(of:)`` goes through a `Double` and is exact only to 2^53, which is where a `Double` stops holding every integer. A
/// `RealDecimal128` holds a count of `7e16` exactly, so this splits it in two halves of 32 bits, each far inside 2^53, and joins them
/// as integers.
///
/// - Returns: The integer part, or `nil` when `value` is not finite or its integer part is beyond `Int`.
@usableFromInline
func wideTruncatedInteger<T: Real>(of value: T) -> Int? {
	guard value.isFinite else { return nil }
	let whole: T = value.rounded(.towardZero)
	let radix: T = T(Int64(4_294_967_296))
	let high: T = (whole / radix).rounded(.towardZero)
	let low: T = whole - high * radix
	guard let upper = truncatedInteger(of: high), let lower = truncatedInteger(of: low) else { return nil }
	guard upper >= -(1 << 31), upper < (1 << 31) else { return nil }
	let (shifted, overflowed) = upper.multipliedReportingOverflow(by: 1 << 32)
	guard !overflowed else { return nil }
	let (joined, joinOverflow) = shifted.addingReportingOverflow(lower)
	guard !joinOverflow else { return nil }
	return joined
}
