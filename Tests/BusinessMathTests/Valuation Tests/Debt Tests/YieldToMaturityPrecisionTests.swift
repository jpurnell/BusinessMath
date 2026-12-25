import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// A yield to maturity is a rate, so how well it is found must not depend on the currency units
/// the price is in, and must be a matter of the type's precision rather than a fixed 1/10000.
///
/// The solver stopped when the price was within 1/10000 of the target, which for a price of
/// 1,000 is 1e-7 relative and for a price of a billion is 1e-13 relative, and gave a yield right to
/// seven digits at best. The oracle here is a round trip: price the bond at a known yield, ask for
/// the yield back, compare. The price is rounded once, which moves the recovered yield by at most
/// a rounding error divided by the modified duration, so the known yield is the right answer to
/// within a few units in the last place.
@Suite("Yield to maturity: precision and scale invariance")
struct YieldToMaturityPrecisionTests {

	static let calendar: Calendar = {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone.current
		return calendar
	}()

	static func date(year: Int, month: Int = 1, day: Int = 15) -> Date {
		calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date(timeIntervalSince1970: 0)
	}

	static let issue: Date = date(year: 2026)

	static func bond(face: Double, coupon: Double, years: Int, frequency: PaymentFrequency) throws -> Bond<Double> {
		try Bond(faceValue: face, couponRate: coupon, maturityDate: date(year: 2026 + years),
			 paymentFrequency: frequency, issueDate: issue)
	}

	static func amortizing(face: Double, coupon: Double, years: Int) throws -> AmortizingBond<Double> {
		let installment: Double = face / Double(years)
		var schedule: [AmortizationPayment<Double>] = []
		for year in 1...years {
			schedule.append(AmortizationPayment(date: date(year: 2026 + year), principalAmount: installment))
		}
		return try AmortizingBond(faceValue: face, couponRate: coupon, maturityDate: date(year: 2026 + years),
							  paymentFrequency: .semiAnnual, issueDate: issue, amortizationSchedule: schedule)
	}

	@Test("A bond priced at a yield returns that yield to within a few ulps", arguments: [
		(0.0537, 10, PaymentFrequency.semiAnnual), (0.0125, 30, PaymentFrequency.quarterly),
		(0.21, 5, PaymentFrequency.monthly), (0.0041, 2, PaymentFrequency.annual)
	])
	func bondRoundTrip(case item: (yield: Double, years: Int, frequency: PaymentFrequency)) throws {
		let bond = try Self.bond(face: 1000, coupon: 0.05, years: item.years, frequency: item.frequency)
		let price: Double = bond.price(yield: item.yield, asOf: Self.issue)
		let solved: Double = try bond.yieldToMaturity(price: price, asOf: Self.issue)
		let gap: Double = abs(solved - item.yield)
		let relative: Double = gap / item.yield
		#expect(relative < 1e-12, "yield \(item.yield) came back as \(solved), relative error \(relative)")
	}

	@Test("An amortizing bond priced at a yield returns that yield to within a few ulps")
	func amortizingRoundTrip() throws {
		let bond = try Self.amortizing(face: 1000, coupon: 0.06, years: 8)
		let price: Double = bond.price(yield: 0.0437, asOf: Self.issue)
		let solved: Double = try bond.yieldToMaturity(price: price, asOf: Self.issue)
		let gap: Double = abs(solved - 0.0437)
		let relative: Double = gap / 0.0437
		#expect(relative < 1e-12, "yield 0.0437 came back as \(solved), relative error \(relative)")
	}

	@Test("The yield does not depend on the units of the face value")
	func scaleInvariance() throws {
		let small = try Self.bond(face: 1000, coupon: 0.05, years: 10, frequency: .semiAnnual)
		let large = try Self.bond(face: 1e12, coupon: 0.05, years: 10, frequency: .semiAnnual)
		let smallPrice: Double = small.price(yield: 0.0612, asOf: Self.issue)
		let largePrice: Double = large.price(yield: 0.0612, asOf: Self.issue)
		let smallYield: Double = try small.yieldToMaturity(price: smallPrice, asOf: Self.issue)
		let largeYield: Double = try large.yieldToMaturity(price: largePrice, asOf: Self.issue)
		let gap: Double = abs(smallYield - largeYield)
		#expect(gap < 1e-14, "face 1e3 gave \(smallYield) and face 1e12 gave \(largeYield)")
	}

	@Test("A price no yield can produce throws instead of returning a yield")
	func impossiblePriceThrows() throws {
		let bond = try Self.bond(face: 1000, coupon: 0.05, years: 10, frequency: .semiAnnual)
		var threw = false
		do {
			let value: Double = try bond.yieldToMaturity(price: Double.nan, asOf: Self.issue)
			Issue.record("returned \(value) for a NaN price")
		} catch OptimizationError.failedToConverge {
			threw = true
		} catch {
			Issue.record("threw \(error), not failedToConverge")
		}
		#expect(threw)
	}
}
