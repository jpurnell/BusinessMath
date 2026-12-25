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
	/// Always computed from `anchor` in one move, so the day of the month cannot drift.
	///
	/// **Integer arithmetic, not Foundation's date addition.** The target year and month come from
	/// the anchor's year and month as one month count; the day is the anchor's, clamped to the target
	/// month's length (or, under ``endOfMonth``, that length), and the length comes from the leap rule
	/// in ``daysInMonth(year:month:)``. Foundation is asked only to read the anchor's components and to
	/// build the date from the result. Until 2026-12-25 this called `Calendar.date(byAdding: .month,
	/// value:to:)`, which on CI's macOS 26.7.3 (`macos-26`) answered 1 March 2026 for 29 February 2032
	/// less 72 months, rolling over instead of clamping, and 28 February 2024 for 31 August 2030 less
	/// 78 months, where macOS 27.2 answered 28 and 29 February. A coupon date must not depend on which.
	///
	/// `nil` when the calendar cannot build the date, or builds a different one (a day among the ten
	/// that the Julian-to-Gregorian change removed in October 1582).
	func date(from anchor: Date, periods: Int, stepMonths: Int) -> Date? {
		let calendar = gregorianUTC
		let parts = calendar.astronomicalComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond],
													from: anchor)
		guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
		let months = periods * stepMonths
		let monthIndex = year * 12 + (month - 1) + months
		let targetYear = Self.floorDivision(monthIndex, by: 12)
		let targetMonth = monthIndex - targetYear * 12 + 1
		let targetLength = Self.daysInMonth(year: targetYear, month: targetMonth)
		let anchorIsMonthEnd = day == Self.daysInMonth(year: year, month: month)
		let toMonthEnd = self == .endOfMonth && months != 0 && anchorIsMonthEnd
		let targetDay = toMonthEnd ? targetLength : Swift.min(day, targetLength)

		var target = DateComponents()
		target.year = targetYear
		target.month = targetMonth
		target.day = targetDay
		target.hour = parts.hour
		target.minute = parts.minute
		target.second = parts.second
		target.nanosecond = parts.nanosecond
		guard let built = calendar.date(from: target) else { return nil }
		let check = calendar.astronomicalComponents([.year, .month, .day], from: built)
		guard check.year == targetYear, check.month == targetMonth, check.day == targetDay else { return nil }
		return built
	}

	/// Days in `month` (1 to 12) of the astronomical `year` (1 BCE is 0), by the calendar's own leap
	/// rule: Julian before 1582 (every fourth year), Gregorian from 1582 (every fourth year, except
	/// centuries, except every fourth century). February 1582 has 28 days under either rule.
	static func daysInMonth(year: Int, month: Int) -> Int {
		switch month {
		case 4, 6, 9, 11:
			return 30
		case 2:
			return isLeapYear(year) ? 29 : 28
		default:
			return 31
		}
	}

	/// Whether the astronomical `year` has a 29 February, by the rule ``daysInMonth(year:month:)`` states.
	static func isLeapYear(_ year: Int) -> Bool {
		let divisibleByFour = year % 4 == 0
		guard year >= 1582 else { return divisibleByFour }
		let divisibleByHundred = year % 100 == 0
		let divisibleByFourHundred = year % 400 == 0
		return divisibleByFour && (!divisibleByHundred || divisibleByFourHundred)
	}

	/// `numerator / denominator` rounded toward negative infinity, for a month count before year 0.
	/// The denominator is positive.
	static func floorDivision(_ numerator: Int, by denominator: Int) -> Int {
		let quotient = numerator / denominator
		let remainder = numerator % denominator
		return remainder < 0 ? quotient - 1 : quotient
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
