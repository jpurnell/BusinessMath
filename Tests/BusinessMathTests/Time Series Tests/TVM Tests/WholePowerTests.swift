#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// `(1 + r)^n` at the whole exponents the time-value functions use, against `Fixtures/wholePowers.json`
/// (`Scripts/reference-fixtures/generate_whole_powers.py`: exact rational arithmetic, rounded once; 52 rates from 0.001 to 0.5,
/// 20 exponents from 1 to 360 and six negative ones).
///
/// Until 2026-12-25 every one of those functions took the power from the real-exponent `pow`. Over all 18,720 pairs of these
/// rates with `n` from 1 to 360 (`measure_whole_powers.py`) that is up to 1.37 units in the last place from exact in
/// `RealDecimal128`, and not the correctly rounded value at 2,964 of them; in `Double` it is within 0.503 units and correctly
/// rounded at all but 23.
@Suite("Whole powers of one plus a rate", .timeLimit(testHangGuard))
struct WholePowerTests {

	struct Case: Decodable {
		let rate: String
		let exponent: Int
		let decimal: String
		let double: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "wholePowers", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "wholePowers", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	#if canImport(BusinessMathDecimal)
	/// `futureValue` of one unit is the power itself: a product by one is exact.
	@Test("RealDecimal128: the future value of one unit is the exact power, correctly rounded, at every case")
	@available(anyAppleOS 26.0, *)
	func decimalFutureValueIsCorrectlyRounded() throws {
		var cases = 0
		var wrong: [String] = []
		for item in try Self.fixture().cases where item.exponent > 0 {
			let rate: RealDecimal128 = try #require(RealDecimal128(item.rate))
			let expected: RealDecimal128 = try #require(RealDecimal128(item.decimal))
			let got: RealDecimal128 = futureValue(presentValue: RealDecimal128(1), rate: rate, periods: item.exponent)
			cases += 1
			if !got.isEqual(to: expected) { wrong.append("(\(item.rate), \(item.exponent)): \(got), exactly \(expected)") }
		}
		#expect(cases == 1040, "\(cases) cases")
		#expect(wrong.isEmpty, "\(wrong.count) of \(cases) are not the correctly rounded power: \(wrong.prefix(3))")
	}

	@Test("RealDecimal128: every case, of either sign, is correctly rounded; and what is out of its range is the type's own power")
	@available(anyAppleOS 26.0, *)
	func decimalWholePower() throws {
		var cases = 0
		var negative = 0
		var farFromBefore = 0
		var moved = 0
		var wrong: [String] = []
		for item in try Self.fixture().cases {
			let rate: RealDecimal128 = try #require(RealDecimal128(item.rate))
			let expected: RealDecimal128 = try #require(RealDecimal128(item.decimal))
			let base: RealDecimal128 = 1 + rate
			let got: RealDecimal128 = wholePower(base, item.exponent)
			cases += 1
			if item.exponent < 0 { negative += 1 }
			if !got.isEqual(to: expected) { wrong.append("(\(item.rate), \(item.exponent)): \(got), exactly \(expected)") }
			// Against the type's own power. Until 2026-12-31 that was within 1.37 units of exact and moved 100 to 400 of
			// these from the two-word power then used here; it is now correctly rounded, so the two agree at every case.
			let before: RealDecimal128 = RealDecimal128.pow(base, RealDecimal128(item.exponent))
			let gap: RealDecimal128 = abs(got - before)
			let allowed: RealDecimal128 = 2 * got.ulp
			if gap > allowed { farFromBefore += 1 }
			if !got.isEqual(to: before) { moved += 1 }
		}
		#expect(farFromBefore == 0, "\(farFromBefore) results are more than two units from the type's own power")
		#expect(moved == 0, "\(moved) of \(cases) results differ from the type's own power")
		#expect(cases == 1352 && negative == 312, "\(cases) cases, \(negative) negative")
		#expect(wrong.isEmpty, "\(wrong.count) of \(cases) are not the correctly rounded power: \(wrong.prefix(3))")
		let one: RealDecimal128 = 1
		let atZero: RealDecimal128 = wholePower(try #require(RealDecimal128("1.07")), 0)
		#expect(atZero.isEqual(to: one))
		// It is the type's power, bit for bit, past a base of 16 or an exponent of 1,024 as everywhere else.
		let wide: RealDecimal128 = try #require(RealDecimal128("16.5"))
		#expect(wholePower(wide, 5).isEqual(to: RealDecimal128.pow(wide, RealDecimal128(5))))
		let near: RealDecimal128 = try #require(RealDecimal128("1.0001"))
		#expect(wholePower(near, 1025).isEqual(to: RealDecimal128.pow(near, RealDecimal128(1025))))
		#expect(wholePower(RealDecimal128.nan, 3).isNaN)
	}

	@Test("RealDecimal128: a base of 2^k to a negative whole power, as the annuity takes it, does not trap")
	@available(anyAppleOS 26.0, *)
	func decimalNegativePowerOfTwoToTheK() throws {
		// 1 + r = 2^60, and presentValueAnnuity takes wholePower(1 + r, -n). Until 2026-12-31 that trapped (arithmetic
		// overflow in the decimal pow's tie test). The value is mpmath's (generate_pow_fixtures.py, `traps`): 2^-180.
		let base: RealDecimal128 = try #require(RealDecimal128("1152921504606846976"))
		let expected: RealDecimal128 = try #require(RealDecimal128("6.525304467998524526710294109256548E-55"))
		#expect(wholePower(base, -3).isEqual(to: expected), "wholePower(2^60, -3) = \(wholePower(base, -3))")
		let annuity: RealDecimal128 = presentValueAnnuity(payment: RealDecimal128(1), rate: base - 1, periods: 3)
		#expect(annuity.isFinite && annuity > 0, "presentValueAnnuity = \(annuity)")
	}
	#endif

	@Test("Double: a whole power is Double.pow's own value at either sign, and nan stays nan")
	func doubleWholePower() throws {
		var worst: UInt64 = 0
		var cases = 0
		for item in try Self.fixture().cases {
			let rate: Double = try #require(Double(item.rate))
			let expected: UInt64 = try #require(UInt64(item.double, radix: 16))
			let base: Double = 1.0 + rate
			let got: Double = wholePower(base, item.exponent)
			#expect(got.bitPattern == Double.pow(base, Double(item.exponent)).bitPattern)
			let apart: UInt64 = got.bitPattern > expected ? got.bitPattern - expected : expected - got.bitPattern
			worst = Swift.max(worst, apart)
			cases += 1
		}
		#expect(cases == 1352)
		#expect(worst <= 1, "worst \(worst) units from the exact power rounded")
		#expect(wholePower(Double.nan, 3).isNaN)
	}

	/// In `Double` the power is the platform's own, as it was: the same bits as `Double.pow`, and within one unit in the last
	/// place of the exact power rounded.
	@Test("Double: the future value of one unit is Double.pow's own value, within one unit of the exact power")
	func doubleFutureValueIsUnchanged() throws {
		var cases = 0
		var worst: UInt64 = 0
		for item in try Self.fixture().cases where item.exponent > 0 {
			let rate: Double = try #require(Double(item.rate))
			let expected: UInt64 = try #require(UInt64(item.double, radix: 16))
			let got: Double = futureValue(presentValue: 1.0, rate: rate, periods: item.exponent)
			let before: Double = Double.pow(1.0 + rate, Double(item.exponent))
			#expect(got.bitPattern == before.bitPattern, "(\(item.rate), \(item.exponent)): \(got), formerly \(before)")
			let apart: UInt64 = got.bitPattern > expected ? got.bitPattern - expected : expected - got.bitPattern
			worst = Swift.max(worst, apart)
			cases += 1
		}
		#expect(cases == 1040, "\(cases) cases")
		#expect(worst <= 1, "worst \(worst) units from the exact power rounded")
	}
}
