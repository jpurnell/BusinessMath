import DecimalCore

/// The two conversions between `Decimal128` and ``Float192``, and the test that decides whether a
/// ``Float192`` value with an error bound determines its own rounding to 34 digits.
///
/// ## The acceptance test (Ziv's strategy)
///
/// A fast function returns a value `v` and a bound on `|v − f|`, where `f` is the exact result. If every
/// number within that bound of `v` rounds (half to even, 34 digits) to the same `Decimal128`, then `f`
/// does too, because rounding is monotone: **the result is the correctly rounded one, with no assumption
/// about `f` beyond the bound.** Otherwise ``round(_:bound:decimalShift:widenedBy:)`` returns `nil` and the
/// caller computes the result in ``Wide``, 100 digits, as before. A wrong answer needs a wrong bound; a
/// loose bound only costs speed.
///
/// ## The arithmetic of the test, with every rounding counted
///
/// Write `u = 2^-191` and let the bound be `|v − f| ≤ λ|v|` (both kinds of ``Bound`` reduce to that form,
/// see ``Bound``). Choose the decimal exponent `q` with `w = v·10^-q` in `[10^33, 10^34)`, so the 34-digit
/// coefficient is `w` rounded to a whole number. `10^-q` comes from a table rounded to nearest (relative
/// error at most `2^-192`, or exact) and the product is rounded toward zero (`< u`), so the computed
/// `w = v·10^-q·(1 + η)` with `|η| ≤ 1.5u`. The exact scaled result is `W = f·10^-q`, and
/// `|w − W| ≤ |w − v·10^-q| + |v − f|·10^-q ≤ (1.5u + λ)·v·10^-q ≤ (1.5u + λ)·w·(1 + 2^-189)`.
///
/// `w < 2^b` where `b ≤ 113` is the bit length of its whole part, so with `λ ≤ 2^-γ(1 + 2^-69)`,
/// `|w − W| < 2^(b − γ)·(1 + 2^-68.9) + 2^(b − 190.4)`.
///
/// The fraction of `w` is read to 64 bits: `F = ⌊frac(w)·2^64⌋`, so `frac(w)` is in `[F, F + 1)·2^-64`.
/// In those units the radius above is below `2^h + 2^-7` with `h = b + 64 − γ` (the second term is under
/// `2^-13` and the correction to the first under `2^-7.9` once `h ≤ 61`), so `R = 2^h + 1` units bounds
/// it for `h ≥ 0`, and `R = 1` for `h < 0`. Then:
///
/// - if `F + 1 + R ≤ 2^63`, the fraction of `W` is strictly below one half: round down;
/// - if `F ≥ 2^63 + R`, it is strictly above one half: round up;
/// - otherwise the bound does not decide the rounding, and the answer is `nil`.
///
/// An exact tie (fraction exactly one half) is never accepted: it sits in the middle of the undecided
/// window whatever the bound, so it goes to the reference path, which rounds half to even. An exactly
/// representable result is another matter. Its fraction is zero, as far from one half as a fraction gets,
/// and every number near it rounds to it, so it is accepted like any other (the one exception is the
/// bottom of a decade, below).
///
/// Two edges of the decade. If the whole part is exactly `10^33` and `F < R`, `W` could lie just below
/// `10^33`, where the last place is ten times finer: `nil`. At the top, a coefficient that rounds up to
/// `10^34` is `10^33` in the next decade, and that is right whether `W` is just below `10^34` or (by less
/// than the radius) just above it.
///
/// The share of results the test cannot decide is the share of fractions inside the window, about
/// `(2R + 1)/2^64`: with `γ = 175` and `b = 113` that is `2^-61`, or 4e-19.
@available(anyAppleOS 26.0, *)
enum ZivRounding {

	/// `10^33`, the smallest 34-digit coefficient.
	static let tenTo33: UInt128 = 1_000_000_000_000_000_000_000_000_000_000_000
	/// `10^34`, one past the largest.
	static let tenTo34: UInt128 = 10_000_000_000_000_000_000_000_000_000_000_000
	/// The exponent bias of decimal128's encoding: a coefficient `c` with biased exponent `e` is `c × 10^(e − 6176)`.
	static let exponentBias: Int = 6176
	/// The largest decimal exponent a 34-digit coefficient can carry.
	static let highestExponent: Int = 6111

	/// What a fast function proves about its value `v` against the exact result `f`.
	///
	/// Both reduce to `|v − f| ≤ λ|v|`:
	///
	/// - `relative(bits: β)` states `|v − f| ≤ 2^-β·|f|`. Then `|f| ≤ |v| + |v − f|` gives
	///   `|v − f| ≤ |v|·2^-β/(1 − 2^-β) ≤ |v|·2^-β·(1 + 2^(1 − β))`, so `γ = β`.
	/// - `absolute(exponent: ρ)` states `|v − f| ≤ 2^ρ`. With `|v| ≥ 2^(e − 1)` for the value's binary
	///   exponent `e`, `|v − f| ≤ |v|·2^(ρ − e + 1)`, so `γ = e − 1 − ρ`. This is the form a function
	///   with a cancellation uses: the window widens by itself as the result shrinks, and the result goes
	///   to the reference path where the fast value has too few good digits.
	///
	/// A `γ` below 70 is refused outright, which keeps the factor `(1 + 2^(1 − β))` under `1 + 2^-69`.
	enum Bound: Sendable, Equatable {
		/// `|v − f| ≤ 2^-bits · |f|`.
		case relative(bits: Int)
		/// `|v − f| ≤ 2^exponent`, in the units of `v` before any decimal shift.
		case absolute(exponent: Int)
	}

	/// The outcome of the test: the rounded value if the bound decided it, and the half-width of the
	/// undecided window in units of `2^-64` of a last place (the result is undecided for about
	/// `(2·units + 1)/2^64` of all fractions).
	struct Decision: Sendable {
		/// The correctly rounded result, or `nil` if the bound did not decide it.
		var value: Decimal128?
		/// `R` of the derivation above; `2^63` (the whole last place) when the bound is too weak to decide
		/// anything, and zero when the result is outside the range the test handles.
		var units: UInt64
	}

	// MARK: Decimal128 to Float192

	/// The sign, whole coefficient and decimal exponent of a finite nonzero value: `±coefficient × 10^exponent`.
	static func parts(_ x: Decimal128) -> (negative: Bool, coefficient: UInt128, exponent: Int)? {
		guard x.isFinite, !x.isZero else { return nil }
		let coefficient: UInt128 = x.significandBitPattern
		guard coefficient < tenTo34 else { return nil }
		return (x.sign == .minus, coefficient, Int(x.exponentBitPattern) - exponentBias)
	}

	/// `10^power` from the table, or `nil` outside it.
	static func powerOfTen(_ power: Int) -> Float192? {
		let table: [Float192] = Float192Constants.powersOfTen
		let index: Int = power - Float192Constants.lowestPowerOfTen
		guard index >= 0, index < table.count else { return nil }
		return table[index]
	}

	/// A finite nonzero `Decimal128` as a ``Float192`` `x̂` with `|x̂ − x| ≤ 2u|x|`, `u = 2^-191`; `nil` for
	/// zero, a value that is not finite, or a decimal exponent outside the table of powers of ten.
	///
	/// The coefficient is below `10^34 < 2^113` and converts exactly. It is multiplied by `10^exponent`
	/// from the table: the entry's relative error is at most `2^-192` and the product is rounded toward
	/// zero, so the relative error is below `2^-192 + u + 2^-383 < 2u`. A whole number below `2^192` (an
	/// exponent from 0 to 57 with a product that fits) converts exactly, since then the entry is exact and
	/// so is the product.
	static func float(_ x: Decimal128) -> Float192? {
		guard let pieces = parts(x) else { return nil }
		var value: Float192 = Float192(pieces.coefficient)
		if pieces.exponent != 0 {
			guard let power = powerOfTen(pieces.exponent) else { return nil }
			value = value.multiplied(by: power)
		}
		return pieces.negative ? value.negated : value
	}

	// MARK: Float192 to Decimal128

	/// A lower estimate of `⌊log10 |v|⌋` from the binary exponent, good to within one: `1233/4096` is
	/// 0.30103 to five places, and the caller corrects by one either way.
	static func decimalExponentEstimate(_ binaryExponent: Int) -> Int {
		((binaryExponent - 1) * 1233) >> 12
	}

	/// The rounding of `v` to 34 digits if `bound` proves it, as derived in the type's documentation.
	///
	/// - Parameters:
	///   - value: The computed value `v`.
	///   - bound: What is proved about `|v − f|`.
	///   - decimalShift: The result is `f × 10^decimalShift`: a power of ten the caller took out exactly.
	///   - extra: Bits by which to weaken the bound (`λ` becomes `λ·2^extra`). Zero in production; the
	///     tests use it to make the undecided window wide enough to observe.
	static func decide(_ value: Float192, bound: Bound, decimalShift: Int = 0, widenedBy extra: Int = 0) -> Decision {
		let undecided: Decision = Decision(value: nil, units: 0)
		guard !value.isZero, extra >= 0 else { return undecided }
		let gamma: Int
		switch bound {
		case .relative(let bits): gamma = bits - extra
		case .absolute(let exponent): gamma = value.exponent - 1 - exponent - extra
		}
		guard gamma >= 70 else { return Decision(value: nil, units: 1 << 63) }

		// Find q with w = |v|·10^-q in [10^33, 10^34).
		var q: Int = decimalExponentEstimate(value.exponent) - 33
		var whole: UInt128 = 0
		var fraction: UInt64 = 0
		var bitLength: Int = 0
		var found: Bool = false
		var attempt: Int = 0
		while attempt < 4, !found {
			attempt += 1
			guard let power = powerOfTen(-q) else { return undecided }
			let scaled: Float192 = q == 0 ? value.magnitude : value.magnitude.multiplied(by: power)
			if scaled.exponent > 113 {
				q += 1
				continue
			}
			if scaled.exponent < 110 {
				q -= 1
				continue
			}
			// The low `drop` bits of the 192 are the fraction; `drop` is 79 to 82.
			let drop: Int = 192 - scaled.exponent
			let upper: UInt128 = (UInt128(scaled.high) << 64) | UInt128(scaled.middle)
			let lower: UInt128 = (UInt128(scaled.middle) << 64) | UInt128(scaled.low)
			let mask: UInt128 = (UInt128(1) << UInt128(drop)) - 1
			whole = upper >> UInt128(drop - 64)
			fraction = UInt64(truncatingIfNeeded: (lower & mask) >> UInt128(drop - 64))
			if whole >= tenTo34 {
				q += 1
				continue
			}
			if whole < tenTo33 {
				q -= 1
				continue
			}
			bitLength = scaled.exponent
			found = true
		}
		guard found else { return undecided }

		let h: Int = bitLength + 64 - gamma
		// A window wider than a quarter of a last place decides nothing: report it as covering everything.
		guard h <= 61 else { return Decision(value: nil, units: 1 << 63) }
		let units: UInt64 = h >= 0 ? (UInt64(1) << UInt64(h)) + 1 : 1
		let halfway: UInt64 = 1 << 63
		var coefficient: UInt128
		if fraction <= halfway - units - 1 {
			// Just above 10^33 is safe only if the exact value cannot be below it.
			if whole == tenTo33, fraction < units { return Decision(value: nil, units: units) }
			coefficient = whole
		} else if fraction >= halfway + units {
			coefficient = whole + 1
		} else {
			return Decision(value: nil, units: units)
		}
		var exponent: Int = q + decimalShift
		if coefficient == tenTo34 {
			coefficient = tenTo33
			exponent += 1
		}
		guard exponent >= -exponentBias, exponent <= highestExponent else { return undecided }
		let sign: FloatingPointSign = value.negative ? .minus : .plus
		let result: Decimal128 = Decimal128(
			sign: sign, exponentBitPattern: UInt(exponent + exponentBias), significandBitPattern: coefficient)
		return Decision(value: result, units: units)
	}

	/// ``decide(_:bound:decimalShift:widenedBy:)`` without the window's width.
	static func round(_ value: Float192, bound: Bound, decimalShift: Int = 0, widenedBy extra: Int = 0) -> Decimal128? {
		decide(value, bound: bound, decimalShift: decimalShift, widenedBy: extra).value
	}
}
