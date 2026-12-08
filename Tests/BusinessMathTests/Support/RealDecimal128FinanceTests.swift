#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// BusinessMath's own financial functions, run on `RealDecimal128`.
///
/// The readiness battery shows the package's assumptions hold for a decimal type. This shows
/// what the answers are. Each expected value is the closed form evaluated by mpmath at 70
/// digits and rounded to 34; `irr` is mpmath's `findroot` on the same cash flows. None comes
/// from the code under test.
///
/// An error is counted in units in the last place of the expected value. Each allowance is
/// the error measured on 2026-12-08, not a margin: zero means the result is the correctly
/// rounded one, and a result that became more accurate would be accepted.
@Suite("Financial functions in RealDecimal128")
struct RealDecimal128FinanceTests {

	/// How far `got` is from `expected`, in units in the last place of `expected`.
	@available(anyAppleOS 26.0, *)
	static func unitsOff(_ got: RealDecimal128, _ expected: String) throws -> RealDecimal128 {
		let reference: RealDecimal128 = try #require(RealDecimal128(expected))
		let gap: RealDecimal128 = (got - reference).magnitude
		return gap / reference.ulp
	}

	@Test("A thirty-year mortgage payment is the correctly rounded value")
	@available(anyAppleOS 26.0, *)
	func mortgagePayment() throws {
		let monthlyRate: RealDecimal128 = 25 / 10_000
		let principal: RealDecimal128 = 250_000
		let monthly: RealDecimal128 = payment(presentValue: principal, rate: monthlyRate, periods: 360)
		let off: RealDecimal128 = try Self.unitsOff(monthly, "1054.010084323626097869117356919269")
		#expect(off == 0, "payment is \(monthly)")
	}

	@Test("Compounding a short rate is exact, with no rounding at all")
	@available(anyAppleOS 26.0, *)
	func futureValueIsExact() throws {
		let rate: RealDecimal128 = 5 / 100
		let grown: RealDecimal128 = futureValue(presentValue: RealDecimal128(1000), rate: rate, periods: 10)
		// 1000 × 1.05^10 has seventeen decimal places.
		let exact: RealDecimal128 = try #require(RealDecimal128("1628.89462677744140625"))
		#expect(grown == exact)
	}

	@Test("Discounting is the correctly rounded value")
	@available(anyAppleOS 26.0, *)
	func discounting() throws {
		let rate: RealDecimal128 = 5 / 100
		let discounted: RealDecimal128 = presentValue(futureValue: RealDecimal128(1000), rate: rate, periods: 10)
		let off: RealDecimal128 = try Self.unitsOff(discounted, "613.9132535407593743585468986044903")
		#expect(off == 0, "present value is \(discounted)")
	}

	@Test("Net present value is the correctly rounded value")
	@available(anyAppleOS 26.0, *)
	func netPresentValue() throws {
		let rate: RealDecimal128 = 1 / 10
		let flows: [RealDecimal128] = [-1000, 300, 400, 500, 600]
		let value: RealDecimal128 = npv(discountRate: rate, cashFlows: flows)
		let off: RealDecimal128 = try Self.unitsOff(value, "388.7712587937982378252851581176149")
		#expect(off == 0, "npv is \(value)")
	}

	@Test("The internal rate of return converges to within 5 units in the 34th digit")
	@available(anyAppleOS 26.0, *)
	func internalRateOfReturn() throws {
		let flows: [RealDecimal128] = [-1000, 300, 400, 500, 600]
		let rate: RealDecimal128 = try irr(cashFlows: flows)
		let off: RealDecimal128 = try Self.unitsOff(rate, "0.2488833566240709637636902308936291")
		#expect(off <= 5, "irr is \(rate), \(off) units off")
		// The solver's stopping rule is the type's own: it does not stop at Double's precision.
		let doubleRate: Double = try irr(cashFlows: [-1000.0, 300, 400, 500, 600])
		let gap: Double = abs(rate.doubleValue - doubleRate)
		#expect(gap <= 1e-15)
	}

	@Test("Annuity values are the correctly rounded values")
	@available(anyAppleOS 26.0, *)
	func annuities() throws {
		let monthlyRate: RealDecimal128 = 25 / 10_000
		let hundred: RealDecimal128 = 100
		let present: RealDecimal128 = presentValueAnnuity(payment: hundred, rate: monthlyRate, periods: 360)
		let future: RealDecimal128 = futureValueAnnuity(payment: hundred, rate: monthlyRate, periods: 360)
		let presentOff: RealDecimal128 = try Self.unitsOff(present, "23718.93815042848546482966052643945")
		let futureOff: RealDecimal128 = try Self.unitsOff(future, "58273.68845982910181501675937399864")
		#expect(presentOff == 0, "present value of the annuity is \(present)")
		#expect(futureOff == 0, "future value of the annuity is \(future)")
	}

	@Test("The number of periods recovers 360 to within 2 units in the 34th digit")
	@available(anyAppleOS 26.0, *)
	func periodsRecovered() throws {
		let monthlyRate: RealDecimal128 = 25 / 10_000
		let principal: RealDecimal128 = 250_000
		let monthly: RealDecimal128 = payment(presentValue: principal, rate: monthlyRate, periods: 360)
		let periods: RealDecimal128 = try numberOfPeriods(rate: monthlyRate, payment: -monthly, presentValue: principal)
		let off: RealDecimal128 = try Self.unitsOff(periods, "360")
		#expect(off <= 2, "periods is \(periods)")
	}
}
#endif
