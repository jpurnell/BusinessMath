//
//  Payment.swift
//  BusinessMath
//
//  Created by Justin Purnell on 10/15/25.
//

import Foundation
import Numerics

// MARK: - Payment Functions

/// Calculates the periodic payment for a loan or annuity.
///
/// This function calculates the payment amount needed to pay off a loan or reach
/// a future value target, similar to Excel's PMT function.
///
/// **Formula (Ordinary Annuity):**
/// ```
/// PMT = [PV × r(1+r)^n - FV × r] / [(1+r)^n - 1]
/// ```
///
/// **Formula (Annuity Due):**
/// ```
/// PMT = PMT_ordinary / (1 + r)
/// ```
///
/// Where:
/// - PV = Present Value (loan amount)
/// - FV = Future Value (balloon payment, default 0)
/// - r = Interest rate per period
/// - n = Number of periods
///
/// - Parameters:
///   - presentValue: The present value or loan amount.
///   - rate: The interest rate per period (e.g., 0.05/12 for 5% annual).
///   - periods: The total number of payment periods.
///   - futureValue: The future value or balloon payment (default: 0).
///   - type: The timing of payments (`.ordinary` or `.due`, default: `.ordinary`).
/// - Returns: The payment amount per period.
///
/// ## Examples
///
/// **Basic Loan:**
/// ```swift
/// let periods = Period.documentationQuarters
/// // $10,000 loan at 5% annual (0.4167%/month) for 60 months
/// let pmt = payment(presentValue: 10000.0, rate: 0.05/12, periods: 60)
/// // Result: $188.71/month
/// ```
///
/// **Mortgage:**
/// ```swift
/// // $250,000 mortgage at 4% annual for 30 years
/// let monthlyRate = 0.04 / 12.0
/// let periods = 30 * 12
/// let pmt = payment(presentValue: 250000.0, rate: monthlyRate, periods: periods)
/// // Result: $1,193.54/month
/// ```
///
/// **Loan with Balloon Payment:**
/// ```swift
/// let periods = Period.documentationQuarters
/// // $10,000 loan with $2,000 balloon at end
/// let pmt = payment(
///     presentValue: 10000.0,
///     rate: 0.05/12,
///     periods: 60,
///     futureValue: 2000.0
/// )
/// // Result: $151.04/month (lower due to balloon)
/// ```
///
/// ## Edge Cases
/// - If `rate` is 0: PMT = (PV - FV) / periods
/// - If `periods` is 0 or negative: returns NaN. There is no payment over a term that does not exist; this
///   returned 0 until 2026-12-31, an amount that looked like an answer.
/// - Annuity due payments are slightly lower (payment at period start)
///
/// ## Numerical accuracy
///
/// For a rate above −100% the payment is evaluated without subtracting one from `(1+r)^n`:
/// `r·(PV − FV·(1+r)^−n)/(1 − (1+r)^−n)` for `r > 0` and `r·(PV·(1+r)^n − FV)/((1+r)^n − 1)` for
/// `r < 0`, with the bracketed differences formed as `expMinusOne(±n·log(onePlus: r))`. The error is at
/// most `13u` (`Double`) or `29u` (`RealDecimal128`) times `r·(|PV| + |FV|·(1+r)^−n)/(1 − (1+r)^−n)`
/// (plus `2u` for an annuity due), `u` being the unit roundoff: a few units in the last place, except
/// where the payment is small because the balloon nearly repays the grown principal, where the error is
/// that of the two terms that cancel. Until 2026-12-31 the textbook form lost `log10(1/(r·n))` digits to
/// the cancellation in `(1+r)^n − 1`: two million units in the last place at `r = 1.5e-7`, `n = 12`.
/// A rate at or below −100%, or not finite, is still evaluated by the textbook formula.
public func payment<T: Real>(
	presentValue: T,
	rate: T,
	periods: Int,
	futureValue: T = T.zero,
	type: AnnuityType = .ordinary
) -> T {
	guard periods > 0 else { return T.nan }

	// Special case: zero interest rate
	if rate == T.zero {
		return (presentValue - futureValue) / T(periods)
	}

	guard let annuity = LevelAnnuity(presentValue: presentValue, rate: rate, periods: periods,
									 futureValue: futureValue) else {
		return textbookPayment(presentValue: presentValue, rate: rate, periods: periods,
							   futureValue: futureValue, type: type)
	}
	let ordinary: T = annuity.payment
	guard type == .due else { return ordinary }
	return ordinary / annuity.compounding.base
}

/// The payment by the textbook formula, `[pv·r·(1+r)^n − fv·r]/[(1+r)^n − 1]`, for the rates the stable
/// form does not cover: not finite, or at or below −100% per period. Kept exactly as it was before
/// 2026-12-31, so those inputs return what they always returned.
private func textbookPayment<T: Real>(
	presentValue: T, rate: T, periods: Int, futureValue: T, type: AnnuityType
) -> T {
	let onePlusRate = T(1) + rate
	let factor = textbookGrowth(onePlusRate, periods)
	let numerator = presentValue * rate * factor - futureValue * rate
	let denominator = factor - T(1)
	var pmt = numerator / denominator
	if type == .due {
		pmt = pmt / onePlusRate
	}
	return pmt
}

/// Calculates the principal portion of a specific payment.
///
/// This function returns how much of a payment goes toward paying down the principal,
/// similar to Excel's PPMT function.
///
/// - Parameters:
///   - rate: The interest rate per period.
///   - period: The specific period to calculate (1-indexed).
///   - totalPeriods: The total number of payment periods.
///   - presentValue: The present value or loan amount.
///   - futureValue: The future value or balloon payment (default: 0).
///   - type: The timing of payments (default: `.ordinary`).
/// - Returns: The principal portion of the payment.
///
/// ## Example
/// ```swift
/// // Principal in first payment of $10,000 loan at 5%/12 for 60 months
/// let ppmt = principalPayment(
///     rate: 0.05/12,
///     period: 1,
///     totalPeriods: 60,
///     presentValue: 10000.0
/// )
/// // Result: ~$147.04
/// ```
///
/// ## Behavior
/// - Principal portion increases over time (early payments pay more interest)
/// - Returns NaN for a period below 1 or a term of no periods (0 until 2026-12-31), and 0 for a period
///   beyond the term, where no payment falls
/// - Last payment pays off remaining balance
///
/// ## Numerical accuracy
///
/// The principal portion of ordinary payment `k` is `r·(PV − FV)·(1+r)^(k−1)/((1+r)^n − 1)`, evaluated
/// as `r·(PV − FV)·(1+r)^−(n−k+1)/(1 − (1+r)^−n)` for `r > 0`; a due payment's is that divided by
/// `1 + r`, and the first due payment is all principal. It is within `13u` (`Double`) or `29u`
/// (`RealDecimal128`) of the exact value, relative, `u` the unit roundoff, plus `2u` for an annuity due.
/// Until 2026-12-31 it was the payment minus the interest portion, which cancels when nearly all of a
/// payment is interest (the early payments of a long loan at a high rate) and lost every digit there.
public func principalPayment<T: Real>(
	rate: T,
	period: Int,
	totalPeriods: Int,
	presentValue: T,
	futureValue: T = T.zero,
	type: AnnuityType = .ordinary
) -> T {
	guard period > 0, totalPeriods > 0 else { return T.nan }
	guard period <= totalPeriods else { return T.zero }

	guard let annuity = LevelAnnuity(presentValue: presentValue, rate: rate, periods: totalPeriods,
									 futureValue: futureValue) else {
		// A zero rate, or one the stable form does not cover: payment minus interest, as before.
		let pmt = payment(presentValue: presentValue, rate: rate, periods: totalPeriods,
						  futureValue: futureValue, type: type)
		let ipmt = interestPayment(rate: rate, period: period, totalPeriods: totalPeriods,
								   presentValue: presentValue, futureValue: futureValue, type: type)
		return pmt - ipmt
	}
	return principalPortion(annuity, period: period, type: type)
}

/// Payment `period`'s principal, `r·(pv − fv)·(1+r)^(k−1)/((1+r)^n − 1)`, stated where the payment falls.
///
/// A due payment is the ordinary one a period earlier, so every portion of it is the ordinary portion
/// discounted by `1 + r`; the first due payment, made before any interest accrues, is all principal.
private func principalPortion<T: Real>(_ annuity: LevelAnnuity<T>, period: Int, type: AnnuityType) -> T {
	guard type == .due else { return annuity.principal(period: period) }
	let base: T = annuity.compounding.base
	if period == 1 { return annuity.payment / base }
	return annuity.principal(period: period) / base
}

/// Calculates the interest portion of a specific payment.
///
/// This function returns how much of a payment goes toward interest,
/// similar to Excel's IPMT function.
///
/// - Parameters:
///   - rate: The interest rate per period.
///   - period: The specific period to calculate (1-indexed).
///   - totalPeriods: The total number of payment periods.
///   - presentValue: The present value or loan amount.
///   - futureValue: The future value or balloon payment (default: 0).
///   - type: The timing of payments (default: `.ordinary`).
/// - Returns: The interest portion of the payment.
///
/// ## Example
/// ```swift
/// // Interest in first payment of $10,000 loan at 5%/12 for 60 months
/// let ipmt = interestPayment(
///     rate: 0.05/12,
///     period: 1,
///     totalPeriods: 60,
///     presentValue: 10000.0
/// )
/// // Result: ~$41.67
/// ```
///
/// ## Behavior
/// - Interest portion decreases over time (as principal is paid down)
/// - Returns NaN for a period below 1 or a term of no periods (0 until 2026-12-31), and 0 for a period
///   beyond the term, where no payment falls
/// - Calculated based on remaining balance at start of period
///
/// ## Numerical accuracy
///
/// The balance after `j` payments is `[PV·((1+r)^n − (1+r)^j) + FV·((1+r)^j − 1)]/((1+r)^n − 1)`,
/// evaluated through `(1+r)^−m` and `1 − (1+r)^−m` (`r > 0`) or `(1+r)^m` and `(1+r)^m − 1` (`r < 0`), none
/// of which cancels or overflows. The interest portion is within `19u` (`Double`) or `43u`
/// (`RealDecimal128`) of `r` times the sum of the two terms' magnitudes, `u` the unit roundoff, plus `2u`
/// for an annuity due. Until 2026-12-31 the balance was `PV·(1+r)^j − PMT·((1+r)^j − 1)/r`, a difference
/// of two numbers of size `PV·(1+r)^j`, which loses every digit when `(1+r)^j` is large: an error of
/// 3e14 on a loan of 1e6 at 30% a period over 480 periods.
public func interestPayment<T: Real>(
	rate: T,
	period: Int,
	totalPeriods: Int,
	presentValue: T,
	futureValue: T = T.zero,
	type: AnnuityType = .ordinary
) -> T {
	guard period > 0, totalPeriods > 0 else { return T.nan }
	guard period <= totalPeriods else { return T.zero }

	// An annuity due pays at the *start* of each period, so the first payment lands at
	// time zero, before any interest has accrued. Its interest portion is exactly zero.
	if type == .due && period == 1 { return T.zero }

	guard let annuity = LevelAnnuity(presentValue: presentValue, rate: rate, periods: totalPeriods,
									 futureValue: futureValue) else {
		return textbookInterestPayment(rate: rate, period: period, totalPeriods: totalPeriods,
									   presentValue: presentValue, futureValue: futureValue, type: type)
	}
	return interestPortion(annuity, period: period, type: type)
}

/// Payment `period`'s interest: the rate times the balance before it, `B_{k−1}`, from
/// ``LevelAnnuity/balance(afterPayments:)``, discounted by `1 + r` for a due payment.
private func interestPortion<T: Real>(_ annuity: LevelAnnuity<T>, period: Int, type: AnnuityType) -> T {
	if type == .due && period == 1 { return T.zero }
	let rate: T = annuity.compounding.rate
	let balance: T = period == 1 ? annuity.presentValue : annuity.balance(afterPayments: period - 1)
	let interest: T = balance * rate
	guard type == .due else { return interest }
	return interest / annuity.compounding.base
}

/// The interest portion as computed before 2026-12-31, kept for a zero rate and for the rates the stable
/// form does not cover (not finite, or at or below −100% per period), so those inputs return what they
/// always returned.
private func textbookInterestPayment<T: Real>(
	rate: T,
	period: Int,
	totalPeriods: Int,
	presentValue: T,
	futureValue: T,
	type: AnnuityType
) -> T {
	guard period > 0, totalPeriods > 0 else { return T.nan }
	guard period <= totalPeriods else { return T.zero }

	// An annuity due pays at the *start* of each period, so the first payment lands at
	// time zero, before any interest has accrued. Its interest portion is exactly zero.
	//
	// This used to return `presentValue × rate` — a full period's interest on the whole
	// principal — because the annuity-due correction below was skipped for period 1. On
	// a 200,000 mortgage that is 1,250 of interest attributed to a payment made before
	// the loan had run for a day, and it made the first year's CUMIPMT 9% too high and
	// its CUMPRINC 41% too low.
	if type == .due && period == 1 { return T.zero }

	// Calculate remaining balance at start of this period
	// This is the FV of the loan at (period - 1) payments
	let remainingBalance: T

	if period == 1 {
		// First payment: interest on full principal
		remainingBalance = presentValue
	} else {
		// Calculate balance after (period - 1) payments
		// Balance = PV * (1+r)^(p-1) - PMT * [((1+r)^(p-1) - 1) / r]
		let pmt = payment(
			presentValue: presentValue,
			rate: rate,
			periods: totalPeriods,
			futureValue: futureValue,
			type: type
		)

		let periodsPaid = period - 1
		let onePlusRate = T(1) + rate
		let factor = textbookGrowth(onePlusRate, periodsPaid)

		if rate == T.zero {
			remainingBalance = presentValue - pmt * T(periodsPaid)
		} else {
			let growth = presentValue * factor
			// Each payment of a due annuity is made one period earlier than the
			// corresponding ordinary one, so it compounds for one period longer. The
			// extra `(1 + rate)` is that period, and leaving it out understated the
			// balance and so the interest.
			let annuityFactor: T = (factor - T(1)) / rate
			let timing: T = type == .due ? T(1) + rate : T(1)
			let paymentsValue = pmt * timing * annuityFactor
			remainingBalance = growth - paymentsValue
		}
	}

	// Interest = remaining balance × rate
	var interest = remainingBalance * rate

	// A due period's cash flows sit at its start, so the interest accrued across the
	// period is discounted back one period to be stated there. Period 1 already returned
	// zero above.
	if type == .due {
		interest = interest / (T(1) + rate)
	}

	return interest
}

/// Calculates the cumulative interest paid over a range of periods.
///
/// This function sums the interest portions of payments from the start period
/// to the end period, similar to Excel's CUMIPMT function.
///
/// - Parameters:
///   - rate: The interest rate per period.
///   - startPeriod: The first period to include (1-indexed).
///   - endPeriod: The last period to include (1-indexed).
///   - totalPeriods: The total number of payment periods.
///   - presentValue: The present value or loan amount.
///   - futureValue: The future value or balloon payment (default: 0).
///   - type: The timing of payments (default: `.ordinary`).
/// - Returns: The cumulative interest paid over the range.
///
/// ## Example
/// ```swift
/// // Total interest paid in first year of 5-year loan
/// let cumInt = cumulativeInterest(
///     rate: 0.05/12,
///     startPeriod: 1,
///     endPeriod: 12,
///     totalPeriods: 60,
///     presentValue: 10000.0
/// )
/// // Result: ~$452.36
/// ```
///
/// ## Numerical accuracy
///
/// Each period's interest portion is computed as in ``interestPayment(rate:period:totalPeriods:presentValue:futureValue:type:)``
/// and the portions are summed pairwise, which adds at most `⌈log2 N⌉` roundings to each. Until
/// 2026-12-31 the portions carried the cancellation described there and were summed left to right.
///
/// ## Domain
/// - `startPeriod...endPeriod` inside `1...totalPeriods`: the sum.
/// - An empty range, `endPeriod == startPeriod − 1` (for example `1...0`): 0, the empty sum.
/// - Any other range (outside the term, or running further backwards), or `totalPeriods ≤ 0`: NaN.
///
/// ## Use Cases
/// - Calculate total interest paid over life of loan
/// - Calculate interest for tax deduction purposes
/// - Compare interest costs between different periods
public func cumulativeInterest<T: Real>(
	rate: T,
	startPeriod: Int,
	endPeriod: Int,
	totalPeriods: Int,
	presentValue: T,
	futureValue: T = T.zero,
	type: AnnuityType = .ordinary
) -> T {
	// An empty range, endPeriod == startPeriod − 1 inside 0...totalPeriods, sums nothing: 0. A range outside
	// 1...totalPeriods, or running further backwards, has no answer: NaN (0 until 2026-12-31, which also dropped
	// the periods of a range that only partly overran the term).
	if totalPeriods > 0, startPeriod > 0, endPeriod == startPeriod - 1, endPeriod <= totalPeriods { return T.zero }
	guard totalPeriods > 0, startPeriod > 0, startPeriod <= endPeriod, endPeriod <= totalPeriods else {
		return T.nan
	}

	guard let annuity = LevelAnnuity(presentValue: presentValue, rate: rate, periods: totalPeriods,
									 futureValue: futureValue) else {
		// A zero rate, or one the stable form does not cover: the left-to-right sum, as before.
		var total = T.zero
		for period in startPeriod...endPeriod {
			let term = interestPayment(rate: rate, period: period, totalPeriods: totalPeriods,
									   presentValue: presentValue, futureValue: futureValue, type: type)
			total = total + term
		}
		return total
	}

	// Pairwise, so the sum adds at most ceil(log2 N) roundings to each term rather than N − 1.
	var terms: [T] = []
	terms.reserveCapacity(endPeriod - startPeriod + 1)
	for period in startPeriod...endPeriod {
		terms.append(interestPortion(annuity, period: period, type: type))
	}
	return pairwiseSum(terms)
}

/// Calculates the cumulative principal paid over a range of periods.
///
/// This function sums the principal portions of payments from the start period
/// to the end period, similar to Excel's CUMPRINC function.
///
/// - Parameters:
///   - rate: The interest rate per period.
///   - startPeriod: The first period to include (1-indexed).
///   - endPeriod: The last period to include (1-indexed).
///   - totalPeriods: The total number of payment periods.
///   - presentValue: The present value or loan amount.
///   - futureValue: The future value or balloon payment (default: 0).
///   - type: The timing of payments (default: `.ordinary`).
/// - Returns: The cumulative principal paid over the range.
///
/// ## Example
/// ```swift
/// // Total principal paid in first year of 5-year loan
/// let cumPrinc = cumulativePrincipal(
///     rate: 0.05/12,
///     startPeriod: 1,
///     endPeriod: 12,
///     totalPeriods: 60,
///     presentValue: 10000.0
/// )
/// // Result: ~$1,812.16
/// ```
///
/// ## Numerical accuracy
///
/// Each period's principal portion is computed as in ``principalPayment(rate:period:totalPeriods:presentValue:futureValue:type:)``
/// and the portions are summed pairwise, which adds at most `⌈log2 N⌉` roundings to each. Until
/// 2026-12-31 the portions carried the cancellation described there and were summed left to right.
///
/// ## Domain
/// - `startPeriod...endPeriod` inside `1...totalPeriods`: the sum.
/// - An empty range, `endPeriod == startPeriod − 1` (for example `1...0`): 0, the empty sum.
/// - Any other range (outside the term, or running further backwards), or `totalPeriods ≤ 0`: NaN.
///
/// ## Use Cases
/// - Track equity buildup in home or vehicle
/// - Calculate remaining balance after N payments
/// - Verify amortization schedule accuracy
public func cumulativePrincipal<T: Real>(
	rate: T,
	startPeriod: Int,
	endPeriod: Int,
	totalPeriods: Int,
	presentValue: T,
	futureValue: T = T.zero,
	type: AnnuityType = .ordinary
) -> T {
	// An empty range, endPeriod == startPeriod − 1 inside 0...totalPeriods, sums nothing: 0. A range outside
	// 1...totalPeriods, or running further backwards, has no answer: NaN (0 until 2026-12-31, which also dropped
	// the periods of a range that only partly overran the term).
	if totalPeriods > 0, startPeriod > 0, endPeriod == startPeriod - 1, endPeriod <= totalPeriods { return T.zero }
	guard totalPeriods > 0, startPeriod > 0, startPeriod <= endPeriod, endPeriod <= totalPeriods else {
		return T.nan
	}

	guard let annuity = LevelAnnuity(presentValue: presentValue, rate: rate, periods: totalPeriods,
									 futureValue: futureValue) else {
		// A zero rate, or one the stable form does not cover: the left-to-right sum, as before.
		var total = T.zero
		for period in startPeriod...endPeriod {
			let term = principalPayment(rate: rate, period: period, totalPeriods: totalPeriods,
									   presentValue: presentValue, futureValue: futureValue, type: type)
			total = total + term
		}
		return total
	}

	// Pairwise, so the sum adds at most ceil(log2 N) roundings to each term rather than N − 1.
	var terms: [T] = []
	terms.reserveCapacity(endPeriod - startPeriod + 1)
	for period in startPeriod...endPeriod {
		terms.append(principalPortion(annuity, period: period, type: type))
	}
	return pairwiseSum(terms)
}
