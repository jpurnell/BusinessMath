/// A binary floating-point number with a 192-bit significand: the working number of the fast paths.
///
/// `Decimal128` holds 34 digits. ``Wide`` carries 100 and is the reference, but it lives on the heap and
/// rescales by powers of ten, so one function costs tens to hundreds of microseconds. `Float192` is three
/// 64-bit words and a binary exponent, about 57.8 digits, held inline: a multiply is nine word products
/// and a shift. That leaves about 23 digits beyond the 34 a result needs, which is what lets a result be
/// *proved* correctly rounded from an error bound (see ``ZivRounding``), with ``Wide`` answering whenever
/// the proof does not go through.
///
/// The value is `±(significand / 2^192) × 2^exponent`, where the significand is the 192-bit whole number
/// `high·2^128 + middle·2^64 + low` and is normalised: its top bit is set, so the magnitude lies in
/// `[2^(exponent − 1), 2^exponent)`. Zero has all three words zero.
///
/// ## The contract every operation keeps
///
/// Write `u = 2^-191`. **Every operation returns its exact mathematical result rounded toward zero to 192
/// bits**, so the returned value is `exact × (1 − δ)` with `0 ≤ δ < u`:
///
/// | Operation | Result |
/// |---|---|
/// | ``multiplied(by:)`` | the exact product, rounded toward zero |
/// | ``multiplied(bySmall:)`` | the exact product with a 64-bit whole number, rounded toward zero |
/// | ``divided(bySmall:)`` | the exact quotient by a 64-bit whole number, rounded toward zero |
/// | ``adding(_:)``, ``subtracting(_:)`` | the exact sum or difference, rounded toward zero, whatever the signs and however much cancels |
/// | ``scaled(byPowerOfTwo:)``, ``negated``, ``magnitude`` | exact |
/// | ``reciprocal()`` | `(1/x)(1 + ε)` with `|ε| ≤ 2^-188` (not a rounding of the exact value; see there) |
///
/// The significand of a product is at least `2^382` before it is cut to 192 bits, and a sum is cut at
/// its own leading bit, so one dropped unit is less than `2^-191` of the result: that is the `u`. The
/// error derivations in `Float192Functions.swift` use nothing about this type but the table above, and
/// `Float192Tests` checks each row against ``Natural``, an exact whole-number type that shares no code
/// with this one.
///
/// Only whole-number arithmetic decides a result: there is no `Double` on any path whose rounding could
/// differ between platforms. (A `Double` picks the multiple of ln 2 an argument is reduced by, and either
/// neighbouring choice is covered by the error analysis.)
///
/// Exponents are `Int` and are added without wrapping; every caller keeps them within a few thousand, far
/// from the range of `Int`. Word arithmetic uses the overflow-reporting operations and carries by hand.
@available(anyAppleOS 26.0, *)
struct Float192: Sendable, Equatable {

	/// Whether the value is negative. Zero is never negative.
	var negative: Bool
	/// The binary exponent: the magnitude is in `[2^(exponent − 1), 2^exponent)`. Zero has exponent 0.
	var exponent: Int
	/// The most significant word of the significand; its top bit is set unless the value is zero.
	var high: UInt64
	/// The middle word of the significand.
	var middle: UInt64
	/// The least significant word of the significand.
	var low: UInt64

	/// Zero.
	static let zero: Float192 = Float192(negative: false, exponent: 0, high: 0, middle: 0, low: 0)
	/// One.
	static let one: Float192 = Float192(negative: false, exponent: 1, high: 1 << 63, middle: 0, low: 0)
	/// Two.
	static let two: Float192 = Float192(negative: false, exponent: 2, high: 1 << 63, middle: 0, low: 0)
	/// One half.
	static let half: Float192 = Float192(negative: false, exponent: 0, high: 1 << 63, middle: 0, low: 0)

	/// The stored fields, as given. The caller keeps the significand normalised.
	init(negative: Bool, exponent: Int, high: UInt64, middle: UInt64, low: UInt64) {
		self.negative = negative
		self.exponent = exponent
		self.high = high
		self.middle = middle
		self.low = low
	}

	/// A whole number below `2^64`, exactly.
	init(_ value: UInt64) {
		guard value != 0 else {
			self = Float192.zero
			return
		}
		let shift: Int = value.leadingZeroBitCount
		self.init(negative: false, exponent: 64 - shift, high: value << shift, middle: 0, low: 0)
	}

	/// A whole number below `2^128`, exactly.
	init(_ value: UInt128) {
		let upper: UInt64 = UInt64(truncatingIfNeeded: value >> 64)
		let lower: UInt64 = UInt64(truncatingIfNeeded: value)
		self = Float192.normalized(negative: false, exponent: 256, 0, 0, upper, lower)
	}

	/// Whether the value is zero.
	var isZero: Bool { high == 0 }

	/// The value with its sign reversed. Exact.
	var negated: Float192 {
		Float192(negative: !negative && !isZero, exponent: exponent, high: high, middle: middle, low: low)
	}

	/// The value without its sign. Exact.
	var magnitude: Float192 {
		Float192(negative: false, exponent: exponent, high: high, middle: middle, low: low)
	}

	/// The value times `2^power`. Exact.
	func scaled(byPowerOfTwo power: Int) -> Float192 {
		guard !isZero else { return self }
		return Float192(negative: negative, exponent: exponent + power, high: high, middle: middle, low: low)
	}

	/// The value to about 53 bits, for choosing a reduction and nothing else.
	///
	/// The top word is converted (rounded to nearest by the standard conversion) and scaled by a power of
	/// two, so the relative error is at most `2^-52`. Callers keep the exponent within a few thousand,
	/// where the scaling is exact.
	var approximation: Double {
		guard !isZero else { return 0 }
		let value: Double = Double(sign: .plus, exponent: exponent - 64, significand: Double(high))
		return negative ? -value : value
	}

	// MARK: Word arithmetic

	/// `x·y + addend + carry` as a two-word number.
	///
	/// The sum is at most `(2^64 − 1)² + 2(2^64 − 1) = 2^128 − 1`, so it fits and the high word's
	/// additions cannot wrap.
	@inline(__always)
	static func multiplyAdd(_ x: UInt64, _ y: UInt64, _ addend: UInt64, _ carry: UInt64) -> (high: UInt64, low: UInt64) {
		let product = x.multipliedFullWidth(by: y)
		let first = product.low.addingReportingOverflow(addend)
		let second = first.partialValue.addingReportingOverflow(carry)
		let firstCarry: UInt64 = first.overflow ? 1 : 0
		let secondCarry: UInt64 = second.overflow ? 1 : 0
		let high: UInt64 = product.high &+ firstCarry &+ secondCarry
		return (high, second.partialValue)
	}

	/// `x + y + carryIn` as a word and a carry out.
	@inline(__always)
	static func addWithCarry(_ x: UInt64, _ y: UInt64, _ carryIn: Bool) -> (value: UInt64, carry: Bool) {
		let first = x.addingReportingOverflow(y)
		let second = first.partialValue.addingReportingOverflow(carryIn ? 1 : 0)
		return (second.partialValue, first.overflow || second.overflow)
	}

	/// `x − y − borrowIn` as a word and a borrow out.
	@inline(__always)
	static func subtractWithBorrow(_ x: UInt64, _ y: UInt64, _ borrowIn: Bool) -> (value: UInt64, borrow: Bool) {
		let first = x.subtractingReportingOverflow(y)
		let second = first.partialValue.subtractingReportingOverflow(borrowIn ? 1 : 0)
		return (second.partialValue, first.overflow || second.overflow)
	}

	/// The number `(l3·2^192 + l2·2^128 + l1·2^64 + l0) × 2^(exponent − 256)`, rounded toward zero to 192 bits.
	///
	/// The leading zero bits are shifted out, the top 192 bits are kept and the rest are dropped, which
	/// is rounding toward zero. A four-word zero gives zero.
	static func normalized(
		negative: Bool, exponent: Int, _ l3: UInt64, _ l2: UInt64, _ l1: UInt64, _ l0: UInt64
	) -> Float192 {
		var a: UInt64 = l3
		var b: UInt64 = l2
		var c: UInt64 = l1
		var d: UInt64 = l0
		var place: Int = exponent
		var moves: Int = 0
		while a == 0, moves < 4 {
			a = b
			b = c
			c = d
			d = 0
			place -= 64
			moves += 1
		}
		guard a != 0 else { return Float192.zero }
		let shift: Int = a.leadingZeroBitCount
		if shift > 0 {
			let back: Int = 64 - shift
			a = (a << shift) | (b >> back)
			b = (b << shift) | (c >> back)
			c = (c << shift) | (d >> back)
			place -= shift
		}
		return Float192(negative: negative, exponent: place, high: a, middle: b, low: c)
	}

	// MARK: Multiplication

	/// The upper four words of the exact 384-bit product of two three-word numbers (words given most
	/// significant first).
	///
	/// All nine word products are formed independently and then summed by column, least significant
	/// first, each column's carry going into the next. A column adds at most five words and a carry
	/// below `2^3`, so its sum is below `2^67` and the wrapping additions of the 128-bit accumulator
	/// never wrap. The two lowest words of the product only feed carries upward and are not returned;
	/// the top word cannot overflow because the whole product is below `2^384`.
	@inline(__always)
	static func fullProduct(
		_ a2: UInt64, _ a1: UInt64, _ a0: UInt64, _ b2: UInt64, _ b1: UInt64, _ b0: UInt64
	) -> (r5: UInt64, r4: UInt64, r3: UInt64, r2: UInt64) {
		let p00 = a0.multipliedFullWidth(by: b0)
		let p01 = a0.multipliedFullWidth(by: b1)
		let p02 = a0.multipliedFullWidth(by: b2)
		let p10 = a1.multipliedFullWidth(by: b0)
		let p11 = a1.multipliedFullWidth(by: b1)
		let p12 = a1.multipliedFullWidth(by: b2)
		let p20 = a2.multipliedFullWidth(by: b0)
		let p21 = a2.multipliedFullWidth(by: b1)
		let p22 = a2.multipliedFullWidth(by: b2)

		var column: UInt128 = UInt128(p00.high) &+ UInt128(p01.low) &+ UInt128(p10.low)
		column = (column >> 64) &+ UInt128(p01.high) &+ UInt128(p10.high)
		column = column &+ UInt128(p02.low) &+ UInt128(p11.low) &+ UInt128(p20.low)
		let r2: UInt64 = UInt64(truncatingIfNeeded: column)
		column = (column >> 64) &+ UInt128(p02.high) &+ UInt128(p11.high)
		column = column &+ UInt128(p20.high) &+ UInt128(p12.low) &+ UInt128(p21.low)
		let r3: UInt64 = UInt64(truncatingIfNeeded: column)
		column = (column >> 64) &+ UInt128(p12.high) &+ UInt128(p21.high) &+ UInt128(p22.low)
		let r4: UInt64 = UInt64(truncatingIfNeeded: column)
		let r5: UInt64 = p22.high &+ UInt64(truncatingIfNeeded: column >> 64)
		return (r5, r4, r3, r2)
	}

	/// The exact product, rounded toward zero to 192 bits.
	///
	/// All nine word products are formed, so the 384-bit product is exact before its low half is dropped.
	/// Both significands are at least `2^191`, so the product is at least `2^382`: its top bit is in one of
	/// the two highest positions, and the kept 192 bits are at least `2^191` units of the dropped part.
	func multiplied(by other: Float192) -> Float192 {
		guard !isZero, !other.isZero else { return Float192.zero }
		let product = Float192.fullProduct(high, middle, low, other.high, other.middle, other.low)
		let r5: UInt64 = product.r5
		let r4: UInt64 = product.r4
		let r3: UInt64 = product.r3
		let r2: UInt64 = product.r2
		let sign: Bool = negative != other.negative
		let place: Int = exponent + other.exponent
		if r5 >> 63 == 1 {
			return Float192(negative: sign, exponent: place, high: r5, middle: r4, low: r3)
		}
		let top: UInt64 = (r5 << 1) | (r4 >> 63)
		let mid: UInt64 = (r4 << 1) | (r3 >> 63)
		let bottom: UInt64 = (r3 << 1) | (r2 >> 63)
		return Float192(negative: sign, exponent: place - 1, high: top, middle: mid, low: bottom)
	}

	/// The exact product with a whole number below `2^64`, rounded toward zero to 192 bits.
	///
	/// Exact whenever the product's significand fits in 192 bits, as it does for a power of two or for a
	/// value with enough trailing zero bits.
	func multiplied(bySmall factor: UInt64) -> Float192 {
		guard !isZero, factor != 0 else { return Float192.zero }
		var step = Float192.multiplyAdd(low, factor, 0, 0)
		let r0: UInt64 = step.low
		step = Float192.multiplyAdd(middle, factor, 0, step.high)
		let r1: UInt64 = step.low
		step = Float192.multiplyAdd(high, factor, 0, step.high)
		return Float192.normalized(negative: negative, exponent: exponent + 64, step.high, step.low, r1, r0)
	}

	// MARK: Division by a whole number

	/// The exact quotient by a whole number from 1 to `2^64 − 1`, rounded toward zero to 192 bits.
	///
	/// The significand is extended by a zero word and divided word by word (long division), giving the
	/// whole part of `significand·2^64 / divisor`, at least `2^191`; cutting that to 192 bits is a second
	/// rounding toward zero, and two of those compose into one. A zero divisor gives zero; no caller
	/// passes one.
	func divided(bySmall divisor: UInt64) -> Float192 {
		guard !isZero, divisor != 0 else { return Float192.zero }
		if divisor >> 32 == 0 { return dividedByHalfWord(divisor) }
		let q3: UInt64 = high / divisor
		var remainder: UInt64 = high % divisor
		// The remainder is below the divisor at each step, which is what `dividingFullWidth` requires.
		let second = divisor.dividingFullWidth((remainder, middle))
		remainder = second.remainder
		let third = divisor.dividingFullWidth((remainder, low))
		remainder = third.remainder
		let fourth = divisor.dividingFullWidth((remainder, 0))
		return Float192.normalized(
			negative: negative, exponent: exponent, q3, second.quotient, third.quotient, fourth.quotient)
	}

	/// ``divided(bySmall:)`` for a divisor below `2^32`, in 32-bit digits so each step is one hardware
	/// division: the running remainder is below `2^32`, so `remainder·2^32 + digit` fits in a word.
	private func dividedByHalfWord(_ divisor: UInt64) -> Float192 {
		var remainder: UInt64 = 0
		let q3: UInt64 = Float192.divideWord(high, divisor, &remainder)
		let q2: UInt64 = Float192.divideWord(middle, divisor, &remainder)
		let q1: UInt64 = Float192.divideWord(low, divisor, &remainder)
		let q0: UInt64 = Float192.divideWord(0, divisor, &remainder)
		return Float192.normalized(negative: negative, exponent: exponent, q3, q2, q1, q0)
	}

	/// One word of a long division by a divisor from 1 to `2^32 − 1`, with a running remainder below the
	/// divisor. A zero divisor gives zero; the one caller has already excluded it.
	@inline(__always)
	private static func divideWord(_ word: UInt64, _ divisor: UInt64, _ remainder: inout UInt64) -> UInt64 {
		guard divisor != 0 else { return 0 }
		let upper: UInt64 = (remainder << 32) | (word >> 32)
		let upperQuotient: UInt64 = upper / divisor
		let upperRemainder: UInt64 = upper % divisor
		let lower: UInt64 = (upperRemainder << 32) | (word & 0xFFFF_FFFF)
		let lowerQuotient: UInt64 = lower / divisor
		remainder = lower % divisor
		return (upperQuotient << 32) | lowerQuotient
	}

	// MARK: Addition and subtraction

	/// Whether this magnitude is at least the other's.
	func magnitudeIsAtLeast(_ other: Float192) -> Bool {
		if isZero || other.isZero { return other.isZero }
		if exponent != other.exponent { return exponent > other.exponent }
		if high != other.high { return high > other.high }
		if middle != other.middle { return middle > other.middle }
		return low >= other.low
	}

	/// A significand extended by a zero guard word and shifted right, with whether any set bit was lost.
	///
	/// The result is the whole part of `(h·2^192 + m·2^128 + l·2^64) / 2^shift`.
	static func aligned(
		_ h: UInt64, _ m: UInt64, _ l: UInt64, by shift: Int
	) -> (l3: UInt64, l2: UInt64, l1: UInt64, l0: UInt64, sticky: Bool) {
		guard shift < 256 else { return (0, 0, 0, 0, true) }
		var a: UInt64 = 0
		var b: UInt64 = 0
		var c: UInt64 = 0
		var d: UInt64 = 0
		var lost: UInt64 = 0
		switch shift / 64 {
		case 0:
			a = h
			b = m
			c = l
		case 1:
			b = h
			c = m
			d = l
		case 2:
			c = h
			d = m
			lost = l
		default:
			d = h
			lost = m | l
		}
		let bits: Int = shift % 64
		if bits > 0 {
			let back: Int = 64 - bits
			lost |= d << back
			d = (d >> bits) | (c << back)
			c = (c >> bits) | (b << back)
			b = (b >> bits) | (a << back)
			a >>= bits
		}
		return (a, b, c, d, lost != 0)
	}

	/// The exact sum, rounded toward zero to 192 bits.
	///
	/// The smaller operand is aligned under the larger with a 64-bit guard word and a sticky flag for
	/// anything below it. For like signs the guard word is simply dropped after the add. For unlike signs
	/// a set sticky flag borrows one more guard unit, which makes the truncated difference the floor of
	/// the exact one: the exact difference is that whole number of guard units plus a fraction of a unit,
	/// and bits are only ever lost to alignment when the exponents differ by more than 64, where at most
	/// one leading bit cancels and the result's last place is far above a guard unit. When more cancels
	/// the alignment lost nothing, and the difference is exact.
	func adding(_ other: Float192) -> Float192 {
		if isZero { return other }
		if other.isZero { return self }
		let selfIsLarger: Bool = magnitudeIsAtLeast(other)
		let larger: Float192 = selfIsLarger ? self : other
		let smaller: Float192 = selfIsLarger ? other : self
		let part = Float192.aligned(smaller.high, smaller.middle, smaller.low, by: larger.exponent - smaller.exponent)

		if larger.negative == smaller.negative {
			let s0 = Float192.addWithCarry(0, part.l0, false)
			let s1 = Float192.addWithCarry(larger.low, part.l1, s0.carry)
			let s2 = Float192.addWithCarry(larger.middle, part.l2, s1.carry)
			let s3 = Float192.addWithCarry(larger.high, part.l3, s2.carry)
			guard s3.carry else {
				return Float192(negative: larger.negative, exponent: larger.exponent, high: s3.value, middle: s2.value, low: s1.value)
			}
			let top: UInt64 = (1 << 63) | (s3.value >> 1)
			let mid: UInt64 = (s3.value << 63) | (s2.value >> 1)
			let bottom: UInt64 = (s2.value << 63) | (s1.value >> 1)
			return Float192(negative: larger.negative, exponent: larger.exponent + 1, high: top, middle: mid, low: bottom)
		}

		let d0 = Float192.subtractWithBorrow(0, part.l0, part.sticky)
		let d1 = Float192.subtractWithBorrow(larger.low, part.l1, d0.borrow)
		let d2 = Float192.subtractWithBorrow(larger.middle, part.l2, d1.borrow)
		let d3 = Float192.subtractWithBorrow(larger.high, part.l3, d2.borrow)
		// The larger magnitude was on top, so there is no borrow out of the highest word.
		return Float192.normalized(
			negative: larger.negative, exponent: larger.exponent, d3.value, d2.value, d1.value, d0.value)
	}

	/// The exact difference, rounded toward zero to 192 bits.
	func subtracting(_ other: Float192) -> Float192 { adding(other.negated) }

	// MARK: Reciprocal

	/// `(1/x)(1 + ε)` with `|ε| ≤ 2^-188`, for a nonzero `x`. Zero gives zero; no caller passes one.
	///
	/// Newton's iteration `z ← z(2 − xz)` from a 62-bit start. With `s` the significand's top word, the
	/// start is the whole part of `2^126 / s` (one hardware division), within `2^-62` of `2^126/s`, and `s`
	/// is within `2^-63` of the whole significand's leading 64 bits, so the start has `|ε₀| ≤ 2^-61`.
	///
	/// One step with `z = (1/x)(1 + ε)`: the product `xz` comes back as `t = (1 + ε)(1 − δ₁)`, so
	/// `2 − t = 1 − ε + δ₁(1 + ε)` exactly, and `(1 + ε)(2 − t) = 1 − ε² + δ₁(1 + ε)²`. The subtraction
	/// and the final product each cut by a further factor `(1 − δ)`, so
	/// `|ε'| ≤ ε² + (1 + ε)²u + 2u(1 + 2^-60) ≤ ε² + 3.01u`.
	/// From `2^-61`: `2^-122 + 3.01u < 2^-121.9`, then `2^-243.8 + 3.01u < 2^-189.4`. Two steps, and the
	/// contract states `2^-188`.
	func reciprocal() -> Float192 {
		guard !isZero else { return Float192.zero }
		// 2^126 / high: the dividend's high word, 2^62, is below the divisor (at least 2^63).
		let start = high.dividingFullWidth((1 << 62, 0))
		// 2^192 / significand is about start × 2^-62, and 1/x is that times 2^-exponent.
		var estimate: Float192 = Float192(start.quotient).scaled(byPowerOfTwo: -62 - exponent)
		let divisor: Float192 = magnitude
		for _ in 0..<2 {
			let product: Float192 = divisor.multiplied(by: estimate)
			let correction: Float192 = Float192.two.subtracting(product)
			estimate = estimate.multiplied(by: correction)
		}
		return negative ? estimate.negated : estimate
	}
}
