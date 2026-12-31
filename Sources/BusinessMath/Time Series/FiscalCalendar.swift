//
//  FiscalCalendar.swift
//  BusinessMath
//
//  Created by Justin Purnell on 10/15/25.
//

import Foundation

// MARK: - The `DateComponents ?? 0` unwraps in this file are structurally dead
//
// Measured 2026-09-29, not reasoned about. `Calendar.dateComponents(_:from:)` and
// `dateComponents(_:from:to:)` populate **every component in the requested set** and return
// `nil` only for a component that was *not* requested. Probed against `.epoch`,
// `.distantPast`, `.distantFuture`, `Date(timeIntervalSince1970: .nan)`, `±.infinity`,
// `±1e300` and `.greatestFiniteMagnitude`: zero `nil`s in any requested field, in both the
// absolute and the difference form. A component left out of the set came back `nil` as
// expected, which is the control that proves the probe could detect one.
//
// Every one of the 74 `?? 0` unwraps across `Period.swift` (61), `PeriodArithmetic.swift` (9)
// and `FiscalCalendar.swift` (4) was then attributed **by variable name** to the request set
// of the `dateComponents` call that produced it, and every one names a component that set
// contains. So none can fire, and the class that has been scoped three times in the
// contaminated-input campaign is empty. Do not re-audit it; do not "fix" the fallbacks.
//
// What the probe did turn up is a **different** defect class, and it is not a `nil` problem:
// a `Date` built from a non-finite `TimeInterval` does not fail, it *clamps*.
// `Date(timeIntervalSince1970: .nan)` reports year **4713** (the Julian epoch) and
// `+.infinity` reports year **506713**. The unwrap is irrelevant there because the component
// is present; the wrong answer was manufactured when the `Date` was constructed. That belongs
// to whoever screens `Date` construction, and it needs its own probe.
//
// Re-measured 2026-11-24 on Linux with Swift 6.4.2 (swift-foundation), which differs from the
// Darwin measurement above for one input only: `Date(timeIntervalSince1970: .nan)`. Asked for
// a request set that includes `.second` or `.nanosecond`, `Calendar.dateComponents` **traps**
// (SIGILL) instead of answering, and asked for `.year` alone it answers `Int.max`, not 4713.
// `±.infinity`, `±1e300`, `.greatestFiniteMagnitude` and the distant dates still answer. This
// package never builds a non-finite `Date` itself, so the exposure is a caller that hands one
// in. Swift 6.2.1 on Linux did not trap. Pinned by `Phase4StatementsAndSeriesTests`.


// MARK: - MonthDay

/// A simple representation of a month and day within a year.
///
/// `MonthDay` is used to specify fiscal year-end dates without a specific year.
/// For example, Apple's fiscal year ends on September 30, represented as `MonthDay(month: 9, day: 30)`.
///
/// ## Example
/// ```swift
/// let sept30 = MonthDay(month: 9, day: 30)  // Apple's fiscal year-end
/// let dec31 = MonthDay(month: 12, day: 31)  // Calendar year-end
/// let june30 = MonthDay(month: 6, day: 30)  // Australian government FY
/// ```
public struct MonthDay: Codable, Equatable, Hashable, Sendable {

	/// The month (1-12).
	public let month: Int

	/// The day of the month (1-31).
	public let day: Int

	/// Creates a month-day representation.
	///
	/// - Parameters:
	///   - month: The month (1-12).
	///   - day: The day (1-31).
	///
	/// - Precondition: `month` must be between 1 and 12 inclusive.
	/// - Precondition: `day` must exist in `month` — 1 to 31, 30 or 29 as the month allows.
	///   February admits 29, so a leap-day fiscal year-end is expressible.
	///
	/// ## Example
	/// ```swift
	/// let yearEnd = MonthDay(month: 9, day: 30)  // September 30
	/// ```
	public init(month: Int, day: Int) {
		guard month >= 1, month <= 12 else {
			preconditionFailure("Month must be between 1 and 12")
		}
		// The day must exist **in its month**, not merely in 1...31.
		//
		// These two guards used to be independent, so every impossible date in the
		// 12 x 31 box constructed silently: `MonthDay(month: 2, day: 30)` and
		// `MonthDay(month: 4, day: 31)` both succeeded. Worse, nothing downstream caught
		// it — a February-30 year-end produced a *plausible* fiscal year, because
		// `FiscalCalendar` orders on (month, day) rather than resolving a date, so
		// 15 March 2025 came back as fiscal 2026 exactly as a February-28 year-end would.
		// The caller had no way to learn their configured year-end does not exist.
		//
		// February admits **29**. A leap-day year-end is unusual and not impossible, and
		// because the comparison is an ordering rather than a date lookup it behaves
		// consistently in common years — measured, 15 March 2024 gives fiscal 2025 and
		// 15 March 2025 gives fiscal 2026, the same answers a February-28 year-end gives.
		// Rejecting 29 would refuse a configuration that works.
		let daysInMonth = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
		let longestDay = daysInMonth[month - 1]
		guard day >= 1, day <= longestDay else {
			preconditionFailure("Day must be between 1 and \(longestDay) for month \(month)")
		}
		self.month = month
		self.day = day
	}
}

// MARK: - FiscalCalendar

/// A fiscal calendar that maps calendar dates to fiscal periods.
///
/// Many organizations use fiscal years that don't align with calendar years. For example:
/// - Apple: Fiscal year ends September 30 (FY2025 runs Oct 1, 2024 - Sep 30, 2025)
/// - Australian Government: Fiscal year ends June 30
/// - UK Government: Fiscal year ends March 31
///
/// `FiscalCalendar` provides methods to convert calendar dates and periods to their
/// fiscal equivalents.
///
/// ## Creating Fiscal Calendars
///
/// ```swift
/// // Standard calendar year (Dec 31 year-end)
/// let standard = FiscalCalendar.standard
///
/// // Apple fiscal year (Sep 30 year-end)
/// let apple = FiscalCalendar(yearEnd: MonthDay(month: 9, day: 30))
///
/// // Australian government (Jun 30 year-end)
/// let australia = FiscalCalendar(yearEnd: MonthDay(month: 6, day: 30))
/// ```
///
/// ## Using Fiscal Calendars
///
/// ```swift
/// let periods = Period.documentationQuarters
/// let apple = FiscalCalendar(yearEnd: MonthDay(month: 9, day: 30))
///
/// // January 15, 2025 is in Apple's FY2025
/// let jan2025 = Calendar.current.date(from: DateComponents(year: 2025, month: 1, day: 15))!
/// let fiscalYear = apple.fiscalYear(for: jan2025)  // 2025
/// let fiscalQuarter = apple.fiscalQuarter(for: jan2025)  // Q2 (Jan-Mar is Q2 for Apple)
/// let fiscalMonth = apple.fiscalMonth(for: jan2025)  // Month 4 (Oct=1, Jan=4)
///
/// // Map calendar periods to fiscal periods
/// let jan = Period.month(year: 2025, month: 1)
/// let fiscalPeriod = apple.periodInFiscalYear(jan)  // 4
/// ```
public struct FiscalCalendar: Codable, Equatable, Sendable {

	/// The year-end date (month and day).
	///
	/// For example, Apple's fiscal year ends on September 30, so `yearEnd` would be
	/// `MonthDay(month: 9, day: 30)`.
	public let yearEnd: MonthDay

	// MARK: - Initialization

	/// Creates a fiscal calendar with the specified year-end.
	///
	/// - Parameter yearEnd: The month and day on which the fiscal year ends.
	///
	/// ## Example
	/// ```swift
	/// // Apple's fiscal year ends September 30
	/// let apple = FiscalCalendar(yearEnd: MonthDay(month: 9, day: 30))
	/// ```
	public init(yearEnd: MonthDay) {
		self.yearEnd = yearEnd
	}

	/// The standard calendar year fiscal calendar (December 31 year-end).
	///
	/// For organizations that use calendar years, the fiscal year equals the calendar year.
	///
	/// ## Example
	/// ```swift
	/// let standard = FiscalCalendar.standard
	/// print(standard.yearEnd.month)  // 12
	/// print(standard.yearEnd.day)    // 31
	/// ```
	public static let standard = FiscalCalendar(yearEnd: MonthDay(month: 12, day: 31))

	// MARK: - Fiscal Year Calculations

	/// Returns the fiscal year for the given date.
	///
	/// The fiscal year is determined by comparing the date to the year-end:
	/// - If the date is after the year-end in the same calendar year, it's in the next fiscal year
	/// - Otherwise, it's in the current fiscal year
	///
	/// For Apple (Sept 30 year-end):
	/// - October 1, 2024 through September 30, 2025 is FY2025
	/// - October 1, 2025 through September 30, 2026 is FY2026
	///
	/// - Parameter date: The date to evaluate.
	/// - Returns: The fiscal year number.
	///
	/// ## Example
	/// ```swift
	/// let apple = FiscalCalendar(yearEnd: MonthDay(month: 9, day: 30))
	/// let jan2025 = Calendar.current.date(from: DateComponents(year: 2025, month: 1, day: 15))!
	/// let fy = apple.fiscalYear(for: jan2025)  // 2025 (part of FY2025)
	/// ```
	public func fiscalYear(for date: Date) -> Int {
		let calendar = gregorianUTC
		let components = calendar.astronomicalComponents([.year, .month, .day], from: calendarSafe(date))
		let calendarYear = components.year ?? 0
		let month = components.month ?? 0
		let day = components.day ?? 0

		// If we're after the year-end in the same calendar year, we're in the next fiscal year
		if month > yearEnd.month || (month == yearEnd.month && day > yearEnd.day) {
			return calendarYear + 1
		}

		return calendarYear
	}

	/// Returns the fiscal quarter (1-4) for the given date.
	///
	/// Fiscal quarters are 3-month periods starting from the beginning of the fiscal year.
	/// The first fiscal quarter (Q1) starts the day after the previous fiscal year-end.
	///
	/// For Apple (Sept 30 year-end):
	/// - Q1: October - December
	/// - Q2: January - March
	/// - Q3: April - June
	/// - Q4: July - September
	///
	/// - Parameter date: The date to evaluate.
	/// - Returns: The fiscal quarter (1-4).
	///
	/// ## Example
	/// ```swift
	/// let apple = FiscalCalendar(yearEnd: MonthDay(month: 9, day: 30))
	/// let jan2025 = Calendar.current.date(from: DateComponents(year: 2025, month: 1, day: 15))!
	/// let fq = apple.fiscalQuarter(for: jan2025)  // 2 (Jan-Mar is Q2)
	/// ```
	public func fiscalQuarter(for date: Date) -> Int {
		let fiscalMonth = self.fiscalMonth(for: date)
		return (fiscalMonth - 1) / 3 + 1
	}

	/// Returns the fiscal half (1-2) for the given date.
	///
	/// Fiscal halves are 6-month periods starting from the beginning of the fiscal year.
	/// H1 covers fiscal months 1-6; H2 covers fiscal months 7-12.
	///
	/// For Apple (Sept 30 year-end):
	/// - H1: October - March
	/// - H2: April - September
	///
	/// - Parameter date: The date to evaluate.
	/// - Returns: The fiscal half (1-2).
	///
	/// ## Example
	/// ```swift
	/// let apple = FiscalCalendar(yearEnd: MonthDay(month: 9, day: 30))
	/// let jan2025 = Calendar.current.date(from: DateComponents(year: 2025, month: 1, day: 15))!
	/// let fh = apple.fiscalHalf(for: jan2025)  // 1 (January is fiscal month 4)
	/// ```
	public func fiscalHalf(for date: Date) -> Int {
		let fiscalMonth = self.fiscalMonth(for: date)
		return (fiscalMonth - 1) / 6 + 1
	}

	/// Returns the fiscal month (1-12) for the given date.
	///
	/// Fiscal month 1 starts the day after the previous fiscal year-end.
	/// For example, with a September 30 year-end, fiscal month 1 is October.
	///
	/// For Apple (Sept 30 year-end):
	/// - Fiscal Month 1 = October
	/// - Fiscal Month 4 = January
	/// - Fiscal Month 12 = September
	///
	/// - Parameter date: The date to evaluate.
	/// - Returns: The fiscal month (1-12).
	///
	/// ## Example
	/// ```swift
	/// let apple = FiscalCalendar(yearEnd: MonthDay(month: 9, day: 30))
	/// let jan2025 = Calendar.current.date(from: DateComponents(year: 2025, month: 1, day: 15))!
	/// let fm = apple.fiscalMonth(for: jan2025)  // 4 (January is fiscal month 4)
	/// ```
	public func fiscalMonth(for date: Date) -> Int {
		let calendar = gregorianUTC
		let components = calendar.dateComponents([.month], from: calendarSafe(date))
		let calendarMonth = components.month ?? 0

		// Calculate fiscal month offset
		// If year-end is Dec 31, fiscal month 1 = Jan (calendar month 1)
		// If year-end is Sep 30, fiscal month 1 = Oct (calendar month 10)
		let fiscalYearStartMonth = yearEnd.month + 1

		// Adjust calendar month relative to fiscal year start
		var fiscalMonth = calendarMonth - fiscalYearStartMonth + 1
		if fiscalMonth <= 0 {
			fiscalMonth += 12
		}

		return fiscalMonth
	}

	// MARK: - Period Integration

	/// Returns the fiscal period number for the given calendar period.
	///
	/// This maps a calendar period to its position within the fiscal year:
	/// - Monthly periods map to fiscal months (1-12)
	/// - Quarterly periods map to fiscal quarters (1-4)
	/// - Semiannual periods map to fiscal halves (1-2)
	/// - Annual periods always map to 1
	/// - Daily periods map to their fiscal month
	///
	/// - Parameter period: The calendar period to map.
	/// - Returns: The fiscal period number.
	///
	/// - Precondition: `period` must not be ``PeriodType/custom``. An arbitrary range
	///   has no position on any fiscal ladder, so there is no number to return. Use
	///   ``fiscalPeriod(for:)`` for a nil-returning form, or ``fiscalMonth(for:)`` on
	///   the range's start date if that is what you actually want.
	///
	/// ## Example
	/// ```swift
	/// let apple = FiscalCalendar(yearEnd: MonthDay(month: 9, day: 30))
	///
	/// // Calendar January is fiscal month 4
	/// let jan = Period.month(year: 2025, month: 1)
	/// let fiscalPeriod = apple.periodInFiscalYear(jan)  // 4
	///
	/// // Calendar Q1 (Jan-Mar) is fiscal Q2
	/// let q1 = Period.quarter(year: 2025, quarter: 1)
	/// let fiscalQuarter = apple.periodInFiscalYear(q1)  // 2
	/// ```
	public func periodInFiscalYear(_ period: Period) -> Int {
		switch period.type {
		case .millisecond, .second, .minute, .hourly, .daily:
			return fiscalMonth(for: period.startDate)

		case .monthly:
			return fiscalMonth(for: period.startDate)

		case .quarterly:
			return fiscalQuarter(for: period.startDate)

		case .semiannual:
			return fiscalHalf(for: period.startDate)

		case .annual:
			return 1  // Annual periods always map to period 1

		case .custom:
			preconditionFailure("""
				PeriodType.custom has no position within a fiscal year: an arbitrary date \
				range does not sit on the monthly, quarterly, semiannual, or annual ladder. \
				Use fiscalPeriod(for:) if a nil result is acceptable, or fiscalMonth(for:) \
				on the range's start date if that is the question you meant to ask.
				""")
		}
	}

	/// Returns the fiscal period number for the given calendar period, or `nil` when
	/// the period has no position on any fiscal ladder.
	///
	/// Identical to ``periodInFiscalYear(_:)`` except that a ``PeriodType/custom``
	/// period yields `nil` instead of trapping. Use this when the period's type is
	/// not known statically.
	///
	/// - Parameter period: The calendar period to map.
	/// - Returns: The fiscal period number, or `nil` for an arbitrary date range.
	public func fiscalPeriod(for period: Period) -> Int? {
		guard period.type.isRegular else { return nil }
		return periodInFiscalYear(period)
	}
}
