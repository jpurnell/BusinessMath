#if canImport(BusinessMathDecimal)
@testable import BusinessMathDecimal
import Foundation
import Testing

/// The facts about the generated tables that the error derivations quote, re-derived here in whole-number
/// arithmetic from the committed constants.
///
/// `Scripts/reference-fixtures/generate_float192_constants.py --check` asserts the same facts with mpmath when
/// the constants are generated. That script does not run where the tests run, so a hand edit of the table,
/// or of a term count, would go unseen there. These tests need no Python: each quoted figure is an inequality
/// between whole numbers (`Natural`) or between ``Float192`` values whose rounding is accounted for.
@Suite("Float192 constants: the table facts the derivations quote")
struct Float192ConstantFactsTests {

	/// `n!` as a whole number.
	@available(anyAppleOS 26.0, *)
	static func factorial(_ n: UInt32) -> Natural {
		var product: Natural = Natural(UInt64(1))
		var factor: UInt32 = 2
		while factor <= n {
			product = product.multiplied(bySmall: factor)
			factor += 1
		}
		return product
	}

	/// Whether a fixed-point coefficient is the nearest unit of `2^-191` to `1/divisor`:
	/// `|coefficient × divisor − 2^191| ≤ divisor / 2`.
	@available(anyAppleOS 26.0, *)
	static func isNearestReciprocal(_ coefficient: Fixed191, of divisor: Natural) -> Bool {
		let units: Natural = Float192Tests.whole(coefficient.high, coefficient.middle, coefficient.low)
		let product: Natural = units.multiplied(by: divisor)
		let target: Natural = Float192Tests.powerOfTwo(191)
		let above: Bool = Natural.compare(product, target) >= 0
		let gap: Natural = above ? product.subtracting(target) : target.subtracting(product)
		return Natural.compare(gap.multiplied(bySmall: 2), divisor) <= 0
	}

	@Test("The exponential's coefficients are 1/k! to the nearest unit, and the omitted terms are below 2^-212")
	@available(anyAppleOS 26.0, *)
	func exponentialSeries() {
		let table: [Fixed191] = Float192Constants.exponentialSeries
		#expect(table.count == 21)
		var wrong: Int = 0
		for (k, coefficient) in table.enumerated() where !Self.isNearestReciprocal(coefficient, of: Self.factorial(UInt32(k))) {
			wrong += 1
		}
		#expect(wrong == 0, "coefficients that are not the nearest unit to 1/k!")
		// With |s| ≤ 2^-7 the terms after degree 20 sum to less than s^21/21! · 1/(1 − s/22)
		// = 2^-147 · 2816 / (21! · 2815). That is below 2^-212 exactly when 2^65 · 2816 < 21! · 2815.
		let left: Natural = Float192Tests.powerOfTwo(65).multiplied(bySmall: 2_816)
		let right: Natural = Self.factorial(21).multiplied(bySmall: 2_815)
		let tailIsBelow: Bool = Natural.compare(left, right) < 0
		#expect(tailIsBelow)
		// And one term fewer would not do: 2^-140/20! is above 2^-212, which is why the degree is 20.
		let shorter: Bool = Natural.compare(Float192Tests.powerOfTwo(72), Self.factorial(20)) < 0
		#expect(!shorter)
	}

	@Test("The logarithm's coefficients are 1/(j + 1) to the nearest unit, and the omitted terms are below 2^-210")
	@available(anyAppleOS 26.0, *)
	func logarithmSeries() {
		let table: [Fixed191] = Float192Constants.logarithmSeries
		#expect(table.count == 26)
		var wrong: Int = 0
		for (j, coefficient) in table.enumerated() where !Self.isNearestReciprocal(coefficient, of: Natural(UInt64(j + 1))) {
			wrong += 1
		}
		#expect(wrong == 0, "coefficients that are not the nearest unit to 1/(j + 1)")
		// The derivation quotes the round figure 2^-7.9 for the reduced argument. The arguments that occur are
		// smaller: the table gives at most 32,641/2^23 plus a rounding (`Float192Tests.logarithmTableReduces`),
		// and the direct path is cut at 2^-8. Both are below ρ = 129/2^15. The terms after j = 25 sum to less
		// than ρ^26/(27(1 − ρ)) = 129^26 · 2^15/(27 · 32639 · 2^390), which is below 2^-210 exactly when
		// 129^26 · 2^225 < 27 · 32639 · 2^390.
		var power: Natural = Natural(UInt64(1))
		for _ in 0..<26 { power = power.multiplied(bySmall: 129) }
		let left: Natural = power.multiplied(by: Float192Tests.powerOfTwo(225))
		let right: Natural = Float192Tests.powerOfTwo(390).multiplied(bySmall: 27).multiplied(bySmall: 32_639)
		let tailIsBelow: Bool = Natural.compare(left, right) < 0
		#expect(tailIsBelow)
	}

	/// `B_54 / (54·53)`, the Stirling coefficient after the 26 in the table, as printed by
	/// `generate_float192_constants.py --check`. It is not in the library because no function uses it: it is
	/// the size of the first omitted term, which bounds the series' remainder.
	@available(anyAppleOS 26.0, *)
	static let stirlingFirstOmitted: Float192 = Float192(
		negative: false, exponent: 84, high: 0xa8eb_fe48_da17_dd99, middle: 0x9790_760b_0ce0_256e, low: 0xc758_797b_f482_6900)

	@Test("Stirling's coefficients alternate and grow by under 63 a step in the table, and the first omitted term at 48 is below 2^-212")
	@available(anyAppleOS 26.0, *)
	func stirlingSeries() {
		let table: [Float192] = Float192Constants.stirling
		#expect(table.count == 26)
		// 1/12, exactly rounded: 12 × c_1 is within one unit in 2^191 of one.
		let twelfth: Float192 = table[0].multiplied(bySmall: 12)
		let nearOne: Bool = twelfth.exponent == 1 || (twelfth.exponent == 0 && twelfth.high == UInt64.max)
		#expect(nearOne)
		var badSign: Int = 0
		var tooSteep: Int = 0
		let all: [Float192] = table + [Self.stirlingFirstOmitted]
		for index in 1..<all.count {
			if all[index].negative == all[index - 1].negative { badSign += 1 }
			// Within the table the derivation uses a ratio of at most 62.06 against y² ≥ 2304: 63 times the one
			// before bounds it. The ratios grow like 2k(2k − 1)/4π², so the omitted coefficient is 67 times the
			// last one kept; it enters only through the remainder below, and 68 bounds it.
			let factor: UInt64 = index < table.count ? 63 : 68
			let ceiling: Float192 = all[index - 1].magnitude.multiplied(bySmall: factor)
			if !ceiling.magnitudeIsAtLeast(all[index]) { tooSteep += 1 }
		}
		#expect(badSign == 0, "successive coefficients with the same sign")
		#expect(tooSteep == 0, "successive coefficients that grow by more than the derivation assumes")
		// The remainder after 26 terms is below |c_27| / y^53. At y = 48: divide by 48 fifty-three times. Each
		// division rounds toward zero, by under 2^-191 of the value, so the quotient computed is within
		// 53·2^-191 of the true one, and a computed value below 2^-212.5 leaves the true one below 2^-212.
		var term: Float192 = Self.stirlingFirstOmitted
		for _ in 0..<53 { term = term.divided(bySmall: 48) }
		// 2^-212.5 = 0.7071… × 2^-212: an exponent of −212 with a leading word under 0.7071 × 2^64, or lower.
		let rootHalf: UInt64 = 0xB504_F333_F9DE_6484
		let belowBound: Bool = term.exponent < -212 || (term.exponent == -212 && term.high < rootHalf)
		#expect(belowBound, "the first omitted term at 48 has exponent \(term.exponent)")
		// And the 26 terms are needed there: the last one kept is not below 2^-212 at 48.
		var kept: Float192 = table[25].magnitude
		for _ in 0..<51 { kept = kept.divided(bySmall: 48) }
		let keptIsNeeded: Bool = kept.exponent > -212
		#expect(keptIsNeeded, "the last kept term at 48 has exponent \(kept.exponent)")
	}

	@Test("Powers of ten up to 10^57 are exact, and every tabulated 10^-n times 10^n is within 2^-190 of one")
	@available(anyAppleOS 26.0, *)
	func powersOfTen() {
		let table: [Float192] = Float192Constants.powersOfTen
		let origin: Int = -Float192Constants.lowestPowerOfTen
		#expect(table.count == 2 * origin + 1)
		var inexact: Int = 0
		var power: Float192 = Float192.one
		for n in 0...57 {
			// 10^n has at most 190 bits here, so multiplying the previous one by ten is exact.
			if table[origin + n] != power { inexact += 1 }
			power = power.multiplied(bySmall: 10)
		}
		#expect(inexact == 0, "powers of ten from 10^0 to 10^57 that are not exact")
		var loose: Int = 0
		for n in 1...origin {
			// Two entries within 2^-192 of exact, and a product rounded by under 2^-191.
			let product: Float192 = table[origin + n].multiplied(by: table[origin - n])
			let gap: Float192 = product.subtracting(Float192.one)
			if !gap.isZero, gap.exponent > -190 { loose += 1 }
		}
		#expect(loose == 0, "pairs 10^n × 10^-n further than 2^-190 from one")
	}
}
#endif
