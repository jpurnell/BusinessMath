import Testing
import Foundation
@testable import BusinessMath

/// A date the Gregorian calendar cannot answer for is refused, and never traps or clamps.
///
/// Measured 2026-12-23 with a Foundation-only probe, one child process per API and date, on
/// Darwin (macOS 27, arm64, Swift 6.4.3) and Linux (Starscream, x86_64, Swift 6.4.3):
///
/// - **NaN.** Linux traps (SIGILL, exit 132) in `startOfDay`, in `date(byAdding:)` for days,
///   months, years and component sets, in `dateComponents` asked for seconds or nanoseconds, and
///   in `dateComponents([.day], from: nan, to:)`. Darwin answers the Julian epoch instead.
/// - **Everything else non-faithful.** No trap on either platform, and the two agree: every
///   instant after 506713-02-07 (`+.infinity` and `.greatestFiniteMagnitude` included) reads as
///   that day, and every instant before noon on 4713-01-01 BCE reads as the Julian epoch. A
///   clamped date is a real-looking date, so a day count across one is a real-looking number:
///   184,334,207 days from 2023 to `+.infinity`.
///
/// So a pathological date was either a trap or a confident wrong answer, depending on the
/// platform. The library now refuses it at each public entry point that hands a caller's date to
/// the calendar: `NaN` from a function that answers a real number, a thrown
/// `BusinessMathError.invalidInput` from one that already throws, and a
/// `DecodingError.dataCorrupted` from the `Period` decoder.
///
/// Each "does not trap" case runs in a child process, so a trap fails one test instead of ending
/// the run. A child cannot be handed a value (the swift-testing in Xcode 26.3 rejects a capture
/// list in `#expect(processExitsWith:)`), so each one walks the static ``unanswerable`` table.
@Suite("A date the calendar cannot answer for is refused, never trapped on or clamped")
struct CalendarDomainSafetyTests {

	// MARK: - Fixtures

	/// Dates the calendar cannot answer for, as seconds from the reference date.
	///
	/// The two finite bounds are one day outside the faithful span measured by the probe
	/// described on the type, written out here rather than read from the library so the test
	/// does not take its expectation from the code under test.
	static let unanswerable: [(String, Double)] = [
		("nan", .nan),
		("+infinity", .infinity),
		("-infinity", -.infinity),
		("greatestFinite", .greatestFiniteMagnitude),
		("-greatestFinite", -.greatestFiniteMagnitude),
		("a day after 506713-02-07", 15_927_175_497_600 + 86_400),
		("a day before noon, 4713-01-01 BCE", -211_845_067_200 - 86_400)
	]

	/// 2024-01-01T00:00:00Z.
	static let january2024 = Date(timeIntervalSinceReferenceDate: 725_846_400)

	/// 2025-01-01T00:00:00Z.
	static let january2025 = Date(timeIntervalSinceReferenceDate: 757_382_400)

	/// 2024-07-01T00:00:00Z.
	static let july2024 = Date(timeIntervalSinceReferenceDate: 741_484_800)

	/// The ladder period types, as the raw values `Period` encodes them with.
	static let ladderTypes: [PeriodType] = [
		.millisecond, .second, .minute, .hourly, .daily, .monthly, .quarterly, .semiannual, .annual
	]

	/// A `Period` payload with `seconds` written the way JSON can carry a non-finite number.
	static func periodJSON(type: PeriodType, seconds: Double) -> Data {
		let dateText: String
		if seconds.isNaN {
			dateText = "\"NaN\""
		} else if seconds == .infinity {
			dateText = "\"Infinity\""
		} else if seconds == -.infinity {
			dateText = "\"-Infinity\""
		} else {
			dateText = "\(seconds)"
		}
		return Data("{\"type\":\(type.rawValue),\"date\":\(dateText)}".utf8)
	}

	/// A decoder that accepts the non-finite spellings in ``periodJSON(type:seconds:)``.
	static func lenientDecoder() -> JSONDecoder {
		let decoder = JSONDecoder()
		decoder.nonConformingFloatDecodingStrategy = .convertFromString(
			positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
		return decoder
	}

	// MARK: - Child-process bodies (one per entry point, every unanswerable date)

	static func everyDayCount() {
		for (_, seconds) in unanswerable {
			let date = Date(timeIntervalSinceReferenceDate: seconds)
			for convention in DayCountConvention.allCases {
				_ = convention.days(from: january2024, to: date)
				_ = convention.days(from: date, to: january2024)
				let forward: Double = convention.yearFraction(from: january2024, to: date)
				let backward: Double = convention.yearFraction(from: date, to: january2024)
				_ = (forward, backward)
			}
		}
	}

	static func everyXNPV() {
		for (_, seconds) in unanswerable {
			let date = Date(timeIntervalSinceReferenceDate: seconds)
			_ = try? xnpv(rate: 0.1, dates: [january2024, date], cashFlows: [-100.0, 110.0])
			_ = try? xnpv(rate: 0.1, dates: [date, january2025], cashFlows: [-100.0, 110.0])
			_ = try? xirr(dates: [january2024, date], cashFlows: [-100.0, 110.0])
		}
	}

	static func everyDecodedPeriod() {
		let decoder = lenientDecoder()
		let reference = Period.month(year: 2024, month: 1)
		for (_, seconds) in unanswerable {
			for type in ladderTypes {
				guard let period = try? decoder.decode(Period.self, from: periodJSON(type: type, seconds: seconds)) else {
					continue
				}
				_ = period.label
				_ = period.endDate
				_ = period.next()
				_ = period.year
				_ = try? reference.distance(to: period)
				_ = period.months()
				_ = period.quarters()
			}
		}
	}

	static func everyDebtSchedule() {
		for (_, seconds) in unanswerable {
			let date = Date(timeIntervalSinceReferenceDate: seconds)
			let late = DebtInstrument(principal: 1_000, interestRate: 0.05, startDate: january2024,
									  maturityDate: date, paymentFrequency: .monthly,
									  amortizationType: .levelPayment)
			let early = DebtInstrument(principal: 1_000, interestRate: 0.05, startDate: date,
									   maturityDate: january2025, paymentFrequency: .monthly,
									   amortizationType: .levelPayment)
			_ = try? late.schedule()
			_ = try? early.schedule()
		}
	}

	static func everyAccrual() {
		for (_, seconds) in unanswerable {
			let date = Date(timeIntervalSinceReferenceDate: seconds)
			let byIssue: Double? = try? accruedInterest(issue: date, firstInterest: july2024,
														settlement: january2025, rate: 0.05)
			let byFirst: Double? = try? accruedInterest(issue: january2024, firstInterest: date,
														settlement: january2025, rate: 0.05)
			let bySettlement: Double? = try? accruedInterest(issue: january2024, firstInterest: july2024,
															 settlement: date, rate: 0.05)
			_ = (byIssue, byFirst, bySettlement)
			_ = try? CouponPeriod<Double>(settlement: january2024, maturity: date)
			_ = try? CouponPeriod<Double>(settlement: date, maturity: january2025)
		}
	}

	// MARK: - No entry point traps

	#if os(macOS) || os(Linux)
	@Test("Day counts and year fractions do not trap", .requiresUnsanitizedRuntime)
	func dayCountsDoNotTrap() async {
		await #expect(processExitsWith: .success) { CalendarDomainSafetyTests.everyDayCount() }
	}

	@Test("xnpv and xirr do not trap", .requiresUnsanitizedRuntime)
	func xnpvDoesNotTrap() async {
		await #expect(processExitsWith: .success) { CalendarDomainSafetyTests.everyXNPV() }
	}

	@Test("A decoded period does not trap", .requiresUnsanitizedRuntime)
	func decodedPeriodDoesNotTrap() async {
		await #expect(processExitsWith: .success) { CalendarDomainSafetyTests.everyDecodedPeriod() }
	}

	@Test("A debt schedule does not trap", .requiresUnsanitizedRuntime)
	func debtScheduleDoesNotTrap() async {
		await #expect(processExitsWith: .success) { CalendarDomainSafetyTests.everyDebtSchedule() }
	}

	@Test("Accrued interest and coupon periods do not trap", .requiresUnsanitizedRuntime)
	func accrualDoesNotTrap() async {
		await #expect(processExitsWith: .success) { CalendarDomainSafetyTests.everyAccrual() }
	}

	/// Builds a ``Bond`` (`amortizing == false`) or an ``AmortizingBond`` whose `role` date is
	/// entry `index` of ``unanswerable``. Run in a child, where the constructor must stop it.
	static func buildBond(index: Int, maturity: Bool, amortizing: Bool) {
		let date = Date(timeIntervalSinceReferenceDate: unanswerable[index].1)
		let issue = maturity ? january2024 : date
		let matures = maturity ? date : january2025
		if amortizing {
			_ = AmortizingBond<Double>(faceValue: 1_000, couponRate: 0.05, maturityDate: matures,
									   paymentFrequency: .semiAnnual, issueDate: issue,
									   amortizationSchedule: [])
		} else {
			_ = Bond<Double>(faceValue: 1_000, couponRate: 0.05, maturityDate: matures,
							 paymentFrequency: .semiAnnual, issueDate: issue)
		}
	}

	/// A bond cannot be built on a date the calendar cannot answer for: the constructor's
	/// precondition stops it, as ``Period/custom(start:end:)``'s does. Unguarded, a maturity of
	/// `+.infinity` left `cashFlowSchedule` running past a 30-second limit (measured on macOS and
	/// Linux, Swift 6.4.3), and a NaN issue date priced the bond with no coupons.
	///
	/// One literal closure per date, because the closure cannot capture the index.
	@Test("A bond on an unanswerable date is stopped by its constructor",
		  .requiresUnsanitizedRuntime,
		  arguments: [false, true])
	func bondConstructorRefuses(amortizing: Bool) async {
		#expect(Self.unanswerable.count == 7, "one exit test per entry below")
		if amortizing {
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 0, maturity: true, amortizing: true) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 1, maturity: true, amortizing: true) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 2, maturity: true, amortizing: true) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 3, maturity: true, amortizing: true) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 4, maturity: true, amortizing: true) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 5, maturity: true, amortizing: true) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 6, maturity: true, amortizing: true) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 0, maturity: false, amortizing: true) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 1, maturity: false, amortizing: true) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 2, maturity: false, amortizing: true) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 3, maturity: false, amortizing: true) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 4, maturity: false, amortizing: true) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 5, maturity: false, amortizing: true) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 6, maturity: false, amortizing: true) }
		} else {
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 0, maturity: true, amortizing: false) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 1, maturity: true, amortizing: false) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 2, maturity: true, amortizing: false) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 3, maturity: true, amortizing: false) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 4, maturity: true, amortizing: false) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 5, maturity: true, amortizing: false) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 6, maturity: true, amortizing: false) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 0, maturity: false, amortizing: false) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 1, maturity: false, amortizing: false) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 2, maturity: false, amortizing: false) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 3, maturity: false, amortizing: false) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 4, maturity: false, amortizing: false) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 5, maturity: false, amortizing: false) }
			await #expect(processExitsWith: .failure) { CalendarDomainSafetyTests.buildBond(index: 6, maturity: false, amortizing: false) }
		}
	}

	/// The control for the exit tests above: the distant dates still build a bond.
	@Test("A bond on the distant dates still builds", .requiresUnsanitizedRuntime)
	func bondOnDistantDatesBuilds() async {
		await #expect(processExitsWith: .success) {
			_ = Bond<Double>(faceValue: 1_000, couponRate: 0.05, maturityDate: .distantFuture,
							 paymentFrequency: .semiAnnual, issueDate: .distantPast)
		}
	}
	#endif

	// MARK: - What each entry point answers instead

	@Test("A day count to or from an unanswerable date is NaN, under every convention",
		  arguments: CalendarDomainSafetyTests.unanswerable)
	func dayCountIsNaN(name: String, seconds: Double) {
		let date = Date(timeIntervalSinceReferenceDate: seconds)
		for convention in DayCountConvention.allCases {
			let forwardDays: Double = convention.days(from: Self.january2024, to: date)
			let backwardDays: Double = convention.days(from: date, to: Self.january2024)
			let forwardYears: Double = convention.yearFraction(from: Self.january2024, to: date)
			let backwardYears: Double = convention.yearFraction(from: date, to: Self.january2024)
			#expect(forwardDays.isNaN, "\(convention) days to \(name): \(forwardDays)")
			#expect(backwardDays.isNaN, "\(convention) days from \(name): \(backwardDays)")
			#expect(forwardYears.isNaN, "\(convention) years to \(name): \(forwardYears)")
			#expect(backwardYears.isNaN, "\(convention) years from \(name): \(backwardYears)")
		}
	}

	/// The control: the widest span a caller is likely to use still counts exactly.
	///
	/// `distantPast` to `distantFuture` reads as 0001-01-01 to 4001-01-01, but Foundation's
	/// Gregorian calendar is Julian before 15 October 1582, and Julian 0001-01-01 is Gregorian
	/// 0000-12-30. So the actual count is two days more than ten 400-year Gregorian cycles
	/// (1,460,970): 1,460,972, which is also the elapsed time, (63,113,904,000 + 63,114,076,800)
	/// seconds / 86,400, both dates being UTC midnights. ISDA sees 4,000 whole calendar years, and
	/// 30/360 sees 4,000 × 360 days, because both read the calendar's year-month-day.
	@Test("The distant dates still count exactly")
	func distantDatesStillCount() {
		let actual: Double = DayCountConvention.actual365.days(from: .distantPast, to: .distantFuture)
		let thirty: Double = DayCountConvention.thirty360.days(from: .distantPast, to: .distantFuture)
		let isda: Double = DayCountConvention.isdaActualActual.yearFraction(from: .distantPast, to: .distantFuture)
		#expect(actual.bitPattern == Double(1_460_972).bitPattern, "got \(actual)")
		#expect(thirty.bitPattern == Double(1_440_000).bitPattern, "got \(thirty)")
		#expect(isda.bitPattern == Double(4_000).bitPattern, "got \(isda)")
	}

	@Test("xnpv over an unanswerable date is NaN, and xirr refuses to converge",
		  arguments: CalendarDomainSafetyTests.unanswerable)
	func xnpvIsNaN(name: String, seconds: Double) throws {
		let date = Date(timeIntervalSinceReferenceDate: seconds)
		let later: Double = try xnpv(rate: 0.1, dates: [Self.january2024, date], cashFlows: [-100.0, 110.0])
		let first: Double = try xnpv(rate: 0.1, dates: [date, Self.january2025], cashFlows: [-100.0, 110.0])
		#expect(later.isNaN, "\(name) as a later date: \(later)")
		#expect(first.isNaN, "\(name) as the base date: \(first)")
		#expect {
			_ = try xirr(dates: [Self.january2024, date], cashFlows: [-100.0, 110.0])
		} throws: { error in
			guard case XNPVError.convergenceFailed = error else { return false }
			return true
		}
	}

	/// Measured on the unguarded code: a zero-coupon bond maturing at `-.infinity` priced at
	/// 6.47e145 per 1,000 of face on Linux, and one valued as of `+.infinity` at `inf`; a NaN date
	/// trapped. The price is the face discounted over a year fraction, and there is none.
	@Test("A zero-coupon bond priced across an unanswerable date is NaN",
		  arguments: CalendarDomainSafetyTests.unanswerable)
	func zeroCouponPriceIsNaN(name: String, seconds: Double) {
		let date = Date(timeIntervalSinceReferenceDate: seconds)
		let maturing = ZeroCouponBond<Double>(faceValue: 1_000, maturityDate: date, issueDate: Self.january2024)
		let ordinary = ZeroCouponBond<Double>(faceValue: 1_000, maturityDate: Self.january2025, issueDate: Self.january2024)
		let byMaturity: Double = maturing.price(yield: 0.05, asOf: Self.july2024)
		let byValuation: Double = ordinary.price(yield: 0.05, asOf: date)
		#expect(byMaturity.isNaN, "maturity \(name): \(byMaturity)")
		#expect(byValuation.isNaN, "as of \(name): \(byValuation)")
	}

	@Test("A period whose date the calendar cannot answer for is not decoded",
		  arguments: CalendarDomainSafetyTests.unanswerable)
	func periodDecodingRefuses(name: String, seconds: Double) {
		let decoder = Self.lenientDecoder()
		for type in Self.ladderTypes {
			#expect("\(type) at \(name)") {
				_ = try decoder.decode(Period.self, from: Self.periodJSON(type: type, seconds: seconds))
			} throws: { error in
				guard case let DecodingError.dataCorrupted(context) = error else { return false }
				return context.codingPath.map(\.stringValue) == ["date"]
					&& context.debugDescription.hasPrefix("A period's date must be one the Gregorian calendar can answer for")
			}
		}
	}

	@Test("A debt schedule with an unanswerable date throws invalidInput",
		  arguments: CalendarDomainSafetyTests.unanswerable)
	func debtScheduleRefuses(name: String, seconds: Double) {
		let date = Date(timeIntervalSinceReferenceDate: seconds)
		let late = DebtInstrument(principal: 1_000, interestRate: 0.05, startDate: Self.january2024,
								  maturityDate: date, paymentFrequency: .monthly,
								  amortizationType: .levelPayment)
		let early = DebtInstrument(principal: 1_000, interestRate: 0.05, startDate: date,
								   maturityDate: Self.january2025, paymentFrequency: .monthly,
								   amortizationType: .levelPayment)
		for (role, instrument) in [("maturity", late), ("start", early)] {
			#expect("\(role) \(name)") {
				_ = try instrument.schedule()
			} throws: { error in
				Self.isCalendarRefusal(error)
			}
		}
	}

	@Test("Accrued interest with an unanswerable date throws invalidInput",
		  arguments: CalendarDomainSafetyTests.unanswerable)
	func accrualRefuses(name: String, seconds: Double) {
		let date = Date(timeIntervalSinceReferenceDate: seconds)
		#expect("issue \(name)") {
			let value: Double = try accruedInterest(issue: date, firstInterest: Self.july2024,
													settlement: Self.january2025, rate: 0.05)
			_ = value
		} throws: { error in Self.isCalendarRefusal(error) }
		#expect("first interest \(name)") {
			let value: Double = try accruedInterest(issue: Self.january2024, firstInterest: date,
													settlement: Self.january2025, rate: 0.05)
			_ = value
		} throws: { error in Self.isCalendarRefusal(error) }
		#expect("settlement \(name)") {
			let value: Double = try accruedInterest(issue: Self.january2024, firstInterest: Self.july2024,
													settlement: date, rate: 0.05)
			_ = value
		} throws: { error in Self.isCalendarRefusal(error) }
	}

	@Test("A coupon period with an unanswerable date throws invalidInput",
		  arguments: CalendarDomainSafetyTests.unanswerable)
	func couponPeriodRefuses(name: String, seconds: Double) {
		let date = Date(timeIntervalSinceReferenceDate: seconds)
		#expect("maturity \(name)") {
			_ = try CouponPeriod<Double>(settlement: Self.january2024, maturity: date)
		} throws: { error in Self.isCalendarRefusal(error) }
		#expect("settlement \(name)") {
			_ = try CouponPeriod<Double>(settlement: date, maturity: Self.january2025)
		} throws: { error in Self.isCalendarRefusal(error) }
	}

	/// A schedule walk that stops at its bound without arriving is a refusal, not an answer.
	///
	/// Both dates are ones the calendar answers for; the span is simply longer than the walk.
	/// Measured on the unguarded code: settlement 2023-03-08 with maturity `distantFuture`
	/// answered 1,200 coupons remaining and -496,013 days accrued.
	@Test("A coupon schedule longer than the walk's bound is refused")
	func couponWalkBoundRefuses() {
		#expect {
			_ = try CouponPeriod<Double>(settlement: Self.january2024, maturity: .distantFuture)
		} throws: { error in
			guard case let BusinessMathError.invalidInput(message, _, _) = error else { return false }
			return message == "Settlement lies more coupon periods before maturity than the schedule walk allows"
		}
	}

	@Test("A quasi-coupon grid longer than the walk's bound is refused")
	func accrualWalkBoundRefuses() {
		#expect {
			let value: Double = try accruedInterest(issue: .distantPast, firstInterest: Self.july2024,
													settlement: Self.january2025, rate: 0.05)
			_ = value
		} throws: { error in
			guard case let BusinessMathError.invalidInput(message, _, _) = error else { return false }
			return message == "The quasi-coupon grid from issue to settlement is longer than the walk allows"
		}
	}

	/// The refusal these entry points share: `invalidInput`, naming the calendar as the reason,
	/// so it cannot be confused with an ordering or frequency refusal from the same function.
	static func isCalendarRefusal(_ error: any Error) -> Bool {
		guard case let BusinessMathError.invalidInput(message, _, _) = error else { return false }
		return message.hasPrefix("A date the Gregorian calendar cannot answer for")
	}
}
