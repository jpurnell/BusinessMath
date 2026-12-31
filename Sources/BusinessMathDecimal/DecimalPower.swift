import DecimalCore
import Numerics

// `x^y` and `x^n`, correctly rounded (2026-12-31; derivation in
// `Scripts/reference-fixtures/evidence/2026-12-29_decimal_measure/POW_CORRECTLY_ROUNDED.md`).
//
// The order of the work, for a finite nonzero `x` and `y`:
//
// 1. A whole `n` whose power is exact in 34 digits keeps the old exact result by repeated squaring, encoding and all
//    (`1.05^2` is `1.1025`). So does `|n| ≤ 2` and `n = −1`, one correctly rounded operation each.
// 2. A whole `n` whose exact power, without trailing zeros, is below 10^35 and has to be rounded is rounded from that
//    exact integer, half to even, at the position decimal128 rounds it: the 35th digit of a normal result, or 10^-6176
//    for a subnormal one. Every exact tie of a whole power is of this kind (``exactWholeRounding(_:_:_:)``).
// 3. ``DecimalFastPath/wholePowerEstimate(_:_:)``: binary powering in ``Float192``, for `|n| ≤ 2^40`.
// 4. ``DecimalFastPath/powerEstimate(logarithm:exponent:)``: `e^(y·ln x)` in ``Float192``.
// 5. ``DecimalMath/powerReference(_:_:)``: the same in ``Wide``, 100 digits. Where the 100-digit value lies within
//    10^-50 of a rounding unit of the midpoint at the position it rounds at, the side is settled exactly, by comparing
//    `x^a` with the midpoint to the power `b` (`y = a/b`) in ``Natural``, when those numbers have at most 20,000 digits
//    (``midpointResolved(_:_:_:)``). Beyond that size the 100-digit value decides: see the note on the reference.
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
		if special { return ieeeSpecialPower(x, y) }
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

	/// `x^y` where `x` or `y` is zero, infinite or NaN: IEEE 754-2019 §9.2.1 (C's `pow`, Annex F), owner's decision of
	/// 2026-12-31. Until then these went through swift-numerics' `Double.pow` on stand-ins, which returns NaN for every
	/// negative base, so `pow(−2, 0)`, `pow(0, 0)`, `pow(−inf, 3)` and `pow(−1, inf)` were NaN.
	///
	/// The rules, in the order the standard's table needs them (an "odd integer" is read from the coefficient,
	/// ``isOddWhole(_:)``, so a 34-digit odd `y` counts):
	///
	/// 1. `y = ±0`: 1, for every `x`, NaN included.
	/// 2. `x = +1`: 1, for every `y`, NaN included.
	/// 3. `x` or `y` NaN: NaN.
	/// 4. `x = ±0`: for `y < 0`, `±inf` with the sign of `x` if `y` is an odd integer, else `+inf` (`−inf` included);
	///    for `y > 0`, `±0` with the sign of `x` if `y` is an odd integer, else `+0` (`+inf` included).
	/// 5. `y = ±inf` (`x` finite and nonzero): 1 for `x = −1`; `+inf` if `|x| > 1` and `y = +inf` or `|x| < 1` and
	///    `y = −inf`; `+0` otherwise.
	/// 6. `x = +inf`: `+0` for `y < 0`, `+inf` for `y > 0`.
	/// 7. `x = −inf`: as `pow(−0, −y)`: `−0` for a negative odd integer, `+0` for any other `y < 0`; `−inf` for a positive
	///    odd integer, `+inf` for any other `y > 0`.
	///
	/// Each result is encoded as `Decimal128(shortest:)` of the corresponding `Double` (1, ±0, ±inf, NaN), as the
	/// special results were before. Every other case (finite nonzero `x` and `y`) is the correctly rounded path.
	static func ieeeSpecialPower(_ x: Decimal128, _ y: Decimal128) -> Decimal128 {
		let one: Decimal128 = Decimal128(shortest: 1.0)
		let positiveZero: Decimal128 = Decimal128(shortest: 0.0)
		let negativeZero: Decimal128 = Decimal128(shortest: -0.0)
		let positiveInfinity: Decimal128 = Decimal128(shortest: Double.infinity)
		let negativeInfinity: Decimal128 = Decimal128(shortest: -Double.infinity)
		if y.isZero { return one }
		if x.isFinite, x.sign == .plus, x == 1 { return one }
		if x.isNaN || y.isNaN { return Decimal128(shortest: Double.nan) }
		let oddInteger: Bool = y.isFinite && y == y.rounded(.towardZero) && isOddWhole(y)
		let negativeY: Bool = y.sign == .minus
		if x.isZero {
			if negativeY { return oddInteger && x.sign == .minus ? negativeInfinity : positiveInfinity }
			return oddInteger && x.sign == .minus ? negativeZero : positiveZero
		}
		if y.isInfinite {
			let magnitude: Decimal128 = x.magnitude
			if magnitude == 1 { return one }
			return (magnitude > 1) == !negativeY ? positiveInfinity : positiveZero
		}
		if x.sign == .plus { return negativeY ? positiveZero : positiveInfinity }
		if negativeY { return oddInteger ? negativeZero : positiveZero }
		return oddInteger ? negativeInfinity : positiveInfinity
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
		// The special cases (and n = 0, IEEE's pow(x, ±0)) take the same rules as the real-exponent overload, so the two
		// agree bit for bit on every whole value. Decimal128(n) is exact for every Int, Int.min included.
		if n == 0 || !x.isFinite || x.isZero { return ieeeSpecialPower(x, Decimal128(n)) }
		if n == 1 || n == 2 || n == -1 { return wholePower(x, n, exact: &exact) }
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
		if let tie = exactWholeRounding(parts.coefficient, parts.exponent, n) {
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

	/// `|x|^n` rounded half to even from the exact power, where the power without trailing zeros is below 10^35 and has
	/// to be rounded; `nil` otherwise.
	///
	/// **Where a whole power can be a tie.** With `x = M × 10^e` and `M` free of trailing zeros, `M^n` has none either (its
	/// last digit is that of `M` to the power `n`, never 0). For a negative `n`, `1/x` is a terminating decimal only for
	/// `M = 2^i` (`5^i × 10^-i`) or `M = 5^j` (`2^j × 10^-j`), and `M` becomes that. So the exact value is `P × 10^s`
	/// with `P = M^|n|` free of trailing zeros. decimal128 rounds it at the quantum `Q = max(d + s − 34, −6176)`, `d` the
	/// digits of `P`; the digits dropped are `Q − s`, and their value is `P mod 10^(Q − s)`. That is exactly half a unit
	/// only if one digit is dropped and it is 5 (two or more dropped digits ending in a nonzero digit are not `50…0`).
	/// One dropped digit means `Q = s + 1`: either `d = 35` (a normal result, its 35th digit) or `s = −6177` with
	/// `d ≤ 35` (a subnormal result, rounded at 10^-6176). Both have `P < 10^35`, which is what this function forms
	/// exactly; it also rounds every other `P < 10^35` that must be rounded, subnormal ones included, so all of those
	/// are exact as well. A power of 2 or more digits past 35 is not a tie and goes on to the estimates.
	static func exactWholeRounding(_ coefficient: UInt128, _ exponent: Int, _ n: Int) -> Decimal128? {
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
			// One of the two counts is zero: base is free of factors of ten. 1/base = base' × 10^-k with base' = 5^twos
			// (base = 2^twos) or 2^fives (base = 5^fives). base' is formed only if it is below 10^35, through the
			// overflow-checked `boundedPower`: base' ≥ 10^35 makes the power base'^|n| ≥ 10^35 for every n ≤ −1, which
			// has 36 digits or more and is neither a tie nor exact in 34 (the derivation above), so `nil` is the right
			// answer, not a refusal. Concretely 5^twos < 10^35 exactly when twos ≤ 50, and 2^fives < 10^35 for every
			// fives ≤ 48 (a coefficient below 10^34 holds no more), so only twos from 51 to 112 return here. Until
			// 2026-12-31 base' was built by repeated multiplication in UInt128, which trapped for twos ≥ 56. With |n| the
			// power is base'^|n| = 5^(twos·|n|) or 2^(fives·|n|), below 10^35 exactly when twos·|n| ≤ 50 or fives·|n| ≤ 116;
			// `boundedPower` below tests that without forming anything larger.
			let k: Int = Swift.max(twos, fives)
			// k − twos twos and k − fives fives, one of the counts zero, so the product of the two is one of them.
			guard let two = boundedPower(2, UInt(k - twos), below: tenTo35),
				  let five = boundedPower(5, UInt(k - fives), below: tenTo35) else { return nil }
			base = two * five
			shift = -shift - k
		}
		// A power of ten is exact or out of range, and never a tie; leave it to the other paths.
		guard base > 1, let power = boundedPower(base, n.magnitude, below: tenTo35) else { return nil }
		// base ≥ 2 and base^|n| < 10^35 < 2^117, so |n| ≤ 116: `Int(n.magnitude)` cannot trap (it would only for
		// n = Int.min, whose power overflows inside `boundedPower`), and |shift| ≤ 6,111 + 34 + 112 keeps the product
		// below 7.3·10^5.
		let scale: Int = shift * Int(n.magnitude)
		var digits: Int = 1
		var probe: UInt128 = power
		while probe >= 10 {
			probe /= 10
			digits += 1
		}
		var place: Int = Swift.max(digits + scale - 34, -ZivRounding.exponentBias)
		let dropped: Int = place - scale
		guard dropped >= 1, place <= ZivRounding.highestExponent else { return nil }
		var kept: UInt128 = 0
		if dropped <= 35 {
			var unit: UInt128 = 1
			for _ in 0..<dropped { unit *= 10 }
			kept = power / unit
			let rest: UInt128 = power % unit
			let half: UInt128 = unit / 2
			if rest > half || (rest == half && kept % 2 == 1) { kept += 1 }
		}
		// dropped > 35: the value is below a tenth of the quantum (10^-6176) and rounds to zero.
		if kept == ZivRounding.tenTo34 {
			kept = ZivRounding.tenTo33
			place += 1
		}
		guard place <= ZivRounding.highestExponent else { return nil }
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
	/// That accuracy is taken from the stated accuracy of ``Wide/ln(_:)``, ``Wide/exp(_:)`` and the series, as every other
	/// reference function here takes it; it is not derived here. Where the 100-digit value lies within 10^-50 of a unit
	/// of the position it rounds at (the 35th digit, or 10^-6176 for a subnormal) from a midpoint, the side is settled
	/// exactly by ``midpointResolved(_:_:_:)`` whenever its numbers have at most 20,000 digits: every whole `y` with
	/// `|y|·digits(x) ≤ 20,000`, and every fractional `y = a/b` with `b ≤ 120` and `|a|·digits(x) ≤ 20,000`, which
	/// includes every input whose `x^y` is exactly a midpoint (section 5 of the derivation). **Outside those sizes a value
	/// that close to a midpoint is rounded by the side the 100 digits fall on**: correct if the stated accuracy holds,
	/// and not proved. No such input has been seen (POW_CORRECTLY_ROUNDED.md, section 13).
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
		if let midpoint = midpointResolved(value, x, y) { return midpoint }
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

	/// The rounding of `value` (the 100-digit `x^y`) settled exactly, where it lies within 10^-50 of a rounding unit of
	/// a midpoint; `nil` where it does not, or where the exact comparison would be too large.
	///
	/// The rounding position is decimal128's: the quantum `Q` is `value.exponent + max(count − 34, 0)`, raised to −6176
	/// for a subnormal result (``Wide/decimal128()`` does the same). With `k` the digits above `Q`, the midpoint is
	/// `(10k + 5) × 10^(Q−1)`, and ``powerVersusMidpoint(_:_:_:_:)`` says on which side of it `x^y` lies, or that it is
	/// on it. Then the result is `k` or `k + 1`, ties to even.
	///
	/// **When `x^y` can be a midpoint at all.** Write `y = a/b` in lowest terms (`b = 2^i 5^j`, since `y` is decimal) and
	/// the midpoint `c`. `c^b = x^a`, so each prime's exponent in `x` is a multiple of `b`. With `x = M × 10^e` and `M` free
	/// of trailing zeros: a prime other than 2 and 5 in `M` needs `M ≥ 3^b`, so `b ≤ 71`; otherwise `M = 2^α` or `5^β`
	/// with `α ≤ 112`, `β ≤ 48`, and `b` divides `v2(x) − v5(x) = ±α` or `±β`, so `b ≤ 112`; and `M = 1` makes `x` a
	/// power of ten, whose powers are powers of ten (never midpoints, whose last nonzero digit is 5) or irrational. The
	/// midpoint's coefficient `10k + 5` has at most 35 digits, so `c^b` has at most `120 × 35` digits and `x^a` the
	/// same number (up to powers of ten), well inside the 20,000 allowed. So every exact midpoint, at any rounding
	/// position, normal or subnormal, is recognised.
	static func midpointResolved(_ value: Wide, _ x: Decimal128, _ y: Decimal128) -> Decimal128? {
		let digits: Natural = value.magnitude
		let count: Int = digits.digitCount
		guard count > 0 else { return nil }
		var place: Int = Swift.max(value.exponent + Swift.max(count - 34, 0), -ZivRounding.exponentBias)
		let drop: Int = place - value.exponent
		guard drop >= 51 else { return nil }
		let first: UInt32 = digits.digit(at: drop - 1)
		guard first == 5 || first == 4 else { return nil }
		for position in (drop - 51)..<(drop - 1) {
			let digit: UInt32 = digits.digit(at: position)
			if first == 5, digit != 0 { return nil }
			if first == 4, digit != 9 { return nil }
		}
		let kept: Natural = digits.shiftedRight(digits: drop)
		let midpoint: Natural = kept.multiplied(bySmall: 10).adding(Natural(UInt64(5)))
		guard let side = powerVersusMidpoint(midpoint, place - 1, x, y) else { return nil }
		var rounded: Natural = kept
		if side > 0 || (side == 0 && kept.isOdd) { rounded = rounded.adding(Natural(UInt64(1))) }
		if rounded.digitCount > 34 {
			rounded = rounded.shiftedRight(digits: 1)
			place += 1
		}
		guard let coefficient = rounded.toUInt128(), place <= ZivRounding.highestExponent else { return nil }
		return Decimal128(
			sign: .plus, exponentBitPattern: UInt(place + ZivRounding.exponentBias), significandBitPattern: coefficient)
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

	/// The largest number of digits ``powerVersusMidpoint(_:_:_:_:)`` forms.
	static let exactComparisonDigits: Int = 20_000

	/// The sign of `x^y − c × 10^g` for a positive finite `x`, exactly: −1, 0 or 1; `nil` if the numbers would be too
	/// large (``exactComparisonDigits``) or `y` is not a quotient `a/b` with `b ≤ 120`.
	///
	/// With `y = a/b` in lowest terms and `t ↦ t^b` increasing on the positives, the sign of `x^y − c·10^g` is that of
	/// `x^a − (c·10^g)^b`. For `a ≥ 0` both sides are whole numbers times powers of ten, compared after aligning the
	/// powers; for `a < 0` it is the sign of `1 − (c·10^g)^b · x^|a|`.
	static func powerVersusMidpoint(_ c: Natural, _ g: Int, _ x: Decimal128, _ y: Decimal128) -> Int? {
		guard var exponentParts = ZivRounding.parts(y), var baseParts = ZivRounding.parts(x) else { return nil }
		while exponentParts.coefficient % 10 == 0 {
			exponentParts.coefficient /= 10
			exponentParts.exponent += 1
		}
		while baseParts.coefficient % 10 == 0 {
			baseParts.coefficient /= 10
			baseParts.exponent += 1
		}
		// y = a/b in lowest terms.
		var a: UInt128 = exponentParts.coefficient
		var b: Int = 1
		if exponentParts.exponent >= 0 {
			guard exponentParts.exponent <= 4 else { return nil }
			for _ in 0..<exponentParts.exponent { a *= 10 }
		} else {
			let places: Int = -exponentParts.exponent
			var twos: Int = 0
			var fives: Int = 0
			var rest: UInt128 = a
			while rest % 2 == 0, twos < places {
				rest /= 2
				twos += 1
			}
			rest = a
			while rest % 5 == 0, fives < places {
				rest /= 5
				fives += 1
			}
			for _ in 0..<(places - twos) {
				b *= 2
				guard b <= 120 else { return nil }
			}
			for _ in 0..<(places - fives) {
				b *= 5
				guard b <= 120 else { return nil }
			}
			for _ in 0..<twos { a /= 2 }
			for _ in 0..<fives { a /= 5 }
		}
		guard a <= UInt128(exactComparisonDigits) else { return nil }
		let power: Int = Int(a)
		let baseDigits: Int = Natural(baseParts.coefficient).digitCount
		guard power * baseDigits <= exactComparisonDigits, b * c.digitCount <= exactComparisonDigits else { return nil }
		let left: Natural = naturalPower(c, b)
		let leftExponent: Int = g * b
		let right: Natural = naturalPower(Natural(baseParts.coefficient), power)
		let rightExponent: Int = baseParts.exponent * power
		if !exponentParts.negative {
			// sign(right·10^rightExponent − left·10^leftExponent)
			return compareScaled(right, rightExponent, left, leftExponent)
		}
		// sign(1 − left·right·10^(leftExponent + rightExponent))
		guard let order = compareScaled(left.multiplied(by: right), leftExponent + rightExponent, Natural(UInt64(1)), 0) else {
			return nil
		}
		return -order
	}

	/// The sign of `p·10^e − q·10^f` for whole `p, q ≥ 1`; `nil` if aligning them would form more than 45,000 digits.
	static func compareScaled(_ p: Natural, _ e: Int, _ q: Natural, _ f: Int) -> Int? {
		let topP: Int = p.digitCount + e
		let topQ: Int = q.digitCount + f
		if topP > topQ { return 1 }
		if topP < topQ { return -1 }
		let low: Int = Swift.min(e, f)
		guard p.digitCount + (e - low) <= 45_000, q.digitCount + (f - low) <= 45_000 else { return nil }
		return Natural.compare(p.shiftedLeft(digits: e - low), q.shiftedLeft(digits: f - low))
	}
}
