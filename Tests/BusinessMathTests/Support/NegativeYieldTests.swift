#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// Yield to maturity below zero. Government bonds in the euro area and in Japan have traded at negative
/// yields; `solveYieldToMaturity` used to move a Newton step below zero to a yield of 0.001, so no
/// negative yield could be found (the iteration threw `failedToConverge`).
///
/// Each case prices a bond at a known yield with the bond's own `price(yield:)` and asks for the yield
/// back. The expected value is the yield the bond was priced at, to within the price's own rounding.
@Suite("Yield to maturity below zero")
struct NegativeYieldTests {

	static let calendar: Calendar = {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone.current
		return calendar
	}()

	static let issue: Date = calendar.date(from: DateComponents(year: 2026, month: 1, day: 15)) ?? Date(timeIntervalSince1970: 0)

	static func maturity(years: Int) -> Date {
		calendar.date(byAdding: .year, value: years, to: issue) ?? issue
	}

	/// A coupon, a (negative or zero) yield, a term in years and a frequency.
	static let bonds: [(coupon: Double, yield: Double, years: Int, frequency: PaymentFrequency)] = [
		(0.01, -0.004, 10, .semiAnnual), (0.0, -0.0005, 5, .annual), (0.02, -0.03, 7, .quarterly),
		(0.005, -0.012, 30, .annual), (0.03, -0.2, 3, .monthly), (0.02, 0.0, 10, .semiAnnual),
		// A price of about 150 times the face value: Newton's method on the price itself needed more than 100
		// steps from the left of the root (the sweep's two failures of 300 were this shape).
		(0.04, -0.2, 15, .quarterly)
	]

	@Test("Double: a bond priced at a negative yield returns that yield")
	func bondRoundTripDouble() throws {
		for item in Self.bonds {
			let bond = try Bond<Double>(
				faceValue: 1000, couponRate: item.coupon, maturityDate: Self.maturity(years: item.years),
				paymentFrequency: item.frequency, issueDate: Self.issue)
			let price: Double = bond.price(yield: item.yield, asOf: Self.issue)
			let solved: Double = try bond.yieldToMaturity(price: price, asOf: Self.issue)
			let gap: Double = abs(solved - item.yield)
			#expect(gap < 1e-11, "priced at \(item.yield), came back as \(solved)")
		}
	}

	@Test("Double: an amortizing bond priced at a negative yield returns that yield")
	func amortizingRoundTripDouble() throws {
		for item in Self.bonds {
			let installment: Double = 1000.0 / Double(item.years)
			var schedule: [AmortizationPayment<Double>] = []
			for year in 1...item.years {
				let date: Date = Self.calendar.date(byAdding: .year, value: year, to: Self.issue) ?? Self.issue
				schedule.append(AmortizationPayment(date: date, principalAmount: installment))
			}
			let bond = try AmortizingBond<Double>(
				faceValue: 1000, couponRate: item.coupon, maturityDate: Self.maturity(years: item.years),
				paymentFrequency: item.frequency, issueDate: Self.issue, amortizationSchedule: schedule)
			let price: Double = bond.price(yield: item.yield, asOf: Self.issue)
			let solved: Double = try bond.yieldToMaturity(price: price, asOf: Self.issue)
			let gap: Double = abs(solved - item.yield)
			#expect(gap < 1e-11, "priced at \(item.yield), came back as \(solved)")
		}
	}

	@Test("A price above the undiscounted sum of the cash flows has a negative yield")
	func priceAboveParIsNegative() throws {
		let bond = try Bond<Double>(
			faceValue: 1000, couponRate: 0.04, maturityDate: Self.maturity(years: 5),
			paymentFrequency: .annual, issueDate: Self.issue)
		// The cash flows sum to 1,200; a price of 1,250 cannot be met by any yield of zero or more.
		let solved: Double = try bond.yieldToMaturity(price: 1250, asOf: Self.issue)
		#expect(solved < 0, "yield \(solved)")
		let repriced: Double = bond.price(yield: solved, asOf: Self.issue)
		let gap: Double = abs(repriced - 1250)
		#expect(gap < 1e-8, "the yield \(solved) prices the bond at \(repriced)")
	}

	@Test("A price no yield can reach still throws instead of returning a number")
	func unreachablePriceThrows() throws {
		let bond = try Bond<Double>(
			faceValue: 1000, couponRate: 0.04, maturityDate: Self.maturity(years: 5),
			paymentFrequency: .annual, issueDate: Self.issue)
		#expect(throws: OptimizationError.self) {
			_ = try bond.yieldToMaturity(price: -5, asOf: Self.issue)
		}
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: a bond priced at a negative yield returns that yield to 28 digits")
	@available(anyAppleOS 26.0, *)
	func bondRoundTripDecimal() throws {
		let ceiling: RealDecimal128 = try #require(RealDecimal128("1e-28"))
		for item in Self.bonds {
			let coupon: RealDecimal128 = try #require(RealDecimal128(String(item.coupon)))
			let known: RealDecimal128 = try #require(RealDecimal128(String(item.yield)))
			let bond = try Bond<RealDecimal128>(
				faceValue: 1000, couponRate: coupon, maturityDate: Self.maturity(years: item.years),
				paymentFrequency: item.frequency, issueDate: Self.issue)
			let price: RealDecimal128 = bond.price(yield: known, asOf: Self.issue)
			let solved: RealDecimal128 = try bond.yieldToMaturity(price: price, asOf: Self.issue)
			let difference: RealDecimal128 = solved - known
			let gap: RealDecimal128 = difference < 0 ? -difference : difference
			#expect(gap < ceiling, "priced at \(known), came back as \(solved)")
		}
	}
	#endif
}
