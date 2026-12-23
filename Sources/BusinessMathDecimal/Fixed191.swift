/// A non-negative fixed-point number below 2, in units of `2^-191`: the accumulator of the two power
/// series the fast paths sum.
///
/// ``Float192`` rounds an addition by aligning, adding and renormalising, which costs more than the
/// multiplication beside it. Inside a Horner evaluation of `e^s` or of `log(1 + r)/r` every partial value
/// lies between 0 and 1.02, so the binary point never moves: three words with the point after the first
/// bit hold the value, an addition is three add-with-carry steps, and a product is the same nine word
/// products as ``Float192``'s with a fixed shift.
///
/// The value is `(high·2^128 + middle·2^64 + low) / 2^191`.
///
/// ## The contract
///
/// With `u = 2^-191`, one unit:
///
/// - ``multiplied(by:)`` returns the exact product with a small argument rounded down to a whole number
///   of units: an absolute error in `[0, u)`.
/// - ``adding(_:)`` and ``subtracting(_:)`` are exact, and return `nil` if the result would leave
///   `[0, 2)`. No series here comes near either end; the `nil` is what makes that a checked fact.
/// - ``float`` is exact.
/// - Each table coefficient is the nearest whole number of units: an absolute error of at most `u/2`.
///
/// ## A series summed in it
///
/// ``series(_:at:)`` evaluates `P(t) = Σ c_j t^j` with positive coefficients `c_j ≤ 1` at a small signed
/// `t`, as `p ← c_j ± |t|·p`. Each step adds the product's `u` and the coefficient's `u/2` to `|t|` times
/// the error so far, so the error `E` of the result obeys `E_j ≤ |t|·E_{j+1} + 1.5u` and, for `|t| < 2^-7`,
/// `E_0 ≤ 1.5u / (1 − |t|) ≤ 1.512u`: absolute, on a value near 1. The argument is held in units of `2^-198` (``Argument``), so replacing
/// `t` by its truncation moves `P` by less than `|P'|·2^-198`, under `0.008u`.
@available(anyAppleOS 26.0, *)
struct Fixed191: Sendable, Equatable {

	/// The most significant word; its top bit is the units place (the value is below 2).
	var high: UInt64
	/// The middle word.
	var middle: UInt64
	/// The least significant word.
	var low: UInt64

	/// The stored words, as given.
	init(high: UInt64, middle: UInt64, low: UInt64) {
		self.high = high
		self.middle = middle
		self.low = low
	}

	/// A signed argument of magnitude below `2^-6`, in units of `2^-198`, rounded toward zero.
	struct Argument: Sendable {
		/// Whether the argument is negative.
		var negative: Bool
		/// The most significant word of the magnitude.
		var high: UInt64
		/// The middle word of the magnitude.
		var middle: UInt64
		/// The least significant word of the magnitude.
		var low: UInt64

		/// The argument nearest `t` toward zero, or `nil` unless `|t| < 2^-6`.
		///
		/// The magnitude in units of `2^-198` is `significand·2^(exponent + 6)`, a right shift by
		/// `−6 − exponent`, which drops less than one unit.
		init?(_ t: Float192) {
			if t.isZero {
				self.negative = false
				self.high = 0
				self.middle = 0
				self.low = 0
				return
			}
			guard t.exponent <= -6 else { return nil }
			// `aligned` shifts the significand above a zero word; 64 more brings it down into three words.
			let shift: Int = -6 - t.exponent
			let parts = Float192.aligned(t.high, t.middle, t.low, by: shift >= 192 ? 256 : shift + 64)
			self.negative = t.negative
			self.high = parts.l2
			self.middle = parts.l1
			self.low = parts.l0
		}
	}

	/// The product with a small argument's magnitude, rounded down to a whole number of units.
	///
	/// The exact product of the two three-word numbers is in units of `2^-(191 + 198)`; dividing by
	/// `2^198` is dropping three words and six bits. The argument is below `2^-6` and this value below 2,
	/// so the product is below `2^-5` and fits with room to spare.
	func multiplied(by argument: Argument) -> Fixed191 {
		let product = Float192.fullProduct(high, middle, low, argument.high, argument.middle, argument.low)
		let top: UInt64 = product.r5 >> 6
		let mid: UInt64 = (product.r4 >> 6) | (product.r5 << 58)
		let bottom: UInt64 = (product.r3 >> 6) | (product.r4 << 58)
		return Fixed191(high: top, middle: mid, low: bottom)
	}

	/// The exact sum, or `nil` if it reaches 2.
	func adding(_ other: Fixed191) -> Fixed191? {
		let s0 = Float192.addWithCarry(low, other.low, false)
		let s1 = Float192.addWithCarry(middle, other.middle, s0.carry)
		let s2 = Float192.addWithCarry(high, other.high, s1.carry)
		guard !s2.carry else { return nil }
		return Fixed191(high: s2.value, middle: s1.value, low: s0.value)
	}

	/// The exact difference, or `nil` if `other` is the larger.
	func subtracting(_ other: Fixed191) -> Fixed191? {
		let d0 = Float192.subtractWithBorrow(low, other.low, false)
		let d1 = Float192.subtractWithBorrow(middle, other.middle, d0.borrow)
		let d2 = Float192.subtractWithBorrow(high, other.high, d1.borrow)
		guard !d2.borrow else { return nil }
		return Fixed191(high: d2.value, middle: d1.value, low: d0.value)
	}

	/// The value as a ``Float192``, exactly.
	var float: Float192 {
		Float192.normalized(negative: false, exponent: 1, high, middle, low, 0)
	}

	/// `Σ coefficients[j]·t^j` by Horner's rule, for positive coefficients no larger than one, within
	/// `1.52u` (absolute) of the exact sum at `t` when `|t| < 2^-7`; see the type's documentation.
	///
	/// `nil` if `|t| ≥ 2^-6`, if there are no coefficients, or if a partial value left `[0, 2)`.
	static func series(_ coefficients: [Fixed191], at t: Float192) -> Float192? {
		guard let argument = Argument(t) else { return nil }
		var index: Int = coefficients.count - 1
		guard index >= 0 else { return nil }
		var sum: Fixed191 = coefficients[index]
		while index > 0 {
			index -= 1
			let product: Fixed191 = sum.multiplied(by: argument)
			let coefficient: Fixed191 = coefficients[index]
			guard let next = argument.negative ? coefficient.subtracting(product) : coefficient.adding(product) else {
				return nil
			}
			sum = next
		}
		return sum.float
	}
}
