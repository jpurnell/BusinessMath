import Testing
import Foundation
@testable import BusinessMath

/// Years before the common era, and the Julian years before 15 October 1582.
///
/// `Period`'s constructors already read a year astronomically, as Foundation's Gregorian calendar does
/// for a year with no era: `Period.year(0)` is 1 BCE and `Period.year(-1)` is 2 BCE. Everything that read
/// the year *back* asked the calendar for `.year` alone, which is counted within the era: 1 for both 1 BCE
/// and 1 CE, and **decreasing** through time before the common era. Measured on the code before this
/// suite (`bondprobe`, arm64 macOS and x86_64 Linux, Swift 6.4.3, identical):
///
/// - Labels: `Period.year(0)` and `Period.year(1)` were both `"1"`; `Period.year(-1)` was `"2"`, the label
///   of 2 CE; `Period.day` of 4713-01-01 BCE was `"4713-01-01"`, the label of 4713 CE. `Period.year(-1).year`
///   was 2.
/// - Periods rebuilt from a year: the months, quarters and halves of `Period.year(-1)` were those of
///   **2 CE** (`"0002-01"`, ...), `Period.month(year: -1, month: 12).next()` was January **1 CE**, not
///   January 1 BCE, and twelve months of 2 BCE aggregated to an annual series came back **empty**.
/// - `FiscalCalendar(yearEnd: 30 June).fiscalYear(for: 1 August 2 BCE)` was 3.
/// - Day counts: 30/360 from 1 January 2 BCE to 1 January 1 BCE was **-360** days, and from 1 BCE to
///   1 CE **0**; actual/actual (the spreadsheet basis) from 2 BCE to 1 BCE was **NaN**.
/// - The ISDA actual/actual year length used the Gregorian leap rule while the calendar is Julian before
///   1582: the whole year 1500 (366 days in the calendar) was 1.0027 years, 1582 (355 days: ten were
///   dropped) 0.9726, and 1 BCE (a Julian leap year) 1.0027.
///
/// The rule now: every year read from a date is astronomical (ISO 8601): 1 BCE is 0, 2 BCE is -1. A label
/// writes it with at least four digits and a minus sign before the common era (`"-0001"` is 2 BCE), so it
/// round-trips through the constructors. A calendar year's length is what the calendar says it is.
@Suite("Years before the common era and before 1582")
struct AstronomicalYearTests {

	/// `distantPast` (0001-01-01) less one day: 31 December 1 BCE.
	static let lastDayOf1BCE = Date(timeIntervalSinceReferenceDate: -63_114_076_800 - 86_400)

	/// Noon, 1 January 4713 BCE (the Julian epoch), the earliest instant the calendar answers for.
	static let julianEpoch = Date(timeIntervalSinceReferenceDate: -211_845_067_200)

	@Test("Labels carry the astronomical year, with a sign before the common era")
	func labels() {
		let tenDaysLater = Date(timeIntervalSinceReferenceDate: -211_845_067_200 + 864_000)
		let observed: [String] = [
			Period.year(1).label, Period.year(0).label, Period.year(-1).label, Period.year(-4712).label,
			Period.month(year: 0, month: 3).label, Period.month(year: -1, month: 6).label,
			Period.quarter(year: -1, quarter: 2).label, Period.semiannual(year: -1, half: 2).label,
			Period.hour(year: -1, month: 6, day: 15, hour: 9).label,
			Period.day(Self.lastDayOf1BCE).label, Period.day(Self.julianEpoch).label,
			Period.custom(start: Self.julianEpoch, end: tenDaysLater).label
		]
		let expected: [String] = [
			"0001", "0000", "-0001", "-4712",
			"0000-03", "-0001-06",
			"-0001-Q2", "-0001-H2",
			"-0001-06-15T09",
			"0000-12-31", "-4712-01-01",
			"-4712-01-01/-4712-01-11"
		]
		#expect(observed == expected, "got \(observed)")
	}

	@Test("A period's year is the year it was built from")
	func yearRoundTrips() {
		let years: [Int] = [Period.year(1).year, Period.year(0).year, Period.year(-1).year,
							Period.month(year: -4712, month: 1).year]
		#expect(years == [1, 0, -1, -4712], "got \(years)")
	}

	@Test("The months, quarters and halves of a year before the common era are its own")
	func subdivisions() {
		let year = Period.year(-1)
		let months = year.months()
		let quarters = year.quarters()
		let halves = year.semiannuals()
		let monthLabels: [String] = months.map { $0.label }
		let quarterLabels: [String] = quarters.map { $0.label }
		let halfLabels: [String] = halves.map { $0.label }
		let expectedMonths: [String] = ["-0001-01", "-0001-02", "-0001-03", "-0001-04", "-0001-05", "-0001-06",
										"-0001-07", "-0001-08", "-0001-09", "-0001-10", "-0001-11", "-0001-12"]
		#expect(monthLabels == expectedMonths, "got \(monthLabels)")
		#expect(quarterLabels == ["-0001-Q1", "-0001-Q2", "-0001-Q3", "-0001-Q4"], "got \(quarterLabels)")
		#expect(halfLabels == ["-0001-H1", "-0001-H2"], "got \(halfLabels)")
		#expect(months.first?.startDate == year.startDate)
		#expect(Period.quarter(year: -1, quarter: 1).months().first?.startDate == year.startDate)
	}

	@Test("Stepping and aggregating across years before the common era")
	func steppingAndAggregation() {
		#expect(Period.month(year: -1, month: 12).next() == Period.month(year: 0, month: 1))
		let months = (1...12).map { Period.month(year: -1, month: $0) }
		let series = TimeSeries(periods: months, values: (1...12).map { Double($0) })
		let annual = series.aggregate(to: .annual, method: .sum)
		#expect(annual.periods == [Period.year(-1)], "got \(annual.periods.map { $0.label })")
		#expect(annual.valuesArray == [78], "got \(annual.valuesArray)")
	}

	@Test("A fiscal year before the common era")
	func fiscalYear() {
		let calendar = FiscalCalendar(yearEnd: MonthDay(month: 6, day: 30))
		let august2BCE = Period.month(year: -1, month: 8).startDate
		let march2BCE = Period.month(year: -1, month: 3).startDate
		#expect(calendar.fiscalYear(for: august2BCE) == 0)
		#expect(calendar.fiscalYear(for: march2BCE) == -1)
	}

	@Test("Day counts across years before the common era")
	func dayCounts() {
		let start2BCE = Period.year(-1).startDate
		let start1BCE = Period.year(0).startDate
		let start1CE = Period.year(1).startDate
		let thirtyBefore: Double = DayCountConvention.thirty360.days(from: start2BCE, to: start1BCE)
		let thirtyAcross: Double = DayCountConvention.thirty360.days(from: start1BCE, to: start1CE)
		let isdaLeap: Double = DayCountConvention.isdaActualActual.yearFraction(from: start1BCE, to: start1CE)
		let spreadsheet: Double = DayCountConvention.actualActual.yearFraction(from: start2BCE, to: start1BCE)
		#expect(thirtyBefore.bitPattern == Double(360).bitPattern, "got \(thirtyBefore)")
		#expect(thirtyAcross.bitPattern == Double(360).bitPattern, "got \(thirtyAcross)")
		#expect(isdaLeap.bitPattern == Double(1).bitPattern, "got \(isdaLeap)")
		#expect(spreadsheet.bitPattern == Double(1).bitPattern, "got \(spreadsheet)")
	}

	/// 1500 is a leap year in the Julian calendar Foundation uses before 1582, and 1582 has 355 days.
	@Test("An ISDA year is as long as the calendar's year, Julian or Gregorian")
	func isdaJulianYears() {
		let whole1500: Double = DayCountConvention.isdaActualActual.yearFraction(
			from: Period.year(1500).startDate, to: Period.year(1501).startDate)
		let whole1582: Double = DayCountConvention.isdaActualActual.yearFraction(
			from: Period.year(1582).startDate, to: Period.year(1583).startDate)
		let part1500: Double = DayCountConvention.isdaActualActual.yearFraction(
			from: Period.month(year: 1500, month: 3).startDate, to: Period.month(year: 1500, month: 9).startDate)
		let expectedPart: Double = 184.0 / 366.0
		#expect(whole1500.bitPattern == Double(1).bitPattern, "got \(whole1500)")
		#expect(whole1582.bitPattern == Double(1).bitPattern, "got \(whole1582)")
		#expect(part1500.bitPattern == expectedPart.bitPattern, "got \(part1500)")
	}

	@Test("A debt schedule and a lease's maturity analysis across the start of the era")
	func debtAndLease() throws {
		let debt = DebtInstrument(principal: 1_000, interestRate: 0.05, startDate: Period.year(-1).startDate,
								  maturityDate: Period.year(1).startDate, paymentFrequency: .annual,
								  amortizationType: .levelPayment)
		let periods = try debt.schedule().periods
		#expect(periods == [Period.year(-1), Period.year(0)], "got \(periods.map { $0.label })")
		let payments = TimeSeries(periods: [Period.year(0), Period.year(1)], values: [100.0, 200.0])
		let lease = Lease(payments: payments, discountRate: 0.05)
		let analysis = lease.maturityAnalysis()
		#expect(analysis == ["Year 1": 100, "Year 2": 200], "got \(analysis)")
	}
}
