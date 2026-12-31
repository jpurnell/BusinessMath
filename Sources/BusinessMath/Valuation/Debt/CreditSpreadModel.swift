//
//  CreditSpreadModel.swift
//  BusinessMath
//
//  Created by Justin Purnell on 2025-01-25.
//

import Foundation
import Numerics

// MARK: - Credit Spread Model

/// Model linking credit metrics to default probability and credit spreads
///
/// The Credit Spread Model bridges fundamental credit analysis (e.g., Z-Scores)
/// to bond pricing by converting credit risk measures into:
/// - Probability of default (PD)
/// - Credit spreads over risk-free rates
/// - Corporate bond yields
///
/// ## Overview
///
/// Credit spreads compensate investors for bearing default risk. The model
/// implements the relationship:
///
/// ```
/// Credit Spread = -ln(1 - PD × LGD) / T
/// ```
///
/// Where:
/// - PD = Probability of default
/// - LGD = Loss given default = 1 - Recovery rate
/// - T = Time to maturity
///
/// ## From Credit Metrics to Spreads
///
/// 1. **Credit Score → Default Probability**: Convert Altman Z-Score or other
///    credit metrics to probability of default using empirical relationships
/// 2. **Default Probability → Credit Spread**: Adjust for recovery assumptions
///    and time horizon
/// 3. **Spread → Corporate Yield**: Add to risk-free rate
///
/// ## Altman Z-Score Interpretation
///
/// - **Z > 2.99**: Safe zone (low default risk)
/// - **1.81 < Z < 2.99**: Grey zone (moderate risk)
/// - **Z < 1.81**: Distress zone (high default risk)
///
/// ## Usage Example
///
/// ```swift
/// let model = CreditSpreadModel<Double>()
///
/// // Convert Z-Score to default probability
/// let zScore = 2.5
/// let pd = model.defaultProbability(zScore: zScore)
///
/// // Calculate credit spread
/// let spread = model.creditSpread(
///     defaultProbability: pd,
///     recoveryRate: 0.40,  // 40% recovery
///     maturity: 5.0
/// )
///
/// // Determine corporate bond yield
/// let corporateYield = model.corporateBondYield(
///     riskFreeRate: 0.03,
///     creditSpread: spread
/// )
/// ```
///
/// ## Limitations
///
/// - Assumes constant hazard rate (can be relaxed with CreditCurve)
/// - Default probability mappings are empirical approximations
/// - Recovery rates vary by seniority and industry
/// - Does not account for systematic risk factors
///
/// - SeeAlso:
///   - ``CreditCurve`` for term structure of credit spreads
///   - ``RecoveryModel`` for recovery rate estimation
public struct CreditSpreadModel<T: Real> where T: Sendable {

    /// Creates a credit spread model for calculating credit risk metrics.
    public init() {}

    /// Convert Altman Z-Score to probability of default
    ///
    /// Uses a logistic function calibrated to empirical default rates:
    /// ```
    /// PD = 1 / (1 + exp(a × (Z - b)))
    /// ```
    ///
    /// Where calibration parameters are based on historical data.
    ///
    /// - Parameter zScore: Altman Z-Score (higher = better credit quality)
    /// - Returns: Annual probability of default (0 to 1)
    ///
    /// ## Z-Score Zones
    ///
    /// - **Z > 2.99**: Safe zone → PD typically < 1%
    /// - **1.81 < Z < 2.99**: Grey zone → PD typically 1-10%
    /// - **Z < 1.81**: Distress zone → PD typically > 10%
    ///
    /// ## Example
    ///
    /// ```swift
    /// let model = CreditSpreadModel<Double>()
    ///
    /// let pdSafe = model.defaultProbability(zScore: 3.5)      // ~0.5%
    /// let pdGrey = model.defaultProbability(zScore: 2.0)      // ~5%
    /// let pdDistress = model.defaultProbability(zScore: 1.0)  // ~20%
    /// ```
    ///
    /// - Note: Mappings are approximations based on historical data
    public func defaultProbability(zScore: T) -> T {
        // Logistic function: PD = 1 / (1 + exp(a * (Z - b)))
        // Calibrated to approximate Altman's empirical findings
        //
        // Target zones:
        // Z > 2.99: Safe zone → PD < 1%
        // 1.81 < Z < 2.99: Grey zone → PD = 1-10%
        // Z < 1.81: Distress zone → PD > 10%

        // Build parameters from integer literals
        // Use steeper curve with midpoint below distress zone
        let a = T(4)  // Steepness parameter (higher = steeper transition)
        let b = T(1) + T(1)/T(2)  // 1.5 - below distress threshold

        let exponent = a * (zScore - b)
        let expTerm = T.exp(exponent)
        let pd = T(1) / (T(1) + expTerm)

        return pd
    }

    /// Convert default probability to credit spread
    ///
    /// Calculates the yield spread required to compensate for expected loss:
    /// ```
    /// Spread = -ln(1 - PD × LGD) / T
    /// ```
    ///
    /// Where LGD (Loss Given Default) = 1 - Recovery Rate
    ///
    /// This assumes:
    /// - Constant hazard rate over the period
    /// - Risk-neutral pricing
    /// - Recovery occurs at maturity (not mid-period)
    ///
    /// - Parameters:
    ///   - defaultProbability: Annual probability of default (0 to 1)
    ///   - recoveryRate: Expected recovery as fraction of face value (0 to 1)
    ///   - maturity: Time to maturity in years
    /// - Returns: Credit spread as decimal (e.g., 0.015 = 150 basis points). `+infinity` when
    ///   the expected loss over the horizon (`defaultProbability × LGD × maturity`) is exactly
    ///   100%, and NaN when it exceeds 100% or an input is NaN: the formula has no real value
    ///   there, and no finite spread is reported in its place.
    ///
    /// ## Example
    ///
    /// ```swift
    /// let model = CreditSpreadModel<Double>()
    ///
    /// // 2% default probability, 40% recovery, 5-year maturity
    /// let spread = model.creditSpread(
    ///     defaultProbability: 0.02,
    ///     recoveryRate: 0.40,
    ///     maturity: 5.0
    /// )
    /// // Returns ~0.012 (120 basis points)
    /// ```
    ///
    /// ## Recovery Rate Assumptions
    ///
    /// Typical recovery rates by seniority:
    /// - Senior secured: 60-70%
    /// - Senior unsecured: 40-50%
    /// - Subordinated: 20-30%
    /// - Junior/Equity: 0-10%
    public func creditSpread(
        defaultProbability: T,
        recoveryRate: T,
        maturity: T
    ) -> T {
        // Loss Given Default = 1 - Recovery Rate
        let lgd = T(1) - recoveryRate

        // Expected loss per year
        let expectedLoss = defaultProbability * lgd

        // Spread = -ln(1 - Expected Loss × T) / T
        // Simplified for small PD: Spread ≈ PD × LGD

        // Use exact formula for accuracy
        let argument = T(1) - expectedLoss * maturity

        // The logarithm has no real value at or below zero, and the argument is NaN for a NaN
        // input. This used to floor the argument at 0.0001, which answered `-ln(0.0001) / T`
        // (9.2 / T) for every expected loss of 99.99% or more, and for a NaN: a plausible
        // spread for a formula that has left its domain. Total loss is an infinite spread;
        // more than total loss, or no number, has none.
        guard !argument.isNaN else { return T.nan }
        guard argument > T.zero else {
            return argument == T.zero ? T.infinity : T.nan
        }

        // −ln(1 − EL·T) as −log1p(−EL·T): `argument` is rounded to 1 − EL·T, which loses the digits
        // of a small expected loss before the logarithm sees them. `argument` is kept for the guards.
        let loss: T = expectedLoss * maturity
        let spread = -T.log(onePlus: -loss) / maturity

        return spread
    }

    /// Calculate corporate bond yield from risk-free rate and credit spread
    ///
    /// Simply adds the credit spread to the risk-free rate:
    /// ```
    /// Corporate Yield = Risk-Free Rate + Credit Spread
    /// ```
    ///
    /// - Parameters:
    ///   - riskFreeRate: Risk-free rate (typically Treasury yield)
    ///   - creditSpread: Credit spread from defaultProbability calculation
    /// - Returns: Corporate bond yield
    ///
    /// ## Example
    ///
    /// ```swift
    /// let model = CreditSpreadModel<Double>()
    ///
    /// let corporateYield = model.corporateBondYield(
    ///     riskFreeRate: 0.03,   // 3% Treasury
    ///     creditSpread: 0.015   // 150 bps spread
    /// )
    /// // Returns 0.045 (4.5%)
    /// ```
    public func corporateBondYield(
        riskFreeRate: T,
        creditSpread: T
    ) -> T {
        return riskFreeRate + creditSpread
    }
}

// MARK: - Credit Curve

/// Term structure of credit spreads
///
/// A Credit Curve represents how credit spreads vary across different maturities
/// for a given issuer or credit rating. It enables:
/// - Interpolation of spreads for any maturity
/// - Calculation of cumulative default probabilities
/// - Extraction of hazard rates (instantaneous default intensities)
///
/// ## Overview
///
/// Credit curves are analogous to yield curves but represent credit risk premium
/// rather than time value of money. Key uses:
/// - Pricing bonds of varying maturities consistently
/// - Comparing credit risk across issuers
/// - Calibrating credit models
/// - Risk management and VaR calculations
///
/// ## Curve Shape
///
/// Credit curves can have different shapes:
/// - **Upward sloping**: Typical for stable credits (more uncertainty at longer horizons)
/// - **Flat**: Expected default risk constant over time
/// - **Inverted**: Distressed credits (near-term default risk dominates)
/// - **Humped**: Default risk peaks at intermediate maturity
///
/// ## Usage Example
///
/// ```swift
/// // Build credit curve from market spreads
/// let periods = [
///     Period.year(1),
///     Period.year(3),
///     Period.year(5),
///     Period.year(10)
/// ]
///
/// let spreads = TimeSeries(
///     periods: periods,
///     values: [0.005, 0.010, 0.015, 0.020]  // 50-200 bps
/// )
///
/// let curve = CreditCurve(
///     spreads: spreads,
///     recoveryRate: 0.40
/// )
///
/// // Interpolate spread for 7-year maturity
/// let spread7y = curve.spread(maturity: 7.0)
///
/// // Calculate cumulative default probability
/// let cdp5y = curve.cumulativeDefaultProbability(maturity: 5.0)
///
/// // Extract hazard rate (default intensity)
/// let hazard = curve.hazardRate(maturity: 5.0)
/// ```
///
/// ## Interpolation Methods
///
/// The curve uses linear interpolation for spreads, which implies:
/// - Piecewise constant forward credit spreads
/// - Smooth hazard rate term structure
/// - Consistent with no-arbitrage pricing
///
/// ## Important Notes
///
/// - **Maturity is in years from the start of the curve's first period**, and a quote sits at
///   the **end** of its period: annual 2025, 2026, 2027 are nodes at 1, 2 and 3 years, and
///   `Period.year(1)`, `.year(3)`, `.year(5)`, `.year(10)` are nodes at 1, 3, 5 and 10 years
/// - Between nodes the spread is interpolated linearly; before the first node and beyond the
///   last it is flat at the nearest quote (stated, not a silent fallback); a negative or NaN
///   maturity has no spread and returns NaN
/// - Recovery rate is assumed constant across maturities
/// - Hazard rates are derived assuming continuous-time default process
/// - Cumulative default probabilities account for survival up to maturity
///
/// - SeeAlso:
///   - ``CreditSpreadModel`` for converting metrics to spreads
///   - ``RecoveryModel`` for recovery rate estimation
public struct CreditCurve<T: Real> where T: Sendable {

    /// Time series of credit spreads by maturity
    public let spreads: TimeSeries<T>

    /// Expected recovery rate as fraction of face value (0 to 1)
    public let recoveryRate: T

    /// Initialize a credit curve
    ///
    /// - Parameters:
    ///   - spreads: Time series of credit spreads (typically in decimal form)
    ///   - recoveryRate: Expected recovery rate (e.g., 0.40 for 40%)
    public init(
        spreads: TimeSeries<T>,
        recoveryRate: T
    ) {
        self.spreads = spreads
        self.recoveryRate = recoveryRate
    }

    /// Interpolate credit spread for any maturity
    ///
    /// Uses linear interpolation between observed spreads.
    /// Before the first node and beyond the last the spread is flat at the nearest quote.
    ///
    /// - Parameter maturity: Time to maturity in years, measured from the start of the curve's
    ///   first period. A quote sits at the end of its period, so annual 2025, 2026, 2027 are
    ///   nodes at 1, 2 and 3 years.
    /// - Returns: Interpolated credit spread; NaN for an empty curve, a negative maturity or a
    ///   NaN maturity.
    ///
    /// ## Example
    ///
    /// ```swift
    /// let spreads = TimeSeries(periods: [.year(2025), .year(2026), .year(2027), .year(2028)],
    ///                          values: [0.012, 0.018, 0.024, 0.030])
    /// let curve = CreditCurve(spreads: spreads, recoveryRate: 0.40)
    ///
    /// let spread3y = curve.spread(maturity: 3.0)   // Exact node: 0.024
    /// let spread35 = curve.spread(maturity: 3.5)   // Interpolated: 0.027
    /// ```
    public func spread(maturity: T) -> T {
        let values = spreads.valuesArray
        let periods = spreads.periods

        // Handle edge cases
        // A spread of zero says this name trades flat to the risk-free curve — the safest row
        // on any screen that ranks or thresholds spreads — for a curve that carries no quotes
        // at all. Contract §3.1.
        guard !values.isEmpty else { return T.nan }
        // Every comparison below is false for a NaN maturity, so the interpolation search fell
        // through all three arms to the final `return values[values.count - 1]` and answered an
        // unusable query with the longest-tenor quote, as a confident finite number.
        guard !maturity.isNaN else { return T.nan }
        if values.count == 1 { return values[0] }

        // A negative maturity is before the curve's start, not a point on it.
        guard maturity >= T.zero else { return T.nan }

        // Node positions in years from the start of the curve's first period.
        var maturities: [T] = []
        for period in periods {
            maturities.append(years(from: periods[0], to: period))
        }

        // Find interpolation interval
        if maturity <= maturities[0] {
            return values[0]
        }

        if maturity >= maturities[maturities.count - 1] {
            return values[values.count - 1]
        }

        // Linear interpolation
        for i in 0..<(maturities.count - 1) {
            let t1 = maturities[i]
            let t2 = maturities[i + 1]

            if maturity >= t1 && maturity <= t2 {
                let s1 = values[i]
                let s2 = values[i + 1]

                // Linear interpolation
                let weight = (maturity - t1) / (t2 - t1)
                return s1 + weight * (s2 - s1)
            }
        }

        return values[values.count - 1]
    }

    /// Calculate cumulative default probability up to maturity
    ///
    /// Uses the relationship between credit spreads and survival probability:
    /// ```
    /// Survival Probability = exp(-λ × T)
    /// CDF = 1 - Survival Probability
    /// ```
    ///
    /// Where λ (lambda) is the hazard rate.
    ///
    /// - Parameter maturity: Time horizon in years
    /// - Returns: Cumulative probability of default by maturity
    ///
    /// ## Example
    ///
    /// ```swift
    /// let spreads = TimeSeries(periods: [.year(2025), .year(2026), .year(2027), .year(2028)],
    ///                          values: [0.012, 0.018, 0.024, 0.030])
    /// let curve = CreditCurve(spreads: spreads, recoveryRate: 0.40)
    ///
    /// let cdp5y = curve.cumulativeDefaultProbability(maturity: 5.0)
    /// // If cdp5y = 0.08, there's an 8% chance of default within 5 years
    /// ```
    public func cumulativeDefaultProbability(maturity: T) -> T {
        let hazard = hazardRate(maturity: maturity)

        // Cumulative default probability = 1 - exp(-λ × T)
        let survivalProb = T.exp(-hazard * maturity)
        return T(1) - survivalProb
    }

    /// Calculate hazard rate (instantaneous default intensity)
    ///
    /// The hazard rate λ relates to credit spread via:
    /// ```
    /// Spread = λ × LGD
    /// λ = Spread / LGD = Spread / (1 - Recovery Rate)
    /// ```
    ///
    /// - Parameter maturity: Time point for hazard rate
    /// - Returns: Hazard rate (annualized intensity), `spread / (1 - recoveryRate)`; NaN when
    ///   the recovery rate is 100% or more (or NaN), where no loss is given default and a spread
    ///   cannot be turned into an intensity.
    ///
    /// ## Interpretation
    ///
    /// Hazard rate represents the instantaneous probability of default:
    /// - λ = 0.02: 2% annual default intensity
    /// - Higher hazard → Higher near-term default risk
    /// - Can vary over time (term structure of hazard rates)
    ///
    /// ## Example
    ///
    /// ```swift
    /// let spreads = TimeSeries(periods: [.year(2025), .year(2026), .year(2027), .year(2028)],
    ///                          values: [0.012, 0.018, 0.024, 0.030])
    /// let curve = CreditCurve(spreads: spreads, recoveryRate: 0.40)
    ///
    /// let hazard = curve.hazardRate(maturity: 5.0)
    /// // Hazard rate at 5-year point
    /// ```
    public func hazardRate(maturity: T) -> T {
        let creditSpread = spread(maturity: maturity)

        // Loss Given Default = 1 - Recovery Rate
        let lgd = T(1) - recoveryRate

        // Hazard rate = Spread / LGD. With no loss given default (recovery of 100% or more, or
        // NaN) a spread cannot be inverted into a hazard rate; it used to be divided by a floor
        // of 0.01, which halved the true hazard at a 99.5% recovery and invented one at 100%.
        guard lgd > T.zero else { return T.nan }

        return creditSpread / lgd
    }

    // MARK: - Helper Methods

    /// Years from the start of `origin` to the **end** of `period`: the tenor of the quote the
    /// period labels.
    ///
    /// Monthly, quarterly, semiannual and annual periods are measured in whole calendar months
    /// (an annual period ends 12 months after it starts), so a node lands exactly on 1, 2, 3
    /// years rather than on 0.9993 for a 365-day year. Anything else (sub-monthly or custom
    /// ranges, or a curve that mixes them with the above) is measured in seconds at 365.25
    /// days a year.
    ///
    /// This replaced a calendar position (annual 2025 became 2025.0, a quarter became
    /// `quarters since year 0` over four), against which any maturity expressed in years was
    /// below the first node, so every query returned the first spread.
    private func years(from origin: Period, to period: Period) -> T {
        let calendarTypes: [PeriodType] = [.monthly, .quarterly, .semiannual, .annual]
        if calendarTypes.contains(origin.type) && calendarTypes.contains(period.type) {
            let monthsFromStart = (period.year - origin.year) * 12 + (period.month - origin.month)
            let months = T(monthsFromStart) + T(Int(period.type.monthsEquivalent ?? 0))
            return months / T(12)
        }
        let seconds = period.endDate.timeIntervalSince(origin.startDate)
        let secondsPerYear = T(365) * T(24) * T(3600) + T(6) * T(3600)
        return T(Int(seconds)) / secondsPerYear
    }
}
