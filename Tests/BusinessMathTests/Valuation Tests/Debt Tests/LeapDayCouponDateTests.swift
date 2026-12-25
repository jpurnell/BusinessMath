import Testing
import Foundation
@testable import BusinessMath

/// Coupon dates around 29 February, written out by hand, so a platform's date arithmetic cannot pass
/// for the rule.
///
/// On CI's macOS 26.7.3 (`macos-26`, run 51785742068), `Calendar.date(byAdding: .month, value:to:)`
/// answered 1 March 2026 for 29 February 2032 less 72 months (rolling over instead of clamping to
/// 28 February) and 28 February 2024 for 31 August 2030 less 78 months (clamping to a common year's
/// February in a leap year); macOS 27.2 answered 28 and 29 February, so the suite passed locally and
/// failed there, 18 issues. ``CouponRollRule/date(from:periods:stepMonths:)`` now computes the target
/// year, month and day as integers and asks Foundation only to build the date, and these expectations
/// do not come from any calendar: every date below is typed in.
@Suite("Coupon dates around 29 February, independent of the platform's date arithmetic")
struct LeapDayCouponDateTests {

	static let calendar: Calendar = {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone.current
		return calendar
	}()

	struct MissingDate: Error {}

	/// A date from an astronomical year (1 BCE is 0), month and day.
	static func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
		guard let value = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { throw MissingDate() }
		return value
	}

	/// "YYYY-MM-DD" with the astronomical year.
	static func text(_ date: Date?) -> String {
		guard let date else { return "nil" }
		let parts = calendar.astronomicalComponents([.year, .month, .day], from: date)
		let month = (parts.month ?? 0) < 10 ? "0\(parts.month ?? 0)" : "\(parts.month ?? 0)"
		let day = (parts.day ?? 0) < 10 ? "0\(parts.day ?? 0)" : "\(parts.day ?? 0)"
		return "\(parts.year ?? 0)-\(month)-\(day)"
	}

	static func grid(_ rule: CouponRollRule, _ anchor: Date, _ periods: [Int], step: Int) -> [String] {
		periods.map { text(rule.date(from: anchor, periods: $0, stepMonths: step)) }
	}

	@Test("The two dates CI's macOS got wrong")
	func theCIFailures() throws {
		for rule in CouponRollRule.allCases {
			let leapMaturity = try Self.date(2032, 2, 29)
			let augustMaturity = try Self.date(2030, 8, 31)
			#expect(Self.text(rule.date(from: leapMaturity, periods: -6, stepMonths: 12)) == "2026-02-28", "\(rule)")
			#expect(Self.text(rule.date(from: augustMaturity, periods: -13, stepMonths: 6)) == "2024-02-29", "\(rule)")
		}
	}

	@Test("A 29 February 2032 maturity, annual: the 28th in common years, the 29th in leap years")
	func leapMaturityAnnual() throws {
		let anchor = try Self.date(2032, 2, 29)
		let expected = ["2031-02-28", "2030-02-28", "2029-02-28", "2028-02-29", "2027-02-28", "2026-02-28", "2024-02-29"]
		for rule in CouponRollRule.allCases {
			#expect(Self.grid(rule, anchor, [-1, -2, -3, -4, -5, -6, -8], step: 12) == expected, "\(rule)")
		}
	}

	@Test("A 29 February 2032 maturity, semiannual")
	func leapMaturitySemiannual() throws {
		let anchor = try Self.date(2032, 2, 29)
		let periods = [-1, -2, -3, -4, -7, -8, -12]
		#expect(Self.grid(.anchorDay, anchor, periods, step: 6)
				== ["2031-08-29", "2031-02-28", "2030-08-29", "2030-02-28", "2028-08-29", "2028-02-29", "2026-02-28"])
		#expect(Self.grid(.endOfMonth, anchor, periods, step: 6)
				== ["2031-08-31", "2031-02-28", "2030-08-31", "2030-02-28", "2028-08-31", "2028-02-29", "2026-02-28"])
	}

	@Test("A 29 February 2032 maturity, quarterly")
	func leapMaturityQuarterly() throws {
		let anchor = try Self.date(2032, 2, 29)
		let periods = [-1, -2, -3, -4, -16]
		#expect(Self.grid(.anchorDay, anchor, periods, step: 3)
				== ["2031-11-29", "2031-08-29", "2031-05-29", "2031-02-28", "2028-02-29"])
		#expect(Self.grid(.endOfMonth, anchor, periods, step: 3)
				== ["2031-11-30", "2031-08-31", "2031-05-31", "2031-02-28", "2028-02-29"])
	}

	@Test("A 29 February 2032 maturity, monthly")
	func leapMaturityMonthly() throws {
		let anchor = try Self.date(2032, 2, 29)
		let periods = [-1, -2, -3, -12, -24, -48]
		#expect(Self.grid(.anchorDay, anchor, periods, step: 1)
				== ["2032-01-29", "2031-12-29", "2031-11-29", "2031-02-28", "2030-02-28", "2028-02-29"])
		#expect(Self.grid(.endOfMonth, anchor, periods, step: 1)
				== ["2032-01-31", "2031-12-31", "2031-11-30", "2031-02-28", "2030-02-28", "2028-02-29"])
	}

	@Test("Forward from 29 February 2028, annual")
	func leapAnchorForward() throws {
		let anchor = try Self.date(2028, 2, 29)
		for rule in CouponRollRule.allCases {
			#expect(Self.grid(rule, anchor, [1, 2, 3, 4], step: 12) == ["2029-02-28", "2030-02-28", "2031-02-28", "2032-02-29"], "\(rule)")
		}
	}

	@Test("Control: a 28 February 2030 maturity, a common year's month end")
	func commonFebruaryControl() throws {
		let anchor = try Self.date(2030, 2, 28)
		#expect(Self.grid(.anchorDay, anchor, [-1, -2, -12], step: 6) == ["2029-08-28", "2029-02-28", "2024-02-28"])
		#expect(Self.grid(.endOfMonth, anchor, [-1, -2, -12], step: 6) == ["2029-08-31", "2029-02-28", "2024-02-29"])
		#expect(Self.grid(.anchorDay, anchor, [-2], step: 12) == ["2028-02-28"])
		#expect(Self.grid(.endOfMonth, anchor, [-2], step: 12) == ["2028-02-29"])
	}

	@Test("Control: a 31 March 2030 maturity clamps the same under both rules")
	func marchControl() throws {
		let anchor = try Self.date(2030, 3, 31)
		for rule in CouponRollRule.allCases {
			#expect(Self.grid(rule, anchor, [-1, -13], step: 6) == ["2029-09-30", "2023-09-30"], "\(rule)")
			#expect(Self.grid(rule, anchor, [-1, -73], step: 1) == ["2030-02-28", "2024-02-29"], "\(rule)")
		}
	}

	@Test("The grid's dates for a 29 February 2032 maturity, through CouponPeriod and Bond")
	func throughTheInstruments() throws {
		let maturity = try Self.date(2032, 2, 29)
		for rule in CouponRollRule.allCases {
			let period = try CouponPeriod<Double>(settlement: try Self.date(2026, 6, 15), maturity: maturity,
												  frequency: .annual, basis: .actualActual, rollRule: rule)
			let observed: [String] = [Self.text(period.previousCouponDate), Self.text(period.nextCouponDate)]
			#expect(observed == ["2026-02-28", "2027-02-28"], "\(rule)")
			#expect(period.couponsRemaining == 6, "\(rule)")
			let bond = try Bond<Double>(faceValue: 1_000, couponRate: 0.05, maturityDate: maturity,
										paymentFrequency: .annual, issueDate: try Self.date(2024, 2, 29), rollRule: rule)
			let coupons: [String] = bond.cashFlowSchedule(asOf: try Self.date(2024, 2, 29))
				.filter { $0.type == .coupon }.map { Self.text($0.date) }
			#expect(coupons == ["2025-02-28", "2026-02-28", "2027-02-28", "2028-02-29",
								"2029-02-28", "2030-02-28", "2031-02-28", "2032-02-29"], "\(rule)")
		}
	}

	@Test("Across year 0: 31 January 1 CE less a month is 31 December 1 BCE")
	func acrossYearZero() throws {
		let anchor = try Self.date(1, 1, 31)
		for rule in CouponRollRule.allCases {
			#expect(Self.text(rule.date(from: anchor, periods: -1, stepMonths: 1)) == "0-12-31", "\(rule)")
			#expect(Self.text(rule.date(from: anchor, periods: -13, stepMonths: 1)) == "-1-12-31", "\(rule)")
		}
		// 1 BCE (year 0) is a Julian leap year, so 29 February 0 exists; a year on it is 28 February 1 CE.
		let leapZero = try Self.date(0, 2, 29)
		for rule in CouponRollRule.allCases {
			#expect(Self.text(rule.date(from: leapZero, periods: 1, stepMonths: 12)) == "1-02-28", "\(rule)")
		}
	}

	@Test("The leap rule: Julian before 1582, Gregorian from 1582")
	func leapRule() {
		let leap: [Int] = [2000, 2024, 2400, 1600, 1500, 1200, 0, -4]
		let common: [Int] = [1900, 2100, 2023, 1582, 1700, -1]
		for year in leap { #expect(CouponRollRule.isLeapYear(year), "\(year)") }
		for year in common { #expect(!CouponRollRule.isLeapYear(year), "\(year)") }
		let lengths: [Int] = (1...12).map { CouponRollRule.daysInMonth(year: 2024, month: $0) }
		#expect(lengths == [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31])
		#expect(CouponRollRule.daysInMonth(year: 2100, month: 2) == 28)
	}
}
