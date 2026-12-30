import DecimalCore
import Numerics

/// A non-negative whole number of any size, in base 10^9.
///
/// This is the smallest integer type that does the job: addition, subtraction, multiplication,
/// division by a small number, and shifting by decimal digits. It exists so ``Wide`` can carry
/// 100 digits, which `UInt128` (38 digits) cannot, through the functions whose argument
/// reduction multiplies many factors.
@available(anyAppleOS 26.0, *)
struct Natural: Sendable, Equatable {

	/// The base of a limb.
	static let base: UInt64 = 1_000_000_000

	/// `10^n` for `0 ≤ n ≤ 9`.
	static let smallPowers: [UInt32] = [
		1, 10, 100, 1_000, 10_000, 100_000, 1_000_000, 10_000_000, 100_000_000, 1_000_000_000
	]

	/// The limbs, least significant first, with no zero limb at the top. Zero has none.
	private(set) var limbs: [UInt32]

	/// Zero.
	init() { limbs = [] }

	/// The limbs as given, least significant first; a zero limb at the top is dropped.
	init(limbs: [UInt32]) {
		self.limbs = limbs
		trim()
	}

	/// A value of `UInt128`.
	init(_ value: UInt128) {
		var rest: UInt128 = value
		var out: [UInt32] = []
		let radix: UInt128 = UInt128(Natural.base)
		while rest > 0 {
			out.append(UInt32(truncatingIfNeeded: rest % radix))
			rest /= radix
		}
		limbs = out
	}

	/// A value of `UInt64`.
	init(_ value: UInt64) { self.init(UInt128(value)) }

	/// The number written in decimal digits; anything else gives zero.
	init(digits text: Substring) {
		var out: [UInt32] = []
		var end: String.Index = text.endIndex
		while end > text.startIndex {
			let start: String.Index = text.index(end, offsetBy: -9, limitedBy: text.startIndex) ?? text.startIndex
			out.append(UInt32(text[start..<end]) ?? 0)
			end = start
		}
		limbs = out
		trim()
	}

	private mutating func trim() {
		while let top = limbs.last, top == 0 { limbs.removeLast() }
	}

	/// Whether the value is zero.
	var isZero: Bool { limbs.isEmpty }

	/// Whether the value is odd.
	var isOdd: Bool { (limbs.first ?? 0) & 1 == 1 }

	/// The number of decimal digits; zero has none.
	var digitCount: Int {
		guard let top = limbs.last else { return 0 }
		var count: Int = 0
		var rest: UInt32 = top
		while rest > 0 {
			count += 1
			rest /= 10
		}
		return count + 9 * (limbs.count - 1)
	}

	/// The value as `UInt128`, or `nil` if it does not fit.
	func toUInt128() -> UInt128? {
		guard digitCount <= 39 else { return nil }
		var value: UInt128 = 0
		for limb in limbs.reversed() {
			let scaled = value.multipliedReportingOverflow(by: UInt128(Natural.base))
			let total = scaled.partialValue.addingReportingOverflow(UInt128(limb))
			guard !scaled.overflow, !total.overflow else { return nil }
			value = total.partialValue
		}
		return value
	}

	/// −1, 0 or 1 as `a` is less than, equal to or greater than `b`.
	static func compare(_ a: Natural, _ b: Natural) -> Int {
		if a.limbs.count != b.limbs.count { return a.limbs.count < b.limbs.count ? -1 : 1 }
		var index: Int = a.limbs.count - 1
		while index >= 0 {
			if a.limbs[index] != b.limbs[index] { return a.limbs[index] < b.limbs[index] ? -1 : 1 }
			index -= 1
		}
		return 0
	}

	/// The sum.
	func adding(_ other: Natural) -> Natural {
		let longer: [UInt32] = limbs.count >= other.limbs.count ? limbs : other.limbs
		let shorter: [UInt32] = limbs.count >= other.limbs.count ? other.limbs : limbs
		var out: [UInt32] = []
		out.reserveCapacity(longer.count + 1)
		var carry: UInt64 = 0
		for index in 0..<longer.count {
			let second: UInt64 = index < shorter.count ? UInt64(shorter[index]) : 0
			let total: UInt64 = UInt64(longer[index]) + second + carry
			out.append(UInt32(truncatingIfNeeded: total % Natural.base))
			carry = total / Natural.base
		}
		if carry > 0 { out.append(UInt32(truncatingIfNeeded: carry)) }
		return Natural(limbs: out)
	}

	/// The difference, for an `other` no larger than `self`; zero otherwise.
	func subtracting(_ other: Natural) -> Natural {
		guard Natural.compare(self, other) > 0 else { return Natural() }
		var out: [UInt32] = []
		out.reserveCapacity(limbs.count)
		var borrow: Int64 = 0
		for index in 0..<limbs.count {
			let second: Int64 = index < other.limbs.count ? Int64(other.limbs[index]) : 0
			var difference: Int64 = Int64(limbs[index]) - second - borrow
			if difference < 0 {
				difference += Int64(Natural.base)
				borrow = 1
			} else {
				borrow = 0
			}
			out.append(UInt32(truncatingIfNeeded: difference))
		}
		return Natural(limbs: out)
	}

	/// The product.
	func multiplied(by other: Natural) -> Natural {
		guard !isZero, !other.isZero else { return Natural() }
		var out: [UInt64] = [UInt64](repeating: 0, count: limbs.count + other.limbs.count)
		for i in 0..<limbs.count {
			var carry: UInt64 = 0
			let first: UInt64 = UInt64(limbs[i])
			for j in 0..<other.limbs.count {
				let current: UInt64 = out[i + j] + first * UInt64(other.limbs[j]) + carry
				out[i + j] = current % Natural.base
				carry = current / Natural.base
			}
			out[i + other.limbs.count] += carry
		}
		return Natural(limbs: out.map { UInt32(truncatingIfNeeded: $0) })
	}

	/// The product with a number below 2^32.
	func multiplied(bySmall factor: UInt32) -> Natural {
		guard factor != 0 else { return Natural() }
		var out: [UInt32] = []
		out.reserveCapacity(limbs.count + 1)
		var carry: UInt64 = 0
		for limb in limbs {
			let current: UInt64 = UInt64(limb) * UInt64(factor) + carry
			out.append(UInt32(truncatingIfNeeded: current % Natural.base))
			carry = current / Natural.base
		}
		while carry > 0 {
			out.append(UInt32(truncatingIfNeeded: carry % Natural.base))
			carry /= Natural.base
		}
		return Natural(limbs: out)
	}

	/// The quotient and remainder on division by a number from 1 to 2^32 − 1.
	func divided(bySmall divisor: UInt32) -> (quotient: Natural, remainder: UInt32) {
		guard divisor != 0 else { return (Natural(), 0) }
		var out: [UInt32] = [UInt32](repeating: 0, count: limbs.count)
		var remainder: UInt64 = 0
		var index: Int = limbs.count - 1
		while index >= 0 {
			let current: UInt64 = remainder * Natural.base + UInt64(limbs[index])
			out[index] = UInt32(truncatingIfNeeded: current / UInt64(divisor))
			remainder = current % UInt64(divisor)
			index -= 1
		}
		return (Natural(limbs: out), UInt32(truncatingIfNeeded: remainder))
	}

	/// The value times `10^count`, for `count ≥ 0`.
	func shiftedLeft(digits count: Int) -> Natural {
		guard count > 0, !isZero else { return self }
		let wholeLimbs: Int = count / 9
		let rest: Int = count % 9
		let scaled: Natural = rest == 0 ? self : multiplied(bySmall: Natural.smallPowers[rest])
		return Natural(limbs: [UInt32](repeating: 0, count: wholeLimbs) + scaled.limbs)
	}

	/// The value divided by `10^count`, rounded down.
	func shiftedRight(digits count: Int) -> Natural {
		guard count > 0 else { return self }
		let wholeLimbs: Int = count / 9
		guard wholeLimbs < limbs.count else { return Natural() }
		let rest: Int = count % 9
		let kept: Natural = Natural(limbs: Array(limbs[wholeLimbs...]))
		return rest == 0 ? kept : kept.divided(bySmall: Natural.smallPowers[rest]).quotient
	}

	/// The decimal digit at a place, counting from zero at the least significant.
	func digit(at place: Int) -> UInt32 {
		let index: Int = place / 9
		guard place >= 0, index < limbs.count else { return 0 }
		return (limbs[index] / Natural.smallPowers[place % 9]) % 10
	}

	/// Whether any digit below a place is not zero.
	func hasNonzeroDigits(below place: Int) -> Bool {
		guard place > 0 else { return false }
		let index: Int = place / 9
		for lower in 0..<Swift.min(index, limbs.count) where limbs[lower] != 0 { return true }
		guard index < limbs.count else { return false }
		return limbs[index] % Natural.smallPowers[place % 9] != 0
	}
}

/// A decimal floating-point number of about 100 digits and an exponent as large as `Int`.
///
/// `Decimal128` holds 34 digits, which a function with a cancellation or a long product
/// cannot be computed in. `Wide` holds 100, rounded down after each operation, so a chain of
/// hundreds of operations still has 90 digits to spare. Its exponent is unbounded in practice,
/// which is what lets a result of 10^6000, or one of 10^-6000, be formed before it is rounded to
/// the type that has to hold it.
///
/// The value is `±magnitude × 10^exponent`.
@available(anyAppleOS 26.0, *)
struct Wide: Sendable {

	/// The number of digits kept.
	static let precision: Int = 100

	var negative: Bool
	var magnitude: Natural
	var exponent: Int

	/// Zero.
	static let zero: Wide = Wide(negative: false, magnitude: Natural(), exponent: 0)
	/// One.
	static let one: Wide = Wide(Int(1))

	init(negative: Bool, magnitude: Natural, exponent: Int) {
		self.negative = negative && !magnitude.isZero
		self.magnitude = magnitude
		self.exponent = magnitude.isZero ? 0 : exponent
	}

	/// A whole number.
	init(_ value: Int) {
		self.init(negative: value < 0, magnitude: Natural(UInt64(value.magnitude)), exponent: 0)
	}

	/// `digits × 10^exponent`.
	init(_ digits: UInt64, exponent: Int) {
		self.init(negative: false, magnitude: Natural(digits), exponent: exponent)
	}

	/// A decimal numeral such as `-0.0833`; anything else gives zero. Used for constants.
	init(parsing text: String) {
		var body: Substring = Substring(text)
		var isNegative: Bool = false
		if body.first == "-" {
			isNegative = true
			body = body.dropFirst()
		}
		let parts: [Substring] = body.split(separator: ".", omittingEmptySubsequences: false)
		guard parts.count <= 2, let whole = parts.first else {
			self = Wide.zero
			return
		}
		let fraction: Substring = parts.count == 2 ? parts[1] : ""
		let all: Substring = Substring(String(whole) + String(fraction))
		self.init(negative: isNegative, magnitude: Natural(digits: all), exponent: -fraction.count)
	}

	/// A non-negative `Double` to about 15 digits, for a starting estimate.
	init(estimate value: Double) {
		guard value.isFinite, value > 0, value < 1e18 else {
			self = Wide.zero
			return
		}
		guard let digits = UInt64(exactly: (value * 1e15).rounded()) else {
			self = Wide.zero
			return
		}
		self.init(digits, exponent: -15)
	}

	/// A finite `Decimal128`, exactly.
	init?(_ x: Decimal128) {
		guard x.isFinite else { return nil }
		if x.isZero {
			self = Wide.zero
			return
		}
		guard let coefficient = UInt128(exactly: DecimalMath.scaled(x.magnitude.significand, 33)) else { return nil }
		self.init(negative: x.sign == .minus, magnitude: Natural(coefficient), exponent: x.exponent - 33)
	}

	/// Whether the value is zero.
	var isZero: Bool { magnitude.isZero }

	/// The power of ten above the magnitude: the value is below `10^topExponent` and not below
	/// `10^(topExponent − 1)`.
	var topExponent: Int { exponent + magnitude.digitCount }

	/// The value with its sign reversed.
	var negated: Wide { Wide(negative: !negative, magnitude: magnitude, exponent: exponent) }

	/// The value without its sign.
	var absolute: Wide { Wide(negative: false, magnitude: magnitude, exponent: exponent) }

	/// This value with the digits past the 100th dropped.
	func rounded() -> Wide {
		let count: Int = magnitude.digitCount
		guard count > Wide.precision else { return self }
		let drop: Int = count - Wide.precision
		return Wide(negative: negative, magnitude: magnitude.shiftedRight(digits: drop), exponent: exponent + drop)
	}

	/// The value times `10^power`, exactly.
	func scaled(byPowerOfTen power: Int) -> Wide {
		Wide(negative: negative, magnitude: magnitude, exponent: exponent + power)
	}

	/// The leading `count` digits as a number and the exponent that puts them back in place:
	/// the value is about `leading × 10^exponent`.
	func leadingDigits(_ count: Int) -> (leading: UInt64, exponent: Int) {
		let have: Int = magnitude.digitCount
		if have >= count {
			let drop: Int = have - count
			let leading: UInt64 = UInt64(truncatingIfNeeded: magnitude.shiftedRight(digits: drop).toUInt128() ?? 0)
			return (leading, exponent + drop)
		}
		let lift: Int = count - have
		let leading: UInt64 = UInt64(truncatingIfNeeded: magnitude.shiftedLeft(digits: lift).toUInt128() ?? 0)
		return (leading, exponent - lift)
	}

	/// The value as a `Double`, for a magnitude between 1e-300 and 1e300.
	var approximation: Double {
		let parts = leadingDigits(17)
		let scale: Double = Double.pow(10, Double(parts.exponent))
		let value: Double = Double(parts.leading) * scale
		return negative ? -value : value
	}

	// MARK: Arithmetic

	/// The sum.
	static func + (a: Wide, b: Wide) -> Wide {
		if a.isZero { return b }
		if b.isZero { return a }
		// A term more than a precision's worth below the other cannot change the kept digits.
		if a.topExponent - b.topExponent > Wide.precision + 2 { return a.rounded() }
		if b.topExponent - a.topExponent > Wide.precision + 2 { return b.rounded() }
		let low: Int = Swift.min(a.exponent, b.exponent)
		let first: Natural = a.magnitude.shiftedLeft(digits: a.exponent - low)
		let second: Natural = b.magnitude.shiftedLeft(digits: b.exponent - low)
		if a.negative == b.negative {
			return Wide(negative: a.negative, magnitude: first.adding(second), exponent: low).rounded()
		}
		let order: Int = Natural.compare(first, second)
		if order == 0 { return Wide.zero }
		if order > 0 {
			return Wide(negative: a.negative, magnitude: first.subtracting(second), exponent: low).rounded()
		}
		return Wide(negative: b.negative, magnitude: second.subtracting(first), exponent: low).rounded()
	}

	/// The difference.
	static func - (a: Wide, b: Wide) -> Wide { a + b.negated }

	/// The product.
	///
	/// From 2026-12-29 the product of two magnitudes of at most ``fusedLimbs`` limbs together is formed and rounded in a
	/// fixed-size scratch on the stack (``multipliedFused(_:_:)``), with one array allocation for the result instead of
	/// four. Larger operands take the code below, unchanged. Both compute the same integers, so the result is the same
	/// value in the same limbs (`WIDE_LIMBS.md` in the 2026-12-29 evidence).
	static func * (a: Wide, b: Wide) -> Wide {
		if let fused = multipliedFused(a, b) { return fused }
		return Wide(negative: a.negative != b.negative, magnitude: a.magnitude.multiplied(by: b.magnitude),
					exponent: a.exponent + b.exponent).rounded()
	}

	/// The most limbs the two magnitudes of a fused product may have together.
	static let fusedLimbs: Int = 36

	/// `a × b` rounded as ``rounded()`` rounds, computed in a stack scratch; `nil` when either magnitude is zero or the two
	/// together exceed ``fusedLimbs`` limbs, where the caller takes the general path.
	///
	/// The product is exact (column by column, with one reduction per column) and the rounding is the floor division by
	/// `10^drop` of ``Natural/shiftedRight(digits:)``, so both give the same integers as before.
	static func multipliedFused(_ a: Wide, _ b: Wide) -> Wide? {
		let x: [UInt32] = a.magnitude.limbs
		let y: [UInt32] = b.magnitude.limbs
		guard !x.isEmpty, !y.isEmpty, x.count + y.count <= fusedLimbs else { return nil }
		// Column by column (Comba): limb k of the product is the sum of x[i]·y[k − i], plus the carry, reduced once. Each
		// product is below (10^9 − 1)², the shorter operand has at most 18 limbs (the two have at most 36), and the
		// carry stays below 18·10^9, so a column is at most 18·(10^9 − 1)² + 18·10^9 < 1.8000001e19 < 2^64: no column
		// overflows, and an overflow would trap rather than wrap. The product is exact, the same integer as the
		// row-by-row loop of Natural.multiplied(by:).
		var out: InlineArray<36, UInt64> = InlineArray(repeating: 0)
		let n: Int = x.count
		let m: Int = y.count
		var carry: UInt64 = 0
		for k in 0..<(n + m - 1) {
			var column: UInt64 = carry
			let first: Int = Swift.max(0, k - (m - 1))
			let last: Int = Swift.min(k, n - 1)
			var i: Int = first
			while i <= last {
				column += UInt64(x[i]) * UInt64(y[k - i])
				i += 1
			}
			out[k] = column % Natural.base
			carry = column / Natural.base
		}
		out[n + m - 1] = carry
		// The old code truncates each limb to 32 bits and trims the zero limbs at the top; the limbs are below 10^9.
		var count: Int = x.count + y.count
		while count > 0, UInt32(truncatingIfNeeded: out[count - 1]) == 0 { count -= 1 }
		guard count > 0 else { return nil }
		var topDigits: Int = 0
		var top: UInt32 = UInt32(truncatingIfNeeded: out[count - 1])
		while top > 0 {
			topDigits += 1
			top /= 10
		}
		let digits: Int = topDigits + 9 * (count - 1)
		var exponent: Int = a.exponent + b.exponent
		var low: Int = 0
		if digits > Wide.precision {
			let drop: Int = digits - Wide.precision
			low = drop / 9
			let rest: Int = drop % 9
			exponent += drop
			if rest != 0 {
				let divisor: UInt64 = UInt64(Natural.smallPowers[rest])
				var remainder: UInt64 = 0
				var index: Int = count - 1
				while index >= low {
					let current: UInt64 = remainder * Natural.base + UInt64(UInt32(truncatingIfNeeded: out[index]))
					out[index] = current / divisor
					remainder = current % divisor
					index -= 1
				}
			}
		}
		var limbs: [UInt32] = []
		limbs.reserveCapacity(count - low)
		for index in low..<count { limbs.append(UInt32(truncatingIfNeeded: out[index])) }
		return Wide(negative: a.negative != b.negative, magnitude: Natural(limbs: limbs), exponent: exponent)
	}

	/// The quotient by a whole number from 1 to 2^32 − 1.
	func divided(bySmall divisor: UInt32) -> Wide {
		guard divisor != 0, !isZero else { return self }
		// Enough digits that dividing keeps a full precision.
		let have: Int = magnitude.digitCount
		let lift: Int = Swift.max(0, Wide.precision + 10 - have)
		let lifted: Natural = magnitude.shiftedLeft(digits: lift)
		let quotient: Natural = lifted.divided(bySmall: divisor).quotient
		return Wide(negative: negative, magnitude: quotient, exponent: exponent - lift).rounded()
	}

	/// The reciprocal, by Newton's iteration `y ← y(2 − xy)` from a 15-digit start.
	///
	/// Each step doubles the digits that are right, so four steps from 15 digits pass 100.
	/// A zero has no reciprocal and gives zero; callers check first.
	func reciprocal() -> Wide {
		guard !isZero else { return self }
		let parts = leadingDigits(15)
		guard parts.leading > 0 else { return Wide.zero }
		// 1e29 / L for L in [1e14, 1e15) is in (1e14, 1e15]: an integer that always converts.
		guard let seed = UInt64(exactly: (1e29 / Double(parts.leading)).rounded()) else { return Wide.zero }
		var estimate: Wide = Wide(seed, exponent: -29 - parts.exponent)
		let divisor: Wide = absolute
		let two: Wide = Wide(Int(2))
		for _ in 0..<4 {
			let product: Wide = divisor * estimate
			estimate = estimate * (two - product)
		}
		return negative ? estimate.negated : estimate
	}

	/// The quotient.
	static func / (a: Wide, b: Wide) -> Wide { a * b.reciprocal() }

	/// −1, 0 or 1 as `a` is less than, equal to or greater than `b`.
	static func compare(_ a: Wide, _ b: Wide) -> Int {
		let difference: Wide = a - b
		if difference.isZero { return 0 }
		return difference.negative ? -1 : 1
	}

	static func < (a: Wide, b: Wide) -> Bool { compare(a, b) < 0 }
	static func > (a: Wide, b: Wide) -> Bool { compare(a, b) > 0 }

	// MARK: Conversion to fixed point and to Decimal128

	/// The value times `10^38` as an integer, rounded down, for a non-negative value below 3.4.
	func fixed38() -> UInt128? {
		guard !negative else { return nil }
		let places: Int = exponent + 38
		let scaled: Natural = places >= 0 ? magnitude.shiftedLeft(digits: places) : magnitude.shiftedRight(digits: -places)
		return scaled.toUInt128()
	}

	/// A non-negative fixed-point value of ``Fixed38``.
	init(fixed38 value: UInt128) {
		self.init(negative: false, magnitude: Natural(value), exponent: -38)
	}

	/// The value rounded half to even to 34 digits, or to a multiple of `10^-6176` where that is
	/// coarser; infinity past the largest finite value.
	///
	/// This is the one rounding a result takes, and it is correct unless the value lies within
	/// 10^-66 of a rounding boundary, which the 100 digits carried make a matter of chance.
	func decimal128() -> Decimal128 {
		let signValue: FloatingPointSign = negative ? .minus : .plus
		let count: Int = magnitude.digitCount
		guard count > 0 else { return Decimal128(sign: signValue, exponent: 0, significand: 0) }
		let lowestExponent: Int = -6176
		var quantum: Int = exponent + Swift.max(count - 34, 0)
		quantum = Swift.max(quantum, lowestExponent)
		let drop: Int = quantum - exponent
		var coefficient: Natural = magnitude
		if drop > 0 {
			if drop > count { return Decimal128(sign: signValue, exponent: 0, significand: 0) }
			let kept: Natural = magnitude.shiftedRight(digits: drop)
			let first: UInt32 = magnitude.digit(at: drop - 1)
			let rest: Bool = magnitude.hasNonzeroDigits(below: drop - 1)
			let roundUp: Bool = first > 5 || (first == 5 && (rest || kept.isOdd))
			coefficient = roundUp ? kept.adding(Natural(UInt64(1))) : kept
		}
		if coefficient.isZero { return Decimal128(sign: signValue, exponent: 0, significand: 0) }
		if coefficient.digitCount > 34 {
			coefficient = coefficient.shiftedRight(digits: 1)
			quantum += 1
		}
		let top: Int = quantum + coefficient.digitCount
		if top > 6145 { return negative ? -Decimal128.infinity : Decimal128.infinity }
		if quantum > 6111 {
			coefficient = coefficient.shiftedLeft(digits: quantum - 6111)
			quantum = 6111
		}
		guard let digits = coefficient.toUInt128() else { return Decimal128.nan }
		return Decimal128(sign: signValue, exponent: quantum, significand: Decimal128(digits))
	}
}
