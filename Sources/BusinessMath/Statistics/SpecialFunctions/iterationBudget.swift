//
//  iterationBudget.swift
//  BusinessMath
//
//  Created 2026-12-09. The iteration caps of the incomplete beta and gamma were the literal 200,
//  written for `Double`; this derives them from the type and the shape.
//

import Foundation
import Numerics

/// The most terms a series or continued fraction for the incomplete beta or gamma may take, for
/// a shape of this size and this type's precision.
///
/// A cap here is a backstop with a reason, not a tuning constant. Both expansions converge in
/// a number of terms that grows with the *square root* of the shape and with the number of digits
/// asked for: the series for `P(a, a)` has terms that fall like `exp(-n²/2a)`, so reaching a
/// relative size of `10^-D` takes `sqrt(2 a D ln 10)` of them, which is `8.6 sqrt(a)` at 16 digits
/// and `12.5 sqrt(a)` at 34; Numerical Recipes (§6.2 and §6.4) gives the same `O(sqrt(a))` growth for
/// the continued fractions. The budget is
///
/// ```
/// (200 + 16 sqrt(shape)) × ceil(bits of T / bits of Double)
/// ```
///
/// which is comfortably above the need at every shape (the factor of 16 is nearly twice 8.6, and
/// the ratio of 3 for a 34-digit type, against a true 2.1, carries the 12.5), is exactly
/// `200 + 16 sqrt(shape)` for `Double`, and for any shape up to 100 is the value at 100 (360 for
/// `Double`), so the common case costs one comparison. It is clamped to ten million terms so that an
/// infinite or absurd shape cannot make the loop endless; a call that needs more than that does
/// not return a value (see `regularizedIncompleteBeta` and ``regularizedLowerIncompleteGamma(a:x:)``).
///
/// - Parameter shape: The larger of the shape parameters.
/// - Returns: The number of terms, at least 200.
func incompleteFunctionIterationBudget<T: Real>(shape: T) -> Int {
	let baseline = 200
	// The precision of `T` in bits against `Double`'s 52, rounded up to a whole number: from the
	// exponent of `ulpOfOne` (a count of radix digits) and the bits a radix digit stands for. It is 1
	// for `Double` and 3 for a 34-digit decimal (the true figure is 2.1; rounding up only makes the
	// cap more generous). Whole numbers and no logarithm, because this runs once per call of a
	// function that costs a few microseconds, and for a generic `T` every operation is a call.
	let digits: Int = -Int(T.ulpOfOne.exponent)
	let precisionRatio: Int = Swift.max((digits * bitsPerDigit(of: T.self) + 51) / 52, 1)

	// Shapes up to 100, nearly all of them: the budget is the same whatever the shape, 200 plus
	// the 160 that `16 sqrt(100)` gives.
	let small: T = T(100)
	if shape <= small { return (baseline + 160) * precisionRatio }

	let root: T = T.sqrt(shape)
	let growth: T = T(16) * root
	let terms: T = T(baseline) + growth
	let scaled: T = T(precisionRatio) * terms
	let ceiling: T = T(10_000_000)
	let wanted: T = scaled < ceiling ? scaled : ceiling
	// The integer part of `wanted`, by binary descent from the largest power of two that fits: no
	// conversion from `T` to `Int` is needed, so this is right for a type that has none.
	var bit = 1
	while bit < (1 << 23), T(bit << 1) <= wanted { bit <<= 1 }
	var count = 0
	while bit > 0 {
		let candidate: T = T(count + bit)
		if candidate <= wanted { count += bit }
		bit >>= 1
	}
	return Swift.max(count, baseline)
}
