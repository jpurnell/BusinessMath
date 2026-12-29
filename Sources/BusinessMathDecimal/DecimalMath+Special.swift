import DecimalCore
import Numerics

/// The error function, the gamma function and the logarithm of its magnitude, for `Decimal128`.
///
/// Each is computed in ``Wide``, 100 digits, and rounded once to 34. The methods follow
/// mpmath (libmp/gammazeta.py and libmp/libhyper.py), which is also what the fixture in
/// `RealDecimal128FunctionTests` is generated from, except where a comment says otherwise:
///
/// - `gamma`, `logGamma`: mpmath's `mpf_gamma`. Shift the argument up to 80 by multiplying the
///   factors `x(x + 1)…`, apply Stirling's series there, and divide. A negative argument uses the
///   reflection formula `Γ(x)·Γ(1 − x) = π / sin(πx)`.
/// - `erf`: the Taylor series, summed in the positive form `erf x = 2x/√π·e^(−x²)·Σ(2x²)ⁿ/(2n+1)!!`
///   (Abramowitz and Stegun 7.1.6), which has no cancellation, unlike the alternating series
///   mpmath's `mpf_erf` sums at raised precision.
/// - `erfc`: below 6, one minus `erf`, at 100 digits; from 6 up, the continued fraction
///   (Abramowitz and Stegun 7.1.14), where mpmath's `mpf_erfc` sums an asymptotic series. Forming
///   `1 − erf` for large `x` cancels away every digit, and the series that replaces it in mpmath
///   needs `x` near 15 before it reaches 34 digits, so the fraction is used from 6.
@available(anyAppleOS 26.0, *)
extension DecimalMath {

	// MARK: Thresholds (measured with mpmath, 60 digits)

	/// Above this `gamma` is infinity: Γ(2124.55) is the largest value decimal128 holds.
	static let gammaCeiling: Int = 2_200
	/// Below this a non-integer `gamma` is zero: Γ(−5000.5) is about 10^-16000.
	static let gammaFloor: Int = -5_000
	/// `erf` is one and `erfc` is two or zero past this: erfc(9) is 4e-37, under half a unit of 1.
	static let erfSaturation: Int = 9
	/// Where the series for `erf` gives way to the continued fraction for `erfc`.
	static let erfSwitch: Int = 6
	/// `erfc` is zero from here: erfc(119.2313) is half the smallest subnormal.
	static let erfcUnderflow: Int = 120

	// MARK: erf and erfc

	/// `erf(a)` for `0 < a < 6`, from the series with no cancellation.
	static func erfSeries(_ a: Wide) -> Wide? {
		let square: Wide = a * a
		let twiceSquare: Wide = square + square
		var term: Wide = Wide.one
		var sum: Wide = Wide.one
		var n: UInt32 = 1
		while n < 2_000 {
			term = (term * twiceSquare).divided(bySmall: 2 * n + 1)
			if term.isZero || term.topExponent < sum.topExponent - (Wide.precision + 3) { break }
			sum = sum + term
			n += 1
		}
		guard let decay = Wide.exp(square.negated) else { return nil }
		let front: Wide = WideConstants.twoOverSqrtPi * a
		return front * decay * sum
	}

	/// `erfc(a)` for `6 ≤ a ≤ 120`, from `e^(−a²)/(√π·K)` where
	/// `K = a + (1/2)/(a + 1/(a + (3/2)/(a + …)))`.
	///
	/// The convergents are formed by the forward recurrence `Aₙ = a·Aₙ₋₁ + (n/2)·Aₙ₋₂`, which has
	/// positive terms and so no cancellation. It stops when two convergents eight steps apart
	/// agree to 102 digits.
	static func erfcContinuedFraction(_ a: Wide) -> Wide? {
		var pBefore: Wide = Wide.one
		var p: Wide = a
		var qBefore: Wide = Wide.zero
		var q: Wide = Wide.one
		var previous: Wide = Wide.zero
		var n: Int = 1
		while n < 20_000 {
			let weight: Wide = Wide(n)
			let nextP: Wide = a * p + (weight * pBefore).divided(bySmall: 2)
			let nextQ: Wide = a * q + (weight * qBefore).divided(bySmall: 2)
			pBefore = p
			p = nextP
			qBefore = q
			q = nextQ
			if n % 8 == 0 {
				let quotient: Wide = p * q.reciprocal()
				let gap: Wide = (quotient - previous).absolute
				if gap.isZero || gap.topExponent < quotient.topExponent - (Wide.precision + 2) { break }
				previous = quotient
			}
			n += 1
		}
		let halfOverSqrtPi: Wide = WideConstants.twoOverSqrtPi * Wide(5, exponent: -1)
		guard let decay = Wide.exp((a * a).negated) else { return nil }
		return decay * halfOverSqrtPi * q * p.reciprocal()
	}

	/// The error function.
	static func erf(_ x: Decimal128) -> Decimal128 {
		if x.isNaN || x.isZero { return x }
		if x.isInfinite { return x.sign == .minus ? -1 : 1 }
		guard let wide = Wide(x) else { return Decimal128.nan }
		let a: Wide = wide.absolute
		let result: Wide
		if a.isBelow(erfSwitch) {
			guard let series = erfSeries(a) else { return Decimal128.nan }
			result = series
		} else if a.isBelow(erfSaturation) {
			guard let tail = erfcContinuedFraction(a) else { return Decimal128.nan }
			result = Wide.one - tail
		} else {
			return x.sign == .minus ? -1 : 1
		}
		return (wide.negative ? result.negated : result).decimal128()
	}

	/// The complementary error function.
	static func erfc(_ x: Decimal128) -> Decimal128 {
		if x.isNaN { return x }
		if x.isInfinite { return x.sign == .minus ? 2 : 0 }
		if x.isZero { return 1 }
		guard let wide = Wide(x) else { return Decimal128.nan }
		let a: Wide = wide.absolute
		if !a.isBelow(erfcUnderflow) { return wide.negative ? 2 : 0 }
		if a.isBelow(erfSwitch) {
			guard let series = erfSeries(a) else { return Decimal128.nan }
			return (wide.negative ? Wide.one + series : Wide.one - series).decimal128()
		}
		guard let tail = erfcContinuedFraction(a) else { return Decimal128.nan }
		let two: Wide = Wide(Int(2))
		return (wide.negative ? two - tail : tail).decimal128()
	}

	// MARK: exp2

	/// The largest `|x|` for which `2^x` can be a finite nonzero value: 2^20414 is above the type's
	/// largest value, and 2^-22000 is under half its smallest subnormal.
	static let exp2Limit: Int = 22_000

	/// `2^x`, correctly rounded.
	///
	/// A whole `x` is formed exactly: `2^n` by repeated squaring, and `2^-n` as `5^n × 10^-n`, which
	/// is exact while it has 100 digits or fewer, so the cases where the exact value is a tie at
	/// 35 digits (`2^-50` ends in a 5 there) round half to even and not by a stray digit. A
	/// fractional `x` is `e^(x·ln 2)` in 100 digits, whose value is never a tie. Either way the
	/// result is rounded once, to 34 digits, and overflow and underflow are the rounding's own.
	static func exp2(_ x: Decimal128) -> Decimal128 {
		if x.isNaN { return x }
		if x.isInfinite { return x.sign == .minus ? 0 : Decimal128.infinity }
		if x.isZero { return 1 }
		if x > Decimal128(exp2Limit) { return Decimal128.infinity }
		if x < Decimal128(-exp2Limit) { return 0 }
		guard let wide = Wide(x) else { return Decimal128.nan }
		if isWhole(x), let n = Int(exactly: x) {
			let exponent: Int = Swift.abs(n)
			let base: Wide = n < 0 ? Wide(Int(5)) : Wide(Int(2))
			let power: Wide = Wide.power(base, exponent)
			return (n < 0 ? power.scaled(byPowerOfTen: -exponent) : power).decimal128()
		}
		guard let value = Wide.exp(wide * WideConstants.ln2) else { return Decimal128.nan }
		return value.decimal128()
	}

	// MARK: sin(πx)

	/// The exact reduction behind `sin(πx)` for a finite non-integer `x`: the sign of `sin(πx)`,
	/// and `g = min(f, 1 − f)` in `(0, ½]` for the fractional part `f` of `|x|`, so that
	/// `|sin(πx)| = sin(πg)`.
	///
	/// `x` is split exactly into a whole part and a fraction, and the sign follows from the whole
	/// part's parity: `sin(π(w + f)) = (−1)^w sin(πf)`, and `sin(−π(w + f)) = −(−1)^w sin(πf)`.
	///
	/// - Returns: `nil` for an integer, where the sine is zero, or an `x` that is not finite.
	static func reduceSinPi(_ x: Decimal128) -> (negative: Bool, nearer: Wide)? {
		guard let wide = Wide(x), !wide.isZero, wide.exponent < 0 else { return nil }
		let places: Int = -wide.exponent
		let whole: Natural = wide.magnitude.shiftedRight(digits: places)
		let fractionDigits: Natural = wide.magnitude.subtracting(whole.shiftedLeft(digits: places))
		guard !fractionDigits.isZero else { return nil }
		let fraction: Wide = Wide(negative: false, magnitude: fractionDigits, exponent: wide.exponent)
		let complement: Wide = Wide.one - fraction
		let nearer: Wide = Wide.compare(fraction, complement) <= 0 ? fraction : complement
		let negative: Bool = wide.negative ? !whole.isOdd : whole.isOdd
		return (negative, nearer)
	}

	/// `sin(πx)`, with an integer `x` giving zero.
	///
	/// The reduction is exact (``reduceSinPi(_:)``), the product with π is formed in 100 digits,
	/// and the sine is ``Fixed38/sineSeries(_:)``, which gives `sin(t)/t` to 38 digits. So the
	/// result is relative-accurate to about 10^-37 however close `x` is to an integer, which is
	/// within one unit in the last place of 34 digits. Internal, and called by no production
	/// code: the public `sin` is computed in `Wide` (see `WideTrigonometry.swift`), whose 100-digit
	/// series this 38-digit one was too coarse to match. It is kept, and tested directly against
	/// mpmath, because `Fixed38.sineSeries` underneath it is the only 38-digit sine.
	static func sinPi(_ x: Decimal128) -> Decimal128 {
		if x.isNaN || x.isInfinite { return Decimal128.nan }
		guard let parts = reduceSinPi(x) else { return x.isFinite ? 0 : Decimal128.nan }
		let angle: Wide = WideConstants.pi * parts.nearer
		guard let square = (angle * angle).fixed38(),
			  let series = Fixed38.sineSeries(square) else { return Decimal128.nan }
		let magnitude: Wide = angle * Wide(fixed38: series)
		return (parts.negative ? magnitude.negated : magnitude).decimal128()
	}

	/// The sign and magnitude of `sin(πx)` to 100 digits, for the reflection formula.
	///
	/// A reflection feeds `log|sin(πx)|` into a `log Γ` that is itself near zero at isolated
	/// negative arguments, and 38 digits of absolute error there is unbounded in units of the last
	/// place. Measured: through ``sinPi(_:)`` `gamma(-1287.4727…)` came out one unit off, and
	/// `logGamma(-2.4259…)` was off by 1.3e-4 of a unit past correct rounding and would be worse
	/// nearer the zero at −2.4570. So the reflection sums the Taylor series of sine at 100 digits.
	static func sinPiParts(_ x: Decimal128) -> (negative: Bool, magnitude: Wide)? {
		guard let parts = reduceSinPi(x) else { return nil }
		let angle: Wide = WideConstants.pi * parts.nearer
		return (parts.negative, sineTaylor(angle))
	}

	/// `sin(t)` for `0 < t ≤ π/2` by its Taylor series, summed until a term is 103 digits below
	/// the sum, so a small `t` keeps all its digits.
	static func sineTaylor(_ t: Wide) -> Wide {
		let square: Wide = t * t
		var term: Wide = t
		var sum: Wide = t
		var n: UInt32 = 1
		while n < 400 {
			let divisor: UInt32 = (2 * n) * (2 * n + 1)
			term = (term * square).divided(bySmall: divisor).negated
			if term.isZero || term.topExponent < sum.topExponent - (Wide.precision + 3) { break }
			sum = sum + term
			n += 1
		}
		return sum
	}

	// MARK: gamma and logGamma

	/// Whether a finite `x` is a whole number.
	static func isWhole(_ x: Decimal128) -> Bool { x == x.rounded(.towardZero) }

	/// `Γ(x)` for a positive `x` as a `Wide`, for `x ≤ 2200`.
	static func gammaPositive(_ x: Wide) -> Wide? {
		guard let shifted = Wide.logGammaShifted(x), let value = Wide.exp(shifted.logGamma) else { return nil }
		guard let product = shifted.product else { return value }
		return value * product.reciprocal()
	}

	/// The gamma function.
	static func gamma(_ x: Decimal128) -> Decimal128 { gamma(x, fastPath: true) }

	/// The gamma function from ``Wide`` alone: what ``gamma(_:)`` returned before its fast path, and what it returns
	/// wherever the fast path's bound does not decide.
	static func gammaReference(_ x: Decimal128) -> Decimal128 { gamma(x, fastPath: false) }

	/// Whether `x` takes the branch of ``gamma(_:)`` that ``gammaPositive(_:)`` answers: positive, below the ceiling,
	/// and not a whole number below 200. The predicates are the branch's own, so the fast path is tried exactly there.
	static func gammaTakesShiftedPath(_ x: Decimal128) -> Bool {
		guard x.isFinite, !x.isZero, x.sign == .plus, let wide = Wide(x) else { return false }
		if !wide.isBelow(gammaCeiling) { return false }
		if isWhole(x), wide.isBelow(200) { return false }
		return true
	}

	/// The gamma function; `fastPath` decides whether ``DecimalFastPath`` is consulted in the shifted branch.
	static func gamma(_ x: Decimal128, fastPath: Bool) -> Decimal128 {
		if x.isNaN { return x }
		if x.isInfinite { return x.sign == .minus ? Decimal128.nan : x }
		if x.isZero { return x.sign == .minus ? -Decimal128.infinity : Decimal128.infinity }
		guard let wide = Wide(x) else { return Decimal128.nan }
		if x.sign == .plus {
			if !wide.isBelow(gammaCeiling) { return Decimal128.infinity }
			if isWhole(x), wide.isBelow(200) {
				// (n − 1)! is a product of whole numbers, exact until it passes 100 digits.
				guard let n = Int(exactly: x) else { return Decimal128.nan }
				var factorial: Wide = Wide.one
				for factor in 2..<Swift.max(n, 2) { factorial = factorial * Wide(factor) }
				return factorial.decimal128()
			}
			if fastPath, let fast = DecimalFastPath.value(.gamma, x) { return fast }
			guard let value = gammaPositive(wide) else { return Decimal128.nan }
			return value.decimal128()
		}
		// A negative whole number is a pole.
		guard let sine = sinPiParts(x) else { return Decimal128.nan }
		let underflow: Bool = x < Decimal128(gammaFloor)
		if underflow { return Decimal128(sign: sine.negative ? .minus : .plus, exponent: 0, significand: 0) }
		// Γ(x) = π / (sin(πx)·Γ(1 − x)).
		let reflected: Wide = Wide.one - wide
		guard let shifted = Wide.logGammaShifted(reflected), let growth = Wide.exp(shifted.logGamma) else {
			return Decimal128.nan
		}
		let denominator: Wide = sine.magnitude * growth
		var numerator: Wide = WideConstants.pi
		if let product = shifted.product { numerator = numerator * product }
		let magnitude: Wide = numerator * denominator.reciprocal()
		return (sine.negative ? magnitude.negated : magnitude).decimal128()
	}

	/// The logarithm of the magnitude of the gamma function.
	static func logGamma(_ x: Decimal128) -> Decimal128 {
		if x.isNaN { return x }
		if x.isInfinite { return Decimal128.infinity }
		if x.isZero { return Decimal128.infinity }
		if x == 1 || x == 2 { return 0 }
		guard let wide = Wide(x) else { return Decimal128.nan }
		if x.sign == .plus {
			guard let value = logGammaPositive(wide) else { return Decimal128.nan }
			return value.decimal128()
		}
		// A negative whole number is a pole.
		guard let sine = sinPiParts(x) else { return Decimal128.infinity }
		// log|Γ(x)| = log π − log|sin πx| − log Γ(1 − x).
		let reflected: Wide = Wide.one - wide
		guard let above = logGammaPositive(reflected),
			  let logPi = Wide.ln(WideConstants.pi),
			  let logSine = Wide.ln(sine.magnitude) else { return Decimal128.nan }
		let reflection: Wide = logPi - logSine
		return (reflection - above).decimal128()
	}

	/// `log Γ(x)` for a positive `x`: Stirling's series, after shifting a small `x` up.
	static func logGammaPositive(_ x: Wide) -> Wide? {
		guard let shifted = Wide.logGammaShifted(x) else { return nil }
		guard let product = shifted.product else { return shifted.logGamma }
		guard let logProduct = Wide.ln(product) else { return nil }
		return shifted.logGamma - logProduct
	}
}
