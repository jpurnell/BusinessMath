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
/// Binary types convert directly. Other types are read back from their printed digits, which
/// rounds to the nearest `Double`. Do not use the result to compute money: it is for an error
/// payload, a whole number already known to be exactly representable, or the entrance to an
/// engine that computes in `Double` anyway.
///
/// - Parameter value: The value to read.
/// - Returns: The nearest `Double`, or NaN if the type does not print as a number.
@inlinable
func approximateDouble<T: Real>(of value: T) -> Double {
	if let same = value as? Double { return same }
	if let binary = value as? any BinaryFloatingPoint { return Double(binary) }
	return Double("\(value)") ?? Double.nan
}
