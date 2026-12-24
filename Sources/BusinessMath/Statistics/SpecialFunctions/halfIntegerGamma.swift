//
//  halfIntegerGamma.swift
//  BusinessMath
//
//  Created 2026-12-23. Gamma functions and powers at whole numbers of halves, by products and a square root, for the step terms of
//  the non-central t's recurrences where a logarithm would be a large number.
//

import Foundation
import Numerics

/// `Γ(z)` for `z` a positive whole number of halves up to 8, by its product: `(z - 1)!` for a whole `z`, and
/// `√π · (1/2)(3/2)…(z - 1)` for a half-integer one. `nil` for any other `z`.
///
/// Every factor is exact, so the value is right to the roundings of at most seven multiplications and one square root.
func gammaOfHalfInteger<T: Real>(_ z: T) -> T? {
	let limit: T = 8
	guard z > T.zero, z <= limit, let whole = wholeNumberFloor(z) else { return nil }
	let fraction: T = z - T(whole)
	let half: T = T(1) / 2
	var product: T
	var factor: T
	if fraction == T.zero {
		product = 1
		factor = 1
		// (z - 1)! = 1 · 2 · … · (whole - 1).
		guard whole >= 2 else { return product }
		for _ in 1..<(whole - 1) {
			factor += 1
			product *= factor
		}
		return product
	}
	guard fraction == half else { return nil }
	product = T.sqrt(T.pi)
	factor = half
	for _ in 0..<whole {
		product *= factor
		factor += 1
	}
	return product
}

/// `Γ(z + 1/2) / Γ(z)` for `z` of 3 or more, or a smaller positive whole number of halves; `nil` otherwise.
///
/// From 3: `√z · exp(z ln(1 + 1/(2z)) - 1/2 + S(z + 1/2) - S(z))`, with `S` Stirling's remainder
/// (``stirlingRemainderAnywhere(_:)``). The exponent is about `-1/(8z)`, so its rounding is an absolute `ε` and the ratio is right to
/// a unit or two in the last place, where the logarithm of the ratio, `(1/2) ln z`, would carry that many times its own size.
func gammaHalfStepRatio<T: Real>(_ z: T) -> T? {
	let three: T = 3
	let half: T = T(1) / 2
	guard z >= three else {
		guard let upper = gammaOfHalfInteger(z + half), let lower = gammaOfHalfInteger(z) else { return nil }
		return upper / lower
	}
	guard z.isFinite else { return nil }
	let reciprocal: T = half / z
	let stepped: T = z * T.log(onePlus: reciprocal)
	let remainderGap: T = stirlingRemainderAnywhere(z + half) - stirlingRemainderAnywhere(z)
	let exponent: T = stepped - half + remainderGap
	return T.sqrt(z) * T.exp(exponent)
}

/// `Γ(z + s) / Γ(z)` for a step `s` that is a whole number of halves from -1/2 to 8 and a `z` for which
/// ``gammaHalfStepRatio(_:)`` answers; `nil` otherwise.
///
/// A product of at most eight exact factors `z + r + i`, times the half-step ratio where `s` is a half-integer.
func gammaRatioAtSmallStep<T: Real>(_ z: T, step s: T) -> T? {
	let half: T = T(1) / 2
	if s == -half {
		// Γ(z - 1/2) / Γ(z) = 1 / (Γ(w + 1/2) / Γ(w)) at w = z - 1/2.
		let lowered: T = z - half
		guard lowered > T.zero, let ratio = gammaHalfStepRatio(lowered) else { return nil }
		return 1 / ratio
	}
	guard s >= T.zero, let whole = wholeNumberFloor(s), whole <= 8 else { return nil }
	let fraction: T = s - T(whole)
	var product: T = 1
	if fraction == half {
		guard let ratio = gammaHalfStepRatio(z) else { return nil }
		product = ratio
	} else if fraction != T.zero {
		return nil
	}
	var factor: T = z + fraction
	for _ in 0..<whole {
		product *= factor
		factor += 1
	}
	return product
}

/// `z^s` for a positive `z` held as two words and `s` a whole number of halves, as two words: binary powering in two words, and a
/// square root corrected to two words for the half. `nil` for any other `s`, or one of 2^41 or more.
///
/// A power `x^a` of the argument of an incomplete beta, written `exp(a ln x)`, has the relative error of `a ln x` times `ε`, and
/// `25 ln y` is 248 at `y` = 5e-5. The products here each cost `ε²`, and an error in `z` is multiplied by `s`, so the power is right
/// to `s ε²`. Where `z` or its reciprocal is too large to split (``DoubleWordArithmetic/canSplitWithReciprocal(_:)``)
/// the same products are taken in one word.
func powerOfWord<T: Real>(_ z: DoubleWord<T>, exponent s: T, arithmetic: DoubleWordArithmetic<T>) -> DoubleWord<T>? {
	guard s >= T.zero, z.high > T.zero, let whole = wholeNumberFloor(s) else { return nil }
	let fraction: T = s - T(whole)
	let half: T = T(1) / 2
	guard fraction == T.zero || fraction == half else { return nil }
	let splittable = arithmetic.canSplitWithReciprocal(z.high)
	var result = DoubleWord<T>(high: 1, low: 0)
	var base = z
	var remaining = whole
	while remaining > 0 {
		if remaining & 1 == 1 {
			result = splittable ? arithmetic.multiply(result, base) : DoubleWord(high: result.high * base.high, low: 0)
		}
		remaining >>= 1
		if remaining > 0 {
			base = splittable ? arithmetic.multiply(base, base) : DoubleWord(high: base.high * base.high, low: 0)
		}
	}
	guard fraction == half else { return result }
	let root: T = T.sqrt(z.high)
	guard splittable, root > T.zero else { return DoubleWord(high: result.high * root, low: 0) }
	// One Newton step in two words: sqrt(z) = r + (z - r²) / (2 r).
	let square = arithmetic.exactProduct(root, root)
	let headGap: T = z.high - square.high
	let tailGap: T = z.low - square.low
	let residual: T = headGap + tailGap
	let rootWord = DoubleWord<T>(high: root, low: residual / (2 * root))
	return arithmetic.multiply(result, rootWord)
}

/// The deviance `a ln(a / m) + m - a` of Loader's saddle-point forms, for a mean `m` held as two words, as two words; `nil` where
/// the squared ratio `((a - m) / (a + m))²` is above 7/10 (`a` and `m` more than a factor of about 11 apart), where the series
/// below is slow, or where a number cannot be split.
///
/// ``binomialDeviance(a:mean:)`` returns the deviance in one word, so its absolute error is the deviance's size times `ε`, and the
/// density that is `exp` of minus the deviance has that relative error: 165 units in the last place in `Double` and 285 in
/// `RealDecimal128` for the non-central t's upper tail at `(-112.5, 300, -45)`, where the first step term is needed 5,700 shapes
/// below the peak of the terms and its two deviances come to about 200 (measured 2026-12-23). Here the series `(a - m) v + 2 a v (v²/3 + v⁴/5 + …)`, `v = (a - m) / (a + m)`, is summed in two words, so the
/// error is the deviance's size times `ε²`, and `exp(high) (1 + low)` is right to the exponential's own rounding.
func binomialDevianceWord<T: Real>(a: T, mean: DoubleWord<T>, arithmetic: DoubleWordArithmetic<T>) -> DoubleWord<T>? {
	guard arithmetic.canSplitWithReciprocal(a), arithmetic.canSplitWithReciprocal(mean.high) else { return nil }
	let gap = arithmetic.add(arithmetic.negate(mean), a)
	let total = arithmetic.add(mean, a)
	let v = arithmetic.divide(gap, total)
	let squared = arithmetic.multiply(v, v)
	let bound: T = T(7) / T(10)
	guard squared.high <= bound else { return nil }
	var sum = arithmetic.multiply(gap, v)
	var power = arithmetic.multiply(arithmetic.multiply(v, a), 2)
	let tolerance: T = T.ulpOfOne * T.ulpOfOne / 4
	// The terms fall by `v²`, at most 7/10, a step: 440 of them reach `ε²` in 34 digits.
	for j in 1...4000 {
		power = arithmetic.multiply(power, squared)
		let piece = arithmetic.divide(power, T(2 * j + 1))
		sum = arithmetic.add(sum, piece)
		if abs(piece.high) <= abs(sum.high) * tolerance { return sum }
	}
	return nil
}
