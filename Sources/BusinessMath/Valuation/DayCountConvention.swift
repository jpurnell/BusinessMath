//
//  DayCountConvention.swift
//  BusinessMath
//
//  Turning a calendar interval into a year fraction.
//

import Foundation
import SwiftDeterminism
import Numerics

/// A cached calendar, Gregorian and fixed to UTC.
///
/// Creating `Calendar` instances is expensive and every method here does calendar
/// arithmetic, so the instance is created once.
///
/// It is deliberately *not* named `cachedCalendar`, which is the name `Period`
/// arithmetic uses for a cached `Calendar.current` — the opposite of this one. Two
/// calendars with opposite semantics under one name is how the wrong one gets
/// reached for.
///
/// **Not `Calendar.current`.** A day count is a statement about calendar dates —
/// 29 February to 31 December is 301 days under 30/360 in every office in the world —
/// and `Calendar.current` makes it a statement about the machine instead. It carries
/// the host's time zone, so the same two `Date` values decompose to different
/// day-of-month components depending on where the process runs, and 30/360's rules
/// are written entirely in terms of day-of-month: *is the start the 31st, is it the
/// last day of February*. Shift the day by one and the February rule stops firing.
///
/// That is the same root cause as the daylight-saving defect fixed at the three
/// `actual/*` sites, where ``civilDaysBetween(_:_:)`` normalises through
/// `startOfDay`. It reached those by making a 24-hour day 23 or 25 hours long; it
/// reaches this one by moving the date across midnight. Fixing three of four sites
/// left the fourth looking like a rule defect, which is what it was mistaken for.
///
/// A Gregorian calendar is also correct on its own terms here: 30/360 and its
/// relatives are Gregorian conventions, and evaluating them in a non-Gregorian
/// current locale would be wrong regardless of the zone.
///
/// ## Internal, and shared, because the doctrine above was file-scoped
///
/// This reasoning was written here and applied here, while `Calendar.current` stayed
/// in every other file that walks a schedule of dates — ``CouponPeriod`` and
/// `ACCRINT`'s quasi-coupon grid among them. A rule stated in one file's private
/// declaration is not a rule the package follows, and the coupon grid drifted a day
/// for exactly the reason set out above.
///
/// Reach for this rather than `Calendar.current` anywhere a calendar date is being
/// treated as a date rather than as an instant.
///
/// ## Where this now comes from
///
/// `SwiftDeterminism` vends `Calendar.gregorianUTC`, and this is an alias for it rather than a
/// second implementation. The module was already linked to this target when the local version was
/// written on 2026-09-10 — one `import` away, five weeks after `FormattingEnvironment.posix`
/// shipped the same calendar — and was not found, because a calendar does not advertise itself
/// from under a type named for formatting. The vended spelling exists because of that.
///
/// The name stays so the thirty-nine call sites do not move, and because the doc comment above
/// is the argument for using it.
let gregorianUTC: Calendar = .gregorianUTC

/// A Gregorian calendar in an explicit time zone.
///
/// ## Why this has to be written at all
///
/// Foundation splits the two things a date calculation needs across two types and offers
/// no constant that pairs them. `Calendar.Identifier.gregorian` fixes the calendar
/// *system* and nothing else — `Calendar(identifier: .gregorian)` still takes
/// `TimeZone.current` for its zone, which is why it looks deterministic and is not.
/// `TimeZone.gmt` is the other half. There is no `Calendar.gregorianUTC` in the standard
/// library, so the pairing is spelled out somewhere or it is spelled out everywhere.
///
/// This is that somewhere. ``gregorianUTC`` is the case the package almost always wants;
/// this function exists for the zone sweeps, which need the same pairing under a zone they
/// choose.
///
/// - Note: **If Foundation ever ships a combined constant, this is the single place to
///   change.** Both this function and ``gregorianUTC`` become one-line forwards to it and
///   no call site moves.
///
/// - Parameter zone: The time zone the calendar resolves dates in.
/// - Returns: A Gregorian calendar fixed to `zone`.
func gregorian(in zone: TimeZone) -> Calendar {
	var calendar = Calendar(identifier: .gregorian)
	calendar.timeZone = zone
	return calendar
}

/// How an interval on the calendar is converted into a fraction of a year.
///
/// Every accrual in fixed income and credit — a coupon, a CDS premium leg, the
/// integral of a hazard curve — is a rate multiplied by a length of time. The rate
/// is quoted per annum, so the length has to be expressed in years, and there is no
/// single right way to do that: February is 28 days, a year is 365 or 366, and some
/// markets have simply agreed to pretend otherwise. A day count convention is that
/// agreement written down. It is a *market* fact, not a numerical detail, and the
/// same cash flows priced on two different conventions give different answers.
///
/// Each case is a fraction. The numerator is the number of days the convention
/// counts in the interval; the denominator is the number of days it calls a year.
///
/// | Convention | Numerator | Denominator | Where it is used |
/// | --- | --- | --- | --- |
/// | ``actual365`` | actual calendar days | 365 | Sterling and most Asian markets; the common default for hazard curves |
/// | ``actual360`` | actual calendar days | 360 | USD and EUR money markets, CDS premium legs |
/// | ``thirty360`` | every month treated as 30 days | 360 | US corporate and agency bonds |
///
/// ## Why the choice is material
///
/// Over a 365-day year, ``actual360`` accrues 365/360 — 1.389% — more than
/// ``actual365``. On a 500 bp credit that is roughly 7 bp a year, compounding across
/// the term of a curve. It is far larger than any rounding error, and it is the
/// difference between two answers that both look perfectly plausible.
///
/// ``thirty360`` is the odd one out: because it treats every month as 30 days, every
/// calendar year is exactly 360/360 = 1, so it is the only one of the three under
/// which a leap year and a common year have the same length.
///
/// ## Example
///
/// ```swift
/// let january = Period.month(year: 2025, month: 1)   // 31 actual days
///
/// let act365: Double = DayCountConvention.actual365.yearFraction(of: january)  // 31/365 = 0.084932
/// let act360: Double = DayCountConvention.actual360.yearFraction(of: january)  // 31/360 = 0.086111
/// let bond30: Double = DayCountConvention.thirty360.yearFraction(of: january)  // 30/360 = 0.083333
/// ```
///
/// ## Topics
///
/// ### Conventions
/// - ``actual365``
/// - ``actual360``
/// - ``thirty360``
///
/// ### Measuring
/// - ``daysInYear``
/// - ``days(in:)``
/// - ``days(from:to:)``
/// - ``yearFraction(of:)``
/// - ``yearFraction(from:to:)``
public enum DayCountConvention: String, Codable, Hashable, CaseIterable, Sendable {

	/// Actual days elapsed, divided by 365.
	///
	/// The numerator is the real number of calendar days, so a common year is
	/// 365/365 = 1 exactly and a leap year is 366/365 ≈ 1.00274. Sterling, Australian
	/// and most Asian money markets quote on this basis, and it is the usual default
	/// for a hazard or survival curve because it keeps a calendar year worth one year.
	///
	/// Also written ACT/365F, the F standing for *fixed*: the denominator stays 365
	/// even in a leap year, which is what distinguishes it from ACT/ACT.
	case actual365 = "ACT/365"

	/// Actual days elapsed, divided by 360.
	///
	/// Same numerator as ``actual365``, smaller denominator, so every interval is
	/// 365/360 = 1.389% longer in year terms. This is the money-market basis in USD
	/// and EUR, and the basis on which a standard CDS premium leg accrues — which is
	/// why a hazard curve bootstrapped from CDS quotes is often integrated on it too.
	case actual360 = "ACT/360"

	/// Every month treated as 30 days, divided by 360 — **the spreadsheet's rule**.
	///
	/// The numerator ignores the calendar: `360 × Δyears + 30 × Δmonths + Δdays`,
	/// with the end-of-month rule that a 31st is treated as a 30th, and a second 31st
	/// only when the first date was *already* the 30th or 31st — tested **before** the
	/// February adjustment, not after.
	///
	/// ## This is not the SIA standard, deliberately
	///
	/// That ordering is the whole difference between this and ``siaThirty360``, and it
	/// is worth being explicit about because the obvious "correction" breaks every
	/// spreadsheet the package reads:
	///
	/// ```
	/// 2020-02-29 → 2020-12-31   thirty360:     301   (what YEARFRAC basis 0 returns)
	///                           siaThirty360:  300   (what the SIA standard defines)
	/// ```
	///
	/// The plain name goes to the spreadsheet's answer for the same reason it does for
	/// ``actualActual``: a caller coming from a workbook means the workbook's rule, and
	/// binding basis 0 to the standard would disagree with the sheet it came from —
	/// silently, in a function whose output prices things. The standard is available and
	/// is explicitly named.
	///
	/// It was previously documented as "(US, NASD)". That label is what invites the
	/// correction, so it is gone.
	/// Every month is worth exactly 1/12 of a year and every year exactly 1, which is
	/// what makes a bond schedule's coupons all equal. Standard for US corporate,
	/// municipal and agency bonds.
	///
	/// Because the numerator is derived from the two dates' month and day numbers, a
	/// stub that starts or ends mid-month is *not* the same as its actual length: a
	/// 1 August to 31 December stub counts 150 days here against 152 actual.
	case thirty360 = "30/360"

	/// Every month treated as 30 days, divided by 360 — **the SIA standard's rule**.
	///
	/// Identical to ``thirty360`` but for when the end-of-month test is applied. The
	/// standard pulls a 31st end date back to a 30th when the start date *is* a 30th,
	/// including a start that became one by the February rule; the spreadsheet tests
	/// the raw start day and so does not.
	///
	/// ```
	/// 2020-02-29 → 2020-12-31   thirty360:     301
	///                           siaThirty360:  300
	/// 2021-02-28 → 2021-07-31   thirty360:     151
	///                           siaThirty360:  150
	/// ```
	///
	/// They agree wherever neither end sits on a February month-end, which is most of
	/// the time — and that is what makes the disagreement dangerous rather than
	/// obvious.
	///
	/// Named for the standard rather than taking the plain name, exactly as
	/// ``isdaActualActual`` is. Use it when the counterparty's documentation says SIA
	/// or "30/360 bond basis" and means it; use ``thirty360`` when the number has to
	/// match a spreadsheet.
	case siaThirty360 = "30/360 (SIA)"

	/// Actual days elapsed, each calendar year divided by its own length — ISDA ACT/ACT.
	///
	/// Named for the standard rather than left as the plain `actualActual`, because
	/// there are two conventions by that name and the other one is what a spreadsheet
	/// means. See ``actualActual``.
	///
	/// The only convention in this enum with no fixed divisor. An interval is split at
	/// every 1 January and each piece is divided by the length of the year it falls in,
	/// 365 or 366, then the pieces are added:
	///
	/// ```
	/// 2023-07-01 → 2024-07-01  =  184/365  +  182/366  ≈  1.001377
	/// ```
	///
	/// That is what makes a calendar year worth **exactly** one, leap or not — ``actual365``
	/// gives 366/365 across a leap year and ``actual360`` gives 366/360. For an
	/// instrument whose coupon is defined per calendar year rather than per fixed
	/// day-count, this is the convention that does not drift.
	///
	/// Most government bond markets quote on this. **A spreadsheet does not** — see
	/// ``actualActual`` for the rule `YEARFRAC`'s basis 1 applies, which differs from
	/// this by about a third of a percent on a period spanning a leap February.
	///
	/// - Note: ``daysInYear`` cannot answer for this case; see ``hasFixedYearLength``.
	case isdaActualActual = "ACT/ACT (ISDA)"

	/// Actual days elapsed over a year length chosen by the spreadsheet's rule — what
	/// `YEARFRAC`'s basis 1 computes.
	///
	/// The plain name goes to this one because it is the convention a caller coming from
	/// a spreadsheet means, and because binding a spreadsheet's basis 1 to
	/// ``isdaActualActual`` would disagree with the sheet it came from — silently, in a
	/// function whose output prices things. ISDA is available and is explicitly named.
	///
	/// ## The rule
	///
	/// The numerator is always the actual number of days. The denominator depends on the
	/// span:
	///
	/// | Span | Denominator |
	/// |---|---|
	/// | inside one calendar year | that year's length, 365 or 366 |
	/// | at most a year, crossing one boundary | 366 if a 29 February falls in the interval, else 365 |
	/// | longer than a year | the mean length of the calendar years it touches |
	///
	/// It is not ISDA's rule and it is not `ACT/365` either. Where ISDA splits the
	/// interval at 1 January and divides each piece by its own year, this picks a single
	/// denominator for the whole span — so a year spanning a leap February comes to
	/// exactly one here and to 1.001377 under ISDA.
	///
	/// - Note: ``daysInYear`` cannot answer for this case; see ``hasFixedYearLength``.
	case actualActual = "ACT/ACT"

	/// Every month treated as 30 days, divided by 360, with the European end-of-month rule.
	///
	/// Identical to ``thirty360`` except in one place, and the difference is worth stating
	/// exactly because it is easy to describe wrongly. Both pull a start date on the 31st
	/// back to the 30th. They differ on the *end* date:
	///
	/// | | End date on the 31st becomes the 30th |
	/// |---|---|
	/// | ``thirty360`` (spreadsheet) | only when the start date was itself pulled back to a 30th |
	/// | ``thirty360European`` (30E/360) | always |
	///
	/// So they agree whenever neither end is a 31st, and whenever the start is. They part
	/// company when the end is a 31st and the start is not:
	///
	/// ```
	/// 2026-01-15 → 2026-03-31    US: 30·2 + (31 − 15) = 76
	///                            EU: 30·2 + (30 − 15) = 75
	/// ```
	///
	/// One day in seventy-six is a 1.3% error in an accrual, which is the kind of
	/// difference that prices something before anyone notices. Eurobonds and most
	/// continental European issues quote on 30E/360; US corporates and municipals on the
	/// US rule.
	case thirty360European = "30E/360"

	// MARK: - Denominator

	/// The number of days this convention calls a year — the divisor.
	///
	/// 365 for ``actual365``; 360 for ``actual360`` and ``thirty360``.
	public var daysInYear: Int {
		switch self {
		case .actual365: return 365
		case .actual360: return 360
		case .thirty360, .siaThirty360: return 360
		case .thirty360European: return 360
		case .actualActual, .isdaActualActual: return 365
		}
	}

	/// Whether ``daysInYear`` is the whole story for this convention.
	///
	/// `false` only for ``actualActual``, which divides each calendar year's portion by
	/// that year's own length and therefore has no single divisor. The 365 it reports
	/// from ``daysInYear`` is a nominal figure and is **wrong for any interval touching a
	/// leap year** — check this property before using that one, or call
	/// ``yearFraction(from:to:)``, which is correct for every case.
	public var hasFixedYearLength: Bool {
		switch self {
		case .actual365, .actual360, .thirty360, .siaThirty360, .thirty360European: return true
		case .actualActual, .isdaActualActual: return false
		}
	}

	// MARK: - Numerator

	/// The number of days this convention counts between two instants.
	///
	/// This is the numerator of the year fraction, exposed on its own because it is
	/// what a market convention is usually quoted in terms of, and because it makes
	/// the difference between conventions inspectable without a division.
	///
	/// - Parameters:
	///   - start: The start of the interval, inclusive.
	///   - end: The end of the interval, exclusive.
	/// - Returns: The counted days. Negative when `end` precedes `start`. Fractional
	///   only for an actual-day convention over an interval that does not land on a
	///   day boundary; ``thirty360`` is defined on dates and always returns a whole
	///   number. `NaN` when either date is one the Gregorian calendar cannot answer for:
	///   NaN, infinite, or outside noon, 1 January 4713 BCE to 7 February 506713.
	///   Foundation traps on a NaN date on Linux and clamps an out-of-span one to a
	///   real-looking date everywhere, so there is no count to report.
	public func days(from start: Date, to end: Date) -> Double {
		guard isCalendarFaithful(start), isCalendarFaithful(end) else { return .nan }
		let counted = countedDays(from: start, to: end)
		guard counted.seconds != 0 else { return Double(counted.days) }
		return Double(counted.days) + Double(counted.seconds) / 86_400.0 // fp-safety:disable — seconds per day, a positive literal
	}

	/// The number of days this convention counts in a period.
	///
	/// - Parameter period: The period to measure.
	/// - Returns: The counted days, from the period's start up to but not including
	///   the instant at which it ends.
	public func days(in period: Period) -> Double {
		return days(from: period.startDate, to: Self.exclusiveEnd(of: period))
	}

	/// ``days(from:to:)`` in any `Real` type, built from the integer counts so that no
	/// conversion from `Double` is involved.
	///
	/// `T.nan` for a date the calendar cannot answer for, as ``days(from:to:)``.
	func dayCount<T: Real>(from start: Date, to end: Date) -> T {
		guard isCalendarFaithful(start), isCalendarFaithful(end) else { return T.nan }
		let counted = countedDays(from: start, to: end)
		let whole = T(counted.days)
		guard counted.seconds != 0 else { return whole }
		let secondsPerDay = T(86_400)
		return whole + T(counted.seconds) / secondsPerDay // fp-safety:disable — seconds per day, a positive literal
	}

	// MARK: - Year Fraction

	/// The length of an interval as a fraction of a year under this convention.
	///
	/// - Parameters:
	///   - start: The start of the interval, inclusive.
	///   - end: The end of the interval, exclusive.
	/// - Returns: ``days(from:to:)`` divided by ``daysInYear``. Negative when `end`
	///   precedes `start`. `T.nan` when either date is one the Gregorian calendar
	///   cannot answer for, as in ``days(from:to:)``: a NaN, an infinity, or a date
	///   the calendar would clamp is not a time to which anything can accrue.
	public func yearFraction<T: Real>(from start: Date, to end: Date) -> T {
		guard isCalendarFaithful(start), isCalendarFaithful(end) else { return T.nan }
		// Neither actual/actual has a single denominator, so neither can go through the
		// shared path below — one changes divisor at every 1 January the interval
		// crosses, the other chooses a divisor from the span as a whole.
		switch self {
		case .isdaActualActual:
			return Self.isdaYearFraction(from: start, to: end)
		case .actualActual:
			return Self.spreadsheetYearFraction(from: start, to: end)
		default:
			break
		}

		let counted = countedDays(from: start, to: end)
		// The divisor is 360 or 365 — a positive constant of the convention, so the
		// quotient is always defined.
		let denominator = T(daysInYear)
		let whole = T(counted.days) / denominator // fp-safety:disable — daysInYear is 360 or 365
		guard counted.seconds != 0 else { return whole }
		return whole + T(counted.seconds) / (denominator * T(86_400)) // fp-safety:disable — daysInYear is 360 or 365
	}

	/// The length of a period as a fraction of a year under this convention.
	///
	/// Defined for every period, including a ``PeriodType/custom`` transition stub,
	/// which reports the length of the range it was constructed with rather than any
	/// type-level average.
	///
	/// Note that this is deliberately *not* ``Period/durationInDays`` divided by
	/// ``daysInYear``. `durationInDays` answers with the granularity ladder's
	/// nominal average — 365.25 for any annual period, 30.4375 for any month —
	/// which is the right answer to "how long is a period of this type" and the
	/// wrong one for a convention whose numerator is defined to be *actual* days.
	/// Under the ladder no calendar year would ever be worth exactly one year.
	///
	/// - Parameter period: The period to measure.
	/// - Returns: The period's length in years under this convention.
	///
	/// ## Example
	///
	/// ```swift
	/// let common: Double = DayCountConvention.actual365.yearFraction(of: Period.year(2025))  // 365/365 = 1.0
	/// let leap: Double   = DayCountConvention.actual365.yearFraction(of: Period.year(2024))  // 366/365 ≈ 1.00274
	/// let bond: Double   = DayCountConvention.thirty360.yearFraction(of: Period.year(2024))  // 360/360 = 1.0
	/// ```
	public func yearFraction<T: Real>(of period: Period) -> T {
		return yearFraction(from: period.startDate, to: Self.exclusiveEnd(of: period))
	}

	// MARK: - Implementation

	/// The instant at which a period stops, exclusive.
	///
	/// ``Period/endDate`` is the *last* instant inside a ladder period — one tick
	/// short of the boundary — whereas a day count is measured to the boundary
	/// itself, so the next rung's start is what is wanted. A
	/// ``PeriodType/custom`` range already stores the end it was built with
	/// verbatim, and cannot be stepped, so it answers for itself.
	private static func exclusiveEnd(of period: Period) -> Date {
		guard period.type.isRegular else { return period.endDate }
		return period.next().startDate
	}

	/// The counted days, split into whole calendar days and a sub-day remainder.
	///
	/// Split rather than returned as one `Double` for two reasons. Whole days must
	/// come from calendar arithmetic and not from elapsed seconds: a daylight-saving
	/// transition makes a day 23 or 25 hours long, and dividing seconds by 86,400
	/// would report March 2025 as 30.958 days. And keeping the two parts as integers
	/// lets ``yearFraction(of:)`` build the ratio out of `T(Int)` values, so a
	/// calendar year under ``actual365`` is `T(365) / T(365)` — exactly 1, with no
	/// `Double`-to-`T` conversion in the path.
	private func countedDays(from start: Date, to end: Date) -> (days: Int, seconds: Int) {
		switch self {
		case .actual365, .actual360, .actualActual, .isdaActualActual:
			return (Self.civilDaysBetween(start, end), 0)

		case .thirty360:
			return (Self.thirty360Days(from: start, to: end, style: .spreadsheet), 0)
		case .siaThirty360:
			return (Self.thirty360Days(from: start, to: end, style: .sia), 0)
		case .thirty360European:
			return (Self.thirty360Days(from: start, to: end, style: .european), 0)
		}
	}

	/// The 30/360 (US, NASD) day count between two dates.
	///
	/// `360 × Δyears + 30 × Δmonths + Δdays`, after pulling a 31st back to a 30th on
	/// the first date, and on the second date only when the first has already been
	/// pulled back. That second condition is the part that is easy to get wrong: it
	/// is what stops a 30 January to 31 March interval from losing a day.
	/// Whether `date` is the last day of February — the 28th in a common year, the 29th
	/// in a leap year.
	///
	/// Only the US 30/360 rule cares. Derived from the following day rather than from a
	/// month-length table, so the leap rule is applied by the calendar rather than
	/// restated here.
	private static func isLastDayOfFebruary(_ date: Date) -> Bool {
		let calendar = gregorianUTC
		let parts = calendar.dateComponents([.month], from: date)
		guard parts.month == 2 else { return false }
		guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) else { return false }
		return calendar.dateComponents([.month], from: tomorrow).month == 3
	}

	/// ISDA actual/actual: split the interval at every 1 January and divide each piece
	/// by the length of the year it falls in.
	///
	/// ```
	/// ─────┬──── 2023 ────┬──── 2024 ────┬─────
	///    start           Jan 1         Jan 1   end
	///      └── 184/365 ───┴──── 1.0 ────┴─ d/366
	/// ```
	///
	/// Whole intervening years contribute exactly one each, which is why a span of
	/// calendar years comes out as an exact integer rather than accumulating rounding.
	private static func isdaYearFraction<T: Real>(from start: Date, to end: Date) -> T {
		// Antisymmetric by construction rather than by a separate backwards path, so the
		// two directions cannot drift apart.
		if end < start {
			let forward: T = isdaYearFraction(from: end, to: start)
			return -forward
		}

		let calendar = gregorianUTC
		guard let startYear = calendar.astronomicalComponents([.year], from: start).year,
			  let endYear = calendar.astronomicalComponents([.year], from: end).year else {
			return T.zero
		}

		if startYear == endYear {
			let elapsed: T = actualDays(from: start, to: end)
			return elapsed / T(daysInYear(of: startYear))
		}

		guard let firstBoundary = calendar.date(from: DateComponents(year: startYear + 1, month: 1, day: 1)),
			  let lastBoundary = calendar.date(from: DateComponents(year: endYear, month: 1, day: 1)) else {
			return T.zero
		}

		let leadingDays: T = actualDays(from: start, to: firstBoundary)
		let leading: T = leadingDays / T(daysInYear(of: startYear))

		let wholeYears = T(endYear - startYear - 1)

		let trailingDays: T = actualDays(from: lastBoundary, to: end)
		let trailing: T = trailingDays / T(daysInYear(of: endYear))

		return leading + wholeYears + trailing
	}

	/// The spreadsheet's actual/actual: actual days over one denominator chosen for the
	/// whole span.
	///
	/// Three cases, and the awkward one is the middle. Inside a single calendar year the
	/// denominator is that year's length. Across more than a year it is the mean length
	/// of the years touched. In between — at most a year but crossing one 1 January —
	/// the denominator is 366 exactly when a 29 February falls in the interval, and 365
	/// otherwise, which is the rule that makes 2023-07-01 → 2024-07-01 come to exactly
	/// one where ISDA gives 1.001377.
	///
	/// Verified against `YEARFRAC(…, 1)` over a grid chosen to separate the branches;
	/// see `DayCountConventionAdditionsTests`.
	private static func spreadsheetYearFraction<T: Real>(from start: Date, to end: Date) -> T {
		if end < start {
			let forward: T = spreadsheetYearFraction(from: end, to: start)
			return -forward
		}

		let calendar = gregorianUTC
		let startParts = calendar.astronomicalComponents([.year, .month, .day], from: start)
		let endParts = calendar.astronomicalComponents([.year, .month, .day], from: end)
		guard let startYear = startParts.year, let endYear = endParts.year,
			  let startMonth = startParts.month, let endMonth = endParts.month,
			  let startDay = startParts.day, let endDay = endParts.day else {
			return T.zero
		}

		let elapsed: T = actualDays(from: start, to: end)

		// "At most a year" the way the spreadsheet counts it: the same calendar year, or
		// the next one at a month-and-day that has not yet passed the start's.
		let sameYear = startYear == endYear
		let nextYear = endYear == startYear + 1
		let notPastTheAnniversary = (endMonth, endDay) <= (startMonth, startDay)
		let withinOneYear = sameYear || (nextYear && notPastTheAnniversary)

		if sameYear {
			return elapsed / T(daysInYear(of: startYear))
		}

		if withinOneYear {
			let containsLeapDay = Self.intervalContainsLeapDay(from: start, to: end,
															   startYear: startYear,
															   endYear: endYear)
			return elapsed / T(containsLeapDay ? 366 : 365)
		}

		var totalDays = 0
		var year = startYear
		while year <= endYear {
			totalDays += daysInYear(of: year)
			year += 1
		}
		let yearCount: T = T(endYear - startYear + 1)
		let averageYear: T = T(totalDays) / yearCount
		return elapsed / averageYear
	}

	/// Whether a 29 February falls within `start...end`, endpoints included.
	///
	/// Only the two years the interval touches need checking, because this is only asked
	/// of a span of at most a year.
	private static func intervalContainsLeapDay(
		from start: Date, to end: Date, startYear: Int, endYear: Int
	) -> Bool {
		let calendar = gregorianUTC
		for year in [startYear, endYear] where daysInYear(of: year) == 366 {
			let components = DateComponents(year: year, month: 2, day: 29)
			guard let leapDay = calendar.date(from: components) else { continue }
			if leapDay >= start && leapDay <= end { return true }
		}
		return false
	}

	/// Actual elapsed days, carrying any sub-day remainder as a fraction.
	private static func actualDays<T: Real>(from start: Date, to end: Date) -> T {
		return T(civilDaysBetween(start, end))
	}

	/// Whole calendar days from `start` to `end`, counted from midnight to midnight.
	///
	/// **Measured between the two dates' midnights, not as elapsed time.** Those differ,
	/// and the difference is a defect: two instants exactly 181 × 86,400 seconds apart —
	/// both UTC midnight — used to come to 181 days on a machine set to UTC and
	/// 181.0417 on one set to New York, because the span crosses a spring-forward and the
	/// local wall clocks then sit an hour apart. About two parts in ten thousand on every
	/// actual/360 and actual/365 accrual, in the direction of the offset, and invisible
	/// on any UTC machine or CI runner. `thirty360` never had it, because it reads
	/// calendar components rather than an interval — so a suite leaning on the 30/360
	/// family stayed green.
	///
	/// Anchoring on midnight also makes the count independent of *which* calendar reads
	/// the dates, which matters more than it sounds: a `Date` is an instant and a day
	/// count needs a civil date, so the two only agree when the calendar that reads a
	/// date matches the one that built it. Fixing the zone to UTC does not help — it just
	/// moves the failure to dates built at local midnight, where UTC then sees 05:00 in
	/// winter and 04:00 in summer and loses a day. Ignoring the time of day is what makes
	/// both readings agree.
	///
	/// The consequence, stated plainly: **these conventions count whole days.** They no
	/// longer carry a sub-day remainder, which nothing depended on and which a day count
	/// has no business expressing.
	///
	/// ## What this is and is not independent of
	///
	/// Verified across fixed offsets, DST offsets, half-hour offsets (`Asia/Kolkata`),
	/// quarter-hour offsets (`Asia/Kathmandu`), a **half-hour DST shift**
	/// (`Australia/Lord_Howe`, +11:00 → +10:30) and a quarter-hour zone that also
	/// observes DST (`Pacific/Chatham`). None of them changes the count, because
	/// `startOfDay` discards the time of day before anything is compared: what survives
	/// is only which civil date each instant falls on, and two instants a whole number of
	/// days apart shift together.
	///
	/// It is **not** independent when the two instants sit at *different* times of day
	/// far enough apart to straddle a date boundary. 00:00 UTC to 12:00 UTC on a later
	/// day is 181 days read in London or Tokyo and 182 read in New York, because there
	/// the second instant has already tipped into the next civil date. That is not
	/// fixable behind this API: a `Date` is an instant, a day count needs a civil date,
	/// and only the caller knows which zone names the dates they mean. Day-granular
	/// inputs — every real accrual — are unaffected.
	///
	/// ## Excel
	///
	/// Excel has no time zones at all. A date there is a serial number, whole part the
	/// day and fractional part the time, and its day counts work on the whole part. So
	/// Excel's model is civil dates with the time of day discarded — which is what this
	/// now does, and the reason the two agree.
	private static func civilDaysBetween(_ start: Date, _ end: Date) -> Int {
		let calendar = gregorianUTC
		let from = calendar.startOfDay(for: start)
		let to = calendar.startOfDay(for: end)
		return calendar.dateComponents([.day], from: from, to: to).day ?? 0
	}

	/// The number of days in a calendar year.
	///
	/// From 1583, the Gregorian rule, derived rather than looked up: every fourth year, except
	/// centuries, except every fourth century. 2000 is a leap year and 2100 is not.
	///
	/// The year is astronomical (1 BCE is 0) and the length is the calendar's own. Foundation's
	/// Gregorian calendar is Julian before 15 October 1582, so a year before 1582 is a leap year when
	/// it is divisible by four (1500 has 366 days, as does 1 BCE), and 1582 itself has 355: ten days
	/// were dropped. Until 2026-12-24 this used the Gregorian rule for every year, so the whole of 1500
	/// measured 1.0027 years and the whole of 1582 0.9726. Computed rather than asked of the calendar,
	/// because the calendar clamps the 1 January after 506713.
	private static func daysInYear(of year: Int) -> Int {
		let divisibleByFour = year % 4 == 0
		guard year >= 1582 else { return divisibleByFour ? 366 : 365 }
		guard year != 1582 else { return 355 }
		let divisibleByHundred = year % 100 == 0
		let divisibleByFourHundred = year % 400 == 0
		let isLeap = divisibleByFour && (!divisibleByHundred || divisibleByFourHundred)
		return isLeap ? 366 : 365
	}

	/// Which 30/360 variant a count is being taken under.
	///
	/// The three differ only in how the end date's 31st is treated, and the difference
	/// is one line each. Modelling it as a style rather than three near-identical
	/// functions is deliberate: three copies of this arithmetic could disagree about a
	/// case none of them was written for.
	private enum ThirtyStyle {
		/// `YEARFRAC` basis 0. The end-of-month test reads the **raw** start day.
		case spreadsheet
		/// The SIA standard. The test reads the start day **after** the February
		/// adjustment, so a February month-end start pulls the end back too.
		case sia
		/// 30E/360. A 31st end date is pulled back unconditionally, and there is no
		/// February rule at all.
		case european
	}

	private static func thirty360Days(from start: Date, to end: Date, style: ThirtyStyle) -> Int {
		let calendar = gregorianUTC
		let from = calendar.astronomicalComponents([.year, .month, .day], from: start)
		let to = calendar.astronomicalComponents([.year, .month, .day], from: end)

		guard let startYear = from.year, let startMonth = from.month, let startDay = from.day,
			  let endYear = to.year, let endMonth = to.month, let endDay = to.day else {
			return 0
		}

		// All three share one adjustment: a start date on the 31st becomes the 30th.
		//
		// February. The two American rules treat the last day of February as a 30th,
		// and when both ends are the last day of February they make the end a 30th
		// too. The European rule has no February case. Omitting this was a defect: it
		// made 28 February to 31 July count 153 days against the spreadsheet's 151,
		// and it went unnoticed because the convention had only ever been checked
		// against its own definition.
		//
		// The end date is where all three part company. European pulls a 31st back
		// unconditionally. The two American rules pull it back only when the start was
		// a 30th or 31st — and they disagree about *when* to ask. The spreadsheet asks
		// before the February adjustment; the SIA standard asks after. That single
		// ordering is the whole difference between 151 and 150 days for 28 February to
		// 31 July, and between 301 and 300 for 29 February to 31 December.
		let applyFebruary = style != .european
		let startIsFebruaryEnd = applyFebruary && Self.isLastDayOfFebruary(start)
		let endIsFebruaryEnd = applyFebruary && Self.isLastDayOfFebruary(end)

		var adjustedStartDay = startDay
		var adjustedEndDay = endDay

		if startIsFebruaryEnd, endIsFebruaryEnd { adjustedEndDay = 30 }
		if startIsFebruaryEnd { adjustedStartDay = 30 }

		let endIsPulledBack: Bool
		switch style {
		case .european:
			endIsPulledBack = endDay == 31
		case .spreadsheet:
			endIsPulledBack = endDay == 31 && startDay >= 30
		case .sia:
			endIsPulledBack = endDay == 31 && adjustedStartDay >= 30
		}
		if endIsPulledBack { adjustedEndDay = 30 }

		if adjustedStartDay == 31 { adjustedStartDay = 30 }

		return 360 * (endYear - startYear)
			+ 30 * (endMonth - startMonth)
			+ (adjustedEndDay - adjustedStartDay)
	}
}
