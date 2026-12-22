import DecimalCore
import Numerics

/// A 128-bit IEEE 754 decimal number that BusinessMath's generic APIs accept.
///
/// BusinessMath is generic over swift-numerics' `Real`. `Decimal128`, from the DecimalAnnex
/// package, conforms to `FloatingPoint` but not to `Real`, and BusinessMath does not own it.
/// This type wraps it and supplies the conformance, so that conformance cannot collide with
/// one the owner adds later (see `project/plans/DECIMAL_READINESS.md`).
///
/// ```swift
/// let rate: RealDecimal128 = 3 / 100                      // exactly 0.03
/// let growth: RealDecimal128 = RealDecimal128.pow(1 + rate, 10)
/// print(growth)                                           // 1.34391637934412192049, exactly
/// ```
///
/// Arithmetic, comparison, rounding and square roots are correctly rounded to 34 significant
/// digits. Every elementary function of `Real` is computed in decimal or in whole-number arithmetic
/// too, none through `Double`: `exp` and `log` correctly rounded, the other exponential, logarithmic,
/// power, root and hyperbolic functions each within a few units in the last place, and `erf`, `erfc`,
/// `gamma`, `logGamma` and the seven trigonometric functions correctly rounded in every argument
/// their committed sweeps sampled.
/// Each function's documentation states its accuracy.
///
/// Build values from integers, from quotients of integers, or from text. A `Double` that
/// passes through ``init(shortest:)`` brings at most 17 significant digits with it.
@available(anyAppleOS 26.0, *)
public struct RealDecimal128: Real, Sendable, Codable {

	/// The wrapped value, for APIs of the decimal package that this type does not forward.
	public var raw: Decimal128

	/// Wraps a decimal value.
	///
	/// - Parameter raw: The value to wrap.
	public init(raw: Decimal128) { self.raw = raw }

	// MARK: Literals and conversions

	/// Creates a value from an integer literal, exactly when it has 34 digits or fewer.
	///
	/// - Parameter value: The literal.
	public init(integerLiteral value: Int128) { raw = Decimal128(integerLiteral: value) }

	/// Creates the value nearest to an integer.
	///
	/// - Parameter source: The integer. It is rounded if it has more than 34 digits.
	public init<Source: BinaryInteger>(_ source: Source) { raw = Decimal128(source) }

	/// Creates a value from an integer, if the integer can be held exactly.
	///
	/// - Parameter source: The integer.
	public init?<Source: BinaryInteger>(exactly source: Source) {
		guard let exact = Decimal128(exactly: source) else { return nil }
		raw = exact
	}

	/// Creates the decimal value with the fewest digits that reads back as the given `Double`.
	///
	/// `0.1` becomes exactly one tenth, where the nearest decimal to the `Double` would be
	/// `0.1000000000000000055511151231257827`. The result has at most 17 significant digits.
	///
	/// - Parameter value: The `Double` to convert.
	public init(shortest value: Double) { raw = Decimal128(shortest: value) }

	/// The nearest `Double` to this value.
	///
	/// The value is read through its decimal text, which `Double` parses with correct rounding.
	public var doubleValue: Double {
		if raw.isNaN { return Double.nan }
		// `description` is always a decimal numeral that `Double` parses; a miss means the two
		// packages no longer agree on the format, and NaN says so where zero would hide it.
		return Double(raw.description) ?? Double.nan
	}

	// MARK: FloatingPoint construction

	/// Creates `significand × 10^exponent` with the given sign.
	///
	/// - Parameters:
	///   - sign: The sign of the result.
	///   - exponent: The power of ten.
	///   - significand: The value to scale.
	public init(sign: FloatingPointSign, exponent: Int, significand: RealDecimal128) {
		raw = Decimal128(sign: sign, exponent: exponent, significand: significand.raw)
	}

	/// Creates a value with one value's sign and another's magnitude.
	///
	/// - Parameters:
	///   - signOf: The value whose sign to take.
	///   - magnitudeOf: The value whose magnitude to take.
	public init(signOf: RealDecimal128, magnitudeOf: RealDecimal128) {
		raw = Decimal128(signOf: signOf.raw, magnitudeOf: magnitudeOf.raw)
	}

	// MARK: Constants

	/// Ten: the exponent counts powers of ten.
	public static var radix: Int { Decimal128.radix }
	/// A quiet NaN.
	public static var nan: RealDecimal128 { RealDecimal128(raw: Decimal128.nan) }
	/// A signaling NaN.
	public static var signalingNaN: RealDecimal128 { RealDecimal128(raw: Decimal128.signalingNaN) }
	/// Positive infinity.
	public static var infinity: RealDecimal128 { RealDecimal128(raw: Decimal128.infinity) }
	/// The largest finite value, `9.999…e6144`.
	public static var greatestFiniteMagnitude: RealDecimal128 { RealDecimal128(raw: Decimal128.greatestFiniteMagnitude) }
	/// π to 34 significant digits.
	public static var pi: RealDecimal128 { RealDecimal128(raw: Decimal128.pi) }
	/// The smallest positive normal value, `1e-6143`.
	public static var leastNormalMagnitude: RealDecimal128 { RealDecimal128(raw: Decimal128.leastNormalMagnitude) }
	/// The smallest positive value.
	public static var leastNonzeroMagnitude: RealDecimal128 { RealDecimal128(raw: Decimal128.leastNonzeroMagnitude) }

	// MARK: Properties

	/// The gap between this value and the next one of larger magnitude.
	public var ulp: RealDecimal128 { RealDecimal128(raw: raw.ulp) }
	/// The sign.
	public var sign: FloatingPointSign { raw.sign }
	/// The power of ten of the leading digit.
	public var exponent: Int { raw.exponent }
	/// The digits, scaled into `[1, 10)`.
	public var significand: RealDecimal128 { RealDecimal128(raw: raw.significand) }
	/// The absolute value.
	public var magnitude: RealDecimal128 { RealDecimal128(raw: raw.magnitude) }
	/// The next value towards positive infinity.
	public var nextUp: RealDecimal128 { RealDecimal128(raw: raw.nextUp) }
	/// Whether the value is normal.
	public var isNormal: Bool { raw.isNormal }
	/// Whether the value is finite.
	public var isFinite: Bool { raw.isFinite }
	/// Whether the value is zero of either sign.
	public var isZero: Bool { raw.isZero }
	/// Whether the value is subnormal.
	public var isSubnormal: Bool { raw.isSubnormal }
	/// Whether the value is an infinity.
	public var isInfinite: Bool { raw.isInfinite }
	/// Whether the value is a NaN.
	public var isNaN: Bool { raw.isNaN }
	/// Whether the value is a signaling NaN.
	public var isSignalingNaN: Bool { raw.isSignalingNaN }
	/// Whether the encoding is canonical.
	public var isCanonical: Bool { raw.isCanonical }

	// MARK: Arithmetic

	/// Adds two values, rounding to 34 digits.
	public static func + (a: RealDecimal128, b: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: a.raw + b.raw) }
	/// Subtracts one value from another, rounding to 34 digits.
	public static func - (a: RealDecimal128, b: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: a.raw - b.raw) }
	/// Multiplies two values, rounding to 34 digits.
	public static func * (a: RealDecimal128, b: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: a.raw * b.raw) }
	/// Divides one value by another, rounding to 34 digits. Division by zero follows IEEE 754.
	public static func / (a: RealDecimal128, b: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: a.raw / b.raw) }
	/// Adds in place.
	public static func += (a: inout RealDecimal128, b: RealDecimal128) { a.raw += b.raw }
	/// Subtracts in place.
	public static func -= (a: inout RealDecimal128, b: RealDecimal128) { a.raw -= b.raw }
	/// Multiplies in place.
	public static func *= (a: inout RealDecimal128, b: RealDecimal128) { a.raw *= b.raw }
	/// Divides in place.
	public static func /= (a: inout RealDecimal128, b: RealDecimal128) { a.raw /= b.raw }
	/// Negates a value.
	public static prefix func - (a: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: -a.raw) }

	/// Replaces this value with its IEEE 754 remainder.
	public mutating func formRemainder(dividingBy other: RealDecimal128) { raw.formRemainder(dividingBy: other.raw) }
	/// Replaces this value with its truncating remainder.
	public mutating func formTruncatingRemainder(dividingBy other: RealDecimal128) {
		raw.formTruncatingRemainder(dividingBy: other.raw)
	}
	/// Replaces this value with its correctly rounded square root.
	public mutating func formSquareRoot() { raw.formSquareRoot() }
	/// Adds a product to this value with a single rounding.
	public mutating func addProduct(_ a: RealDecimal128, _ b: RealDecimal128) { raw.addProduct(a.raw, b.raw) }
	/// Rounds to a whole number.
	public mutating func round(_ rule: FloatingPointRoundingRule) { raw.round(rule) }

	// MARK: Comparison

	/// Whether two values are numerically equal. `1.0` and `1.00` are.
	public func isEqual(to other: RealDecimal128) -> Bool { raw.isEqual(to: other.raw) }
	/// Whether this value is less than another.
	public func isLess(than other: RealDecimal128) -> Bool { raw.isLess(than: other.raw) }
	/// Whether this value is less than or equal to another.
	public func isLessThanOrEqualTo(_ other: RealDecimal128) -> Bool { raw.isLessThanOrEqualTo(other.raw) }
	/// Whether this value precedes or ties another in IEEE 754's total order.
	public func isTotallyOrdered(belowOrEqualTo other: RealDecimal128) -> Bool {
		raw.isTotallyOrdered(belowOrEqualTo: other.raw)
	}
	/// The distance to another value.
	public func distance(to other: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: raw.distance(to: other.raw)) }
	/// This value advanced by a stride.
	public func advanced(by stride: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: raw.advanced(by: stride.raw)) }

	// MARK: Coding

	/// Decodes from the decimal package's text form.
	public init(from decoder: any Decoder) throws { raw = try Decimal128(from: decoder) }
	/// Encodes as the decimal package's text form, which keeps every digit.
	public func encode(to encoder: any Encoder) throws { try raw.encode(to: encoder) }
}

@available(anyAppleOS 26.0, *)
extension RealDecimal128: LosslessStringConvertible, CustomDebugStringConvertible {

	/// Creates a value from a decimal numeral such as `"0.03"` or `"1.5e6"`.
	///
	/// - Parameter description: The text to read.
	public init?(_ description: String) {
		guard let parsed = Decimal128(description) else { return nil }
		raw = parsed
	}

	/// The value as a decimal numeral, keeping trailing zeros.
	public var description: String { raw.description }
	/// The value as a decimal numeral, with NaN payloads and signs shown.
	public var debugDescription: String { raw.debugDescription }
}
