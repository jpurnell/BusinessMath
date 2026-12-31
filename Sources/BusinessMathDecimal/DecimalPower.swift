import DecimalCore
import Numerics

// `x^y` and `x^n`, correctly rounded (2026-12-31; derivation in
// `Scripts/reference-fixtures/evidence/2026-12-29_decimal_measure/POW_CORRECTLY_ROUNDED.md`).
//
// The order of the work, for a finite nonzero `x` and `y`:
//
// 1. A whole `n` whose power is exact in 34 digits keeps the old exact result by repeated squaring, encoding and all
//    (`1.05^2` is `1.1025`). So does `|n| ≤ 2` and `n = −1`, one correctly rounded operation each.
// 2. A whole `n` whose exact power has 35 digits is rounded from that exact integer, half to even: the only place an
//    exact tie can come from with a whole exponent.
// 3. ``DecimalFastPath/wholePowerEstimate(_:_:)``: binary powering in ``Float192``, for `|n| ≤ 2^40`.
// 4. ``DecimalFastPath/powerEstimate(logarithm:exponent:)``: `e^(y·ln x)` in ``Float192``.
// 5. ``DecimalMath/powerReference(_:_:)``: the same in ``Wide``, 100 digits, with an exact test for the one
//    case 100 digits cannot settle, a result exactly halfway between two 34-digit numbers.
//
// Steps 3 and 4 return only a result their error bound proves (``ZivRounding``). Every result from steps 2 to 5 carries
// a 34-digit coefficient (the form ``ZivRounding`` gives), except a subnormal one.

@available(anyAppleOS 26.0, *)
extension DecimalFastPath {

	/// `x^n` for a finite nonzero `x` and `1 ≤ |n| ≤ 2^40`, by binary powering of `|x|` in ``Float192``: relative error
	/// at most `(3|n| + 8)u`, `u = 2^-191`, declared as `2^-(190 − L)` with `L` the bit length of `3|n| + 8`.
	///
	/// **Derivation.** ``ZivRounding/float(_:)`` gives `x̂ = |x|(1 + ε)`, `|ε| < 2u`. Each multiply returns its exact
	/// product times `(1 − δ)`, `0 ≤ δ < u`. Right-to-left binary powering forms `x̂^(2^j)` by squaring; the rounding of
	/// the `i`th square is raised to the power `2^(j − i)` in the `j`th, and the result multiplies the squares of the set
	/// bits of `|n|`, so that rounding appears in the result to the power `Σ_{set j ≥ i} 2^(j − i) ≤ ⌊|n|/2^i⌋`. Summed
	/// over the squares that is `|n| − popcount(|n|)`, and the result's own products add `popcount(|n|) − 1` (the first
	/// factor is taken, not multiplied by one). So the computed power is `|x|^|n|·(1 + ε)^|n|·Π(1 − δ_k)` with at most
	/// `|n| − 1` factors `(1 − δ)`: relative error at most `(1 + 2u)^|n|·… − 1 < (3|n| − 1)u·(1 + 2^-140)` for
	/// `|n| ≤ 2^40`. A negative `n` takes ``Float192/reciprocal()``, within `2^-188 = 8u`. In all `(3|n| + 8)u` with
	/// room for the second-order terms; `3|n| + 8 < 2^L` with a whole unit to spare, and the declaration drops one bit more.
	///
	/// Exponents: `|x̂| < 2^20500` and `|n| ≤ 2^40` keep every binary exponent below `2^55`, far inside `Int`.
	static func wholePowerEstimate(_ x: Decimal128, _ n: Int) -> Estimate? {
		guard n != 0, n.magnitude <= 1 << 40, let base = ZivRounding.float(x.magnitude) else { return nil }
		var result: Float192 = Float192.one
		var square: Float192 = base
		var remaining: UInt = n.magnitude
		var first: Bool = true
		while remaining > 0 {
			if remaining & 1 == 1 {
				result = first ? square : result.multiplied(by: square)
				first = false
			}
			remaining >>= 1
			if remaining > 0 { square = square.multiplied(by: square) }
		}
		if n < 0 { result = result.reciprocal() }
		let units: UInt64 = 3 * UInt64(n.magnitude) + 8
		let bits: Int = 190 - (64 - units.leadingZeroBitCount)
		return Estimate(value: result, bound: .relative(bits: bits), decimalShift: 0)
	}

	/// `ln x` for a positive finite `x` other than 1, with a bound on its *relative* error in units of `u = 2^-191`.
	///
	/// `x = m × 10^E` with `m` in `(1/√10, √10]` (``DecimalMath/centred(_:)``), as in ``logarithmEstimate(_:)``, whose
	/// derivation this repeats in relative form:
	///
	/// - `E = 0`, `d = m − 1` exact and `|d| ≤ 2^-8`: `d̂·P(d̂)`, within `4.56u|d|`, and `|ln(1 + d)| ≥ 0.996|d|`:
	///   relative `4.58u`, stated as `4.62`.
	/// - Otherwise the logarithm of `m̂` is within `2u` (the conversion) plus `(3 + 2.5|k|)u` with `|k| ≤ 2` of
	///   ``Float192Math/logarithm(_:)``: absolute `10.01u`. For `E ≠ 0` the sum `E·ln 10 + ln m̂` adds `1.5u·|E|·ln 10 =
	///   3.4539u|E|` for the multiple of the table constant and `u` relative for its own rounding toward zero.
	///
	/// The absolute part is divided by `|L̂|` from ``Float192/approximation`` (relative error `2^-52`; the exact `|L|` is
	/// at least `|L̂|(1 − 2^-50)` wherever the result is below `2^-100`, which is where it is used), and the whole is
	/// multiplied by 1.001: every `Double` operation here rounds a quantity that is then raised by more than its error.
	static func powerLogarithm(_ x: Decimal128) -> (value: Float192, units: Double)? {
		guard x.isFinite, !x.isZero, x.sign == .plus, x != 1 else { return nil }
		let parts = DecimalMath.centred(x)
		if parts.exponent == 0 {
			var flags: DecimalFloatingPointStatusFlags = []
			let difference: Decimal128 = parts.mantissa.subtracting(1, &flags)
			if !flags.contains(.inexact), !difference.isZero, difference.magnitude <= logDirect,
			   let small = ZivRounding.float(difference), let value = Float192Math.logOnePlusSmall(small) {
				return (value, 4.62)
			}
		}
		guard let mantissa = ZivRounding.float(parts.mantissa),
			  let logMantissa = Float192Math.logarithm(mantissa) else { return nil }
		var value: Float192 = logMantissa.value
		var absolute: Double = 10.01
		var relative: Double = 0
		if parts.exponent != 0 {
			guard parts.exponent.magnitude <= 6_300 else { return nil }
			value = Float192Math.signedMultiple(Float192Constants.ln10, parts.exponent).adding(value)
			absolute += 3.4540 * Double(parts.exponent.magnitude)
			relative = 1
		}
		let size: Double = value.magnitude.approximation
		guard size > 0 else { return nil }
		return (value, (absolute / size + relative) * 1.001)
	}

	/// `e^t` for `t = ŷ·L̂` already formed (``powerLogarithm(_:)`` and the conversion of `y`), with `|t̂| < 15,000`.
	///
	/// **Bound.** `ŷ` is within `2u` of `y` (relative), `L̂` within `λu` of `L = ln x`, and the product rounds toward zero
	/// (`u`): `|t̂ − yL| ≤ |t̂|·(λ + 3)u·(1 + 2^-99)`. The reduction is ``exponentialEstimate(_:)``'s: `p = round(t̂/ln 10)`,
	/// `R = t̂ − p·ln 10` with `|R| < 2` required, so `|p|·ln 10 ≤ |t̂| + 2`, the multiple is off by `1.5002u(|t̂| + 2)`
	/// and the subtraction by `2u`; ``Float192Math/exponential(_:)`` with `|k| ≤ 3` adds `167.12u` relative. An absolute
	/// error `Δ` in the argument is a relative `e^Δ − 1` in the result, so the total relative error is at most
	/// `u·(|t̂|(λ + 4.5002) + 172.13)·(1 + 2^-140)`. That is computed in `Double`, raised by 1.001 and one unit, and
	/// declared as `2^-(190 − ⌊log2⌋)`: the next power of two up.
	static func powerEstimate(product t: Float192, logarithmUnits: Double) -> Estimate? {
		let size: Double = t.magnitude.approximation
		guard size < 15_000 else { return nil }
		let estimate: Double = (t.approximation * Float192Math.inverseLn10).rounded()
		guard let power = Int(exactly: estimate) else { return nil }
		var reduced: Float192 = t
		if power != 0 { reduced = t.subtracting(Float192Math.signedMultiple(Float192Constants.ln10, power)) }
		guard reduced.isZero || reduced.exponent <= 1, let value = Float192Math.exponential(reduced) else { return nil }
		let units: Double = (size * (logarithmUnits + 4.5002) + 172.13) * 1.001 + 1
		guard units.isFinite, units < 0x1p100 else { return nil }
		let bits: Int = 190 - Int(units.exponent)
		return Estimate(value: value, bound: .relative(bits: bits), decimalShift: power)
	}

	/// The fast estimate of `x^y` for a positive finite `x` other than 1 and a finite `y` with `10^-50 ≤ |y| < 10^50`,
	/// with `t̂` (for the caller's overflow test), or `nil` where a piece does not apply.
	static func powerParts(_ x: Decimal128, _ y: Decimal128) -> (product: Float192, estimate: Estimate?)? {
		guard let logarithm = powerLogarithm(x), let exponent = ZivRounding.float(y) else { return nil }
		let t: Float192 = exponent.multiplied(by: logarithm.value)
		return (t, powerEstimate(product: t, logarithmUnits: logarithm.units))
	}
}

@available(anyAppleOS 26.0, *)
extension DecimalMath {

	/// `10^50` and `10^-50`: outside them `|y·ln x|` is above `10^15` (`|ln x| ≥ 9.9·10^-35` for `x ≠ 1`), or below
	/// `1.5·10^-46` (`|ln x| ≤ 14,222`), where `x^y` is `0`, infinite, or 1 to 34 digits.
	static let powerHugeExponent: Decimal128 = scaled(1, 50)
	static let powerTinyExponent: Decimal128 = scaled(1, -50)

	/// `x^y`, correctly rounded. The special cases are those of ``pow(_:_:)-(Decimal128,Decimal128)``.
	static func powCorrectlyRounded(_ x: Decimal128, _ y: Decimal128) -> Decimal128 {
		let special: Bool = !x.isFinite || !y.isFinite || x.isZero || y.isZero
		// The special cases are the old function's, unchanged (Double.pow on stand-ins: see POW_CORRECTLY_ROUNDED.md,
		// section 7, for where that differs from IEEE 754's pow).
		if special { return Decimal128(shortest: Double.pow(baseClass(x), exponentClass(y))) }
		let isWhole: Bool = y == y.rounded(.towardZero)
		if isWhole, let n = Int(exactly: y) { return powCorrectlyRounded(x, n) }
		if x.sign == .minus, !isWhole { return Decimal128.nan }
		// A half is a square root, which the type rounds correctly (and encodes as IEEE 754 prefers, as before).
		if y == scaled(5, -1) { return x.squareRoot() }
		// A whole exponent too large for Int: odd or even by its coefficient. (The old pow took every such exponent as
		// even, which is true only past 10^34.)
		let magnitude: Decimal128 = powerOfPositive(correctlyRounded: x.magnitude, y)
		return x.sign == .minus && isOddWhole(y) ? -magnitude : magnitude
	}

	/// Whether a finite whole `y` is odd, from its coefficient. (`y/2` rounds for an odd `y` of 34 digits, so halving
	/// cannot tell.)
	static func isOddWhole(_ y: Decimal128) -> Bool {
		guard let parts = ZivRounding.parts(y), parts.exponent <= 0 else { return false }
		var coefficient: UInt128 = parts.coefficient
		var place: Int = parts.exponent
		while place < 0 {
			coefficient /= 10
			place += 1
		}
		return coefficient % 2 == 1
	}

	/// `x^n` for a whole `n`, correctly rounded.
	static func powCorrectlyRounded(_ x: Decimal128, _ n: Int) -> Decimal128 {
		var exact: Bool = true
		if n == 0 || n == 1 || n == 2 || n == -1 || !x.isFinite || x.isZero { return wholePower(x, n, exact: &exact) }
		guard let parts = ZivRounding.parts(x) else { return Decimal128.nan }
		// Step 1: exact by squaring, which the old function returned and encoded this way. A decimal product is exact
		// when its digits without trailing zeros fit in 34 (the exponent absorbs the zeros), so the test is on the
		// coefficient stripped of them; for a negative n the reciprocal must be exact as well, which `wholePower` reports.
		var stripped: UInt128 = parts.coefficient
		while stripped % 10 == 0 { stripped /= 10 }
		if boundedPower(stripped, n.magnitude, below: ZivRounding.tenTo34) != nil {
			let squared: Decimal128 = wholePower(x, n, exact: &exact)
			if exact { return squared }
		}
		let negative: Bool = parts.negative && n.magnitude & 1 == 1
		let magnitude: Decimal128 = x.magnitude
		let result: Decimal128
		if let tie = exactThirtyFiveDigits(parts.coefficient, parts.exponent, n) {
			result = tie
		} else if let estimate = DecimalFastPath.wholePowerEstimate(magnitude, n),
				  let value = ZivRounding.round(estimate.value, bound: estimate.bound, decimalShift: estimate.decimalShift) {
			result = value
		} else if magnitude == 1 {
			// Only a coefficient of 1 with a nonzero exponent pattern reaches here: 1.000…0^n is exactly 1.
			result = oneRounded
		} else {
			result = powerOfPositive(correctlyRounded: magnitude, Decimal128(n))
		}
		return negative ? -result : result
	}

	/// `base^exponent` if it is below `limit`, else `nil`. Every intermediate is at most the result, so the first one
	/// past the limit ends the search.
	static func boundedPower(_ base: UInt128, _ exponent: UInt, below limit: UInt128) -> UInt128? {
		var result: UInt128 = 1
		var square: UInt128 = base
		var remaining: UInt = exponent
		while remaining > 0 {
			if remaining & 1 == 1 {
				let product = result.multipliedReportingOverflow(by: square)
				guard !product.overflow, product.partialValue < limit else { return nil }
				result = product.partialValue
			}
			remaining >>= 1
			if remaining > 0 {
				let next = square.multipliedReportingOverflow(by: square)
				guard !next.overflow, next.partialValue < limit else { return nil }
				square = next.partialValue
			}
		}
		return result
	}

	/// `10^35`.
	static let tenTo35: UInt128 = ZivRounding.tenTo34 * 10

	/// `|x|^n` rounded half to even when it is exactly a 35-digit number, else `nil`.
	///
	/// With `x = M × 10^e` and `M` free of trailing zeros, `M^n` has none either (its last digit is that of `M` to the
	/// power `n`, never 0), so `|x|^n` is halfway between two 34-digit numbers only if `M^n` has exactly 35 digits and
	/// ends in 5; a power with 36 digits or more has a nonzero digit below the 35th. For a negative `n`, `1/x` is a
	/// terminating decimal only for `M = 2^i` (`5^i × 10^-i`) or `M = 5^j` (`2^j × 10^-j`), and then the same holds.
	static func exactThirtyFiveDigits(_ coefficient: UInt128, _ exponent: Int, _ n: Int) -> Decimal128? {
		var base: UInt128 = coefficient
		var shift: Int = exponent
		while base % 10 == 0 {
			base /= 10
			shift += 1
		}
		if n < 0 {
			var rest: UInt128 = base
			var twos: Int = 0
			var fives: Int = 0
			while rest % 2 == 0 {
				rest /= 2
				twos += 1
			}
			while rest % 5 == 0 {
				rest /= 5
				fives += 1
			}
			guard rest == 1 else { return nil }
			// One of the two counts is zero: base is free of factors of ten.
			let k: Int = Swift.max(twos, fives)
			var reciprocal: UInt128 = 1
			for _ in 0..<(k - twos) { reciprocal *= 2 }
			for _ in 0..<(k - fives) { reciprocal *= 5 }
			base = reciprocal
			shift = -shift - k
		}
		guard let power = boundedPower(base, n.magnitude, below: tenTo35), power >= ZivRounding.tenTo34 else { return nil }
		// base ≥ 2 here (a power of 1 is below 10^34), so |n| ≤ 116 and the product below cannot overflow.
		var kept: UInt128 = power / 10
		let last: UInt128 = power % 10
		if last > 5 || (last == 5 && kept % 2 == 1) { kept += 1 }
		var place: Int = shift * Int(n.magnitude) + 1
		if kept == ZivRounding.tenTo34 {
			kept = ZivRounding.tenTo33
			place += 1
		}
		guard place >= -ZivRounding.exponentBias, place <= ZivRounding.highestExponent else { return nil }
		return Decimal128(
			sign: .plus, exponentBitPattern: UInt(place + ZivRounding.exponentBias), significandBitPattern: kept)
	}

	/// `x^y` for a positive finite `x` and a finite nonzero `y`, correctly rounded: steps 4 and 5 of the file's note.
	static func powerOfPositive(correctlyRounded x: Decimal128, _ y: Decimal128) -> Decimal128 {
		if x == 1 { return oneRounded }
		if y.magnitude >= powerHugeExponent { return (x > 1) == (y.sign == .plus) ? Decimal128.infinity : 0 }
		if y.magnitude < powerTinyExponent { return oneRounded }
		if let parts = DecimalFastPath.powerParts(x, y) {
			// t̂ is within 2^-70 of y·ln x (relative) whenever these are used; the thresholds are those of the old pow.
			let decades: Double = parts.product.approximation * Float192Math.inverseLn10
			if decades > 6_200 { return Decimal128.infinity }
			if decades < -6_300 { return 0 }
			if let estimate = parts.estimate,
			   let value = ZivRounding.round(estimate.value, bound: estimate.bound, decimalShift: estimate.decimalShift) {
				return value
			}
		}
		return powerReference(x, y)
	}

	/// `x^y` for a positive finite `x` other than 1 and a finite `y` with `10^-50 ≤ |y| < 10^50`, in ``Wide``: the
	/// reference for `pow`.
	///
	/// `L = ln x` from ``logOnePlusSeries(_:)`` when `x − 1` is exact and at most `10^-3` (relative accuracy about
	/// `10^-99`), else ``Wide/ln(_:)`` (absolute `10^-97`, so relative `10^-94` where `|L| > 10^-3`). `t = y·L` is
	/// formed exactly in `y` and rounded once, and ``Wide/exp(_:)`` adds about `10^-97`. With `|t| ≤ 14,507` past the
	/// thresholds, the result is within about `1.5·10^-90` of `x^y`, relative.
	///
	/// So a result more than that from the midpoint between two 34-digit numbers rounds correctly. One that is
	/// *exactly* a midpoint has to be recognised: `x^y` is rational there (``exactMidpoint(_:_:_:)``). One that is within
	/// `1.5·10^-90` of a midpoint without being on it would be rounded by whichever side the 100 digits fall, as every
	/// other reference function here is rounded from 100 digits.
	static func powerReference(_ x: Decimal128, _ y: Decimal128) -> Decimal128 {
		guard let wideY = Wide(y) else { return Decimal128.nan }
		let logarithm: Wide
		var flags: DecimalFloatingPointStatusFlags = []
		let difference: Decimal128 = x.subtracting(1, &flags)
		if !flags.contains(.inexact), difference.magnitude <= logSeriesLimit, let small = Wide(difference) {
			logarithm = logOnePlusSeries(small)
		} else {
			guard let wide = Wide(x), let value = Wide.ln(wide) else { return Decimal128.nan }
			logarithm = value
		}
		let t: Wide = wideY * logarithm
		let decades: Double = t.approximation * Float192Math.inverseLn10
		if decades > 6_200 { return Decimal128.infinity }
		if decades < -6_300 { return 0 }
		guard let value = Wide.exp(t) else { return Decimal128.nan }
		if let midpoint = exactMidpoint(value, x, y) { return midpoint }
		let rounded: Decimal128 = value.decimal128()
		// A result that underflows to zero is the zero of the smallest exponent, as the old pow's rounding left it (the
		// thresholds above return the zero of exponent 0, as the old pow's did).
		if rounded.isZero { return Decimal128(sign: .plus, exponentBitPattern: 0, significandBitPattern: 0) }
		return fullCoefficient(rounded)
	}

	/// The same value with a 34-digit coefficient where the exponent range allows: the encoding every computed `pow`
	/// result carries.
	static func fullCoefficient(_ value: Decimal128) -> Decimal128 {
		guard let parts = ZivRounding.parts(value) else { return value }
		var coefficient: UInt128 = parts.coefficient
		var place: Int = parts.exponent
		while coefficient < ZivRounding.tenTo33, place > -ZivRounding.exponentBias {
			coefficient *= 10
			place -= 1
		}
		return Decimal128(
			sign: parts.negative ? .minus : .plus, exponentBitPattern: UInt(place + ZivRounding.exponentBias),
			significandBitPattern: coefficient)
	}

	/// The rounding of `x^y` when it is exactly halfway between two 34-digit numbers and `value` (the 100-digit result)
	/// is within `10^-50` of a unit in its 35th digit of that midpoint; `nil` otherwise.
	///
	/// **When `x^y` can be a midpoint.** Write `y = a/b` in lowest terms (`b = 2^i 5^j`, since `y` is decimal) and the
	/// midpoint `c = C × 10^g` with `C` a 35-digit number ending in 5. `c^b = x^a`. A whole `y` (`b = 1`) never reaches
	/// here with a midpoint (`exactThirtyFiveDigits(_:_:_:)` took every one in `Int` range, and a larger power has more
	/// than 35 digits). For `b > 1`, each prime's exponent in `x` is a multiple of `b`. With `x = M × 10^e`, `M` free of
	/// trailing zeros: a prime other than 2 and 5 in `M` needs `M ≥ 3^b`, so `b ≤ 71`; otherwise `M = 2^α` or `5^β`
	/// with `α ≤ 112`, `β ≤ 48`, and `b` divides `v2(x) − v5(x) = ±α` or `±β`, so `b ≤ 112`; and `M = 1` makes `x` a
	/// power of ten, whose powers are powers of ten or irrational, never midpoints. So `b ≤ 112` (the code allows 120).
	/// Then `C^b` has at most 4,200 digits, `M^|a|` as many (they are equal up to powers of ten, and neither ends in 0),
	/// and the test compares them exactly in ``Natural``.
	static func exactMidpoint(_ value: Wide, _ x: Decimal128, _ y: Decimal128) -> Decimal128? {
		let digits: Natural = value.magnitude
		let count: Int = digits.digitCount
		guard count >= 85 else { return nil }
		let drop: Int = count - 35
		var zeros: Bool = true
		var nines: Bool = true
		for place in (drop - 50)..<drop {
			let digit: UInt32 = digits.digit(at: place)
			if digit != 0 { zeros = false }
			if digit != 9 { nines = false }
		}
		let kept: Natural = digits.shiftedRight(digits: drop)
		let candidate: Natural
		if zeros, kept.digit(at: 0) == 5 {
			candidate = kept
		} else if nines, kept.digit(at: 0) == 4 {
			candidate = kept.adding(Natural(UInt64(1)))
		} else {
			return nil
		}
		let place: Int = value.exponent + drop
		guard isExactPower(candidate, place, x, y) else { return nil }
		var rounded: Natural = candidate.shiftedRight(digits: 1)
		var exponent: Int = place + 1
		if rounded.isOdd { rounded = rounded.adding(Natural(UInt64(1))) }
		if rounded.digitCount > 34 {
			rounded = rounded.shiftedRight(digits: 1)
			exponent += 1
		}
		guard let coefficient = rounded.toUInt128(), exponent >= -ZivRounding.exponentBias,
			  exponent <= ZivRounding.highestExponent else { return nil }
		return Decimal128(
			sign: .plus, exponentBitPattern: UInt(exponent + ZivRounding.exponentBias), significandBitPattern: coefficient)
	}

	/// `base^exponent` in ``Natural``, exactly.
	static func naturalPower(_ base: Natural, _ exponent: Int) -> Natural {
		var result: Natural = Natural(UInt64(1))
		var square: Natural = base
		var remaining: Int = exponent
		while remaining > 0 {
			if remaining & 1 == 1 { result = result.multiplied(by: square) }
			remaining >>= 1
			if remaining > 0 { square = square.multiplied(by: square) }
		}
		return result
	}

	/// Whether `(C × 10^g)^b = x^a` exactly, for `y = a/b` in lowest terms with `b > 1` (see ``exactMidpoint(_:_:_:)``).
	static func isExactPower(_ c: Natural, _ g: Int, _ x: Decimal128, _ y: Decimal128) -> Bool {
		guard var exponentParts = ZivRounding.parts(y), var baseParts = ZivRounding.parts(x) else { return false }
		while exponentParts.coefficient % 10 == 0 {
			exponentParts.coefficient /= 10
			exponentParts.exponent += 1
		}
		guard exponentParts.exponent < 0 else { return false }
		let places: Int = -exponentParts.exponent
		var twos: Int = 0
		var fives: Int = 0
		var rest: UInt128 = exponentParts.coefficient
		while rest % 2 == 0 {
			rest /= 2
			twos += 1
		}
		rest = exponentParts.coefficient
		while rest % 5 == 0 {
			rest /= 5
			fives += 1
		}
		// b = 10^places / gcd(Y, 10^places) = 2^i 5^j.
		let i: Int = Swift.max(0, places - twos)
		let j: Int = Swift.max(0, places - fives)
		guard i <= 6, j <= 2 else { return false }
		var b: Int = 1
		for _ in 0..<i { b *= 2 }
		for _ in 0..<j { b *= 5 }
		guard b > 1, b <= 120 else { return false }
		var a: UInt128 = exponentParts.coefficient
		for _ in 0..<(places - i) { a /= 2 }
		for _ in 0..<(places - j) { a /= 5 }
		while baseParts.coefficient % 10 == 0 {
			baseParts.coefficient /= 10
			baseParts.exponent += 1
		}
		// Both sides have the same digits up to a power of ten; C^b has at most 4,200 (b ≤ 120), so a larger M^|a| is
		// not equal and is not formed.
		guard baseParts.coefficient > 1, a <= 15_000 else { return false }
		let rightDigits: Double = Double(a) * Double.log10(Double(baseParts.coefficient))
		guard rightDigits <= 4_300 else { return false }
		let power: Int = Int(a)
		let left: Natural = naturalPower(c, b)
		let right: Natural = naturalPower(Natural(baseParts.coefficient), power)
		if !exponentParts.negative {
			return left == right && g * b == baseParts.exponent * power
		}
		// c^b · x^|a| = 1: the product is 10^s with s = −(g·b + e·|a|).
		let s: Int = -(g * b + baseParts.exponent * power)
		guard s >= 0 else { return false }
		let product: Natural = left.multiplied(by: right)
		return product.digitCount == s + 1 && product.digit(at: s) == 1 && !product.hasNonzeroDigits(below: s)
	}
}
