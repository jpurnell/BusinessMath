import DecimalCore
import Numerics

// The decimal package has no elementary functions, so `Real`'s are supplied here, in two groups.
//
// Computed in decimal: the exponential, logarithmic, power, root and hyperbolic functions.
// Each is within a few units in the last of its 34 digits; the bound stated on each function
// is the largest error measured against mpmath, and `RealDecimal128FunctionTests` asserts it.
//
// Computed in `Double`: the trigonometric functions, `erf`, `erfc`, `gamma` and `logGamma`.
// These carry `Double`'s accuracy, about 16 significant digits of the 34, and `Double`'s range:
// `gamma(200)` is infinity here although the type could hold it. Such a result is converted
// with `init(shortest:)`, so it prints at most 17 digits and never shows digits it does not have.

// MARK: - Computed in decimal

@available(anyAppleOS 26.0, *)
extension RealDecimal128 {

	/// `e^x`, computed in decimal: within 1 unit in the last place.
	public static func exp(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.exp(x.raw)) }

	/// `e^x − 1`, computed in decimal: within 1 unit in the last place, however small `x` is.
	public static func expMinusOne(_ x: RealDecimal128) -> RealDecimal128 {
		RealDecimal128(raw: DecimalMath.expMinusOne(x.raw))
	}

	/// The natural logarithm, computed in decimal: within 1 unit in the last place.
	public static func log(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.log(x.raw)) }

	/// `log(1 + x)`, computed in decimal: within 1 unit in the last place, however small `x` is.
	public static func log(onePlus x: RealDecimal128) -> RealDecimal128 {
		RealDecimal128(raw: DecimalMath.logOnePlus(x.raw))
	}

	/// The base-10 logarithm, computed in decimal: within 1 unit in the last place, and exact
	/// for a power of ten.
	public static func log10(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.log10(x.raw)) }

	/// The base-2 logarithm, computed in decimal: within 1 unit in the last place, and exact
	/// for a power of two.
	public static func log2(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.log2(x.raw)) }

	/// `10^x`, computed in decimal: within 1 unit in the last place, and exact for a whole `x`.
	public static func exp10(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.exp10(x.raw)) }

	/// `2^x`, computed in decimal: within 2 units in the last place, and exact for a whole `x`
	/// whose power fits in 34 digits.
	public static func exp2(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.pow(2, x.raw)) }

	/// `x^y`, computed in decimal: within 2 units in the last place.
	///
	/// A whole-number `y` is treated as the whole-number overload treats it, and a `y` of one half
	/// is the correctly rounded square root. A negative `x` with a fractional `y` is NaN.
	public static func pow(_ x: RealDecimal128, _ y: RealDecimal128) -> RealDecimal128 {
		RealDecimal128(raw: DecimalMath.pow(x.raw, y.raw))
	}

	/// `x^n` for a whole number `n`, computed in decimal: exact when the result fits in 34
	/// digits, and within 2 units in the last place otherwise.
	///
	/// Repeated squaring is used while every step is exact, which covers `(1 + r)^n` for a
	/// rate with a few decimal places and a modest `n`: `1.03^10` is `1.34391637934412192049`
	/// to the last digit. Once a step would round, the power is taken through the logarithm,
	/// whose error does not grow with `n`.
	///
	/// - Parameters:
	///   - x: The base.
	///   - n: The exponent. A negative exponent gives the reciprocal of the positive power.
	public static func pow(_ x: RealDecimal128, _ n: Int) -> RealDecimal128 {
		RealDecimal128(raw: DecimalMath.pow(x.raw, n))
	}

	/// The square root, correctly rounded to 34 digits.
	public static func sqrt(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: x.raw.squareRoot()) }

	/// The real `n`th root, computed in decimal: within 2 units in the last place, and exact
	/// when the root has 17 digits or fewer.
	///
	/// - Parameters:
	///   - x: The radicand. A negative value has a real root only for an odd `n`.
	///   - n: The degree. Zero gives NaN.
	public static func root(_ x: RealDecimal128, _ n: Int) -> RealDecimal128 {
		RealDecimal128(raw: DecimalMath.root(x.raw, n))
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

	/// The hyperbolic sine, computed in decimal: within 1 unit in the last place.
	public static func sinh(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.sinh(x.raw)) }

	/// The hyperbolic cosine, computed in decimal: within 1 unit in the last place.
	public static func cosh(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.cosh(x.raw)) }

	/// The hyperbolic tangent, computed in decimal: within 2 units in the last place.
	public static func tanh(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.tanh(x.raw)) }

	/// The inverse hyperbolic sine, computed in decimal: within 5 units in the last place.
	public static func asinh(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.asinh(x.raw)) }

	/// The inverse hyperbolic cosine, computed in decimal: within 5 units in the last place.
	public static func acosh(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.acosh(x.raw)) }

	/// The inverse hyperbolic tangent, computed in decimal: within 5 units in the last place.
	public static func atanh(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.atanh(x.raw)) }
}

// MARK: - Computed in Double

@available(anyAppleOS 26.0, *)
extension RealDecimal128 {

	/// Applies a `Double` function and converts the result without inventing digits.
	@inlinable
	static func throughDouble(_ x: RealDecimal128, _ function: (Double) -> Double) -> RealDecimal128 {
		RealDecimal128(shortest: function(x.doubleValue))
	}

	/// The cosine, computed in `Double`: about 16 significant digits.
	public static func cos(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.cos($0) } }
	/// The sine, computed in `Double`: about 16 significant digits.
	public static func sin(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.sin($0) } }
	/// The tangent, computed in `Double`: about 16 significant digits.
	public static func tan(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.tan($0) } }
	/// The inverse cosine, computed in `Double`: about 16 significant digits.
	public static func acos(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.acos($0) } }
	/// The inverse sine, computed in `Double`: about 16 significant digits.
	public static func asin(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.asin($0) } }
	/// The inverse tangent, computed in `Double`: about 16 significant digits.
	public static func atan(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.atan($0) } }
	/// The angle of the point `(x, y)`, computed in `Double`: about 16 significant digits.
	public static func atan2(y: RealDecimal128, x: RealDecimal128) -> RealDecimal128 {
		RealDecimal128(shortest: Double.atan2(y: y.doubleValue, x: x.doubleValue))
	}
	/// The error function, computed in `Double`: about 16 significant digits.
	public static func erf(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.erf($0) } }
	/// The complementary error function, computed in `Double`: about 16 significant digits,
	/// and zero above about 27, where `Double` underflows although this type would not.
	public static func erfc(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.erfc($0) } }
	/// The gamma function, computed in `Double`: about 16 significant digits, and infinity
	/// above 171.6, where `Double` overflows although this type would not.
	public static func gamma(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.gamma($0) } }
	/// The logarithm of the gamma function's magnitude, computed in `Double`: about 16 significant digits.
	public static func logGamma(_ x: RealDecimal128) -> RealDecimal128 { throughDouble(x) { Double.logGamma($0) } }
}
