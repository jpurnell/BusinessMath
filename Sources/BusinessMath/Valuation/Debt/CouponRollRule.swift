//
//  CouponRollRule.swift
//  BusinessMath
//
//  Which day of the month a coupon falls on.
//

import Foundation

/// Which day of the month a coupon date falls on when it is moved a whole number of months
/// from the date that fixes the schedule.
///
/// Every coupon schedule in this library is a grid of dates a whole number of months from one
/// **anchor**: maturity for ``Bond``, ``AmortizingBond`` (and so ``CallableBond``) and
/// ``CouponPeriod``, and the first interest date for
/// ``accruedInterest(issue:firstInterest:settlement:rate:par:frequency:basis:rollRule:)``.
/// Coupon *k* is the anchor moved *k* steps of months, always counted from the anchor itself,
/// never from the coupon before it. Stepping from the previous result lets the day only fall: a
/// schedule from 31 January went to 29 February and then stayed on the 29th, which is what every
/// schedule here did until 2026-12-24.
///
/// The two rules differ only when the anchor is the last day of a month shorter than 31 days.
///
/// | Anchor (maturity), semiannual | ``anchorDay`` | ``endOfMonth`` |
/// |---|---|---|
/// | 30 September | 30 March | 31 March |
/// | 28 February (common year) | 28 August | 31 August |
/// | 30 November | 30 May | 31 May |
/// | 31 August | 29 February in a leap year, 28 February otherwise | the same |
/// | 15 June (not a month end) | 15 December | 15 December: the rule does not apply |
///
/// ``endOfMonth`` is the default everywhere (``standard``): it is the rule Microsoft Excel's
/// `COUPPCD` and `COUPNCD` follow, measured by the owner on 2026-12-24 (12 rows, bases 0, 1 and
/// 4, `Fixtures/excelCouponDates.json`), and the one QuantLib's `Schedule` applies with
/// `endOfMonth` set and an unadjusted (no business-day) convention. One rule for every entry
/// point means a ``Bond``, its ``CouponPeriod`` and its accrued interest put the same bond's
/// coupons on the same dates.
public enum CouponRollRule: String, Sendable, Hashable, CaseIterable, Codable {

	/// Keep the anchor's day of the month, moved to the month's last day where the month is
	/// shorter.
	///
	/// A 30 September maturity pays on 30 March; a 31 August maturity pays on 28 or 29 February.
	case anchorDay

	/// When the anchor is the last day of its month, every other date is the last day of its
	/// month. Otherwise the same as ``anchorDay``. The default (``standard``).
	///
	/// A 30 September maturity pays on 31 March; a 28 February maturity (in a common year) pays
	/// on 31 August. The anchor itself never moves. Excel's coupon functions follow this rule,
	/// and so does QuantLib's `Schedule` when its `endOfMonth` flag is set.
	case endOfMonth

	/// The rule every schedule uses unless told otherwise: ``Bond``, ``AmortizingBond`` (and so
	/// ``CallableBond``), ``CouponPeriod``,
	/// ``accruedInterest(issue:firstInterest:settlement:rate:par:frequency:basis:rollRule:)``,
	/// ``bondPrice(settlement:maturity:rate:yield:redemption:frequency:basis:rollRule:)`` and the
	/// yield and duration functions built on it.
	///
	/// ``endOfMonth``, because Excel's `COUPPCD` and `COUPNCD` follow it in every row of the
	/// owner's measurement that tells the two rules apart. Every default argument names this
	/// constant, so it is the one place the default is set.
	public static let standard: CouponRollRule = .endOfMonth

	/// The coupon date `periods` steps of `stepMonths` months from `anchor`, which is negative to
	/// count back.
	///
	/// Always computed from `anchor` in one move, so the day of the month cannot drift. `nil` only
	/// when the calendar cannot produce the date.
	func date(from anchor: Date, periods: Int, stepMonths: Int) -> Date? {
		let calendar = gregorianUTC
		let months = periods * stepMonths
		// Foundation clamps the day to the target month's length: 31 January plus one month is
		// 29 February 2024, plus two months is 31 March.
		guard let moved = calendar.date(byAdding: .month, value: months, to: anchor) else { return nil }
		guard self == .endOfMonth, months != 0, Self.isLastDayOfMonth(anchor, calendar: calendar) else {
			return moved
		}
		guard let days = calendar.range(of: .day, in: .month, for: moved) else { return nil }
		let day = calendar.component(.day, from: moved)
		return calendar.date(byAdding: .day, value: days.count - day, to: moved)
	}

	/// Whether `date` is the last day of its month, read from the following day so the calendar
	/// applies the leap rule.
	static func isLastDayOfMonth(_ date: Date, calendar: Calendar) -> Bool {
		guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) else { return false }
		return calendar.component(.day, from: tomorrow) == 1
	}
}

/// The coupon dates of a schedule anchored at `maturity`, generated backward: every date
/// `maturity` moved back a whole number of `stepMonths` that falls strictly after `start`, in
/// ascending order, with `maturity` last.
///
/// Empty when `maturity` is not after `start`. Whatever is left between `start` and the earliest
/// date is the first period, shorter than a full one unless the span is a whole number of periods.
func couponDatesBackward(
	to maturity: Date, after start: Date, stepMonths: Int, rule: CouponRollRule
) -> [Date] {
	var dates: [Date] = []
	var periods = 0
	while let date = rule.date(from: maturity, periods: -periods, stepMonths: stepMonths), date > start {
		dates.append(date)
		periods += 1
	}
	return dates.reversed()
}
