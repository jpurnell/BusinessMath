import Foundation
import Numerics

/// Converts a `Double` into any `Real` type without requiring that type to be binary.
///
/// `FloatingPoint` can be built from integers but not from a `Double`, so the value is rebuilt
/// from its 53-bit integer significand and a power of two. For binary types the result is the
/// same as the type's own `Double` initializer outside the subnormal range.
///
/// This is for numbers that are born in `Double`, such as a random draw. Money and rates the
/// caller supplies should arrive in `T` already: converting `0.03` here carries its binary
/// representation error into a type that could have held `0.03` exactly.
///
/// - Parameter value: The value to convert.
/// - Returns: `value` in `T`. NaN, infinities and the sign of zero are preserved.
@inlinable
func realValue<T: Real>(of value: Double) -> T {
	// `Double` callers sample in loops and need no rebuilding.
	if let same = value as? T { return same }
	if value.isNaN { return T.nan }
	let negative = value.sign == .minus
	if value.isInfinite { return negative ? -T.infinity : T.infinity }
	if value.isZero { return negative ? -T.zero : T.zero }

	let magnitude = value.magnitude
	let scaled = magnitude.significand * 4_503_599_627_370_496.0 // 2^52, exact
	// A finite, nonzero significand is in [1, 2), so `scaled` is a whole number in [2^52, 2^53).
	guard var significand = Int64(exactly: scaled) else { return T.nan }
	var exponent = Int(magnitude.exponent) - 52

	// An odd significand keeps the intermediate integer as short as the value allows.
	let trailing = significand.trailingZeroBitCount
	significand >>= trailing
	exponent += trailing

	var result = T(significand)
	while exponent != 0 {
		let step = Swift.min(abs(exponent), 62)
		let power = T(Int64(1) << step)
		if exponent > 0 {
			result *= power
			exponent -= step
		} else {
			result /= power
			exponent += step
		}
	}
	return negative ? -result : result
}

/// Reads any `Real` value as a `Double`, for places that report or count in `Double`.
///
/// Binary types convert directly. For other types nothing in `Real` says how they print, so the
/// value is read from its own digits (see ``approximateDoubleFromDigits(of:)``). Its printed
/// form is used when it parses to the same number, because a parse rounds correctly. A type
/// that prints `Decimal64(1.5)`, which does not parse, or six significant digits, which parse to
/// the wrong number, is still read correctly. Do not use the result to compute money: it is for
/// an error payload, a whole number already known to be exactly representable, or the entrance
/// to an engine that computes in `Double` anyway.
///
/// - Parameter value: The value to read.
/// - Returns: The nearest `Double`, or within a few ulps of it.
@inlinable
func approximateDouble<T: Real>(of value: T) -> Double {
	if let same = value as? Double { return same }
	if let binary = value as? any BinaryFloatingPoint { return Double(binary) }
	let fromDigits: Double = approximateDoubleFromDigits(of: value)
	guard let parsed = Double("\(value)") else { return fromDigits }
	if parsed.bitPattern == fromDigits.bitPattern { return parsed }
	guard parsed.isFinite, fromDigits.isFinite else { return fromDigits }
	// Agreement to 1e-12 relative; compared as a product so there is no division.
	let gap: Double = abs(parsed - fromDigits)
	let allowance: Double = abs(fromDigits) * 1e-12
	return gap <= allowance ? parsed : fromDigits
}

/// Reads a `Real` value as a `Double` from its digits in its own radix, without printing it.
///
/// The significand is taken apart one digit at a time. Each step multiplies by the radix and
/// subtracts a whole number, which is exact in the type's own radix. The digits are gathered
/// into a whole number while `Double` can still hold them, which is then scaled by the radix to
/// the value's exponent.
///
/// - Parameter value: The value to read.
/// - Returns: The value as a `Double`, within a few ulps; NaN, infinities and the sign of zero
///   are preserved, and a value outside `Double`'s range becomes zero or infinity.
@inlinable
func approximateDoubleFromDigits<T: Real>(of value: T) -> Double {
	if value.isNaN { return Double.nan }
	let negative: Bool = value.sign == .minus
	if value.isInfinite { return negative ? -Double.infinity : Double.infinity }
	if value.isZero { return negative ? -0.0 : 0.0 }

	let radix: Int = T.radix
	let radixT: T = T(radix)
	let radixDouble: Double = Double(radix)
	var remaining: T = value.significand.magnitude
	var whole: Double = 0
	var placesAfterFirst: Int = -1
	// 2^60: further digits are below what a Double holds.
	while whole < 1_152_921_504_606_846_976.0 {
		let digitValue: T = remaining.rounded(.towardZero)
		var digit: Int = 0
		while digit + 1 < radix, T(digit + 1) <= digitValue { digit += 1 }
		whole = whole * radixDouble + Double(digit)
		placesAfterFirst += 1
		let fraction: T = remaining - digitValue
		remaining = fraction * radixT
		if remaining.isZero || !remaining.isFinite { break }
		guard placesAfterFirst < 200 else { break }
	}

	// Scale by radix^power in two halves, so an intermediate does not overflow or underflow
	// when the result would not.
	let power: Int = Int(value.exponent) - placesAfterFirst
	let half: Int = power / 2
	let first: Double = Foundation.pow(radixDouble, Double(half))
	let second: Double = Foundation.pow(radixDouble, Double(power - half))
	let magnitude: Double = whole * first * second
	return negative ? -magnitude : magnitude
}

/// The integer part of `value`, or `nil` when `value` is not finite or does not fit an `Int`.
///
/// What `Int(value)` is for a `Double`, for any `Real`, and total where `Int(_:)` traps. The whole number goes
/// through a `Double`, which holds every integer up to 2^53 exactly whatever radix `T` has; callers bound their
/// argument well inside that, and a larger one is refused with `nil` rather than rounded.
///
/// - Parameter value: Any value.
/// - Returns: `value` truncated toward zero, or `nil` if it has no `Int`.
@inlinable
func truncatedInteger<T: Real>(of value: T) -> Int? {
	guard value.isFinite else { return nil }
	let whole: T = value.rounded(.towardZero)
	let asDouble: Double = approximateDouble(of: whole)
	return Int(exactly: asDouble)
}
