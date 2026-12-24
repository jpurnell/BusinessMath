//
//  doubleWordArithmetic.swift
//  BusinessMath
//
//  Created 2026-12-21. Unevaluated sums of two numbers of the working type, for the continued fraction of the incomplete beta.
//

import Foundation
import Numerics

/// The unevaluated sum `high + low` of two numbers of the working type, `|low| <= ulp(high)/2`: about twice the type's digits,
/// in the type's own arithmetic and with no wider type to reach for.
///
/// The incomplete beta's continued fraction at a shape of 1e5 or more is a recurrence whose terms are all of size one and
/// differ from the fixed point by `1/a`. A relative rounding error of `ε` in one coefficient moves the value by `a ε` in a
/// few terms (measured: 2.8e-11 in `Double` at 500,000 and `x` = 1 - 4e-6, in the forward and the backward evaluation alike,
/// and the same size when only the coefficients are rounded), and no rewriting of the recurrence in the working type removes
/// it. Held to two words it is `a ε²`.
///
/// The error-free transformations are Knuth's `TwoSum` and Dekker's `TwoProduct` with Veltkamp's splitting. They are valid in
/// any radix (a binary `Double`, and the decimal128 whose precision of 34 digits is even) for a type that rounds to nearest.
@usableFromInline
struct DoubleWord<T: Real> {
	/// The leading word.
	@usableFromInline var high: T
	/// The correction, at most half a unit in the last place of `high`.
	@usableFromInline var low: T

	/// The word `high + low`, unevaluated.
	@inlinable
	init(high: T, low: T) {
		self.high = high
		self.low = low
	}

	/// The sum of two words that is exact: `x + y` as `high + low`, with no rounding lost.
	@inlinable
	static func exactSum(_ x: T, _ y: T) -> DoubleWord<T> {
		let sum: T = x + y
		let virtual: T = sum - x
		let anchor: T = sum - virtual
		let leftError: T = x - anchor
		let rightError: T = y - virtual
		return DoubleWord(high: sum, low: leftError + rightError)
	}

	/// `x - y` with no rounding lost.
	@inlinable
	static func exactDifference(_ x: T, _ y: T) -> DoubleWord<T> {
		exactSum(x, -y)
	}

	/// The word's value rounded to the working type.
	@inlinable
	var rounded: T { high + low }
}

/// The arithmetic on ``DoubleWord``, holding the splitting constant of the working type.
@usableFromInline
struct DoubleWordArithmetic<T: Real> {
	/// `radix^ceil(p/2) + 1` for a type of `p` digits: Veltkamp's constant.
	@usableFromInline let splitter: T

	/// The arithmetic of the working type: the splitter from the radix and the precision that `T.ulpOfOne` records (`radix^(1 - p)`).
	@inlinable
	init() {
		let radix: T = T(T.radix)
		let logRadix: T = T.log(radix)
		let logUnit: T = T.log(T.ulpOfOne)
		let ratio: T = -logUnit / logRadix
		let nearest: T = ratio.rounded()
		var digits: Int = 1
		var counted: T = 0
		while counted < nearest {
			counted += 1
			digits += 1
		}
		let half: Int = (digits + 1) / 2
		var power: T = 1
		for _ in 0..<half { power *= radix }
		splitter = power + 1
	}

	/// The high and low halves of `x`, each of at most half the digits, `x = high + low` exactly.
	@inlinable
	func split(_ x: T) -> (high: T, low: T) {
		let scaled: T = splitter * x
		let gap: T = scaled - x
		let high: T = scaled - gap
		return (high, x - high)
	}

	/// `x * y` as a word with no rounding lost.
	@inlinable
	func exactProduct(_ x: T, _ y: T) -> DoubleWord<T> {
		let product: T = x * y
		let left = split(x)
		let right = split(y)
		let highs: T = left.high * right.high
		let first: T = highs - product
		let cross1: T = left.high * right.low
		let cross2: T = left.low * right.high
		let lows: T = left.low * right.low
		let second: T = first + cross1
		let third: T = second + cross2
		return DoubleWord(high: product, low: third + lows)
	}

	/// Renormalises `high + low` where `|high| >= |low|`.
	@inlinable
	func fastSum(_ high: T, _ low: T) -> DoubleWord<T> {
		let sum: T = high + low
		let remainder: T = sum - high
		return DoubleWord(high: sum, low: low - remainder)
	}

	@inlinable
	func add(_ x: DoubleWord<T>, _ y: DoubleWord<T>) -> DoubleWord<T> {
		let heads = DoubleWord<T>.exactSum(x.high, y.high)
		let tails = DoubleWord<T>.exactSum(x.low, y.low)
		let middle: T = heads.low + tails.high
		let first = fastSum(heads.high, middle)
		let last: T = first.low + tails.low
		return fastSum(first.high, last)
	}

	@inlinable
	func add(_ x: DoubleWord<T>, _ y: T) -> DoubleWord<T> {
		let heads = DoubleWord<T>.exactSum(x.high, y)
		let middle: T = heads.low + x.low
		return fastSum(heads.high, middle)
	}

	@inlinable
	func negate(_ x: DoubleWord<T>) -> DoubleWord<T> {
		DoubleWord(high: -x.high, low: -x.low)
	}

	@inlinable
	func subtract(_ x: DoubleWord<T>, _ y: DoubleWord<T>) -> DoubleWord<T> {
		add(x, negate(y))
	}

	@inlinable
	func multiply(_ x: DoubleWord<T>, _ y: DoubleWord<T>) -> DoubleWord<T> {
		let head = exactProduct(x.high, y.high)
		let crossLeft: T = x.high * y.low
		let crossRight: T = x.low * y.high
		let cross: T = crossLeft + crossRight
		let low: T = head.low + cross
		return fastSum(head.high, low)
	}

	@inlinable
	func multiply(_ x: DoubleWord<T>, _ y: T) -> DoubleWord<T> {
		let head = exactProduct(x.high, y)
		let cross: T = x.low * y
		let low: T = head.low + cross
		return fastSum(head.high, low)
	}

	/// `x / y`, to about twice the working precision, by three quotient digits of the working type.
	@inlinable
	func divide(_ x: DoubleWord<T>, _ y: DoubleWord<T>) -> DoubleWord<T> {
		let first: T = x.high / y.high
		let firstTimes = multiply(y, first)
		let remainder1 = subtract(x, firstTimes)
		let second: T = remainder1.high / y.high
		let secondTimes = multiply(y, second)
		let remainder2 = subtract(remainder1, secondTimes)
		let third: T = remainder2.high / y.high
		let head = fastSum(first, second)
		return add(head, third)
	}

	/// `1 / y`.
	@inlinable
	func reciprocal(_ y: DoubleWord<T>) -> DoubleWord<T> {
		divide(DoubleWord(high: 1, low: 0), y)
	}

	/// `x / y` for a divisor of one word, by two quotient digits of the working type.
	@inlinable
	func divide(_ x: DoubleWord<T>, _ y: T) -> DoubleWord<T> {
		let first: T = x.high / y
		let product = exactProduct(first, y)
		let headGap: T = x.high - product.high
		let tailGap: T = x.low - product.low
		let remainder: T = headGap + tailGap
		let second: T = remainder / y
		return fastSum(first, second)
	}

	/// Whether a positive `value` and its reciprocal can both be split without overflow: Veltkamp's splitting multiplies by
	/// ``splitter``, and a product that overflows turns every word made from it into `nan`.
	@inlinable
	func canSplitWithReciprocal(_ value: T) -> Bool {
		let bound: T = T.greatestFiniteMagnitude / (4 * splitter)
		guard value.isFinite, value > T.zero, value < bound else { return false }
		let reciprocal: T = 1 / value
		return reciprocal < bound
	}

	/// The factor of a recurrence: `value` and its reciprocal as two words, or, where `value` cannot be split
	/// (``canSplitWithReciprocal(_:)``), its leading word alone and the reciprocal of that, used in the working type's own arithmetic.
	@inlinable
	func recurrenceFactor(_ value: DoubleWord<T>) -> RecurrenceFactor<T> {
		guard canSplitWithReciprocal(value.high) else {
			let single = DoubleWord<T>(high: value.high, low: 0)
			return RecurrenceFactor(word: single, inverse: DoubleWord(high: 1 / value.high, low: 0), twoWords: false)
		}
		return RecurrenceFactor(word: value, inverse: reciprocal(value), twoWords: true)
	}

	/// `value * factor * multiplier`.
	@inlinable
	func scale(_ value: DoubleWord<T>, by factor: RecurrenceFactor<T>, times multiplier: T) -> DoubleWord<T> {
		guard factor.twoWords else {
			let product: T = value.high * factor.word.high
			return DoubleWord(high: product * multiplier, low: 0)
		}
		return multiply(multiply(value, factor.word), multiplier)
	}

	/// `value * factor / divisor`.
	@inlinable
	func scale(_ value: DoubleWord<T>, by factor: RecurrenceFactor<T>, over divisor: T) -> DoubleWord<T> {
		guard factor.twoWords else {
			let product: T = value.high * factor.word.high
			return DoubleWord(high: product / divisor, low: 0)
		}
		return divide(multiply(value, factor.word), divisor)
	}

	/// `value * multiplier / factor`.
	@inlinable
	func scale(_ value: DoubleWord<T>, times multiplier: T, over factor: RecurrenceFactor<T>) -> DoubleWord<T> {
		guard factor.twoWords else {
			let product: T = value.high * multiplier
			return DoubleWord(high: product / factor.word.high, low: 0)
		}
		return multiply(multiply(value, multiplier), factor.inverse)
	}
}

/// A positive number that a recurrence multiplies and divides by at every step, with its reciprocal: see
/// ``DoubleWordArithmetic/recurrenceFactor(_:)``.
///
/// A recurrence of `k` steps raises its factor to the `k`th power, so a factor held in one word puts `k` times that word's rounding
/// into the last term (a relative `k ε / 2`: thousands of units in the last place over the window of a non-central distribution at a
/// non-centrality of a few thousand). Held to two words the factor's own error is `ε²`.
@usableFromInline
struct RecurrenceFactor<T: Real> {
	/// The factor.
	@usableFromInline let word: DoubleWord<T>
	/// Its reciprocal.
	@usableFromInline let inverse: DoubleWord<T>
	/// Whether both are two words; `false` where the factor is too large or too small to split, and one word is used.
	@usableFromInline let twoWords: Bool

	/// A factor from its parts.
	@inlinable
	init(word: DoubleWord<T>, inverse: DoubleWord<T>, twoWords: Bool) {
		self.word = word
		self.inverse = inverse
		self.twoWords = twoWords
	}
}
