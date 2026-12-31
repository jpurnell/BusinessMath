import DecimalCore
import Numerics

// The decimal package has no elementary functions, so `Real`'s are supplied here, and every one of
// them is computed in decimal: none goes through `Double`.
//
// Fourteen are computed in 38-digit fixed point (`Fixed38`) and are within a few units in the last of
// their 34 digits. The special functions (`erf`, `erfc`, `gamma`, `logGamma`), the seven
// trigonometric functions and `expMinusOne` from 0.5 up are computed in `Wide`, 100 digits, and rounded
// once; each was correctly rounded in every argument of its committed sweep. The bound stated on each
// function is the largest error measured against mpmath, and `RealDecimal128FunctionTests` asserts it.
//
// Five have a fast path in front (`exp`, `log`, `logGamma`, `erf`, `erfc`): the function is computed in
// `Float192`, a 192-bit binary number, with a derived error bound, and the result is returned only if the
// bound proves its rounding to 34 digits (`ZivRounding`, `DecimalFastPath`). Otherwise `Wide` answers. So
// `exp` and `log` are correctly rounded, where their fixed-point versions were within one unit.

// MARK: - Computed in decimal

@available(anyAppleOS 26.0, *)
extension RealDecimal128 {

	/// `e^x`, computed in decimal and correctly rounded to 34 digits.
	///
	/// The result is taken from a 192-bit computation whenever its error bound proves the rounding, and
	/// from a 100-digit one otherwise; either way it is the 34-digit number nearest the exact value. Before
	/// 2026-12-21 it was within one unit in the last place (0.500001 measured), and not the nearest value
	/// at 1 of the committed sweep's 9,773 arguments.
	public static func exp(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.expCorrectlyRounded(x.raw)) }

	/// `e^x − 1`, computed in decimal: correctly rounded in each of 10,000 sampled arguments.
	///
	/// The worst error measured against mpmath (`Scripts/reference-fixtures/sweep_decimal_functions.py`,
	/// seed 20261209) was 0.499999 of a unit in the last place. Below 0.5 in magnitude it is
	/// `x` times a series, which keeps the digits of a tiny argument; from 0.5 up, `e^x` is taken
	/// in 100 digits and one is subtracted there, before the single rounding. (Subtracting from a
	/// 34-digit `e^x` was 4.43 units off at `x = 2.386…`, where `e^x` lies just above a power of
	/// ten and the difference falls in the decade below; the series alone was 0.5008 off at
	/// −1.193….)
	public static func expMinusOne(_ x: RealDecimal128) -> RealDecimal128 {
		RealDecimal128(raw: DecimalMath.expMinusOne(x.raw))
	}

	/// The natural logarithm, computed in decimal and correctly rounded to 34 digits.
	///
	/// The result is taken from a 192-bit computation whenever its error bound proves the rounding, and
	/// from a 100-digit one otherwise; either way it is the 34-digit number nearest the exact value. Before
	/// 2026-12-21 it was within one unit in the last place (0.63 measured), and not the nearest value at
	/// 128 of the committed sweep's 9,997 arguments. `log(1)` is exactly zero.
	public static func log(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.logCorrectlyRounded(x.raw)) }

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

	/// `2^x`, computed in decimal: correctly rounded in each sampled argument, and exact for a
	/// whole `x` whose power fits in 34 digits.
	///
	/// A whole `x` is formed exactly (`2^n` by squaring, `2^-n` as `5^n × 10^-n`), a fractional one
	/// as `e^(x·ln 2)` in 100 digits; either way one rounding to 34 digits. Before 2026-12-09 this
	/// was `pow(2, x)`, documented as within 2 units and measured at up to 8.94 near the overflow
	/// edge, where `x·ln 2` is a 5-digit number held to 38 places.
	public static func exp2(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.exp2(x.raw)) }

	/// `x^y`, computed in decimal and correctly rounded: the 34-digit value nearest the exact power, ties to even.
	///
	/// A whole-number `y` is treated as the whole-number overload treats it, and a `y` of one half is the square root. A
	/// negative `x` with a fractional `y` is NaN. Zero, infinite and NaN arguments follow IEEE 754's `pow` (as C's does):
	/// `pow(x, 0)` is 1 for every `x`, `pow(1, y)` is 1 for every `y`, `pow(−1, ±inf)` is 1, and zero and infinite bases
	/// take the standard's signs, an odd whole `y` read exactly (since 2026-12-31; before, a negative base there gave NaN).
	/// The result is proved by a 192-bit estimate and its error bound where that
	/// bound settles the rounding, and computed to 100 digits otherwise. Where the 100-digit value is within 10^-50 of a
	/// rounding unit from a midpoint (at the 35th digit, or at 10^-6176 for a subnormal result), the side is settled by an
	/// exact comparison, and an exact tie rounds to even. The one case not proved: such a value whose exact comparison
	/// would need numbers of more than 20,000 digits is rounded by the side the 100 digits fall on, which rests on the
	/// stated, not derived, accuracy of the 100-digit logarithm and exponential (none has been seen). Until 2026-12-31 this was within 2 units in the last place as documented, and
	/// measured up to 22 units where `y·ln x` is large (`0.9999999855251^(9.35·10^11)`, about `10^-5880`). Every result that is not exact by
	/// repeated squaring (see the whole-number overload) and not a square root carries a 34-digit coefficient, or the
	/// smallest exponent for a subnormal one.
	public static func pow(_ x: RealDecimal128, _ y: RealDecimal128) -> RealDecimal128 {
		RealDecimal128(raw: DecimalMath.powCorrectlyRounded(x.raw, y.raw))
	}

	/// `x^n` for a whole number `n`, computed in decimal and correctly rounded: exact when the result fits in 34 digits.
	///
	/// Repeated squaring is used while every step is exact, which covers `(1 + r)^n` for a rate with a few decimal places and
	/// a modest `n`: `1.03^10` is `1.34391637934412192049` to the last digit, encoded as the squaring leaves it. Otherwise the
	/// power is correctly rounded: from the exact power wherever it has at most 35 digits without trailing zeros and must be
	/// rounded (every tie, normal or subnormal, is of that kind), from a 192-bit power whose error bound settles the
	/// rounding, and from 100 digits where it does not, with the same exact comparison and caveat as `pow(_:_:)` with a
	/// real exponent. Until 2026-12-31 this was within 2 units in the last place.
	///
	/// - Parameters:
	///   - x: The base.
	///   - n: The exponent. A negative exponent gives the reciprocal of the positive power, rounded once.
	public static func pow(_ x: RealDecimal128, _ n: Int) -> RealDecimal128 {
		RealDecimal128(raw: DecimalMath.powCorrectlyRounded(x.raw, n))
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

	/// The error function, computed in decimal: correctly rounded in each of 10,000 sampled arguments.
	///
	/// The worst error measured against mpmath (`Scripts/reference-fixtures/sweep_decimal_functions.py`,
	/// seed 20261209) was 0.499995 of a unit in the last place, which is the rounding itself, so a
	/// caller can rely on 1 unit. A tiny `x` keeps its relative accuracy:
	/// `erf(1e-6000)` is `2x/√π` to 34 digits. Past 9 the result is `±1`, to the last digit.
	public static func erf(_ x: RealDecimal128) -> RealDecimal128 {
		if let fast = DecimalFastPath.value(.erf, x.raw) { return RealDecimal128(raw: fast) }
		return RealDecimal128(raw: DecimalMath.erf(x.raw))
	}

	/// The complementary error function, computed in decimal: correctly rounded in each of 10,000
	/// sampled arguments.
	///
	/// The worst error measured against mpmath (the same committed sweep) was 0.499944 of a unit in the last place, so a caller
	/// can rely on 1 unit. It is not formed as `1 − erf(x)` for large `x`, which would lose every
	/// digit; it keeps its 34 digits down to the smallest subnormal and is zero from about 119.23,
	/// where `Double` gave up at about 27.
	public static func erfc(_ x: RealDecimal128) -> RealDecimal128 {
		if let fast = DecimalFastPath.value(.erfc, x.raw) { return RealDecimal128(raw: fast) }
		return RealDecimal128(raw: DecimalMath.erfc(x.raw))
	}

	/// The gamma function, computed in decimal: correctly rounded in each of 10,000 sampled arguments.
	///
	/// The worst error measured against mpmath (the same committed sweep) was 0.499921 of a unit in the last place, so a caller
	/// can rely on 1 unit. Exact for a whole `x` while `(x − 1)!` fits in 34 digits. It overflows to
	/// infinity from about 2124.55 where `Double` did at 171.6. A zero gives infinity of the zero's
	/// sign, a negative whole number or `-infinity` gives NaN, and a negative non-integer uses the
	/// reflection formula, with `sin(πx)` computed in decimal.
	public static func gamma(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.gamma(x.raw)) }

	/// The logarithm of the gamma function's magnitude, computed in decimal: correctly rounded in
	/// each of 10,000 sampled arguments.
	///
	/// The worst error measured against mpmath (the same committed sweep) was 0.499984 of a unit in the last place, so a caller
	/// can rely on 1 unit. Zero at 1 and at 2, and infinity at zero and at the negative whole numbers.
	/// It stays finite far past where `gamma` overflows, to about 10^6140.
	public static func logGamma(_ x: RealDecimal128) -> RealDecimal128 {
		if let fast = DecimalFastPath.value(.logGamma, x.raw) { return RealDecimal128(raw: fast) }
		return RealDecimal128(raw: DecimalMath.logGamma(x.raw))
	}
}

// MARK: - Trigonometric functions

@available(anyAppleOS 26.0, *)
extension RealDecimal128 {

	/// The cosine, computed in decimal: correctly rounded in each sampled argument, over the
	/// whole range of the type.
	///
	/// The argument is reduced modulo π/2 with as many digits of 2/π as its exponent needs (up to
	/// 6,900 are stored), and the reduction is redone with more digits if the argument lies so
	/// near a multiple of π/2 that leading digits were lost. The cosine of zero is exactly 1,
	/// and of an infinity NaN.
	public static func cos(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.cos(x.raw)) }

	/// The sine, computed in decimal: correctly rounded in each sampled argument, over the whole
	/// range of the type.
	///
	/// Reduced as ``cos(_:)`` is. The sine of a signed zero is that zero, of an infinity NaN, and a
	/// tiny argument keeps all its digits.
	public static func sin(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.sin(x.raw)) }

	/// The tangent, computed in decimal: correctly rounded in each sampled argument, over the whole
	/// range of the type.
	///
	/// Formed from one reduction, as the quotient of a sine and a cosine kept to 100 digits, so it
	/// stays right where the cosine is tiny. It is never infinite for a finite argument.
	public static func tan(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.tan(x.raw)) }

	/// The inverse cosine, computed in decimal: correctly rounded in each sampled argument.
	///
	/// NaN outside `[-1, 1]`. Near ±1 it keeps its digits, because `1 − x²` and `1 + x` are formed
	/// exactly in 100 digits.
	public static func acos(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.acos(x.raw)) }

	/// The inverse sine, computed in decimal: correctly rounded in each sampled argument.
	///
	/// NaN outside `[-1, 1]`; a tiny argument keeps all its digits.
	public static func asin(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.asin(x.raw)) }

	/// The inverse tangent, computed in decimal: correctly rounded in each sampled argument.
	///
	/// The limit at ±infinity is ±π/2, correctly rounded; a tiny argument keeps all its digits.
	public static func atan(_ x: RealDecimal128) -> RealDecimal128 { RealDecimal128(raw: DecimalMath.atan(x.raw)) }

	/// The angle of the point `(x, y)` in `(−π, π]`, computed in decimal: correctly rounded in each
	/// sampled argument.
	///
	/// Every combination of signed zeros, infinities and NaN follows IEEE 754 and C99, for example
	/// `atan2(±0, −0)` is `±π` and `atan2(±∞, −∞)` is `±3π/4`. The quotient `y/x` is never formed in
	/// 34 digits, so a ratio of 10^12000 or 10^-12000 does not overflow or underflow on the way.
	public static func atan2(y: RealDecimal128, x: RealDecimal128) -> RealDecimal128 {
		RealDecimal128(raw: DecimalMath.atan2(y: y.raw, x: x.raw))
	}
}
