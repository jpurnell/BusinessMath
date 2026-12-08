import DecimalCore
import Numerics

// The decimal package has no elementary functions. Until each has a decimal implementation,
// it is computed in `Double` and carries `Double`'s accuracy: about 16 significant digits of
// the 34 the type can hold. Such a result is converted with `init(shortest:)`, so it shows at
// most 17 digits and does not print digits it does not have.

@available(anyAppleOS 26.0, *)
extension RealDecimal128 {

	/// Applies a `Double` function and converts the result without inventing digits.
	@inlinable
	static func throughDouble(_ x: RealDecimal128, _ function: (Double) -> Double) -> RealDecimal128 {
		RealDecimal128(shortest: function(x.doubleValue))
	}

	/// `e^x`, computed in `Double`: about 16 significant digits.
	public static func exp(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.exp($0) } }
	/// `e^x − 1`, computed in `Double`: about 16 significant digits.
	public static func expMinusOne(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.expMinusOne($0) } }
	/// The hyperbolic cosine, computed in `Double`: about 16 significant digits.
	public static func cosh(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.cosh($0) } }
	/// The hyperbolic sine, computed in `Double`: about 16 significant digits.
	public static func sinh(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.sinh($0) } }
	/// The hyperbolic tangent, computed in `Double`: about 16 significant digits.
	public static func tanh(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.tanh($0) } }
	/// The cosine, computed in `Double`: about 16 significant digits.
	public static func cos(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.cos($0) } }
	/// The sine, computed in `Double`: about 16 significant digits.
	public static func sin(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.sin($0) } }
	/// The tangent, computed in `Double`: about 16 significant digits.
	public static func tan(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.tan($0) } }
	/// The natural logarithm, computed in `Double`: about 16 significant digits.
	public static func log(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.log($0) } }
	/// `log(1 + x)`, computed in `Double`: about 16 significant digits.
	public static func log(onePlus x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.log(onePlus: $0) } }
	/// The inverse hyperbolic cosine, computed in `Double`: about 16 significant digits.
	public static func acosh(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.acosh($0) } }
	/// The inverse hyperbolic sine, computed in `Double`: about 16 significant digits.
	public static func asinh(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.asinh($0) } }
	/// The inverse hyperbolic tangent, computed in `Double`: about 16 significant digits.
	public static func atanh(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.atanh($0) } }
	/// The inverse cosine, computed in `Double`: about 16 significant digits.
	public static func acos(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.acos($0) } }
	/// The inverse sine, computed in `Double`: about 16 significant digits.
	public static func asin(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.asin($0) } }
	/// The inverse tangent, computed in `Double`: about 16 significant digits.
	public static func atan(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.atan($0) } }
	/// `x^y`, computed in `Double`: about 16 significant digits.
	public static func pow(_ x: RealDecimal128, _ y: RealDecimal128) -> RealDecimal128 {
		RealDecimal128(shortest: Double.pow(x.doubleValue, y.doubleValue))
	}
	/// The `n`th root, computed in `Double`: about 16 significant digits.
	public static func root(_ x: RealDecimal128, _ n: Int) -> RealDecimal128 {
		RealDecimal128(shortest: Double.root(x.doubleValue, n))
	}
	/// The angle of the point `(x, y)`, computed in `Double`: about 16 significant digits.
	public static func atan2(y: RealDecimal128, x: RealDecimal128) -> RealDecimal128 {
		RealDecimal128(shortest: Double.atan2(y: y.doubleValue, x: x.doubleValue))
	}
	/// The error function, computed in `Double`: about 16 significant digits.
	public static func erf(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.erf($0) } }
	/// The complementary error function, computed in `Double`: about 16 significant digits.
	public static func erfc(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.erfc($0) } }
	/// `2^x`, computed in `Double`: about 16 significant digits.
	public static func exp2(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.exp2($0) } }
	/// `10^x`, computed in `Double`: about 16 significant digits.
	public static func exp10(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.exp10($0) } }
	/// The gamma function, computed in `Double`: about 16 significant digits.
	public static func gamma(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.gamma($0) } }
	/// The base-2 logarithm, computed in `Double`: about 16 significant digits.
	public static func log2(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.log2($0) } }
	/// The base-10 logarithm, computed in `Double`: about 16 significant digits.
	public static func log10(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.log10($0) } }
	/// The logarithm of the gamma function's magnitude, computed in `Double`: about 16 significant digits.
	public static func logGamma(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.logGamma($0) } }

	// MARK: Computed in decimal

	/// The square root, correctly rounded to 34 digits.
	public static func sqrt(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: x.raw.squareRoot()) }

	/// `x^n` for a whole number `n`, by repeated squaring in decimal.
	///
	/// Each multiplication rounds to 34 digits, so the result is within about `log2(n)` to `n`
	/// units in the last place, and is exact whenever every intermediate product fits in 34
	/// digits. `(1 + r)^n` for a rate with a few decimal places is the case this is for.
	///
	/// - Parameters:
	///   - x: The base.
	///   - n: The exponent. A negative exponent gives the reciprocal of the positive power.
	public static func pow(_ x: RealDecimal128, _ n: Int) -> RealDecimal128 {
		var result: Decimal128 = 1
		var square: Decimal128 = x.raw
		var remaining: UInt = n.magnitude
		while remaining > 0 {
			if remaining & 1 == 1 { result *= square }
			remaining >>= 1
			if remaining > 0 { square *= square }
		}
		if n < 0 { return RealDecimal128(raw: 1 / result) }
		return RealDecimal128(raw: result)
	}

	/// `sqrt(x² + y²)` in decimal, scaled so the squares neither overflow nor underflow.
	public static func hypot(_ x: RealDecimal128, _ y: RealDecimal128) -> RealDecimal128 {
		if x.isInfinite || y.isInfinite { return RealDecimal128.infinity }
		let larger: Decimal128 = Swift.max(x.raw.magnitude, y.raw.magnitude)
		let smaller: Decimal128 = Swift.min(x.raw.magnitude, y.raw.magnitude)
		// Zero, or a NaN that `max` passed through: either is its own answer.
		guard larger > 0 else { return RealDecimal128(raw: larger + smaller) }
		let ratio: Decimal128 = smaller / larger
		let sum: Decimal128 = 1 + ratio * ratio
		return RealDecimal128(raw: larger * sum.squareRoot())
	}
}
