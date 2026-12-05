import Foundation
import Testing
import Numerics
@testable import BusinessMath

/// The dated money functions need `Real` and nothing about radix 2.
///
/// Each helper below is constrained to `Real` alone, so this file stops compiling if any of
/// these functions requires `BinaryFloatingPoint` again. Expected values are worked by hand.
@Suite("Dated money functions need only Real")
struct MoneyPathRealOnlyTests {
    private static func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let parts = DateComponents(year: year, month: month, day: day)
        return try #require(calendar.date(from: parts))
    }

    /// 90 of the 180 days of a 30/360 half year, on a coupon of 1000 × 5% / 2 = 25.
    private func halfCoupon<T: Real & Sendable>(_: T.Type) throws -> T {
        let rate: T = T(5) / T(100)
        return try accruedInterest(
            issue: Self.date(2025, 1, 1), firstInterest: Self.date(2025, 7, 1),
            settlement: Self.date(2025, 4, 1), rate: rate, par: T(1000))
    }

    @Test func accruedInterestIsHalfTheCoupon() throws {
        let asDouble = try halfCoupon(Double.self)
        let asFloat = try halfCoupon(Float.self)
        let doubleError: Double = abs(asDouble - 12.5)
        let floatError: Float = abs(asFloat - 12.5)
        #expect(doubleError < 1e-12)
        #expect(floatError < 1e-5)
    }

    private func period<T: Real & Sendable>(_: T.Type) throws -> CouponPeriod<T> {
        try CouponPeriod<T>(settlement: Self.date(2025, 4, 1), maturity: Self.date(2027, 7, 1))
    }

    @Test func couponPeriodCountsThirtyThreeSixtyDays() throws {
        let found = try period(Double.self)
        let accruedError: Double = abs(found.daysAccrued - 90)
        let remainingError: Double = abs(found.daysToNextCoupon - 90)
        let lengthError: Double = abs(found.daysInPeriod - 180)
        #expect(accruedError < 1e-12)
        #expect(remainingError < 1e-12)
        #expect(lengthError < 1e-12)
    }

    /// -1000 today and 1100 in exactly 365 days is worth nothing at 10%.
    private func oneYearValue<T: Real & Sendable>(_: T.Type) throws -> T {
        let dates = [try Self.date(2025, 1, 1), try Self.date(2026, 1, 1)]
        let rate: T = T(1) / T(10)
        return try xnpv(rate: rate, dates: dates, cashFlows: [T(-1000), T(1100)])
    }

    @Test func xnpvAtTheExactRateIsZero() throws {
        let value = try oneYearValue(Double.self)
        let error: Double = abs(value)
        #expect(error < 1e-9)
    }

    private func oneYearRate<T: Real & Sendable>(_: T.Type) throws -> T {
        let dates = [try Self.date(2025, 1, 1), try Self.date(2026, 1, 1)]
        return try xirr(dates: dates, cashFlows: [T(-1000), T(1100)])
    }

    @Test func xirrRecoversTenPercent() throws {
        let found = try oneYearRate(Double.self)
        let error: Double = abs(found - 0.1)
        #expect(error < 1e-7)
    }

    /// A bond bought on a coupon date at a yield equal to its coupon is worth par.
    private func parBond<T: Real & Sendable>(_: T.Type) throws -> (price: T, yield: T, duration: T) {
        let settlement = try Self.date(2025, 1, 1)
        let maturity = try Self.date(2030, 1, 1)
        let coupon: T = T(6) / T(100)
        let price: T = try bondPrice(
            settlement: settlement, maturity: maturity, rate: coupon, yield: coupon)
        let yield: T = try bondYield(
            settlement: settlement, maturity: maturity, rate: coupon, price: T(100))
        let duration: T = try bondDuration(
            settlement: settlement, maturity: maturity, rate: coupon, yield: coupon)
        return (price, yield, duration)
    }

    @Test func aParBondIsWorthPar() throws {
        let found = try parBond(Double.self)
        let priceError: Double = abs(found.price - 100)
        let yieldError: Double = abs(found.yield - 0.06)
        #expect(priceError < 1e-9)
        #expect(yieldError < 1e-7)
        // Macaulay duration of a five-year 6% semiannual par bond: (1.03 / 0.03) × (1 - 1.03^-10) / 2.
        let durationError: Double = abs(found.duration - 4.393_054_455)
        #expect(durationError < 1e-6)
    }

    private func tail<T: Real & Sendable>(_: T.Type) -> (quantile: T, var90: T, var95: T) {
        let values: [T] = [T(5), T(1), T(4), T(2), T(3)]
        let sorted: [T] = [T(1), T(2), T(3), T(4), T(5)]
        let tenth: T = T(1) / T(10)
        let confidence: T = T(9) / T(10)
        let middle: T = quantile(sorted: sorted, p: tenth)
        let atNinety: T = ValueAtRisk.calculate(values: values, confidenceLevel: confidence)
        return (middle, atNinety, ValueAtRisk.var95(values: values))
    }

    /// Type 7 quantile of 1...5: position p × 4, interpolated.
    @Test func valueAtRiskIsTheInterpolatedQuantile() {
        let found = tail(Double.self)
        let quantileError: Double = abs(found.quantile - 1.4)
        let ninetyError: Double = abs(found.var90 - 1.4)
        let ninetyFiveError: Double = abs(found.var95 - 1.2)
        #expect(quantileError < 1e-12)
        #expect(ninetyError < 1e-12)
        #expect(ninetyFiveError < 1e-12)
    }

    private func spread<T: Real & Sendable>(_: T.Type, maturity: T) -> T where T: Codable {
        let hazard: T = T(2) / T(100)
        let years = (2025...2030).map { Period.year($0) }
        let series = TimeSeries<T>(periods: years, values: Array(repeating: hazard, count: years.count))
        return HazardRateCurve(hazardRates: series).cdsSpread(maturity: maturity)
    }

    /// With a flat hazard every quarter has the same ratio, so the spread is
    /// 4 × (e^(0.02/4) − 1) × (1 − 0.4).
    @Test func flatHazardSpreadHasAClosedForm() {
        let found = spread(Double.self, maturity: 2)
        let error: Double = abs(found - 0.012_030_050_062_5)
        #expect(error < 1e-9)
    }

    @Test func aMaturityShorterThanAQuarterHasNoSpread() {
        let found = spread(Double.self, maturity: 0.1)
        #expect(found.isNaN)
    }
}
