//
//  FutureValue.swift
//  BusinessMath
//
//  Created by Justin Purnell on 10/15/25.
//

import Foundation
import Numerics

// MARK: - Future Value Functions

/// Calculates the future value of a present sum.
///
/// Future Value (FV) is the value of a current amount after earning interest over time.
/// The formula is:
///
/// FV = PV × (1 + r)^n
///
/// Where:
/// - PV = Present Value
/// - r = Interest rate per period
/// - n = Number of periods
///
/// - Parameters:
///   - presentValue: The current value to grow.
///   - rate: The interest rate per period (e.g., 0.10 for 10%).
///   - periods: The number of periods.
/// - Returns: The future value.
///
/// ## Example
/// ```swift
/// let periods = Period.documentationQuarters
/// // What will $1000 grow to in 5 years at 10% interest?
/// let fv = futureValue(presentValue: 1000.0, rate: 0.10, periods: 5)
/// // Result: $1,610.51
/// ```
///
/// ## Edge Cases
/// - If `rate` is 0, returns the present value unchanged.
/// - If `periods` is 0, returns the present value unchanged.
/// - If `periods` is negative, returns the value `|periods|` periods *earlier*, `PV·(1 + r)^n`: the formula holds for
///   every whole `n` (until 2026-12-31 this returned the present value unchanged).
/// - If `presentValue` is 0, returns 0.
/// - Negative rates are allowed (representing deflation or negative interest); at or below −100% the power is the
///   whole-number one, so the textbook value is returned in every type.
public func futureValue<T: Real>(presentValue: T, rate: T, periods: Int) -> T {
	guard presentValue != T.zero else { return T.zero }
	guard periods != 0 else { return presentValue }

	// FV = PV * (1 + r)^n
	let growthFactor = textbookGrowth(T(1) + rate, periods)
	return presentValue * growthFactor
}

/// Calculates the future value of an annuity (stream of equal payments).
///
/// An annuity is a series of equal payments made at regular intervals.
/// The future value is the sum of all payments plus their accumulated interest.
///
/// **Ordinary Annuity** (payments at end of period):
/// ```
/// FV = PMT × [((1 + r)^n - 1) / r]
/// ```
///
/// **Annuity Due** (payments at beginning of period):
/// ```
/// FV = FV_ordinary × (1 + r)
/// ```
///
/// Where:
/// - PMT = Payment per period
/// - r = Interest rate per period
/// - n = Number of periods
///
/// - Parameters:
///   - payment: The payment amount per period.
///   - rate: The interest rate per period (e.g., 0.10 for 10%).
///   - periods: The number of payment periods.
///   - type: The timing of payments (`.ordinary` or `.due`).
/// - Returns: The future value of the annuity.
///
/// ## Examples
/// ```swift
/// let periods = Period.documentationQuarters
/// // Ordinary annuity: $100/year for 5 years at 10%
/// let fvOrdinary = futureValueAnnuity(
///     payment: 100.0,
///     rate: 0.10,
///     periods: 5,
///     type: .ordinary
/// )
/// // Result: $610.51
///
/// // Annuity due: Same payments at beginning of period
/// let fvDue = futureValueAnnuity(
///     payment: 100.0,
///     rate: 0.10,
///     periods: 5,
///     type: .due
/// )
/// // Result: $671.56 (higher because payments grow longer)
/// ```
///
/// ## Real-World Applications
///
/// **Retirement Savings:**
/// ```swift
/// // 401k: $500/month for 30 years at 7% annual return
/// let monthlyRate = 0.07 / 12.0
/// let periods = 30 * 12
/// let retirementFV = futureValueAnnuity(
///     payment: 500.0,
///     rate: monthlyRate,
///     periods: periods,
///     type: .ordinary
/// )
/// // Result: ~$607,438
/// ```
///
/// **College Savings:**
/// ```swift
/// // Monthly contributions for 18 years at 6% annual return
/// let monthlyRate = 0.06 / 12.0
/// let periods = 18 * 12
/// let collegeFV = futureValueAnnuity(
///     payment: 300.0,
///     rate: monthlyRate,
///     periods: periods,
///     type: .ordinary
/// )
/// // Result: ~$131,067
/// ```
///
/// **Savings Account:**
/// ```swift
/// let periods = Period.documentationQuarters
/// // $200/month deposits at 0.5%/month interest
/// let savingsFV = futureValueAnnuity(
///     payment: 200.0,
///     rate: 0.005,
///     periods: 60,
///     type: .ordinary
/// )
/// // Result: ~$13,954
/// ```
///
/// ## Relationship with Present Value
///
/// Future Value and Present Value are reciprocal:
/// ```swift
/// let pv = 1_000.0
/// let rate = 0.05
/// let periods = 4
///
/// let fv = futureValue(presentValue: pv, rate: rate, periods: periods)
/// let backToPV = presentValue(futureValue: fv, rate: rate, periods: periods)
/// // backToPV ≈ pv
/// ```
///
/// ## Edge Cases
/// - If `rate` is 0, FV = payment × periods for both ordinary and due.
/// - If `periods` is 0, returns 0: an annuity of no payments. If `periods` is negative, or `payment` is NaN,
///   returns NaN (0 until 2026-12-31).
/// - If `payment` is 0, returns 0.
/// - For a single period:
///   - Ordinary annuity: FV = payment (no growth)
///   - Due annuity: FV = payment × (1 + rate) (grows for one period)
///
/// ## Numerical accuracy
///
/// `(1+r)^n − 1` is formed as `expMinusOne(n·log(onePlus: r))` while `(1+r)^n` is below 2, and as the
/// power minus one from 2 up, where the subtraction loses at most one bit; the power is corrected for
/// the rounding of `1 + r`. The result is within `11u` (`Double`) or `27u` (`RealDecimal128`) relative,
/// `u` the unit roundoff, plus `2u` for an annuity due. Until 2026-12-31 `(1+r)^n − 1` lost
/// `log10(1/(r·n))` digits when `r·n` was small.
public func futureValueAnnuity<T: Real>(
	payment: T,
	rate: T,
	periods: Int,
	type: AnnuityType = .ordinary
) -> T {
	// A NaN payment or a negative term has no value (both returned 0 until 2026-12-31: a NaN payment at a zero
	// term, and any payment at a negative one). An annuity of no payments is worth exactly 0.
	guard !payment.isNaN, periods >= 0 else { return T.nan }
	guard payment != T.zero else { return T.zero }
	guard periods > 0 else { return T.zero }

	// Special case: zero interest rate
	// FV = payment * periods (no growth)
	if rate == T.zero {
		return payment * T(periods)
	}

	// Rates at or below −100% or not finite keep the textbook evaluation.
	guard rate.isFinite, rate > T(-1) else {
		let onePlusRate = T(1) + rate
		let growthFactor = textbookGrowth(onePlusRate, periods)
		let numerator = growthFactor - T(1)
		let fvOrdinary = payment * (numerator / rate)
		return type == .due ? fvOrdinary * onePlusRate : fvOrdinary
	}

	// FV = PMT * [((1 + r)^n - 1) / r], with (1 + r)^n − 1 formed without subtracting one from a
	// number close to one (see `CompoundingRate.powerMinusOne`).
	let compounding: CompoundingRate<T> = CompoundingRate(rate: rate)
	let onePlusRate: T = compounding.base
	let numerator: T = compounding.powerMinusOne(T(periods))
	let fvOrdinary = payment * (numerator / rate)

	// For annuity due, multiply by (1 + rate)
	// This accounts for payments occurring at the start of each period
	switch type {
	case .ordinary:
		return fvOrdinary
	case .due:
		return fvOrdinary * onePlusRate
	}
}
