import Foundation
import Numerics

// `FloatingPoint`'s layout members count powers of the type's radix: `exponent`, `significand`,
// `ulp`, and `T(sign:exponent:significand:)`, which scales by `radix^exponent`. Code that wrote a
// power of two through them gets a power of ten from a decimal type. These helpers say what they
// mean and are exact for binary types, so `Double` results do not change.

/// `2^n` in `T`, whatever `T`'s radix.
///
/// For a binary type this builds the power exactly, as `T(sign:exponent:significand:)` always
/// did. For any other radix it is `T.pow(2, n)`, which a decimal type rounds once.
///
/// - Parameter n: The power of two.
/// - Returns: `2^n`, or zero or infinity outside `T`'s range.
@inlinable
func powerOfTwo<T: Real>(_ n: Int) -> T {
	if T.radix == 2 { return T(sign: .plus, exponent: T.Exponent(n), significand: T(1)) }
	return T.pow(T(2), n)
}

/// `value × 2^n`, whatever `T`'s radix.
///
/// For a binary type this adjusts the exponent, which is exact and keeps values that are only
/// representable as subnormals. For any other radix it multiplies by ``powerOfTwo(_:)``.
///
/// - Parameters:
///   - value: A non-negative value to scale.
///   - n: The power of two.
/// - Returns: `value × 2^n`.
@inlinable
func scaledByPowerOfTwo<T: Real>(_ value: T, _ n: Int) -> T {
	if T.radix == 2 { return T(sign: .plus, exponent: T.Exponent(n), significand: value) }
	let factor: T = powerOfTwo(n)
	return value * factor
}

/// The natural logarithm of `T.radix`, for code that scales by powers of the radix.
@inlinable
func logOfRadix<T: Real>(_: T.Type) -> T {
	T.log(T(T.radix))
}

/// The bits one digit of `T`'s radix stands for, rounded up: 1 for binary, 4 for decimal.
///
/// For bounds that count bits, so that a decimal exponent range or digit count is converted
/// to at least as many bits as it really spans.
@inlinable
func bitsPerDigit<T: Real>(of _: T.Type) -> Int {
	var bits: Int = 0
	var reach: Int = 1
	while reach < T.radix {
		reach <<= 1
		bits += 1
	}
	return Swift.max(bits, 1)
}
