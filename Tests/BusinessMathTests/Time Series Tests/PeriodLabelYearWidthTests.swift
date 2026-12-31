import Testing
import Foundation
@testable import BusinessMath

/// A period's label carries its whole year, zero-padded on the left to four digits.
///
/// Before 2026-12-24 two things were wrong, measured on macOS (Xcode's Swift 6.4.2) and Linux (Swift 6.4.3):
///
/// - **A daily label padded the year on the right.** It used Foundation's
///   `padding(toLength:withPad:startingAt:)`, which appends, so `distantPast` (0001-01-01) was
///   labelled `"1000-01-01"`: a real-looking date a thousand years away.
/// - **Every other label kept only the last four digits of the year.** `paddingLeft(toLength:)`
///   returns the suffix of a longer string, so June 12345 was `"2345-06"` and the faithful span's
///   last day, 506713-02-07, was `"6713-02-07"`.
///
/// The dates are seconds from the reference date, computed outside the library from the
/// proleptic Gregorian calendar (Foundation's calendar is Julian only before 1582).
@Suite("A period label carries the whole year, padded on the left")
struct PeriodLabelYearWidthTests {

	/// 12345-06-15T00:00:00Z.
	static let june15Year12345 = Date(timeIntervalSinceReferenceDate: 326_439_331_200)

	/// 12345-06-20T00:00:00Z.
	static let june20Year12345 = Date(timeIntervalSinceReferenceDate: 326_439_763_200)

	/// 506713-02-07T00:00:00Z, the last day of the span the calendar answers for faithfully.
	static let lastFaithfulDay = Date(timeIntervalSinceReferenceDate: 15_927_175_497_600)

	@Test("A daily label pads a short year on the left")
	func dailyPadsOnTheLeft() {
		let label = Period.day(.distantPast).label
		#expect(label == "0001-01-01", "got \(label)")
	}

	@Test("A daily label keeps a year of five or more digits")
	func dailyKeepsLongYear() {
		let june = Period.day(Self.june15Year12345).label
		let last = Period.day(Self.lastFaithfulDay).label
		#expect(june == "12345-06-15", "got \(june)")
		#expect(last == "506713-02-07", "got \(last)")
	}

	@Test("Every other ladder label keeps a year of five digits")
	func ladderKeepsLongYear() {
		let millisecond = Period.millisecond(year: 12345, month: 6, day: 15, hour: 9, minute: 30, second: 5, millisecond: 7).label
		let second = Period.second(year: 12345, month: 6, day: 15, hour: 9, minute: 30, second: 5).label
		let minute = Period.minute(year: 12345, month: 6, day: 15, hour: 9, minute: 30).label
		let hour = Period.hour(year: 12345, month: 6, day: 15, hour: 9).label
		let month = Period.month(year: 12345, month: 6).label
		let quarter = Period.quarter(year: 12345, quarter: 2).label
		let annual = Period.year(12345).label
		#expect(millisecond == "12345-06-15T09:30:05.007", "got \(millisecond)")
		#expect(second == "12345-06-15T09:30:05", "got \(second)")
		#expect(minute == "12345-06-15T09:30", "got \(minute)")
		#expect(hour == "12345-06-15T09", "got \(hour)")
		#expect(month == "12345-06", "got \(month)")
		#expect(quarter == "12345-Q2", "got \(quarter)")
		#expect(annual == "12345", "got \(annual)")
	}

	@Test("A half-year and a custom label keep a year of five digits")
	func halfAndCustomKeepLongYear() {
		let half = Period.semiannual(year: 12345, half: 1).label
		let custom = Period.custom(start: Self.june15Year12345, end: Self.june20Year12345).label
		#expect(half == "12345-H1", "got \(half)")
		#expect(custom == "12345-06-15/12345-06-20", "got \(custom)")
	}

	@Test("Four-digit and shorter years are unchanged by the fix")
	func shortYearsUnchanged() {
		let month = Period.month(year: 999, month: 3).label
		let ordinary = Period.month(year: 2025, month: 1).label
		#expect(month == "0999-03", "got \(month)")
		#expect(ordinary == "2025-01", "got \(ordinary)")
	}
}
