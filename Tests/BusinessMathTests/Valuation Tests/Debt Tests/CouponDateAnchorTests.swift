import Testing
import Foundation
import Numerics
@testable import BusinessMath

/// Coupon dates are counted from one anchor, never from the previous result, under a stated roll rule.
///
/// Every schedule walk added months to the date it had just produced, so the day of the month could
/// only fall: a bond issued on 31 January paid on the 29th from February on (29 February, then 29 March,
/// 29 April, ...) and its last coupon fell two days before maturity. Measured on the code before this
/// suite (`bondprobe drift`, arm64 macOS and x86_64 Linux, Swift 6.4.3; the dates identical, one price an
/// ulp apart): `Bond` and `AmortizingBond` from 31 January, 30 January, 29 January, 31 August, 30 November
/// and 29 February all drifted (from 29 February 2024 annually, 2028 and 2032 paid on the 28th);
/// `CouponPeriod` with a maturity of 31 March 2030 put the previous coupon on 30 March 2024, and one of
/// 31 August 2030 on 28 February 2024 with the next on 28 August; `accruedInterest` on actual/actual summed
/// over a drifted grid.
///
/// The rule now: coupon `k` is the anchor moved `k` steps of months in one move (maturity for `Bond`,
/// `AmortizingBond` and `CouponPeriod`, generated backward; the first interest date for `accruedInterest`),
/// with the day set by ``CouponRollRule``. Every expectation below is written out by hand for both rules,
/// and the default-argument tests read the expected value for whichever rule is the default, so changing
/// ``CouponRollRule/standard`` needs only `standardRule`'s pin changed here. The Excel oracle for the default
/// is `ExcelCouponDateTests`.
@Suite("Coupon dates are anchored, under either roll rule")
struct CouponDateAnchorTests {

	static let calendar: Calendar = {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone.current
		return calendar
	}()

	struct MissingDate: Error {}

	static func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
		guard let value = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { throw MissingDate() }
		return value
	}

	static func text(_ date: Date) -> String {
		let parts = calendar.dateComponents([.year, .month, .day], from: date)
		let month = (parts.month ?? 0) < 10 ? "0\(parts.month ?? 0)" : "\(parts.month ?? 0)"
		let day = (parts.day ?? 0) < 10 ? "0\(parts.day ?? 0)" : "\(parts.day ?? 0)"
		return "\(parts.year ?? 0)-\(month)-\(day)"
	}

	/// A bond schedule and its coupon dates under each rule.
	struct Schedule {
		let name: String
		let issue: Date
		let maturity: Date
		let frequency: PaymentFrequency
		let anchorDay: [String]
		let endOfMonth: [String]

		func expected(_ rule: CouponRollRule) -> [String] {
			switch rule {
			case .anchorDay: return anchorDay
			case .endOfMonth: return endOfMonth
			}
		}
	}

	static func schedules() throws -> [Schedule] {
		let monthlyFrom31January = ["2024-02-29", "2024-03-31", "2024-04-30", "2024-05-31", "2024-06-30", "2024-07-31",
									"2024-08-31", "2024-09-30", "2024-10-31", "2024-11-30", "2024-12-31", "2025-01-31"]
		let semiannualFrom31August = ["2024-02-29", "2024-08-31", "2025-02-28", "2025-08-31", "2026-02-28", "2026-08-31"]
		let annualFrom29February = ["2025-02-28", "2026-02-28", "2027-02-28", "2028-02-29",
									"2029-02-28", "2030-02-28", "2031-02-28", "2032-02-29"]
		let quantLibBackward = ["1996-08-31", "1997-02-28", "1997-08-31"]
		return [
			Schedule(name: "monthly to 31 January", issue: try date(2024, 1, 31), maturity: try date(2025, 1, 31),
					 frequency: .monthly, anchorDay: monthlyFrom31January, endOfMonth: monthlyFrom31January),
			Schedule(name: "semiannual to 31 August (29 February in a leap year)", issue: try date(2023, 8, 31),
					 maturity: try date(2026, 8, 31), frequency: .semiAnnual,
					 anchorDay: semiannualFrom31August, endOfMonth: semiannualFrom31August),
			Schedule(name: "quarterly to 30 November", issue: try date(2023, 11, 30), maturity: try date(2025, 11, 30),
					 frequency: .quarterly,
					 anchorDay: ["2024-02-29", "2024-05-30", "2024-08-30", "2024-11-30",
								 "2025-02-28", "2025-05-30", "2025-08-30", "2025-11-30"],
					 endOfMonth: ["2024-02-29", "2024-05-31", "2024-08-31", "2024-11-30",
								  "2025-02-28", "2025-05-31", "2025-08-31", "2025-11-30"]),
			Schedule(name: "monthly to 30 July (not a month end)", issue: try date(2024, 1, 30), maturity: try date(2024, 7, 30),
					 frequency: .monthly,
					 anchorDay: ["2024-02-29", "2024-03-30", "2024-04-30", "2024-05-30", "2024-06-30", "2024-07-30"],
					 endOfMonth: ["2024-02-29", "2024-03-30", "2024-04-30", "2024-05-30", "2024-06-30", "2024-07-30"]),
			Schedule(name: "monthly to 29 July 2023", issue: try date(2023, 1, 29), maturity: try date(2023, 7, 29),
					 frequency: .monthly,
					 anchorDay: ["2023-02-28", "2023-03-29", "2023-04-29", "2023-05-29", "2023-06-29", "2023-07-29"],
					 endOfMonth: ["2023-02-28", "2023-03-29", "2023-04-29", "2023-05-29", "2023-06-29", "2023-07-29"]),
			Schedule(name: "annual to 29 February 2032", issue: try date(2024, 2, 29), maturity: try date(2032, 2, 29),
					 frequency: .annual, anchorDay: annualFrom29February, endOfMonth: annualFrom29February),
			Schedule(name: "semiannual to 30 September", issue: try date(2024, 9, 30), maturity: try date(2026, 9, 30),
					 frequency: .semiAnnual,
					 anchorDay: ["2025-03-30", "2025-09-30", "2026-03-30", "2026-09-30"],
					 endOfMonth: ["2025-03-31", "2025-09-30", "2026-03-31", "2026-09-30"]),
			Schedule(name: "semiannual to 28 February 2027 (a common year)", issue: try date(2025, 2, 28),
					 maturity: try date(2027, 2, 28), frequency: .semiAnnual,
					 anchorDay: ["2025-08-28", "2026-02-28", "2026-08-28", "2027-02-28"],
					 endOfMonth: ["2025-08-31", "2026-02-28", "2026-08-31", "2027-02-28"]),
			Schedule(name: "semiannual to 30 November", issue: try date(2024, 11, 30), maturity: try date(2026, 11, 30),
					 frequency: .semiAnnual,
					 anchorDay: ["2025-05-30", "2025-11-30", "2026-05-30", "2026-11-30"],
					 endOfMonth: ["2025-05-31", "2025-11-30", "2026-05-31", "2026-11-30"]),
			Schedule(name: "semiannual 28 February 2019 to 2023 (QuantLib's shape, unadjusted)", issue: try date(2019, 2, 28),
					 maturity: try date(2023, 2, 28), frequency: .semiAnnual,
					 anchorDay: ["2019-08-28", "2020-02-28", "2020-08-28", "2021-02-28",
								 "2021-08-28", "2022-02-28", "2022-08-28", "2023-02-28"],
					 endOfMonth: ["2019-08-31", "2020-02-29", "2020-08-31", "2021-02-28",
								  "2021-08-31", "2022-02-28", "2022-08-31", "2023-02-28"]),
			Schedule(name: "short first coupon, 15 January 2024 to 30 September 2025", issue: try date(2024, 1, 15),
					 maturity: try date(2025, 9, 30), frequency: .semiAnnual,
					 anchorDay: ["2024-03-30", "2024-09-30", "2025-03-30", "2025-09-30"],
					 endOfMonth: ["2024-03-31", "2024-09-30", "2025-03-31", "2025-09-30"]),
			// QuantLib test-suite/schedule.cpp, testBackwardDatesWithEomAdjustment: 22 Aug 1996 to 31 Aug 1997,
			// 6 months, Unadjusted, backwards, endOfMonth: 22 Aug 1996, 31 Aug 1996, 28 Feb 1997, 31 Aug 1997.
			Schedule(name: "QuantLib backward with a 9-day first period", issue: try date(1996, 8, 22),
					 maturity: try date(1997, 8, 31), frequency: .semiAnnual,
					 anchorDay: quantLibBackward, endOfMonth: quantLibBackward),
			Schedule(name: "a span shorter than one period", issue: try date(2024, 1, 1), maturity: try date(2024, 3, 1),
					 frequency: .semiAnnual, anchorDay: ["2024-03-01"], endOfMonth: ["2024-03-01"])
		]
	}

	static func coupons<B: BondLike>(_ bond: B, asOf: Date) -> [String] {
		bond.cashFlowSchedule(asOf: asOf).filter { $0.type == .coupon }.map { text($0.date) }
	}

	@Test("Bond and AmortizingBond coupons, backward from maturity, under each rule", arguments: CouponRollRule.allCases)
	func bondSchedules(rule: CouponRollRule) throws {
		for schedule in try Self.schedules() {
			let bond = try Bond<Double>(faceValue: 1_000, couponRate: 0.06, maturityDate: schedule.maturity,
										paymentFrequency: schedule.frequency, issueDate: schedule.issue, rollRule: rule)
			let amortizing = try AmortizingBond<Double>(
				faceValue: 1_000, couponRate: 0.06, maturityDate: schedule.maturity, paymentFrequency: schedule.frequency,
				issueDate: schedule.issue,
				amortizationSchedule: [AmortizationPayment(date: schedule.maturity, principalAmount: 1_000)], rollRule: rule)
			let expected = schedule.expected(rule)
			let bondCoupons = Self.coupons(bond, asOf: schedule.issue)
			let amortizingCoupons = Self.coupons(amortizing, asOf: schedule.issue)
			#expect(bondCoupons == expected, "Bond \(schedule.name), \(rule): \(bondCoupons)")
			#expect(amortizingCoupons == expected, "AmortizingBond \(schedule.name), \(rule): \(amortizingCoupons)")
			#expect(bond.rollRule == rule)
			#expect(amortizing.rollRule == rule)
		}
	}

	/// The owner's decision of 2026-12-24, after measuring Excel's COUPPCD and COUPNCD: the end-of-month
	/// rule is the default for every schedule. Pinned so a change to it is deliberate.
	@Test("The standard rule is endOfMonth")
	func standardRule() {
		#expect(CouponRollRule.standard == .endOfMonth)
	}

	@Test("A bond built without a rule uses CouponRollRule.standard")
	func bondDefaultRule() throws {
		for schedule in try Self.schedules() {
			let bond = try Bond<Double>(faceValue: 1_000, couponRate: 0.06, maturityDate: schedule.maturity,
										paymentFrequency: schedule.frequency, issueDate: schedule.issue)
			let amortizing = try AmortizingBond<Double>(
				faceValue: 1_000, couponRate: 0.06, maturityDate: schedule.maturity, paymentFrequency: schedule.frequency,
				issueDate: schedule.issue,
				amortizationSchedule: [AmortizationPayment(date: schedule.maturity, principalAmount: 1_000)])
			#expect(Self.coupons(bond, asOf: schedule.issue) == schedule.expected(CouponRollRule.standard), "Bond \(schedule.name)")
			#expect(Self.coupons(amortizing, asOf: schedule.issue) == schedule.expected(CouponRollRule.standard),
					"AmortizingBond \(schedule.name)")
		}
	}

	/// The short first period pays a whole coupon, as every coupon in the old walks did: the amount is
	/// `face × rate / frequency` whatever the period's length. Stated, not endorsed; see the CHANGELOG.
	@Test("The short first coupon pays the same amount as the others", arguments: CouponRollRule.allCases)
	func shortFirstCouponAmount(rule: CouponRollRule) throws {
		let issue = try Self.date(2024, 1, 15)
		let bond = try Bond<Double>(faceValue: 1_000, couponRate: 0.05, maturityDate: try Self.date(2025, 9, 30),
									paymentFrequency: .semiAnnual, issueDate: issue, rollRule: rule)
		let flows = bond.cashFlowSchedule(asOf: issue)
		let amounts: [UInt64] = flows.filter { $0.type == .coupon }.map { $0.amount.bitPattern }
		let whole: Double = 25
		#expect(amounts == [UInt64](repeating: whole.bitPattern, count: 4), "\(flows.map { $0.amount })")
		let principal: [UInt64] = flows.filter { $0.type == .principal }.map { $0.amount.bitPattern }
		let face: Double = 1_000
		#expect(principal == [face.bitPattern])
	}

	@Test("A callable bond takes its coupon dates from its bond's rule", arguments: CouponRollRule.allCases)
	func callableFollowsBond(rule: CouponRollRule) throws {
		let issue = try Self.date(2024, 9, 30)
		let bond = try Bond<Double>(faceValue: 1_000, couponRate: 0.06, maturityDate: try Self.date(2026, 9, 30),
									paymentFrequency: .semiAnnual, issueDate: issue, rollRule: rule)
		let callable = try CallableBond(bond: bond, callSchedule: [])
		#expect(callable.bond.rollRule == rule)
		#expect(Self.coupons(callable.bond, asOf: issue) == (rule == .anchorDay
			? ["2025-03-30", "2025-09-30", "2026-03-30", "2026-09-30"]
			: ["2025-03-31", "2025-09-30", "2026-03-31", "2026-09-30"]))
	}

	// MARK: - The date function itself, forward, against QuantLib's own tests

	static func grid(_ rule: CouponRollRule, from anchor: Date, periods: ClosedRange<Int>, stepMonths: Int) -> [String] {
		periods.map { rule.date(from: anchor, periods: $0, stepMonths: stepMonths).map(text) ?? "nil" }
	}

	/// QuantLib test-suite/schedule.cpp, testEomAdjustment, schedule s1: 29 Feb 2024 for one year, monthly,
	/// Unadjusted, endOfMonth. Fetched 2026-12-24.
	@Test("Monthly from 29 February 2024 matches QuantLib's testEomAdjustment")
	func quantLibMonthlyFromLeapDay() throws {
		let anchor = try Self.date(2024, 2, 29)
		let quantLib = ["2024-02-29", "2024-03-31", "2024-04-30", "2024-05-31", "2024-06-30", "2024-07-31", "2024-08-31",
						"2024-09-30", "2024-10-31", "2024-11-30", "2024-12-31", "2025-01-31", "2025-02-28"]
		let anchorDay = ["2024-02-29", "2024-03-29", "2024-04-29", "2024-05-29", "2024-06-29", "2024-07-29", "2024-08-29",
						 "2024-09-29", "2024-10-29", "2024-11-29", "2024-12-29", "2025-01-29", "2025-02-28"]
		#expect(Self.grid(.endOfMonth, from: anchor, periods: 0...12, stepMonths: 1) == quantLib)
		#expect(Self.grid(.anchorDay, from: anchor, periods: 0...12, stepMonths: 1) == anchorDay)
	}

	/// QuantLib testForwardDatesWithEomAdjustment: 31 Aug 1996 to 15 Sep 1997, 6 months, Unadjusted, forwards,
	/// endOfMonth: 31 Aug 1996, 28 Feb 1997, 31 Aug 1997, then the termination date. The grid is the first three.
	@Test("Forward from 31 August 1996 matches QuantLib's testForwardDatesWithEomAdjustment", arguments: CouponRollRule.allCases)
	func quantLibForward(rule: CouponRollRule) throws {
		let grid = Self.grid(rule, from: try Self.date(1996, 8, 31), periods: 0...2, stepMonths: 6)
		#expect(grid == ["1996-08-31", "1997-02-28", "1997-08-31"])
	}

	/// 28 Feb 2019 to 28 Feb 2023 semiannual, forwards. With a business-day calendar QuantLib rolls the month
	/// ends that fall on weekends (29 Feb 2020 and 31 Aug 2019 were Saturdays); unadjusted, the end-of-month rule
	/// gives every month's last day, and anchorDay gives the 28th.
	@Test("Forward from 28 February 2019, both rules")
	func quantLibForward2019() throws {
		let anchor = try Self.date(2019, 2, 28)
		#expect(Self.grid(.endOfMonth, from: anchor, periods: 0...8, stepMonths: 6)
				== ["2019-02-28", "2019-08-31", "2020-02-29", "2020-08-31", "2021-02-28",
					"2021-08-31", "2022-02-28", "2022-08-31", "2023-02-28"])
		#expect(Self.grid(.anchorDay, from: anchor, periods: 0...8, stepMonths: 6)
				== ["2019-02-28", "2019-08-28", "2020-02-28", "2020-08-28", "2021-02-28",
					"2021-08-28", "2022-02-28", "2022-08-28", "2023-02-28"])
	}

	@Test("A time of day on the anchor is kept on every date", arguments: CouponRollRule.allCases)
	func timeOfDayKept(rule: CouponRollRule) throws {
		let anchor = try Self.date(2024, 9, 30).addingTimeInterval(13 * 3_600 + 25 * 60)
		for periods in [-3, -1, 1, 5] {
			let moved = try #require(rule.date(from: anchor, periods: periods, stepMonths: 6))
			let parts = Self.calendar.dateComponents([.hour, .minute, .second], from: moved)
			#expect([parts.hour, parts.minute, parts.second] == [13, 25, 0], "\(rule) \(periods): \(moved)")
		}
	}

	// MARK: - The spreadsheet grid

	struct PeriodCase {
		let maturity: Date
		let anchorDay: (String, String, Int)
		let endOfMonth: (String, String, Int)

		func expected(_ rule: CouponRollRule) -> [String] {
			let value = rule == .anchorDay ? anchorDay : endOfMonth
			return [value.0, value.1, "\(value.2)"]
		}
	}

	/// Settlement 15 June 2024, semiannual: (maturity, previous, next, coupons remaining) for each rule.
	static func periodCases() throws -> [PeriodCase] {
		[
			PeriodCase(maturity: try date(2030, 3, 31), anchorDay: ("2024-03-31", "2024-09-30", 12),
					   endOfMonth: ("2024-03-31", "2024-09-30", 12)),
			PeriodCase(maturity: try date(2030, 8, 31), anchorDay: ("2024-02-29", "2024-08-31", 13),
					   endOfMonth: ("2024-02-29", "2024-08-31", 13)),
			PeriodCase(maturity: try date(2029, 11, 30), anchorDay: ("2024-05-30", "2024-11-30", 11),
					   endOfMonth: ("2024-05-31", "2024-11-30", 11)),
			PeriodCase(maturity: try date(2030, 9, 30), anchorDay: ("2024-03-30", "2024-09-30", 13),
					   endOfMonth: ("2024-03-31", "2024-09-30", 13)),
			PeriodCase(maturity: try date(2030, 2, 28), anchorDay: ("2024-02-28", "2024-08-28", 12),
					   endOfMonth: ("2024-02-29", "2024-08-31", 12)),
			PeriodCase(maturity: try date(2029, 6, 15), anchorDay: ("2024-06-15", "2024-12-15", 10),
					   endOfMonth: ("2024-06-15", "2024-12-15", 10))
		]
	}

	static func observed(_ period: CouponPeriod<Double>) -> [String] {
		[text(period.previousCouponDate), text(period.nextCouponDate), "\(period.couponsRemaining)"]
	}

	@Test("The spreadsheet coupon grid under each rule", arguments: CouponRollRule.allCases)
	func couponPeriods(rule: CouponRollRule) throws {
		let settlement = try Self.date(2024, 6, 15)
		for item in try Self.periodCases() {
			let period = try CouponPeriod<Double>(settlement: settlement, maturity: item.maturity,
												  frequency: .semiAnnual, basis: .actualActual, rollRule: rule)
			#expect(Self.observed(period) == item.expected(rule), "maturity \(Self.text(item.maturity)), \(rule)")
		}
	}

	@Test("The spreadsheet grid's default is CouponRollRule.standard")
	func couponPeriodDefault() throws {
		let settlement = try Self.date(2024, 6, 15)
		for item in try Self.periodCases() {
			let period = try CouponPeriod<Double>(settlement: settlement, maturity: item.maturity,
												  frequency: .semiAnnual, basis: .actualActual)
			#expect(Self.observed(period) == item.expected(CouponRollRule.standard),
					"maturity \(Self.text(item.maturity))")
		}
	}

	// MARK: - ACCRINT

	/// Issue 15 February 2023, settlement 15 March 2025, semiannual, actual/actual, 5% on 1,000: 25 a period.
	///
	/// First interest 31 August 2024, both rules: grid 31 Aug 2022, 28 Feb 2023, 31 Aug 2023, 29 Feb 2024,
	/// 31 Aug 2024, 28 Feb 2025, 31 Aug 2025: 13 of 181 days, four whole periods, 15 of 184.
	///
	/// First interest 30 September 2024. anchorDay: 30 Sep 2022, 30 Mar 2023, 30 Sep 2023, 30 Mar 2024,
	/// 30 Sep 2024, 30 Mar 2025: 43 of 181 days, three whole periods, 166 of 181. endOfMonth: 30 Sep 2022,
	/// 31 Mar 2023, 30 Sep 2023, 31 Mar 2024, 30 Sep 2024, 31 Mar 2025: 44 of 182, three whole, 166 of 182.
	static func accrued(first: Double, whole: Int, last: Double) -> Double {
		var fraction: Double = 0
		fraction += first
		for _ in 0..<whole { fraction += 1 }
		fraction += last
		let couponRate: Double = 0.05 / 2
		let perPeriod: Double = 1_000 * couponRate
		return perPeriod * fraction
	}

	static func accruedExpected(firstInterestDay: Int, rule: CouponRollRule) -> Double {
		if firstInterestDay == 31 { return accrued(first: 13.0 / 181.0, whole: 4, last: 15.0 / 184.0) }
		switch rule {
		case .anchorDay: return accrued(first: 43.0 / 181.0, whole: 3, last: 166.0 / 181.0)
		case .endOfMonth: return accrued(first: 44.0 / 182.0, whole: 3, last: 166.0 / 182.0)
		}
	}

	static func accruedObserved(firstInterest: Date, rule: CouponRollRule?) throws -> Double {
		let issue = try date(2023, 2, 15)
		let settlement = try date(2025, 3, 15)
		guard let rule else {
			return try accruedInterest(issue: issue, firstInterest: firstInterest, settlement: settlement, rate: 0.05,
									   par: 1_000, frequency: .semiAnnual, basis: .actualActual)
		}
		return try accruedInterest(issue: issue, firstInterest: firstInterest, settlement: settlement, rate: 0.05,
								   par: 1_000, frequency: .semiAnnual, basis: .actualActual, rollRule: rule)
	}

	@Test("ACCRINT's quasi-coupon grid under each rule, to the bit", arguments: CouponRollRule.allCases)
	func accruedInterestGrid(rule: CouponRollRule) throws {
		for (year, month, day) in [(2024, 8, 31), (2024, 9, 30)] {
			let observed = try Self.accruedObserved(firstInterest: try Self.date(year, month, day), rule: rule)
			let expected = Self.accruedExpected(firstInterestDay: day, rule: rule)
			#expect(observed.bitPattern == expected.bitPattern, "first interest day \(day), \(rule): \(observed) vs \(expected)")
		}
	}

	@Test("ACCRINT's default is CouponRollRule.standard")
	func accruedInterestDefault() throws {
		let observed = try Self.accruedObserved(firstInterest: try Self.date(2024, 9, 30), rule: nil)
		let expected = Self.accruedExpected(firstInterestDay: 30, rule: CouponRollRule.standard)
		#expect(observed.bitPattern == expected.bitPattern, "\(observed) vs \(expected)")
	}

	// MARK: - PRICE, DURATION, MDURATION and YIELD on the grid

	/// Settlement 30 March 2024, maturity 30 September 2024, semiannual, actual/actual, 5% coupon, 6% yield.
	///
	/// anchorDay: settlement is a coupon date, so A = 0, DSC = E = 184 and N = 1: the price is 102.5 / 1.03.
	/// endOfMonth: the previous coupon is 30 Sep 2023 and the next 31 Mar 2024, a day after settlement:
	/// E = 183, A = 182, DSC = 1, N = 2.
	static func priceExpected(_ rule: CouponRollRule) -> Double {
		let coupon: Double = 100 * 0.05 / 2
		let growth: Double = 1 + 0.06 / 2
		switch rule {
		case .anchorDay:
			let unexpired: Double = 184.0 / 184.0
			var total: Double = coupon / Double.pow(growth, 0 + unexpired)
			total += 100 / Double.pow(growth, 0 + unexpired)
			let accrued: Double = coupon * (0.0 / 184.0)
			return total - accrued
		case .endOfMonth:
			let unexpired: Double = 1.0 / 183.0
			var total: Double = coupon / Double.pow(growth, 0 + unexpired)
			total += coupon / Double.pow(growth, 1 + unexpired)
			total += 100 / Double.pow(growth, 1 + unexpired)
			let accrued: Double = coupon * (182.0 / 183.0)
			return total - accrued
		}
	}

	static func priceObserved(_ rule: CouponRollRule?) throws -> Double {
		let settlement = try date(2024, 3, 30)
		let maturity = try date(2024, 9, 30)
		guard let rule else {
			return try bondPrice(settlement: settlement, maturity: maturity, rate: 0.05, yield: 0.06,
								 frequency: .semiAnnual, basis: .actualActual)
		}
		return try bondPrice(settlement: settlement, maturity: maturity, rate: 0.05, yield: 0.06,
							 frequency: .semiAnnual, basis: .actualActual, rollRule: rule)
	}

	@Test("PRICE on the grid of each rule, to the bit", arguments: CouponRollRule.allCases)
	func bondPriceGrid(rule: CouponRollRule) throws {
		let observed = try Self.priceObserved(rule)
		let expected = Self.priceExpected(rule)
		#expect(observed.bitPattern == expected.bitPattern, "\(rule): \(observed) vs \(expected)")
	}

	@Test("PRICE's default is CouponRollRule.standard")
	func bondPriceDefault() throws {
		let observed = try Self.priceObserved(nil)
		let expected = Self.priceExpected(CouponRollRule.standard)
		#expect(observed.bitPattern == expected.bitPattern, "\(observed) vs \(expected)")
	}

	/// The same bond. anchorDay: one flow, one period away, so DURATION is exactly half a year. endOfMonth:
	/// flows at 1/183 and 1 + 1/183 periods.
	static func durationExpected(_ rule: CouponRollRule) -> Double {
		let growth: Double = 1 + 0.06 / 2
		switch rule {
		case .anchorDay:
			return 0.5
		case .endOfMonth:
			let unexpired: Double = 1.0 / 183.0
			let near: Double = 0 + unexpired
			let far: Double = 1 + unexpired
			let first: Double = 2.5 / Double.pow(growth, near)
			let second: Double = 102.5 / Double.pow(growth, far)
			var present: Double = 0
			var weighted: Double = 0
			present += first
			weighted += first * near
			present += second
			weighted += second * far
			let inPeriods: Double = weighted / present
			return inPeriods / 2
		}
	}

	@Test("DURATION and MDURATION follow the rule they are given", arguments: CouponRollRule.allCases)
	func durations(rule: CouponRollRule) throws {
		let settlement = try Self.date(2024, 3, 30)
		let maturity = try Self.date(2024, 9, 30)
		let duration: Double = try bondDuration(settlement: settlement, maturity: maturity, rate: 0.05, yield: 0.06,
												frequency: .semiAnnual, basis: .actualActual, rollRule: rule)
		let modified: Double = try bondModifiedDuration(settlement: settlement, maturity: maturity, rate: 0.05, yield: 0.06,
														frequency: .semiAnnual, basis: .actualActual, rollRule: rule)
		let expected = Self.durationExpected(rule)
		let growth: Double = 1 + 0.06 / 2
		let expectedModified: Double = expected / growth
		#expect(duration.bitPattern == expected.bitPattern, "\(rule): \(duration) vs \(expected)")
		#expect(modified.bitPattern == expectedModified.bitPattern, "\(rule): \(modified) vs \(expectedModified)")
	}

	/// YIELD inverts PRICE on the same grid. Both bounds are measured (see the note at the assertions); a
	/// yield found on the other rule's grid is far outside the first.
	@Test("YIELD inverts PRICE on the grid of the rule it is given", arguments: CouponRollRule.allCases)
	func yieldRoundTrip(rule: CouponRollRule) throws {
		let settlement = try Self.date(2024, 3, 30)
		let maturity = try Self.date(2024, 9, 30)
		let price = Self.priceExpected(rule)
		let recovered: Double = try bondYield(settlement: settlement, maturity: maturity, rate: 0.05, price: price,
											  frequency: .semiAnnual, basis: .actualActual, rollRule: rule)
		let other: CouponRollRule = rule == .anchorDay ? .endOfMonth : .anchorDay
		let crossed: Double = try bondYield(settlement: settlement, maturity: maturity, rate: 0.05, price: price,
											frequency: .semiAnnual, basis: .actualActual, rollRule: other)
		let error: Double = abs(recovered - 0.06)
		let crossedError: Double = abs(crossed - 0.06)
		// Measured 2026-12-24, arm64 macOS, Swift 6.4.3: the round trip misses 0.06 by 1.5959e-16 under both
		// rules. The same price read on the other rule's grid misses by 5.828e-5 and 5.796e-5, about 3.6e11 times as far.
		#expect(error <= 1.6e-16, "\(rule): \(recovered) error \(error)")
		#expect(crossedError > 5e-5, "\(rule) price read on \(other): \(crossed)")
	}
}
