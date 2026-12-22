#if canImport(BusinessMathDecimal)
@testable import BusinessMathDecimal
import DecimalCore
import Foundation
import SwiftDeterminism
import Testing
import TestSupport

/// The rounding test of the fast paths: when a value and its error bound decide a 34-digit result, and
/// which result.
///
/// Every expectation is worked out by hand from the definition, in the comment beside it; none comes
/// from the code. The values are whole numbers plus a binary fraction, which `Float192` holds exactly and
/// which need no scaling (their decimal exponent is zero), so the fraction the test reads is the
/// fraction written here.
@Suite("Ziv rounding of a Float192 to 34 digits")
struct ZivRoundingTests {

	/// `10^33 + offset + numerator / 2^places`, exactly (it needs at most 110 + places bits).
	@available(anyAppleOS 26.0, *)
	static func value(offset: UInt64, numerator: UInt64, places: Int) -> Float192 {
		let whole: Float192 = Float192(ZivRounding.tenTo33 + UInt128(offset))
		let fraction: Float192 = Float192(numerator).scaled(byPowerOfTwo: -places)
		return whole.adding(fraction)
	}

	/// `±coefficient × 10^exponent`, from the encoding's fields.
	@available(anyAppleOS 26.0, *)
	static func decimal(_ coefficient: UInt128, exponent: Int = 0, negative: Bool = false) -> Decimal128 {
		Decimal128(sign: negative ? .minus : .plus, exponentBitPattern: UInt(exponent + 6176), significandBitPattern: coefficient)
	}

	/// A numeral read as a `Decimal128`.
	@available(anyAppleOS 26.0, *)
	static func parsed(_ text: String) throws -> Decimal128 {
		try #require(Decimal128(text), "could not read \(text)")
	}

	/// The rounding under a relative bound of `2^-bits`, with the optional shift and weakening.
	@available(anyAppleOS 26.0, *)
	static func rounded(_ value: Float192, bits: Int, shift: Int = 0, widen: Int = 0) -> Decimal128? {
		let bound: ZivRounding.Bound = ZivRounding.Bound.relative(bits: bits)
		return ZivRounding.round(value, bound: bound, decimalShift: shift, widenedBy: widen)
	}

	/// The rounding under an absolute bound of `2^exponent`.
	@available(anyAppleOS 26.0, *)
	static func rounded(_ value: Float192, absolute exponent: Int) -> Decimal128? {
		let bound: ZivRounding.Bound = ZivRounding.Bound.absolute(exponent: exponent)
		return ZivRounding.round(value, bound: bound)
	}

	/// `10^33 + offset` at a decimal exponent.
	@available(anyAppleOS 26.0, *)
	static func coefficient(_ offset: UInt128, exponent: Int = 0, negative: Bool = false) -> Decimal128? {
		let whole: UInt128 = ZivRounding.tenTo33 + offset
		return decimal(whole, exponent: exponent, negative: negative)
	}

	@Test("A fraction clear of one half rounds to the nearer whole coefficient")
	@available(anyAppleOS 26.0, *)
	func plainRounding() {
		// 10^33 + 7 + 1/4 rounds down to 10^33 + 7; + 3/4 rounds up to 10^33 + 8.
		let quarter: Float192 = Self.value(offset: 7, numerator: 1, places: 2)
		let threeQuarters: Float192 = Self.value(offset: 7, numerator: 3, places: 2)
		let down: Decimal128? = Self.rounded(quarter, bits: 175)
		let up: Decimal128? = Self.rounded(threeQuarters, bits: 175)
		let seven: Decimal128? = Self.coefficient(7)
		let eight: Decimal128? = Self.coefficient(8)
		#expect(down == seven)
		#expect(up == eight)
		// The sign rides along, and the decimal shift moves the exponent and nothing else.
		let negative: Decimal128? = Self.rounded(threeQuarters.negated, bits: 175, shift: -40)
		let negativeEight: Decimal128? = Self.coefficient(8, exponent: -40, negative: true)
		#expect(negative == negativeEight)
	}

	@Test("An exact tie is never decided; an exactly representable value is, except at the bottom of a decade")
	@available(anyAppleOS 26.0, *)
	func tiesDeclinedExactValuesDecided() {
		// The fraction is exactly one half: inside the window whatever the bound.
		let tie: Float192 = Self.value(offset: 7, numerator: 1, places: 1)
		let tieUp: Decimal128? = Self.rounded(tie, bits: 190)
		let tieDown: Decimal128? = Self.rounded(tie.negated, bits: 190)
		#expect(tieUp == nil)
		#expect(tieDown == nil)
		// A whole coefficient above 10^33 is decided (its fraction, zero, is far from one half)...
		let exact: Decimal128? = Self.rounded(Self.value(offset: 7, numerator: 0, places: 1), bits: 175)
		let seven: Decimal128? = Self.coefficient(7)
		#expect(exact == seven)
		// ...but 10^33 itself is not: the exact result could lie just below it, in the finer decade.
		let edge: Decimal128? = Self.rounded(Float192(ZivRounding.tenTo33), bits: 175)
		#expect(edge == nil)
	}

	@Test("The undecided window is exactly as wide as the bound makes it")
	@available(anyAppleOS 26.0, *)
	func windowWidth() {
		// The value 10^33 + 7 + 1/2 ± 2^-40 has 110 bits before the point, and its fraction is 2^24 units
		// of 2^-64 from one half. A relative bound of 2^-γ gives h = 110 + 64 − γ and a window of
		// R = 2^h + 1 units. Rounding up needs 2^24 ≥ R; rounding down needs 2^24 ≥ R + 1. Both hold for
		// h ≤ 23 (γ ≥ 151) and fail for h = 24 (γ = 150).
		let above: Float192 = Self.value(offset: 7, numerator: (1 << 39) + 1, places: 40)
		let below: Float192 = Self.value(offset: 7, numerator: (1 << 39) - 1, places: 40)
		let seven: Decimal128? = Self.coefficient(7)
		let eight: Decimal128? = Self.coefficient(8)
		let aboveDecided: Decimal128? = Self.rounded(above, bits: 151)
		let belowDecided: Decimal128? = Self.rounded(below, bits: 151)
		let aboveUndecided: Decimal128? = Self.rounded(above, bits: 150)
		let belowUndecided: Decimal128? = Self.rounded(below, bits: 150)
		#expect(aboveDecided == eight)
		#expect(belowDecided == seven)
		#expect(aboveUndecided == nil)
		#expect(belowUndecided == nil)
		// The reported half-width is R: 2^23 + 1 at γ = 151.
		let bound: ZivRounding.Bound = ZivRounding.Bound.relative(bits: 151)
		let units: UInt64 = ZivRounding.decide(above, bound: bound).units
		let expectedUnits: UInt64 = (1 << 23) + 1
		#expect(units == expectedUnits)
		// Weakening a bound by 5 bits is the same as stating a bound 5 bits weaker.
		let weakened: Decimal128? = Self.rounded(above, bits: 156, widen: 5)
		let weakenedTooFar: Decimal128? = Self.rounded(above, bits: 156, widen: 6)
		#expect(weakened == eight)
		#expect(weakenedTooFar == nil)
		// An absolute bound 2^ρ on a value of binary exponent 110 is relative 2^(ρ − 109): ρ = −42 is γ = 151.
		let absolute: Decimal128? = Self.rounded(above, absolute: -42)
		let absoluteTooWeak: Decimal128? = Self.rounded(above, absolute: -41)
		#expect(absolute == eight)
		#expect(absoluteTooWeak == nil)
	}

	@Test("A bound too weak to decide anything is refused, and says so")
	@available(anyAppleOS 26.0, *)
	func weakBounds() {
		let plain: Float192 = Self.value(offset: 7, numerator: 1, places: 2)
		let everything: UInt64 = 1 << 63
		// γ below 70 is refused outright; h above 61 leaves no room for a decision.
		let refused = ZivRounding.decide(plain, bound: ZivRounding.Bound.relative(bits: 69))
		#expect(refused.value == nil)
		#expect(refused.units == everything)
		let wide = ZivRounding.decide(plain, bound: ZivRounding.Bound.relative(bits: 112))
		#expect(wide.value == nil)
		#expect(wide.units == everything)
		// h = 61 is the widest window that can still decide: R = 2^61 + 1, and the fraction one quarter
		// is 2^62 units below one half.
		let narrow: Decimal128? = Self.rounded(plain, bits: 113)
		let seven: Decimal128? = Self.coefficient(7)
		#expect(narrow == seven)
		let ofZero: Decimal128? = Self.rounded(Float192.zero, bits: 175)
		#expect(ofZero == nil)
	}

	@Test("The top of a decade rounds into the next one")
	@available(anyAppleOS 26.0, *)
	func decadeTop() {
		// 10^34 − 1/4 is within half a last place of 10^34: the result is 10^33 × 10^1.
		let last: Float192 = Float192(ZivRounding.tenTo34 - 1)
		let top: Float192 = last.adding(Float192(UInt64(3)).scaled(byPowerOfTwo: -2))
		let rounded: Decimal128? = Self.rounded(top, bits: 175)
		let nextDecade: Decimal128? = Self.coefficient(0, exponent: 1)
		#expect(rounded == nextDecade)
		// 10^34 − 3/4 stays in its decade.
		let under: Float192 = last.adding(Float192(UInt64(1)).scaled(byPowerOfTwo: -2))
		let stays: Decimal128? = Self.rounded(under, bits: 175)
		let largest: Decimal128? = Self.decimal(ZivRounding.tenTo34 - 1)
		#expect(stays == largest)
	}

	@Test("A result the type cannot hold with 34 digits is left to the reference path")
	@available(anyAppleOS 26.0, *)
	func exponentRange() {
		let plain: Float192 = Self.value(offset: 7, numerator: 1, places: 2)
		// Exponent −6176 is the smallest a 34-digit coefficient takes (the smallest normal number).
		let lowest: Decimal128? = Self.rounded(plain, bits: 175, shift: -6176)
		let expectedLowest: Decimal128? = Self.coefficient(7, exponent: -6176)
		let belowLowest: Decimal128? = Self.rounded(plain, bits: 175, shift: -6177)
		#expect(lowest == expectedLowest)
		#expect(belowLowest == nil)
		let highest: Decimal128? = Self.rounded(plain, bits: 175, shift: 6111)
		let expectedHighest: Decimal128? = Self.coefficient(7, exponent: 6111)
		let aboveHighest: Decimal128? = Self.rounded(plain, bits: 175, shift: 6112)
		#expect(highest == expectedHighest)
		#expect(aboveHighest == nil)
		// A value beyond the table of powers of ten cannot be scaled.
		let huge: Decimal128? = Self.rounded(Float192.one.scaled(byPowerOfTwo: 700), bits: 175)
		#expect(huge == nil)
	}

	@Test("Values that need scaling round as mpmath rounds them")
	@available(anyAppleOS 26.0, *)
	func scaledValues() throws {
		// 1/3 and 2/3 at 192 bits are within 2^-191 of the fractions; their 34-digit roundings are plain.
		let third: Decimal128? = Self.rounded(Float192.one.divided(bySmall: 3), bits: 185)
		let twoThirds: Decimal128? = Self.rounded(Float192.two.divided(bySmall: 3), bits: 185)
		let expectedThird: Decimal128 = try Self.parsed("0.3333333333333333333333333333333333")
		let expectedTwoThirds: Decimal128 = try Self.parsed("0.6666666666666666666666666666666667")
		#expect(third == expectedThird)
		#expect(twoThirds == expectedTwoThirds)
		// 2^-300 = 4.9090934652977265530957719549862756429752155124994e-91 (mpmath, 80 digits).
		let tiny: Decimal128? = Self.rounded(Float192.one.scaled(byPowerOfTwo: -300), bits: 185)
		let expectedTiny: Decimal128 = try Self.parsed("4.909093465297726553095771954986276e-91")
		#expect(tiny == expectedTiny)
	}

	// MARK: - Decimal128 to Float192

	@Test("A whole number converts exactly, and a fraction to within 2u")
	@available(anyAppleOS 26.0, *)
	func conversion() throws {
		let five: Float192 = try #require(ZivRounding.float(Decimal128(5)))
		let expectedFive: Float192 = Float192(UInt64(5))
		#expect(five == expectedFive)
		let large: Decimal128 = try Self.parsed("1e57")
		let largeFloat: Float192 = try #require(ZivRounding.float(large))
		// 10^57 = 5^57 × 2^57, and 5^57 has 133 bits: exact in 192.
		let tableIndex: Int = 57 - Float192Constants.lowestPowerOfTen
		let tenTo57: Float192 = Float192Constants.powersOfTen[tableIndex]
		#expect(largeFloat == tenTo57)
		let negative: Float192 = try #require(ZivRounding.float(Decimal128(-12)))
		let minusTwelve: Float192 = Float192(UInt64(12)).negated
		#expect(negative == minusTwelve)
		let ofZero: Float192? = ZivRounding.float(Decimal128.zero)
		let ofNaN: Float192? = ZivRounding.float(Decimal128.nan)
		let ofInfinity: Float192? = ZivRounding.float(Decimal128.infinity)
		#expect(ofZero == nil)
		#expect(ofNaN == nil)
		#expect(ofInfinity == nil)
		let beyond: Decimal128 = try Self.parsed("1e-200")
		let ofBeyond: Float192? = ZivRounding.float(beyond)
		#expect(ofBeyond == nil)

		// |x̂ − x| ≤ 2u|x| = 2^-190|x| for x = c × 10^-n: with X the significand of x̂ and s = 192 − exponent,
		// |X·10^n − c·2^s| ≤ c·2^(s − 190). Both sides are multiplied by 2^190 to keep them whole numbers.
		var generator = Xoshiro256StarStar(seed: 20_261_232)
		var failures: Int = 0
		for _ in 0..<3_000 {
			let high: UInt128 = UInt128(generator.next()) << 64
			let coefficient: UInt128 = (high | UInt128(generator.next())) % ZivRounding.tenTo34
			let places: Int = Int(generator.uniform(below: 100)) + 1
			guard coefficient > 0 else { continue }
			let x: Decimal128 = Self.decimal(coefficient, exponent: -places)
			guard let converted = ZivRounding.float(x) else {
				failures += 1
				continue
			}
			let shift: Int = 192 - converted.exponent
			var power: Natural = Natural(UInt64(1))
			for _ in 0..<places { power = power.multiplied(bySmall: 10) }
			guard shift >= 0 else {
				failures += 1
				continue
			}
			let lift: Natural = Float192Tests.powerOfTwo(190)
			let got: Natural = Float192Tests.significand(converted).multiplied(by: power).multiplied(by: lift)
			let exact: Natural = Natural(coefficient).multiplied(by: Float192Tests.powerOfTwo(shift)).multiplied(by: lift)
			let above: Bool = Natural.compare(got, exact) >= 0
			let gap: Natural = above ? got.subtracting(exact) : exact.subtracting(got)
			let allowed: Natural = Natural(coefficient).multiplied(by: Float192Tests.powerOfTwo(shift))
			if Natural.compare(gap, allowed) > 0 { failures += 1 }
		}
		#expect(failures == 0, "conversions further than 2u from the decimal value")
	}
}
#endif
