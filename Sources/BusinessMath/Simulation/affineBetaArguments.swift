//
//  affineBetaArguments.swift
//  BusinessMath
//
//  Created 2026-12-21. The beta on `[min, max]` and the Kumaraswamy at a large shape, from the position held as two words.
//

import Foundation
import Numerics

/// The position `u = (x - min)/(max - min)` of `x` in `[min, max]` and its distance from the top `1 - u = (max - x)/(max - min)`, as
/// two words each, from the exact differences and one quotient, or `nil` when the arithmetic cannot be done in words (a bound beyond
/// the splitting range, a zero or non-finite width, an `x` outside the open support).
///
/// A density or distribution function of a large shape moves by `a ε` with the last digit of `u`, and `(x - min) * (1/width)` rounds
/// twice (the reciprocal, then the product). The oracle divides exactly.
func affinePositionWords<T: Real>(x: T, min: T, max: T) -> (upper: DoubleWord<T>, lower: DoubleWord<T>, width: DoubleWord<T>)? {
	guard x.isFinite, min.isFinite, max.isFinite, x > min, x < max else { return nil }
	let arithmetic = DoubleWordArithmetic<T>()
	let range: T = T.sqrt(T.greatestFiniteMagnitude) / (4 * arithmetic.splitter)
	guard abs(x) < range, abs(min) < range, abs(max) < range else { return nil }
	let width = DoubleWord<T>.exactDifference(max, min)
	guard width.high > T.zero, width.high.isFinite else { return nil }
	let offset = DoubleWord<T>.exactDifference(x, min)
	let remainder = DoubleWord<T>.exactDifference(max, x)
	let one = DoubleWord<T>(high: 1, low: 0)
	if offset.high <= remainder.high {
		let upper = arithmetic.divide(offset, width)
		return (upper, arithmetic.subtract(one, upper), width)
	}
	let lower = arithmetic.divide(remainder, width)
	return (arithmetic.subtract(one, lower), lower, width)
}

/// `I_u(a, b)` at `u = (x - min)/(max - min)` for a beta of a shape above ``twoWordShapeFloor()``; `nil` below it or where the position
/// cannot be held as words, and the caller's own arithmetic stands.
@usableFromInline
@_specialize(where T == Double)
func affineBetaDistribution<T: Real>(alpha: T, beta: T, x: T, min: T, max: T) -> T? {
	guard Swift.max(alpha, beta) > twoWordShapeFloor() else { return nil }
	guard let words = affinePositionWords(x: x, min: min, max: max) else { return nil }
	return totalizedResult { try regularizedIncompleteBeta(upper: words.upper, lower: words.lower, a: alpha, b: beta) }
}

/// The density of a beta on `[min, max]` at `x`, `u^(a-1) (1-u)^(b-1) / (B(a, b) (max - min))`, from the position held as two words;
/// `nil` where ``logBetaDensityExact(a:b:x:complement:belowThreshold:)`` has no form (a shape under the saddle-point threshold in a
/// narrow type) or the position cannot be held as words.
@usableFromInline
@_specialize(where T == Double)
func affineBetaDensity<T: Real>(alpha: T, beta: T, x: T, min: T, max: T) -> T? {
	let threshold: T = saddlePointShapeThreshold()
	let floor: T = threshold > T(100) ? T(3) : threshold
	guard Swift.max(alpha, beta) > floor else { return nil }
	guard let words = affinePositionWords(x: x, min: min, max: max) else { return nil }
	guard let density = logBetaDensityLargeShapeWords(a: alpha, b: beta, upper: words.upper, lower: words.lower, minimumShape: floor) else { return nil }
	let logWidth: T = wordLogarithm(words.width)
	return T.exp(density - logWidth)
}

/// `ln u` for `u = (x - min)/(max - min)`, from the position held as two words, where either shape is above ``twoWordShapeFloor()``; `nil`
/// otherwise. The Kumaraswamy's `shape * ln u` is `a ε` wrong with `u` rounded.
@usableFromInline
func affineLogPosition<T: Real>(shape: T, other: T, x: T, min: T, max: T) -> T? {
	guard Swift.max(shape, other) > twoWordShapeFloor() else { return nil }
	guard let words = affinePositionWords(x: x, min: min, max: max) else { return nil }
	return wordLogarithm(words.upper)
}
