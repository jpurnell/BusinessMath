import DecimalCore
import Numerics

/// The pieces the trigonometric functions are assembled from: a square root, the cosine series and
/// the inverse tangent, all on ``Wide`` (100 digits).
@available(anyAppleOS 26.0, *)
extension Wide {

	/// The square root of a non-negative value; zero for zero or a negative value, which callers
	/// exclude.
	///
	/// The value is written `m × 10^(2k)` with `m` in `[0.1, 10)`. The reciprocal square root `y` of
	/// `m` is found by the division-free iteration `y ← y(3 − m·y²)/2`, which doubles the digits
	/// that are right each step (a 15-digit start gives 30, 60, then past 100 in three), and the
	/// root is `m·y·10^k`. This is Newton's method on `1/y² − m`, the form used where a division is
	/// dearer than a multiplication; it is not copied from a library.
	func squareRoot() -> Wide {
		guard !isZero, !negative else { return Wide.zero }
		let top: Int = topExponent
		let evenTop: Int = top.isMultiple(of: 2) ? top : top - 1
		let mantissa: Wide = Wide(negative: false, magnitude: magnitude, exponent: exponent - evenTop)
		let rootGuess: Double = Double.sqrt(mantissa.approximation)
		guard rootGuess > 0 else { return Wide.zero }
		var estimate: Wide = Wide(estimate: 1 / rootGuess)
		let three: Wide = Wide(Int(3))
		for _ in 0..<3 {
			let square: Wide = estimate * estimate
			let product: Wide = mantissa * square
			let factor: Wide = three - product
			estimate = (estimate * factor).divided(bySmall: 2)
		}
		let root: Wide = mantissa * estimate
		return root.scaled(byPowerOfTen: evenTop / 2)
	}

	/// `cos(t)` for `|t| ≤ 1` by its Taylor series, summed until a term is 103 digits below the sum.
	static func cosineTaylor(_ t: Wide) -> Wide {
		let square: Wide = t * t
		var term: Wide = Wide.one
		var sum: Wide = Wide.one
		var n: UInt32 = 1
		while n < 400 {
			let divisor: UInt32 = (2 * n - 1) * (2 * n)
			term = (term * square).divided(bySmall: divisor).negated
			if term.isZero || term.topExponent < sum.topExponent - (Wide.precision + 3) { break }
			sum = sum + term
			n += 1
		}
		return sum
	}

	/// `atan(t)` for `0 < t ≤ 1`.
	///
	/// The argument is halved in angle until it is below 0.05, by `atan(t) = 2·atan(t/(1 + √(1 + t²)))`
	/// (the half-angle reduction of MPFR's algorithms document, section "atan"), then the Taylor series
	/// `t − t³/3 + t⁵/5 − …` is summed (about 40 terms for 100 digits) and the sum is doubled back.
	/// A tiny `t` takes no halving and keeps all its relative digits.
	static func arctangentSmall(_ t: Wide) -> Wide {
		var y: Wide = t
		var halvings: Int = 0
		let threshold: Wide = Wide(5, exponent: -2)
		while halvings < 8, compare(y, threshold) > 0 {
			let root: Wide = (Wide.one + y * y).squareRoot()
			y = y * (Wide.one + root).reciprocal()
			halvings += 1
		}
		let square: Wide = y * y
		var power: Wide = y
		var sum: Wide = y
		var n: UInt32 = 1
		while n < 400 {
			power = (power * square).negated
			let term: Wide = power.divided(bySmall: 2 * n + 1)
			if term.isZero || term.topExponent < sum.topExponent - (Wide.precision + 3) { break }
			sum = sum + term
			n += 1
		}
		return sum.scaled(byPowerOfTwo: halvings)
	}

	/// `base^exponent` for `exponent ≥ 0`, by repeated squaring; exact while the digits fit in 100.
	static func power(_ base: Wide, _ exponent: Int) -> Wide {
		var result: Wide = Wide.one
		var square: Wide = base
		var remaining: Int = Swift.max(exponent, 0)
		while remaining > 0 {
			if remaining % 2 == 1 { result = result * square }
			remaining /= 2
			if remaining > 0 { square = square * square }
		}
		return result
	}

	/// The value times `2^power`, for a small non-negative `power`.
	func scaled(byPowerOfTwo power: Int) -> Wide {
		var out: Wide = self
		for _ in 0..<Swift.max(power, 0) { out = out + out }
		return out
	}
}

/// The trigonometric functions of `Decimal128`, computed in ``Wide`` and rounded once to 34 digits.
///
/// - `sin`, `cos`, `tan`: mpmath's `mpf_cos_sin` and `mod_pi2` (libmp/libelefun.py). The argument is
///   reduced modulo π/2 with enough digits of the constant for its exponent, the reduced value is
///   tested for lost leading digits, and the reduction is redone with more digits when it has lost
///   too many (mpmath adds `20 << i` bits per retry; here 128 digits). The quadrant then selects
///   the signed sine or cosine of the reduced value. Where mpmath multiplies by a stored π/2, this
///   multiplies by a stored 2/π and keeps the fraction exactly, which gives the fractional part
///   directly and makes the loss of digits visible as the count of leading zeros.
/// - `atan`: mpmath's `mpf_atan`: for an argument above 1, `π/2 − atan(1/x)`; the series itself
///   follows the half-angle reduction of MPFR's algorithms document.
/// - `asin`, `acos`: mpmath's `mpf_asin` and `mpf_acos`: `asin x = 2·atan(x/(1 + √(1 − x²)))` and
///   `acos x = 2·atan(√(1 − x²)/(1 + x))`. Neither forms `1 − x²` or `1 + x` in 34 digits: the
///   argument has at most 34 digits, so in 100 both are exact and nothing cancels near ±1.
/// - `atan2`: mpmath's `mpf_atan2` (the quotient's arctangent, plus π for a negative `x`), with the
///   quotient formed in `Wide`, whose exponent cannot overflow, and the special values of IEEE 754
///   and C99.
@available(anyAppleOS 26.0, *)
extension DecimalMath {

	/// π/2 to 100 digits.
	static let halfPi: Wide = WideConstants.pi.divided(bySmall: 2)

	/// The number of digits of guard the first reduction attempt carries beyond the argument's own.
	static let reductionGuard: Int = 140

	/// The most reduction attempts, each carrying 128 digits more than the last.
	static let reductionAttempts: Int = 5

	/// All ``WideTrigConstants/digitCount`` stored digits of 2/π after the point, as one whole number, read once.
	///
	/// A reduction needs the leading `places` digits as a whole number. That is this number divided by
	/// `10^(digitCount − places)` and rounded down, which ``Natural/shiftedRight(digits:)`` forms exactly, so it is the
	/// same value, in the same trimmed limbs, as reading the `places`-digit prefix of the text. Until 2026-12-29 the prefix
	/// was read from the text on every call, which cost more than a quarter of a reduction.
	static let twoOverPiDigits: Natural = Natural(digits: Substring(WideTrigConstants.twoOverPi))

	/// A reduction of `|x|` modulo π/2: `|x| = (4m + quadrant)·π/2 + remainder`, `|remainder| ≤ π/4`.
	struct HalfPiReduction {
		var quadrant: Int
		var remainder: Wide
		/// How many attempts the reduction took: 1 unless the argument was so near a multiple of
		/// π/2 that the first attempt lost too many digits.
		var attempts: Int
	}

	/// Reduces a finite `a ≥ 0.5`, a `Wide` of at most 34 digits, modulo π/2.
	///
	/// With `a = M·10^e` and `C = ⌊(2/π)·10^P⌋`, the product `M·C` is formed exactly as an integer.
	/// Its digits above `10^(P−e)` give the number of quarter turns (only its residue mod 4 is
	/// kept) and the digits below are the fraction `f` of a quarter turn, with `0 ≤ error < 10^-G`
	/// because `P = (digits before the point of a) + G`. A fraction of one half or more is replaced by
	/// `f − 1` and one more quarter turn. The remainder is `f·π/2`.
	///
	/// If `f` has `z` leading zeros the remainder is known to `G − z` digits, so an attempt is
	/// accepted only when `z ≤ G − 106`, which leaves the 100 digits `Wide` carries; otherwise the
	/// reduction is redone with `G` raised by 128. After five attempts (`G` up to 652) it gives up
	/// and returns `nil`, which no decimal128 argument is known to reach: a 34-digit `M` leaves
	/// `f` no smaller than about 10^-40 in the cases sought out (see `decimalFunctions.json`).
	static func reduceModuloHalfPi(_ a: Wide) -> HalfPiReduction? {
		let top: Int = Swift.max(a.topExponent, 0)
		for attempt in 0..<reductionAttempts {
			let guardDigits: Int = reductionGuard + 128 * attempt
			let places: Int = top + guardDigits
			guard places <= WideTrigConstants.digitCount else { return nil }
			let constant: Natural = twoOverPiDigits.shiftedRight(digits: WideTrigConstants.digitCount - places)
			let product: Natural = a.magnitude.multiplied(by: constant)
			// The product is `integer + fraction × 10^-shift`, shift digits of fraction.
			let shift: Int = places - a.exponent
			guard shift > 0 else { return nil }
			let whole: Natural = product.shiftedRight(digits: shift)
			let fraction: Natural = product.subtracting(whole.shiftedLeft(digits: shift))
			guard !fraction.isZero else { continue }
			let roundsUp: Bool = fraction.digit(at: shift - 1) >= 5
			let nearer: Natural = roundsUp ? Natural(UInt64(1)).shiftedLeft(digits: shift).subtracting(fraction) : fraction
			guard !nearer.isZero else { continue }
			let leadingZeros: Int = shift - nearer.digitCount
			guard leadingZeros <= guardDigits - 106 else { continue }
			let turns: Int = Int((whole.limbs.first ?? 0) % 4)
			let quadrant: Int = (turns + (roundsUp ? 1 : 0)) % 4
			let reduced: Wide = Wide(negative: roundsUp, magnitude: nearer, exponent: -shift).rounded()
			return HalfPiReduction(quadrant: quadrant, remainder: reduced * halfPi, attempts: attempt + 1)
		}
		return nil
	}

	/// A finite non-zero `x` reduced: its sign, the quadrant, and the signed remainder in `[−π/4, π/4]`.
	///
	/// Below one half no reduction is done: the quadrant is 0 and the remainder is `|x|`.
	static func reducedArgument(_ x: Decimal128) -> (negative: Bool, quadrant: Int, remainder: Wide)? {
		guard let wide = Wide(x), !wide.isZero else { return nil }
		let magnitude: Wide = wide.absolute
		let half: Wide = Wide(5, exponent: -1)
		if Wide.compare(magnitude, half) >= 0 {
			guard let reduction = reduceModuloHalfPi(magnitude) else { return nil }
			return (wide.negative, reduction.quadrant, reduction.remainder)
		}
		return (wide.negative, 0, magnitude)
	}

	/// The sine of a finite non-zero `x` to about 100 digits.
	///
	/// Only the series the quadrant selects is summed: quadrants 0 and 2 take the sine of the remainder, 1 and 3 its
	/// cosine. Until 2026-12-29 both were summed (``sineAndCosine(_:)``) and one was discarded; each series is a function
	/// of the remainder alone, so the one kept is the same value either way.
	static func sineWide(_ x: Decimal128) -> Wide? {
		guard let parts = reducedArgument(x) else { return nil }
		let size: Wide = parts.remainder.absolute
		var value: Wide
		switch parts.quadrant {
		case 1:
			value = Wide.cosineTaylor(size)
		case 3:
			value = Wide.cosineTaylor(size).negated
		default:
			let series: Wide = sineTaylor(size)
			let sine: Wide = parts.remainder.negative ? series.negated : series
			value = parts.quadrant == 2 ? sine.negated : sine
		}
		return parts.negative ? value.negated : value
	}

	/// The cosine of a finite non-zero `x` to about 100 digits, summing only the series the quadrant selects
	/// (as ``sineWide(_:)`` does): quadrants 0 and 2 take the cosine of the remainder, 1 and 3 its sine.
	static func cosineWide(_ x: Decimal128) -> Wide? {
		guard let parts = reducedArgument(x) else { return nil }
		let size: Wide = parts.remainder.absolute
		switch parts.quadrant {
		case 0:
			return Wide.cosineTaylor(size)
		case 2:
			return Wide.cosineTaylor(size).negated
		default:
			let series: Wide = sineTaylor(size)
			let sine: Wide = parts.remainder.negative ? series.negated : series
			return parts.quadrant == 1 ? sine.negated : sine
		}
	}

	/// The sine and cosine of a finite non-zero `x`, each to about 100 digits.
	static func sineAndCosine(_ x: Decimal128) -> (sine: Wide, cosine: Wide)? {
		guard let parts = reducedArgument(x) else { return nil }
		let quadrant: Int = parts.quadrant
		let remainder: Wide = parts.remainder
		let size: Wide = remainder.absolute
		let sineValue: Wide = sineTaylor(size)
		let cosineValue: Wide = Wide.cosineTaylor(size)
		let sine: Wide = remainder.negative ? sineValue.negated : sineValue
		var sinValue: Wide = sine
		var cosValue: Wide = cosineValue
		switch quadrant {
		case 1:
			sinValue = cosineValue
			cosValue = sine.negated
		case 2:
			sinValue = sine.negated
			cosValue = cosineValue.negated
		case 3:
			sinValue = cosineValue.negated
			cosValue = sine
		default:
			break
		}
		return (parts.negative ? sinValue.negated : sinValue, cosValue)
	}

	/// The sine, correctly rounded: from the ``Float192`` fast path where its bound proves the rounding
	/// (``DecimalFastPath``), otherwise from ``sinReference(_:)``. Both give the correctly rounded value, so the result
	/// is the reference's in every case the fast path decides.
	static func sin(_ x: Decimal128) -> Decimal128 {
		if x.isNaN || x.isInfinite { return Decimal128.nan }
		if x.isZero { return x }
		if let fast = DecimalFastPath.value(.sin, x) { return fast }
		return sinReference(x)
	}

	/// The sine from ``Wide`` alone, rounded once.
	static func sinReference(_ x: Decimal128) -> Decimal128 {
		if x.isNaN || x.isInfinite { return Decimal128.nan }
		if x.isZero { return x }
		guard let sine = sineWide(x) else { return Decimal128.nan }
		return sine.decimal128()
	}

	/// The cosine, correctly rounded: the fast path where it decides, otherwise ``cosReference(_:)``.
	static func cos(_ x: Decimal128) -> Decimal128 {
		if x.isNaN || x.isInfinite { return Decimal128.nan }
		if x.isZero { return 1 }
		if let fast = DecimalFastPath.value(.cos, x) { return fast }
		return cosReference(x)
	}

	/// The cosine from ``Wide`` alone, rounded once.
	static func cosReference(_ x: Decimal128) -> Decimal128 {
		if x.isNaN || x.isInfinite { return Decimal128.nan }
		if x.isZero { return 1 }
		guard let cosine = cosineWide(x) else { return Decimal128.nan }
		return cosine.decimal128()
	}

	/// The tangent, correctly rounded: the fast path where it decides, otherwise ``tanReference(_:)``.
	static func tan(_ x: Decimal128) -> Decimal128 {
		if x.isNaN || x.isInfinite { return Decimal128.nan }
		if x.isZero { return x }
		if let fast = DecimalFastPath.value(.tan, x) { return fast }
		return tanReference(x)
	}

	/// The tangent from ``Wide`` alone, from one reduction: the quotient of the sine and cosine is formed in 100 digits
	/// and rounded once.
	static func tanReference(_ x: Decimal128) -> Decimal128 {
		if x.isNaN || x.isInfinite { return Decimal128.nan }
		if x.isZero { return x }
		guard let parts = sineAndCosine(x), !parts.cosine.isZero else { return Decimal128.nan }
		return (parts.sine * parts.cosine.reciprocal()).decimal128()
	}

	// MARK: Inverse functions

	/// `atan(t)` for `t > 0` of any size: above 1, `π/2 − atan(1/t)`.
	static func arctangentPositive(_ t: Wide) -> Wide {
		if Wide.compare(t, Wide.one) > 0 {
			return halfPi - Wide.arctangentSmall(t.reciprocal())
		}
		return Wide.arctangentSmall(t)
	}

	/// The value `π/2` carrying the sign of `x`, rounded.
	private static func signedHalfPi(_ negative: Bool) -> Decimal128 {
		(negative ? halfPi.negated : halfPi).decimal128()
	}

	/// The inverse tangent, correctly rounded: the ``Float192`` fast path where its bound proves the rounding, otherwise
	/// ``atanReference(_:)``.
	static func atan(_ x: Decimal128) -> Decimal128 {
		if x.isNaN { return x }
		if x.isZero { return x }
		if x.isInfinite { return signedHalfPi(x.sign == .minus) }
		if let fast = DecimalFastPath.value(.atan, x) { return fast }
		return atanReference(x)
	}

	/// The inverse tangent from ``Wide`` alone, rounded once.
	static func atanReference(_ x: Decimal128) -> Decimal128 {
		if x.isNaN { return x }
		if x.isZero { return x }
		if x.isInfinite { return signedHalfPi(x.sign == .minus) }
		guard let wide = Wide(x) else { return Decimal128.nan }
		let result: Wide = arctangentPositive(wide.absolute)
		return (wide.negative ? result.negated : result).decimal128()
	}

	/// The inverse sine, correctly rounded; NaN outside `[-1, 1]`.
	static func asin(_ x: Decimal128) -> Decimal128 {
		if x.isNaN { return x }
		if x.isZero { return x }
		if x.isInfinite { return Decimal128.nan }
		guard let wide = Wide(x) else { return Decimal128.nan }
		let magnitude: Wide = wide.absolute
		let order: Int = Wide.compare(magnitude, Wide.one)
		if order > 0 { return Decimal128.nan }
		if order == 0 { return signedHalfPi(wide.negative) }
		// 2·atan(x / (1 + √(1 − x²))); x² has at most 68 digits, so 1 − x² is exact.
		let root: Wide = (Wide.one - magnitude * magnitude).squareRoot()
		let quotient: Wide = magnitude * (Wide.one + root).reciprocal()
		let result: Wide = Wide.arctangentSmall(quotient).scaled(byPowerOfTwo: 1)
		return (wide.negative ? result.negated : result).decimal128()
	}

	/// The inverse cosine, correctly rounded; NaN outside `[-1, 1]`.
	static func acos(_ x: Decimal128) -> Decimal128 {
		if x.isNaN { return x }
		if x.isInfinite { return Decimal128.nan }
		if x.isZero { return halfPi.decimal128() }
		guard let wide = Wide(x) else { return Decimal128.nan }
		let magnitude: Wide = wide.absolute
		let order: Int = Wide.compare(magnitude, Wide.one)
		if order > 0 { return Decimal128.nan }
		if order == 0 { return wide.negative ? WideConstants.pi.decimal128() : Decimal128(sign: .plus, exponent: 0, significand: 0) }
		// 2·atan(√(1 − x²) / (1 + x)); 1 + x is exact in 100 digits, and positive.
		let root: Wide = (Wide.one - magnitude * magnitude).squareRoot()
		let denominator: Wide = Wide.one + wide
		let quotient: Wide = root * denominator.reciprocal()
		let result: Wide = arctangentPositive(quotient).scaled(byPowerOfTwo: 1)
		return result.decimal128()
	}

	/// The angle of the point `(x, y)` in `(−π, π]`, correctly rounded, with the special values of
	/// IEEE 754 and C99.
	static func atan2(y: Decimal128, x: Decimal128) -> Decimal128 {
		if y.isNaN || x.isNaN { return Decimal128.nan }
		let yNegative: Bool = y.sign == .minus
		let xNegative: Bool = x.sign == .minus
		let threeQuarterPi: Wide = (WideConstants.pi * Wide(Int(3))).divided(bySmall: 4)
		let quarterPi: Wide = WideConstants.pi.divided(bySmall: 4)
		if y.isInfinite {
			if x.isInfinite {
				let angle: Wide = xNegative ? threeQuarterPi : quarterPi
				return (yNegative ? angle.negated : angle).decimal128()
			}
			return signedHalfPi(yNegative)
		}
		if x.isInfinite {
			// A finite y: zero beside +infinity, π beside −infinity, each with y's sign.
			if !xNegative { return Decimal128(sign: y.sign, exponent: 0, significand: 0) }
			return (yNegative ? WideConstants.pi.negated : WideConstants.pi).decimal128()
		}
		if y.isZero {
			if !xNegative { return y }
			return (yNegative ? WideConstants.pi.negated : WideConstants.pi).decimal128()
		}
		if x.isZero { return signedHalfPi(yNegative) }
		guard let wideY = Wide(y), let wideX = Wide(x) else { return Decimal128.nan }
		let ratio: Wide = wideY.absolute * wideX.absolute.reciprocal()
		let angle: Wide = arctangentPositive(ratio)
		let result: Wide = xNegative ? WideConstants.pi - angle : angle
		return (yNegative ? result.negated : result).decimal128()
	}
}
