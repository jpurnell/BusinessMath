//
//  BondPricing.swift
//  BusinessMath
//
//  Created by Justin Purnell on 2025-01-25.
//

import Foundation
import Numerics

// MARK: - Cash Flow Type

/// Type of cash flow from a bond
public enum BondCashFlowType: Sendable {
    case coupon
    case principal
    case callRedemption // LIVE: used for callable bond cash flow schedules
    case putRedemption // LIVE: used for puttable bond cash flow schedules
}

// MARK: - Bond Cash Flow

/// Represents a single cash flow from a bond
public struct BondCashFlow<T: Real>: Sendable where T: Sendable {
    /// Date when the cash flow occurs.
    public let date: Date

    /// Amount of the cash flow.
    public let amount: T

    /// Type of cash flow (coupon, principal, call redemption, or put redemption).
    public let type: BondCashFlowType

    /// Creates a bond cash flow with specified characteristics.
    ///
    /// - Parameters:
    ///   - date: Date when the cash flow occurs
    ///   - amount: Amount of the cash flow
    ///   - type: Type of cash flow
    public init(date: Date, amount: T, type: BondCashFlowType) {
        self.date = date
        self.amount = amount
        self.type = type
    }
}

// MARK: - Bond Protocol

/// Day counts in this file
/// ------------------------
///
/// Every discounting step here answers "how many years from the valuation date to this
/// cash flow", and that answer is a **convention**, not a measurement. Until 2026-09-13
/// each of the ten sites that needed it built its own from a `365.25` constant applied to
/// a raw seconds interval — ten copies of the same eight lines, which the duplication
/// checker had already flagged as a 188-token clone.
///
/// Two things were wrong with that beyond the repetition:
///
/// - **365.25 is not a day-count convention.** ACT/365, ACT/360, 30/360 and ACT/ACT are
///   conventions, each with a standard and a counterparty behind it. 365.25 is the mean
///   length of a Gregorian year — a reasonable average, and not a basis anyone settles on.
/// - **Seconds are not days.** `Date.timeIntervalSince` returns elapsed seconds, which
///   absorb daylight-saving shifts into a figure that is supposed to count calendar days.
///
/// Both are now routed through ``DayCountConvention/yearFraction(from:to:)``, and the
/// convention is a stored property on each instrument, so a bond states the basis it is
/// quoted on instead of the arithmetic choosing silently.
///
/// The default is ``DayCountConvention/actual365`` — the named standard nearest the old
/// behaviour, so existing callers move by cents rather than dollars. Measured on a 5%
/// semiannual bond priced at a 5% yield: **12¢ at two years, 31¢ at ten, 55¢ at thirty**,
/// per 1,000 of face. Callers who settle on 30/360 or ACT/ACT can now say so, which is
/// the point of the change.
///
/// Those three figures were measured on bonds whose maturity is `issue + years × 365.25 days`,
/// which is not a whole number of coupon periods after issue, and the coupon walk of the
/// time (forward from issue) dropped the coupon due at maturity. From 2026-12-24 coupons are
/// counted back from maturity and the ten-year bond prices at 999.70, not 984.45; the
/// day-count comparison has not been re-measured on the corrected schedule.

/// Protocol for any instrument that can be priced like a bond
public protocol BondLike {
    associatedtype T: Real where T: Sendable

    /// Generate cash flow schedule
    ///
    /// The flows strictly after `asOf`. An empty schedule means a valuation date after the last
    /// flow, and nothing else. For a valuation date the Gregorian calendar cannot answer for (NaN,
    /// an infinity, or a finite date outside noon, 1 January 4713 BCE to 7 February 506713) no flow
    /// can be placed before or after it, and this requirement cannot throw, so the conforming types
    /// in this library return every flow of the instrument with a **NaN amount**: a sum over the
    /// schedule is NaN, never the 0 of an empty list. Their `price` is NaN and their
    /// `yieldToMaturity` throws for such a date.
    ///
    /// **Nothing left to pay.** For a valuation date on or after the last flow (a zero-coupon bond at
    /// its maturity, any bond after it) every conforming type answers the same way: the schedule is
    /// empty; `price` is exactly zero, the value of no flows; `yieldToMaturity` throws
    /// `BusinessMathError.invalidInput` ("No cash flows remain after the valuation date"), because no
    /// rate discounts nothing to a price; and `macaulayDuration`, `modifiedDuration` and `convexity`
    /// are NaN, because a weighted average over no flows is undefined. ``CallableBond`` follows it:
    /// price zero, option value zero, effective duration NaN, and its OAS throws the same refusal.
    func cashFlowSchedule(asOf: Date) -> [BondCashFlow<T>]

    /// Price the bond given a yield
    func price(yield: T, asOf: Date) -> T

    /// Calculate yield to maturity given a price
    func yieldToMaturity(price: T, asOf: Date) throws -> T

    /// Face value of the bond
    var faceValue: T { get } // LIVE: protocol requirement for bond pricing

    /// Maturity date
    var maturityDate: Date { get } // LIVE: protocol requirement for bond pricing

    /// The day-count convention used to turn a pair of dates into a year fraction.
    ///
    /// Every discounting step in this file asks "how many years from the valuation date
    /// to this cash flow", and the answer is a *convention*, not a fact: ACT/365 and
    /// 30/360 give different numbers for the same two dates, and both are correct under
    /// their own standard. Making it a stored property means the instrument states which
    /// one governs it instead of the arithmetic deciding silently.
    var dayCount: DayCountConvention { get } // LIVE: protocol requirement for bond pricing
}

// MARK: - Fixed-Rate Bond

/// Traditional fixed-rate bond with periodic coupon payments
///
/// This is the most common type of bond, featuring:
/// - Fixed coupon rate
/// - Periodic interest payments (annual, semiannual, quarterly, or monthly)
/// - Principal repayment at maturity (bullet structure)
/// - Standard pricing and yield calculations
///
/// ## Overview
///
/// A fixed-rate bond pays a constant coupon (interest) payment at regular intervals
/// and returns the full principal at maturity. The price of the bond is the present
/// value of all future cash flows discounted at the yield to maturity.
///
/// ## Pricing Formula
///
/// ```
/// Price = Σ(Coupon / (1 + y/m)^t) + Face Value / (1 + y/m)^n
/// ```
///
/// Where:
/// - Coupon = Face Value × Coupon Rate / m
/// - y = Yield to maturity (annual)
/// - m = Payments per year
/// - n = Total number of periods
/// - t = Period number
///
/// ## Bond Price Relationships
///
/// - **Par**: Price = Face Value when Coupon Rate = Yield
/// - **Premium**: Price > Face Value when Coupon Rate > Yield
/// - **Discount**: Price < Face Value when Coupon Rate < Yield
///
/// ## Usage Example
///
/// ```swift
/// // Create a 10-year bond with 5% coupon, semiannual payments
/// let bond = try Bond(
///     faceValue: 1000.0,
///     couponRate: 0.05,
///     maturityDate: Date().addingTimeInterval(10 * 365 * 24 * 3600),
///     paymentFrequency: .semiAnnual,
///     issueDate: Date()
/// )
///
/// // Price at 6% yield
/// let price = bond.price(yield: 0.06)
/// print("Bond price: $\(price)")  // Will be < $1000 (discount)
///
/// // Calculate YTM for a bond trading at $950
/// let ytm = try bond.yieldToMaturity(price: 950.0)
/// print("Yield to maturity: \(ytm * 100)%")
/// ```
///
/// - SeeAlso:
///   - ``ZeroCouponBond`` for bonds without coupon payments
///   - ``AmortizingBond`` for bonds with principal amortization
public struct Bond<T: Real>: BondLike where T: Sendable {

    /// Face value (par value) of the bond
    public let faceValue: T

    /// Annual coupon rate (as decimal, e.g., 0.05 for 5%)
    public let couponRate: T

    /// Date when the bond matures and principal is repaid
    public let maturityDate: Date

    /// Frequency of coupon payments
    public let paymentFrequency: PaymentFrequency

    /// Date when the bond was issued
    public let issueDate: Date

    /// The day-count convention governing this bond's year fractions.
    public let dayCount: DayCountConvention

    /// Which day of the month the coupons fall on. See ``CouponRollRule``.
    public let rollRule: CouponRollRule

    /// Initialize a fixed-rate bond
    ///
    /// Coupons are counted **backward from maturity**: one on the maturity date and one every
    /// `12 / periodsPerYear` months before it, each moved from maturity in one step under
    /// `rollRule`, for every such date after `issueDate`. When the span is not a whole number of
    /// periods the first period is the short one; its coupon is the same amount as every other,
    /// `faceValue × couponRate / periodsPerYear`.
    ///
    /// - Parameters:
    ///   - faceValue: Par value of the bond (typically $1000)
    ///   - couponRate: Annual coupon rate (e.g., 0.05 for 5%)
    ///   - maturityDate: Date when bond matures
    ///   - paymentFrequency: How often coupons are paid
    ///   - issueDate: Date when bond was issued
    ///   - dayCount: The convention used to turn two dates into a year fraction.
    ///     Defaults to ACT/365; pass 30/360 or ACT/ACT to match a quoted basis.
    ///   - rollRule: Which day of the month the coupons fall on. Defaults to
    ///     ``CouponRollRule/standard`` (``CouponRollRule/endOfMonth``): a 30 September
    ///     maturity pays on 31 March. Pass ``CouponRollRule/anchorDay`` for 30 March.
    ///
    /// - Throws: `BusinessMathError.invalidInput` ("A date the Gregorian calendar cannot answer
    ///   for was supplied as the issue date" or "... maturity date") when `issueDate` or
    ///   `maturityDate` is NaN, infinite, or outside noon, 1 January 4713 BCE to 7 February
    ///   506713. The coupon walk steps from one to the other with the calendar, which traps on a
    ///   NaN date on Linux and clamps an out-of-span one, so `cashFlowSchedule` with a maturity of
    ///   `+.infinity` did not finish in 30 seconds (measured on macOS and Linux, Swift 6.4.3), and
    ///   with a NaN issue date it priced a bond with no coupons.
    ///
    /// This initialiser trapped by precondition on such a date until 2026-12-24 and before that
    /// accepted it; it now throws, which is source-breaking (callers add `try`).
    public init(
        faceValue: T,
        couponRate: T,
        maturityDate: Date,
        paymentFrequency: PaymentFrequency,
        issueDate: Date,
        dayCount: DayCountConvention = .actual365,
        rollRule: CouponRollRule = .standard
    ) throws {
        guard isCalendarFaithful(issueDate) else { throw calendarDomainError("issue date", issueDate) }
        guard isCalendarFaithful(maturityDate) else { throw calendarDomainError("maturity date", maturityDate) }
        self.faceValue = faceValue
        self.couponRate = couponRate
        self.maturityDate = maturityDate
        self.paymentFrequency = paymentFrequency
        self.issueDate = issueDate
        self.dayCount = dayCount
        self.rollRule = rollRule
    }

    /// Generate the complete cash flow schedule for the bond
    ///
    /// Creates a list of all future coupon payments and the principal repayment.
    ///
    /// - Parameter asOf: Valuation date (defaults to today)
    /// - Returns: The flows strictly after `asOf`, sorted by date; empty only when `asOf` is on
    ///   or after maturity. For a valuation date the calendar cannot answer for, every flow of
    ///   the bond with a NaN amount (see ``BondLike/cashFlowSchedule(asOf:)``).
    ///
    /// ## Example
    ///
    /// ```swift
    /// let bond = try Bond(
    ///     faceValue: 1000.0,
    ///     couponRate: 0.05,
    ///     maturityDate: Date().addingTimeInterval(10 * 365 * 24 * 3600),
    ///     paymentFrequency: .semiAnnual,
    ///     issueDate: Date()
    /// )
    ///
    /// let cashFlows = bond.cashFlowSchedule()
    /// for cf in cashFlows {
    ///     print("\(cf.date): $\(cf.amount) (\(cf.type))")
    /// }
    /// ```
    public func cashFlowSchedule(asOf: Date = Date()) -> [BondCashFlow<T>] {
        // Every comparison with a NaN date is false, so the walk below dropped every flow and the
        // price of the empty schedule was 0.0 (measured on macOS and Linux, Swift 6.4.3).
        guard isCalendarFaithful(asOf) else { return unanswerableSchedule(flows(after: Date(timeIntervalSinceReferenceDate: -.infinity))) }
        return flows(after: asOf)
    }

    /// The flows strictly after `asOf`, which the caller has screened.
    private func flows(after asOf: Date) -> [BondCashFlow<T>] {
        var cashFlows: [BondCashFlow<T>] = []

        let periodsPerYear = paymentFrequency.periodsPerYear
        let m = T(periodsPerYear)  // Convert Int to T
        let couponPayment = faceValue * couponRate / m

        // Backward from maturity, each date moved from maturity in one step. This walked forward
        // from issue, adding months to the previous date, until 2026-12-24: the day of the month
        // could only fall (31 January paid on the 29th from February on), and a span that was not
        // a whole number of periods lost its last coupon (see `CouponRollRule`).
        for date in couponDatesBackward(to: maturityDate, after: issueDate,
                                        stepMonths: 12 / periodsPerYear, rule: rollRule)
        where date > asOf {
            cashFlows.append(BondCashFlow(date: date, amount: couponPayment, type: .coupon))
        }

        // Add principal repayment at maturity (if in the future)
        if maturityDate > asOf {
            cashFlows.append(BondCashFlow(
                date: maturityDate,
                amount: faceValue,
                type: .principal
            ))
        }

        return cashFlows.sorted { $0.date < $1.date }
    }

    /// Calculate bond price given a yield to maturity
    ///
    /// Discounts all future cash flows at the given yield to determine present value.
    ///
    /// - Parameters:
    ///   - yield: Yield to maturity (as decimal, e.g., 0.06 for 6%)
    ///   - asOf: Valuation date
    /// - Returns: Present value of the bond
    ///
    /// ## Formula
    ///
    /// Price = Σ(CF_t / (1 + y/m)^t)
    ///
    /// Where CF_t is the cash flow at time t
    ///
    /// NaN for a valuation date the calendar cannot answer for (it was 0.0 for NaN and
    /// `+.infinity` until 2026-12-24, the price of a bond with nothing left to pay).
    public func price(yield: T, asOf: Date = Date()) -> T {
        guard isCalendarFaithful(asOf) else { return T.nan }
        let cashFlows = cashFlowSchedule(asOf: asOf)
        let periodsPerYear = paymentFrequency.periodsPerYear
        let m = T(periodsPerYear)
        let periodicYield = yield / m

        var presentValue: T = 0

        for cashFlow in cashFlows {
            // Calculate periods from asOf to cash flow date
            let years: T = dayCount.yearFraction(from: asOf, to: cashFlow.date)
            let periods = years * m

            let discountFactor = T.pow(T(1) + periodicYield, periods)
            presentValue += cashFlow.amount / discountFactor
        }

        return presentValue
    }

    /// Calculate yield to maturity given a bond price
    ///
    /// Uses Newton-Raphson method to find the yield that makes the
    /// present value of cash flows equal to the given price.
    ///
    /// The stopping rule is on the *yield*, not the price: the Newton correction
    /// `(price(y) - target) / price′(y)` has the price's units in numerator and denominator, so it
    /// is the same at a face value of 1,000 and of a trillion, and it is compared with
    /// `√T.ulpOfOne` times the yield (or times `√T.ulpOfOne` itself for a yield near zero). Newton's
    /// method roughly squares its error, so a correction under that bound leaves the corrected yield
    /// accurate to the precision of `T`: about 16 digits in `Double`, about 33 in `RealDecimal128`.
    /// This replaces an absolute price tolerance of 1/10,000, which gave 7 digits at best in
    /// `Double` and the same in any other type. The method is the one `irr` uses.
    ///
    /// A negative yield is returned as one (a price above the sum of the undiscounted cash flows has no other).
    ///
    /// - Parameters:
    ///   - price: Market price of the bond
    ///   - asOf: Valuation date
    /// - Returns: Yield to maturity (annualized)
    /// - Throws: `BusinessMathError.invalidInput` ("A date the Gregorian calendar cannot answer
    ///   for was supplied as the valuation date") for a valuation date the calendar cannot answer
    ///   for; `OptimizationError.failedToConverge` if the iteration does not converge in 100
    ///   steps, or a step is not a finite number (for example a NaN price)
    ///
    /// ## Example
    ///
    /// ```swift
    /// let bond = try Bond(
    ///     faceValue: 1000.0,
    ///     couponRate: 0.05,
    ///     maturityDate: Date().addingTimeInterval(10 * 365 * 24 * 3600),
    ///     paymentFrequency: .semiAnnual,
    ///     issueDate: Date()
    /// )
    ///
    /// let ytm = try bond.yieldToMaturity(price: 950.0)
    /// print("YTM: \(ytm * 100)%")
    /// ```
    public func yieldToMaturity(price: T, asOf: Date = Date()) throws -> T {
        guard isCalendarFaithful(asOf) else { throw calendarDomainError("valuation date", asOf) }
        guard !flows(after: asOf).isEmpty else { throw noCashFlowsRemainError(asOf) }
        return try solveYieldToMaturity(
            initialGuess: couponRate,
            targetPrice: price,
            lowerBound: -T(paymentFrequency.periodsPerYear),
            price: { self.price(yield: $0, asOf: asOf) },
            modifiedDuration: { self.modifiedDuration(yield: $0, asOf: asOf) }
        )
    }

    /// Calculate current yield
    ///
    /// Current yield is the annual coupon payment divided by the current price.
    /// This is a simple yield measure that ignores capital gains/losses.
    ///
    /// - Parameter price: Current market price
    /// - Returns: Current yield (as decimal)
    ///
    /// ## Formula
    ///
    /// Current Yield = Annual Coupon / Price
    ///
    /// ## Example
    ///
    /// ```swift
    /// let bond = try Bond(
    ///     faceValue: 1000.0,
    ///     couponRate: 0.05,
    ///     maturityDate: Date().addingTimeInterval(10 * 365 * 24 * 3600),
    ///     paymentFrequency: .semiAnnual,
    ///     issueDate: Date()
    /// )
    ///
    /// let currentYield = bond.currentYield(price: 950.0)
    /// // If coupon is 5%, current yield = 50 / 950 ≈ 5.26%
    /// ```
    public func currentYield(price: T) -> T {
        let annualCoupon = faceValue * couponRate
        return annualCoupon / price
    }

    /// Calculate Macaulay duration
    ///
    /// Macaulay duration is the weighted average time to receive cash flows,
    /// where weights are the present values of each cash flow.
    ///
    /// - Parameters:
    ///   - yield: Yield to maturity
    ///   - asOf: Valuation date
    /// - Returns: Macaulay duration in years
    ///
    /// ## Formula
    ///
    /// Duration = Σ(t × PV(CF_t)) / Price
    ///
    /// ## Interpretation
    ///
    /// - Duration < Maturity (due to coupon payments)
    /// - Higher coupon → Lower duration
    /// - Longer maturity → Higher duration
    public func macaulayDuration(yield: T, asOf: Date = Date()) -> T {
        guard isCalendarFaithful(asOf) else { return T.nan }
        let cashFlows = cashFlowSchedule(asOf: asOf)
        // Nothing left to pay: a weighted average over no flows (see ``BondLike``).
        guard !cashFlows.isEmpty else { return T.nan }
        let periodsPerYear = paymentFrequency.periodsPerYear
        let m = T(periodsPerYear)
        let periodicYield = yield / m
        let bondPrice = price(yield: yield, asOf: asOf)

        var weightedTime: T = 0

        for cashFlow in cashFlows {
            let years: T = dayCount.yearFraction(from: asOf, to: cashFlow.date)
            let periods = years * m

            let discountFactor = T.pow(T(1) + periodicYield, periods)
            let pv = cashFlow.amount / discountFactor

            weightedTime += years * pv
        }

        return weightedTime / bondPrice
    }

    /// Calculate modified duration
    ///
    /// Modified duration measures the percentage change in bond price
    /// for a 1% change in yield.
    ///
    /// - Parameters:
    ///   - yield: Yield to maturity
    ///   - asOf: Valuation date
    /// - Returns: Modified duration
    ///
    /// ## Formula
    ///
    /// Modified Duration = Macaulay Duration / (1 + y/m)
    ///
    /// ## Usage
    ///
    /// Approximate price change: ΔPrice/Price ≈ -ModDuration × ΔYield
    ///
    /// ## Example
    ///
    /// ```swift
    /// let bond = try Bond(
    ///     faceValue: 1000.0,
    ///     couponRate: 0.05,
    ///     maturityDate: Date().addingTimeInterval(10 * 365 * 24 * 3600),
    ///     paymentFrequency: .semiAnnual,
    ///     issueDate: Date()
    /// )
    ///
    /// let modDur = bond.modifiedDuration(yield: 0.06)
    /// // If yield increases by 0.01 (1%), price decreases by ~modDur%
    /// ```
    public func modifiedDuration(yield: T, asOf: Date = Date()) -> T {
        let macDuration = macaulayDuration(yield: yield, asOf: asOf)
        let periodsPerYear = paymentFrequency.periodsPerYear
        let m = T(periodsPerYear)
        return macDuration / (T(1) + yield / m)
    }

    /// Calculate convexity
    ///
    /// Convexity measures the curvature of the price-yield relationship.
    /// It improves the duration approximation for larger yield changes.
    ///
    /// - Parameters:
    ///   - yield: Yield to maturity
    ///   - asOf: Valuation date
    /// - Returns: Convexity
    ///
    /// ## Formula
    ///
    /// Convexity = Σ(t(t+1) × PV(CF_t)) / (Price × (1 + y/m)²)
    ///
    /// ## Usage
    ///
    /// Improved price approximation:
    /// ΔPrice/Price ≈ -ModDuration × ΔYield + 0.5 × Convexity × (ΔYield)²
    ///
    /// ## Interpretation
    ///
    /// - Convexity is always positive for option-free bonds
    /// - Higher convexity → Better price performance
    /// - Investors prefer positive convexity
    public func convexity(yield: T, asOf: Date = Date()) -> T {
        guard isCalendarFaithful(asOf) else { return T.nan }
        let cashFlows = cashFlowSchedule(asOf: asOf)
        guard !cashFlows.isEmpty else { return T.nan }
        let periodsPerYear = paymentFrequency.periodsPerYear
        let m = T(periodsPerYear)
        let periodicYield = yield / m
        let bondPrice = price(yield: yield, asOf: asOf)

        var convexitySum: T = 0

        for cashFlow in cashFlows {
            let years: T = dayCount.yearFraction(from: asOf, to: cashFlow.date)
            let periods = years * m

            let discountFactor = T.pow(T(1) + periodicYield, periods)
            let pv = cashFlow.amount / discountFactor

            // t(t+1) term for convexity
            let timeFactor = periods * (periods + 1)
            convexitySum += timeFactor * pv
        }

        let denominator = bondPrice * T.pow(T(1) + periodicYield, 2)
        return convexitySum / (denominator * m * m)
    }
}

// MARK: - Zero Coupon Bond

/// Zero coupon bond with no periodic interest payments
///
/// A zero coupon bond (also called a pure discount bond) does not pay any coupons.
/// Instead, it is sold at a deep discount to face value and pays the full face value
/// at maturity. The return comes entirely from capital appreciation.
///
/// ## Overview
///
/// Zero coupon bonds are the simplest form of fixed-income security:
/// - **No coupon payments**: All return comes from price appreciation
/// - **Single cash flow**: Only the face value payment at maturity
/// - **Duration equals maturity**: Most interest rate sensitive bond type
/// - **Deep discount pricing**: Traded well below par value
///
/// ## Pricing Formula
///
/// ```
/// Price = Face Value / (1 + y)^t
/// ```
///
/// Where:
/// - y = Yield to maturity (annual)
/// - t = Years to maturity
///
/// ## Characteristics
///
/// - **Maximum Duration**: Macaulay duration equals time to maturity
/// - **High Volatility**: Most sensitive to interest rate changes
/// - **No Reinvestment Risk**: No coupons to reinvest
/// - **Tax Implications**: Imputed interest may be taxable annually
///
/// ## Usage Example
///
/// ```swift
/// let zeroCoupon = try ZeroCouponBond(
///     faceValue: 1000.0,
///     maturityDate: Date().addingTimeInterval(10 * 365 * 24 * 3600),
///     issueDate: Date()
/// )
///
/// // Price at 5% yield: 1000 / (1.05)^10 ≈ $613.91
/// let price = zeroCoupon.price(yield: 0.05)
///
/// // Calculate YTM for a bond trading at $600
/// let ytm = try zeroCoupon.yieldToMaturity(price: 600.0)
/// ```
///
/// - SeeAlso:
///   - ``Bond`` for traditional coupon-paying bonds
///   - ``AmortizingBond`` for bonds with principal amortization
public struct ZeroCouponBond<T: Real>: BondLike where T: Sendable {

    /// Face value (par value) of the bond
    public let faceValue: T

    /// Date when the bond matures and principal is repaid
    public let maturityDate: Date

    /// Date when the bond was issued
    public let issueDate: Date

    /// The day-count convention governing this bond's year fractions.
    public let dayCount: DayCountConvention

    /// Initialize a zero coupon bond
    ///
    /// - Parameters:
    ///   - faceValue: Par value of the bond (amount paid at maturity)
    ///   - maturityDate: Date when bond matures
    ///   - issueDate: Date when bond was issued
    ///   - dayCount: The convention used to turn two dates into a year fraction.
    ///     Defaults to ACT/365; pass 30/360 or ACT/ACT to match a quoted basis.
    ///
    /// - Throws: `BusinessMathError.invalidInput` ("A date the Gregorian calendar cannot answer for
    ///   was supplied as the issue date" or "... maturity date") for a NaN, infinite or out-of-span
    ///   date, as ``Bond`` does. Until 2026-12-24 such a date was accepted, and a NaN or `+.infinity`
    ///   maturity gave an empty schedule. Source-breaking: callers add `try`.
    public init(
        faceValue: T,
        maturityDate: Date,
        issueDate: Date,
        dayCount: DayCountConvention = .actual365
    ) throws {
        guard isCalendarFaithful(issueDate) else { throw calendarDomainError("issue date", issueDate) }
        guard isCalendarFaithful(maturityDate) else { throw calendarDomainError("maturity date", maturityDate) }
        self.faceValue = faceValue
        self.maturityDate = maturityDate
        self.issueDate = issueDate
        self.dayCount = dayCount
    }

    /// Generate cash flow schedule (single principal payment at maturity)
    ///
    /// - Parameter asOf: Valuation date
    /// - Returns: Array with single cash flow at maturity
    public func cashFlowSchedule(asOf: Date = Date()) -> [BondCashFlow<T>] {
        // A NaN date fails both comparisons, so an unscreened one answered an empty schedule.
        guard isCalendarFaithful(asOf) else {
            return [BondCashFlow(date: maturityDate, amount: T.nan, type: .principal)]
        }
        // Zero coupon bonds have only one cash flow: principal at maturity
        if maturityDate > asOf {
            return [BondCashFlow(date: maturityDate, amount: faceValue, type: .principal)]
        } else {
            return []
        }
    }

    /// Calculate bond price given a yield
    ///
    /// Uses the simple present value formula for a single future payment.
    ///
    /// - Parameters:
    ///   - yield: Yield to maturity (annual, as decimal)
    ///   - asOf: Valuation date
    /// - Returns: Present value of the bond
    ///
    /// ## Formula
    ///
    /// Price = Face Value / (1 + yield)^years
    ///
    /// Exactly zero on or after maturity, when nothing is left to pay (see ``BondLike``). Until
    /// 2026-12-24 the formula ran on a negative time, so a month after maturity priced at 1,055.63 per
    /// 1,000: the face compounded forward.
    public func price(yield: T, asOf: Date = Date()) -> T {
        guard isCalendarFaithful(asOf) else { return T.nan }
        guard maturityDate > asOf else { return T.zero }
        let years: T = dayCount.yearFraction(from: asOf, to: maturityDate)

        let discountFactor = T.pow(T(1) + yield, years)
        return faceValue / discountFactor
    }

    /// Calculate yield to maturity given a price
    ///
    /// For zero coupon bonds, YTM can be calculated directly:
    /// YTM = (Face Value / Price)^(1/years) - 1
    ///
    /// - Parameters:
    ///   - price: Market price of the bond
    ///   - asOf: Valuation date
    /// - Returns: Yield to maturity (annualized)
    /// - Throws: `BusinessMathError.invalidInput` for a valuation date the Gregorian calendar cannot
    ///   answer for (until 2026-12-24 it returned NaN for one), and on or after maturity ("No cash
    ///   flows remain after the valuation date"; it returned `inf` at maturity and -0.369 a month after).
    public func yieldToMaturity(price: T, asOf: Date = Date()) throws -> T {
        guard isCalendarFaithful(asOf) else { throw calendarDomainError("valuation date", asOf) }
        guard maturityDate > asOf else { throw noCashFlowsRemainError(asOf) }
        let years: T = dayCount.yearFraction(from: asOf, to: maturityDate)

        // YTM = (Face / Price)^(1/years) - 1, as expm1(log(ratio)/years) when the yield is small
        // (`rootMinusOne`), so it keeps its digits instead of only those of the root that differ from one.
        let ratio = faceValue / price
        return rootMinusOne(ratio, periods: years)
    }

    /// Calculate Macaulay duration (equals time to maturity for zero coupon bonds)
    ///
    /// - Parameters:
    ///   - yield: Yield to maturity
    ///   - asOf: Valuation date
    /// - Returns: Duration in years (equals years to maturity)
    public func macaulayDuration(yield: T, asOf: Date = Date()) -> T {
        // Nothing left to pay on or after maturity: undefined, not a negative time (see ``BondLike``).
        guard isCalendarFaithful(asOf), maturityDate > asOf else { return T.nan }
        // For zero coupon bonds, duration = time to maturity
        let years: T = dayCount.yearFraction(from: asOf, to: maturityDate)

        return years
    }

    /// Calculate modified duration
    ///
    /// - Parameters:
    ///   - yield: Yield to maturity
    ///   - asOf: Valuation date
    /// - Returns: Modified duration
    public func modifiedDuration(yield: T, asOf: Date = Date()) -> T {
        let macDuration = macaulayDuration(yield: yield, asOf: asOf)
        return macDuration / (T(1) + yield)
    }

    /// Calculate convexity
    ///
    /// - Parameters:
    ///   - yield: Yield to maturity
    ///   - asOf: Valuation date
    /// - Returns: Convexity
    public func convexity(yield: T, asOf: Date = Date()) -> T {
        guard isCalendarFaithful(asOf), maturityDate > asOf else { return T.nan }
        let years: T = dayCount.yearFraction(from: asOf, to: maturityDate)

        // For zero coupon: Convexity = t(t+1) / (1+y)^2
        let numerator = years * (years + T(1))
        let denominator = T.pow(T(1) + yield, T(2))
        return numerator / denominator
    }
}

// MARK: - Amortization Payment

/// Represents a scheduled principal repayment on an amortizing bond
public struct AmortizationPayment<T: Real>: Sendable where T: Sendable {
    /// Date of the principal payment
    public let date: Date

    /// Amount of principal to be repaid
    public let principalAmount: T

    /// Creates an amortization payment with specified date and amount.
    ///
    /// - Parameters:
    ///   - date: Date of the principal payment
    ///   - principalAmount: Amount of principal to be repaid
    public init(date: Date, principalAmount: T) {
        self.date = date
        self.principalAmount = principalAmount
    }
}

// MARK: - Amortizing Bond

/// Amortizing bond with periodic principal repayments
///
/// An amortizing bond (also called a sinking fund bond or principal amortization bond)
/// repays principal gradually over the life of the bond rather than all at maturity.
/// This reduces credit risk and typically results in lower duration than bullet bonds.
///
/// ## Overview
///
/// Amortizing bonds combine features of bonds and loans:
/// - **Periodic coupons**: Interest payments on remaining principal balance
/// - **Principal amortization**: Gradual repayment of face value
/// - **Reduced duration**: Lower than comparable bullet bonds
/// - **Lower credit risk**: Outstanding principal declines over time
///
/// ## Cash Flows
///
/// Each payment date typically includes:
/// 1. **Coupon payment**: Interest on current outstanding principal
/// 2. **Principal payment**: Scheduled amortization amount
///
/// The coupon amount decreases over time as principal is repaid.
///
/// ## Common Amortization Patterns
///
/// - **Level payments**: Equal total payments (like a mortgage)
/// - **Equal principal**: Same principal amount each period
/// - **Bullet with amortization**: Partial amortization with balloon payment
/// - **Custom schedule**: Any specified amortization pattern
///
/// ## Usage Example
///
/// ```swift
/// // 5-year bond with equal annual principal payments
/// let maturity = Date().addingTimeInterval(5 * 365 * 24 * 3600)
///
/// var schedule: [AmortizationPayment<Double>] = []
/// for year in 1...5 {
///     let date = Date().addingTimeInterval(Double(year) * 365 * 24 * 3600)
///     schedule.append(AmortizationPayment(date: date, principalAmount: 200.0))
/// }
///
/// let bond = try AmortizingBond(
///     faceValue: 1000.0,
///     couponRate: 0.06,
///     maturityDate: maturity,
///     paymentFrequency: .annual,
///     issueDate: Date(),
///     amortizationSchedule: schedule
/// )
///
/// // Calculate price and duration
/// let price = bond.price(yield: 0.06)
/// let duration = bond.macaulayDuration(yield: 0.06)
/// ```
///
/// ## Important Notes
///
/// - Coupon payments are calculated on the **remaining principal balance**
/// - Duration is typically lower than equivalent bullet bond
/// - Total principal payments should sum to face value
/// - Amortization schedule must be in chronological order
///
/// - SeeAlso:
///   - ``Bond`` for traditional bullet bonds
///   - ``ZeroCouponBond`` for bonds without coupons
public struct AmortizingBond<T: Real>: BondLike where T: Sendable {

    /// Face value (par value) of the bond
    public let faceValue: T

    /// Annual coupon rate (as decimal, e.g., 0.05 for 5%)
    public let couponRate: T

    /// Date when the bond matures and final payment is made
    public let maturityDate: Date

    /// Frequency of coupon payments
    public let paymentFrequency: PaymentFrequency

    /// Date when the bond was issued
    public let issueDate: Date

    /// Schedule of principal amortization payments
    public let amortizationSchedule: [AmortizationPayment<T>]

    /// The day-count convention governing this bond's year fractions.
    public let dayCount: DayCountConvention

    /// Which day of the month the coupons fall on. See ``CouponRollRule``.
    public let rollRule: CouponRollRule

    /// Initialize an amortizing bond
    ///
    /// Coupon dates are those of a ``Bond`` with the same dates, frequency and rule: backward
    /// from maturity, with any short period first.
    ///
    /// - Parameters:
    ///   - faceValue: Par value of the bond
    ///   - couponRate: Annual coupon rate (e.g., 0.05 for 5%)
    ///   - maturityDate: Date when bond matures
    ///   - paymentFrequency: How often coupons are paid
    ///   - issueDate: Date when bond was issued
    ///   - amortizationSchedule: Schedule of principal repayments
    ///   - dayCount: The convention used to turn two dates into a year fraction.
    ///     Defaults to ACT/365; pass 30/360 or ACT/ACT to match a quoted basis.
    ///   - rollRule: Which day of the month the coupons fall on. Defaults to
    ///     ``CouponRollRule/standard`` (``CouponRollRule/endOfMonth``).
    ///
    /// - Throws: `BusinessMathError.invalidInput` ("A date the Gregorian calendar cannot answer
    ///   for was supplied as the issue date", "... maturity date" or "... amortization payment
    ///   date") when one of those dates is NaN, infinite, or outside noon, 1 January 4713 BCE to
    ///   7 February 506713. The coupon walk steps from issue to maturity with the calendar, which
    ///   traps on a NaN date on Linux and clamps an out-of-span one (`cashFlowSchedule` with a
    ///   maturity of `+.infinity` did not finish in 30 seconds), and a NaN amortization date fails
    ///   every comparison in the walk, so its principal was silently left out of the schedule.
    ///
    /// This initialiser trapped by precondition on an issue or maturity date until 2026-12-24;
    /// it now throws, which is source-breaking (callers add `try`).
    public init(
        faceValue: T,
        couponRate: T,
        maturityDate: Date,
        paymentFrequency: PaymentFrequency,
        issueDate: Date,
        amortizationSchedule: [AmortizationPayment<T>],
        dayCount: DayCountConvention = .actual365,
        rollRule: CouponRollRule = .standard
    ) throws {
        guard isCalendarFaithful(issueDate) else { throw calendarDomainError("issue date", issueDate) }
        guard isCalendarFaithful(maturityDate) else { throw calendarDomainError("maturity date", maturityDate) }
        for payment in amortizationSchedule where !isCalendarFaithful(payment.date) {
            throw calendarDomainError("amortization payment date", payment.date)
        }
        self.faceValue = faceValue
        self.couponRate = couponRate
        self.maturityDate = maturityDate
        self.paymentFrequency = paymentFrequency
        self.issueDate = issueDate
        self.amortizationSchedule = amortizationSchedule
        self.dayCount = dayCount
        self.rollRule = rollRule
    }

    /// Generate cash flow schedule with coupons and principal payments
    ///
    /// Creates both coupon payments (on declining balance) and principal payments.
    ///
    /// - Parameter asOf: Valuation date
    /// - Returns: The flows strictly after `asOf`, sorted by date; empty only when `asOf` is on
    ///   or after the last flow. For a valuation date the calendar cannot answer for, every flow
    ///   of the bond with a NaN amount (see ``BondLike/cashFlowSchedule(asOf:)``).
    public func cashFlowSchedule(asOf: Date = Date()) -> [BondCashFlow<T>] {
        guard isCalendarFaithful(asOf) else { return unanswerableSchedule(flows(after: Date(timeIntervalSinceReferenceDate: -.infinity))) }
        return flows(after: asOf)
    }

    /// The flows strictly after `asOf`, which the caller has screened.
    private func flows(after asOf: Date) -> [BondCashFlow<T>] {
        var cashFlows: [BondCashFlow<T>] = []

        let periodsPerYear = paymentFrequency.periodsPerYear
        let m = T(periodsPerYear)

        // Track remaining principal for coupon calculations
        var remainingPrincipal = faceValue

        // The same dates as `Bond`: backward from maturity, each moved from it in one step.
        let couponDates = couponDatesBackward(to: maturityDate, after: issueDate,
                                              stepMonths: 12 / periodsPerYear, rule: rollRule)
        for currentDate in couponDates {
            if currentDate > asOf {
                // Calculate coupon on current remaining principal
                let couponPayment = remainingPrincipal * couponRate / m
                cashFlows.append(BondCashFlow(
                    date: currentDate,
                    amount: couponPayment,
                    type: .coupon
                ))
            }

            // Check if any principal payments occur before next coupon date
            for amortPayment in amortizationSchedule {
                if amortPayment.date <= currentDate && amortPayment.date > asOf {
                    // Add principal payment
                    if !cashFlows.contains(where: { $0.date == amortPayment.date && $0.type == .principal }) {
                        cashFlows.append(BondCashFlow(
                            date: amortPayment.date,
                            amount: amortPayment.principalAmount,
                            type: .principal
                        ))
                        remainingPrincipal -= amortPayment.principalAmount
                    }
                }
            }
        }

        // Add any remaining principal payments
        for amortPayment in amortizationSchedule {
            if amortPayment.date > asOf {
                if !cashFlows.contains(where: { $0.date == amortPayment.date && $0.type == .principal }) {
                    cashFlows.append(BondCashFlow(
                        date: amortPayment.date,
                        amount: amortPayment.principalAmount,
                        type: .principal
                    ))
                }
            }
        }

        return cashFlows.sorted { $0.date < $1.date }
    }

    /// Calculate bond price given a yield
    ///
    /// Discounts all future cash flows (coupons and principal payments) at the given yield.
    ///
    /// - Parameters:
    ///   - yield: Yield to maturity (as decimal)
    ///   - asOf: Valuation date
    /// - Returns: Present value of the bond; NaN for a valuation date the calendar cannot answer
    ///   for (0.0 for NaN and `+.infinity` until 2026-12-24).
    public func price(yield: T, asOf: Date = Date()) -> T {
        guard isCalendarFaithful(asOf) else { return T.nan }
        let cashFlows = cashFlowSchedule(asOf: asOf)

        var presentValue: T = 0

        for cashFlow in cashFlows {
            let years: T = dayCount.yearFraction(from: asOf, to: cashFlow.date)

            let discountFactor = T.pow(T(1) + yield, years)
            presentValue += cashFlow.amount / discountFactor
        }

        return presentValue
    }

    /// Calculate yield to maturity given a price
    ///
    /// Uses Newton-Raphson method to find the yield that matches the given price, stopping on the
    /// size of the yield correction relative to the yield, as ``Bond/yieldToMaturity(price:asOf:)``
    /// does.
    ///
    /// A negative yield is returned as one (a price above the sum of the undiscounted cash flows has no other).
    ///
    /// - Parameters:
    ///   - price: Market price of the bond
    ///   - asOf: Valuation date
    /// - Returns: Yield to maturity (annualized)
    /// - Throws: `BusinessMathError.invalidInput` for a valuation date the Gregorian calendar
    ///   cannot answer for; `OptimizationError` if convergence fails
    public func yieldToMaturity(price: T, asOf: Date = Date()) throws -> T {
        guard isCalendarFaithful(asOf) else { throw calendarDomainError("valuation date", asOf) }
        guard !flows(after: asOf).isEmpty else { throw noCashFlowsRemainError(asOf) }
        return try solveYieldToMaturity(
            initialGuess: couponRate,
            targetPrice: price,
            lowerBound: -T(1),
            price: { self.price(yield: $0, asOf: asOf) },
            modifiedDuration: { self.modifiedDuration(yield: $0, asOf: asOf) }
        )
    }

    /// Calculate Macaulay duration
    ///
    /// - Parameters:
    ///   - yield: Yield to maturity
    ///   - asOf: Valuation date
    /// - Returns: Macaulay duration in years
    public func macaulayDuration(yield: T, asOf: Date = Date()) -> T {
        guard isCalendarFaithful(asOf) else { return T.nan }
        let cashFlows = cashFlowSchedule(asOf: asOf)
        guard !cashFlows.isEmpty else { return T.nan }
        let bondPrice = price(yield: yield, asOf: asOf)

        var weightedTime: T = 0

        for cashFlow in cashFlows {
            let years: T = dayCount.yearFraction(from: asOf, to: cashFlow.date)

            let discountFactor = T.pow(T(1) + yield, years)
            let pv = cashFlow.amount / discountFactor

            weightedTime += years * pv
        }

        return weightedTime / bondPrice
    }

    /// Calculate modified duration
    ///
    /// - Parameters:
    ///   - yield: Yield to maturity
    ///   - asOf: Valuation date
    /// - Returns: Modified duration
    public func modifiedDuration(yield: T, asOf: Date = Date()) -> T {
        let macDuration = macaulayDuration(yield: yield, asOf: asOf)
        return macDuration / (T(1) + yield)
    }

    /// Calculate convexity
    ///
    /// - Parameters:
    ///   - yield: Yield to maturity
    ///   - asOf: Valuation date
    /// - Returns: Convexity
    public func convexity(yield: T, asOf: Date = Date()) -> T {
        guard isCalendarFaithful(asOf) else { return T.nan }
        let cashFlows = cashFlowSchedule(asOf: asOf)
        guard !cashFlows.isEmpty else { return T.nan }
        let bondPrice = price(yield: yield, asOf: asOf)

        var convexitySum: T = 0

        for cashFlow in cashFlows {
            let years: T = dayCount.yearFraction(from: asOf, to: cashFlow.date)

            let discountFactor = T.pow(T(1) + yield, years)
            let pv = cashFlow.amount / discountFactor

            let timeFactor = years * (years + T(1))
            convexitySum += timeFactor * pv
        }

        let denominator = bondPrice * T.pow(T(1) + yield, T(2))
        return convexitySum / denominator
    }
}

// MARK: - Nothing left to pay

/// The refusal a yield (or an OAS) gives for a valuation date on or after the last flow.
func noCashFlowsRemainError(_ asOf: Date) -> BusinessMathError {
    BusinessMathError.invalidInput(
        message: "No cash flows remain after the valuation date",
        value: "\(asOf.timeIntervalSinceReferenceDate) seconds from the reference date",
        expectedRange: "a valuation date before the last cash flow")
}

// MARK: - Unanswerable valuation date

/// The schedule a bond answers for a valuation date the calendar cannot answer for: every flow,
/// each with a NaN amount.
///
/// ``BondLike/cashFlowSchedule(asOf:)`` cannot throw. The two other answers it could give are
/// both real-looking: an empty schedule (what NaN and `+.infinity` produced before 2026-12-24,
/// whose sum is the 0.0 of a matured bond) or the whole schedule with its amounts (what
/// `-.infinity` produced, 1,475 per 1,000 of face for a ten-year 5% bond). A NaN amount keeps the
/// dates and types a caller may inspect and makes any sum, discount or weighted average over the
/// schedule NaN.
func unanswerableSchedule<T: Real & Sendable>(_ flows: [BondCashFlow<T>]) -> [BondCashFlow<T>] {
    flows.map { BondCashFlow(date: $0.date, amount: T.nan, type: $0.type) }
}

// MARK: - Optimization Error

/// Errors that can occur during optimization (e.g., YTM calculation)
public enum OptimizationError: Error {
    case failedToConverge(message: String)
    case invalidInput(message: String)
    /// Two dimensions that disagree — a right-hand side of the wrong length, a ragged matrix, a
    /// point whose arity does not match the search space.
    ///
    /// Distinct from ``invalidInput(message:)``, which covers a dimension that is absent or
    /// nonsensical rather than *inconsistent*. The distinction is actionable: a mismatch is a bug
    /// at the call site, and naming both counts tells the caller which argument to correct.
    case dimensionMismatch(message: String)
    case nonFiniteValue(message: String)
    /// A computation whose values are still finite but can no longer be trusted — typically a
    /// pivot small enough that elimination amplifies rounding error past the point of meaning.
    ///
    /// Distinct from ``singularMatrix(message:)``, which is exact singularity, and from
    /// ``nonFiniteValue(message:)``, where a value has already gone non-finite. A nearly singular
    /// matrix is invertible in exact arithmetic; it is the floating-point solve that fails. So
    /// rescaling or reformulating may succeed where retrying unchanged will not — which is why
    /// this is worth distinguishing rather than folding into either neighbour.
    case numericalInstability(message: String)
    case singularMatrix(message: String)
    case maxIterationsReached // LIVE: used by iterative solvers
    case unsupportedConstraints(String)
    case nonlinearModel(message: String)  // NEW: For MILP solvers requiring linear models
}


// MARK: - Yield solver

/// Newton's method for the yield at which a bond's price equals a target, shared by the coupon
/// and amortizing bonds.
///
/// The derivative is `-price × modifiedDuration`, which is exact for the compounding each bond
/// prices with. **The stopping rule is on the yield, and is scale-invariant.** The correction
/// `(price(y) - target) / derivative` has the price's units in both numerator and denominator,
/// so it does not depend on the currency units of the face value; it is compared with
/// `√T.ulpOfOne × max(|y|, √T.ulpOfOne)`. Newton's method roughly squares its error, so a
/// correction below the square root of the precision leaves the *corrected* yield accurate to the
/// precision itself (the argument `irr` makes, for the same reason). The earlier rule, a price
/// error under 1/10,000, was an absolute residual in currency units for a function that returns a
/// rate: 7 digits at best, and a face value of 1e12 could not meet it at all.
///
/// **A yield may be negative.** The price is defined for every yield above `lowerBound`, minus the
/// number of compounding periods a year for `Bond` and minus one for `AmortizingBond` (where
/// `1 + y/m` reaches zero), and is a decreasing convex function of the yield there, so the root is
/// unique and Newton's method approaches it monotonically from the side where the price is too high.
/// A step that would leave that domain is replaced by half the distance to the bound, and no
/// convergence is declared on a step that was moved. The previous code moved a step below zero to a
/// yield of 0.001, so a bond that prices at a negative yield (government bonds in the euro area and in
/// Japan have) could not be found: the iteration threw `failedToConverge` (measured: 251 of 300 bonds priced
/// at a negative yield).
///
/// - Parameters:
///   - initialGuess: The starting yield.
///   - targetPrice: The price to match.
///   - lowerBound: The yield the price is not defined at or below.
///   - price: The bond's price at a yield.
///   - modifiedDuration: The bond's modified duration at a yield.
/// - Returns: The yield.
/// - Throws: `OptimizationError.failedToConverge` if 100 iterations do not converge, or a
///   correction is not finite (a NaN or infinite price, or a zero derivative).
func solveYieldToMaturity<T: Real>(
    initialGuess: T,
    targetPrice: T,
    lowerBound: T,
    price: (T) -> T,
    modifiedDuration: (T) -> T
) throws -> T {
    let maxIterations = 100
    let root: T = T.sqrt(T.ulpOfOne)
    var rate: T = initialGuess

    for _ in 0..<maxIterations {
        let currentPrice: T = price(rate)
        let error: T = currentPrice - targetPrice

        // An exact root: no step, no rounding.
        if error.isZero { return rate }

        let duration: T = modifiedDuration(rate)
        let derivative: T = -currentPrice * duration
        var correction: T = derivative.isZero ? T.nan : error / derivative
        // Far from the root (a price more than twice or less than half the target) the price is
        // exponential in the yield, and Newton's method on it crawls from the left of the root (a step of
        // about the reciprocal of the duration in the *logarithm* of the price): measured, 100 steps were not
        // enough for a quarterly bond at a yield of -0.2 from a start at the coupon. The logarithm of a sum
        // of exponentials is convex and decreasing too, so Newton's method on `ln price - ln target` has the
        // same monotone convergence and covers that distance in a few steps; near the root the ordinary
        // step (and every result there) is unchanged.
        if targetPrice > T.zero, currentPrice > T.zero, duration > T.zero {
            let ratio: T = currentPrice / targetPrice
            let farAbove: Bool = ratio > T(2)
            let farBelow: Bool = ratio < T(1) / T(2)
            if farAbove || farBelow {
                let logRatio: T = T.log(ratio)
                correction = -logRatio / duration
            }
        }
        guard correction.isFinite else {
            throw OptimizationError.failedToConverge(
                message: "YTM calculation failed: the Newton correction at yield \(rate) is not a finite number"
            )
        }

        var next: T = rate - correction
        var moved = false
        if next <= lowerBound {
            // Outside the domain of the price: halve the distance to the bound instead.
            let room: T = rate - lowerBound
            let half: T = room / T(2)
            next = rate - half
            moved = true
        }
        rate = next

        // Convergence, measured on the yield and tested after the step, so the corrected value
        // is the one returned.
        let reference: T = Swift.max(abs(rate), root)
        let threshold: T = root * reference
        if !moved, abs(correction) <= threshold { return rate }
    }

    throw OptimizationError.failedToConverge(
        message: "YTM calculation did not converge after \(maxIterations) iterations"
    )
}
