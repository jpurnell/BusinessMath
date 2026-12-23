import Testing
import Foundation
@testable import BusinessMath

/// A `Date` backed by NaN must never end the process, on any platform.
///
/// Measured 2026-11-24: on Darwin and Swift 6.2.1 Linux, Foundation maps a NaN date to the Julian
/// epoch (`-211845110400` seconds from the reference date). On Linux with Swift 6.4.x,
/// swift-foundation traps instead (`Calendar.startOfDay(for:)`), or answers a calendar year of
/// `Int.max` that `FiscalCalendar.fiscalYear(for:)` then overflows on `+ 1`. The library is
/// pinned to the Darwin answer on every platform, so a caller gets the same value everywhere and
/// nothing traps. Each case runs in a child process so a trap fails one test instead of the run.
@Suite("A NaN Date never traps")
struct NaNDateSafetyTests {

	/// The value Darwin's Foundation answers for a NaN date.
	private static let julianEpoch: Double = -211_845_110_400

	@Test("Period.day(NaN) returns the Julian-epoch day and does not trap",
		  .requiresUnsanitizedRuntime)
	func periodDayOfNaN() async {
		#if os(macOS) || os(Linux)
		await #expect(processExitsWith: .success) {
			_ = Period.day(Date(timeIntervalSinceReferenceDate: .nan))
		}
		#endif
		let period = Period.day(Date(timeIntervalSinceReferenceDate: .nan))
		#expect(period == period, "a period is equal to itself")
		#expect(period.startDate.timeIntervalSinceReferenceDate == Self.julianEpoch)
	}

	/// The fiscal calendars under test: a December, a September and a 1 January year end.
	static let fiscalCalendars: [FiscalCalendar] = [
		FiscalCalendar.standard,
		FiscalCalendar(yearEnd: MonthDay(month: 9, day: 30)),
		FiscalCalendar(yearEnd: MonthDay(month: 1, day: 1))
	]

	/// Every fiscal query on every calendar in ``fiscalCalendars``, with a NaN date.
	///
	/// Run as one exit test rather than one per argument because an exit test's closure cannot
	/// carry a value in: the swift-testing that ships with Xcode 26.3 (the one Chromedome's
	/// macOS 15 build uses) rejects a capture list in `#expect(processExitsWith:)`, and an
	/// implicit capture is rejected everywhere. The child reads the same static list, so every
	/// calendar is still exercised and a trap in any of them still fails the test.
	static func everyFiscalQueryOfNaN() {
		let nan = Date(timeIntervalSinceReferenceDate: .nan)
		for calendar in fiscalCalendars {
			_ = calendar.fiscalYear(for: nan)
			_ = calendar.fiscalQuarter(for: nan)
			_ = calendar.fiscalHalf(for: nan)
			_ = calendar.fiscalMonth(for: nan)
		}
	}

	@Test("No fiscal query traps on a NaN date, on any of the calendars",
		  .requiresUnsanitizedRuntime)
	func fiscalCalendarOfNaNDoesNotTrap() async {
		#if os(macOS) || os(Linux)
		await #expect(processExitsWith: .success) {
			NaNDateSafetyTests.everyFiscalQueryOfNaN()
		}
		#endif
	}

	@Test("FiscalCalendar answers a NaN date with the Julian-epoch answer",
		  arguments: NaNDateSafetyTests.fiscalCalendars)
	func fiscalCalendarOfNaN(calendar: FiscalCalendar) {
		// The answer is the Julian-epoch date's answer, on every platform.
		let nan = Date(timeIntervalSinceReferenceDate: .nan)
		let epoch = Date(timeIntervalSinceReferenceDate: Self.julianEpoch)
		#expect(calendar.fiscalYear(for: nan) == calendar.fiscalYear(for: epoch))
		#expect(calendar.fiscalQuarter(for: nan) == calendar.fiscalQuarter(for: epoch))
		#expect(calendar.fiscalHalf(for: nan) == calendar.fiscalHalf(for: epoch))
		#expect(calendar.fiscalMonth(for: nan) == calendar.fiscalMonth(for: epoch))
	}

	@Test("A real date is unchanged by the guard")
	func realDateUnchanged() {
		let date = Date(timeIntervalSinceReferenceDate: 7.0e8)
		#expect(Period.day(date).startDate.timeIntervalSinceReferenceDate.isFinite)
		#expect(FiscalCalendar.standard.fiscalYear(for: date) >= 2020)
	}
}
