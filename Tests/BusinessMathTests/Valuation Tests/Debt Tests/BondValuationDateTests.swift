import Testing
import Foundation
@testable import BusinessMath

/// A bond built on, or valued as of, a date the Gregorian calendar cannot answer for.
///
/// Measured 2026-12-24 on the code before this suite (`bondprobe`; arm64 macOS with Xcode's Swift 6.4.2 and
/// x86_64 Linux on Starscream with Swift 6.4.3, identical output on both), for a 5% semiannual `Bond` and a 6%
/// annual `AmortizingBond` valued at NaN, `+.infinity`, `-.infinity` and one day either side of
/// the faithful span:
///
/// - `price` answered **0.0** for NaN, `+.infinity` and a date after the span, because every
///   `> asOf` comparison in `cashFlowSchedule` is false (NaN) or every flow is before the date,
///   so the schedule was empty and the sum of nothing is zero. The same 0.0 a matured bond
///   answers, which is why it reads as an answer.
/// - `cashFlowSchedule` was empty for those dates, and the *whole* schedule (20 flows, 1,475 per
///   1,000 of face) for `-.infinity` and a date before the span.
/// - `yieldToMaturity` threw `failedToConverge` ("the Newton correction ... is not a finite
///   number"), which names the iteration, not the date.
/// - The durations and convexity were NaN by `0 / 0`, by accident rather than by a check.
///
/// Now each value-returning method answers NaN, `yieldToMaturity` throws the calendar refusal,
/// and `cashFlowSchedule` (which the ``BondLike`` protocol does not let throw) lists every flow of
/// the bond with a NaN amount, so a sum over it is NaN and never the 0 of an empty list.
@Suite("A bond on, or valued as of, a date the calendar cannot answer for")
struct BondValuationDateTests {

	// MARK: - Fixtures (seconds from the reference date, computed outside the library)

	/// 2024-01-01T00:00:00Z.
	static let issue = Date(timeIntervalSinceReferenceDate: 725_760_000)

	/// 2029-01-01T00:00:00Z.
	static let maturity = Date(timeIntervalSinceReferenceDate: 883_612_800)

	/// 2026-07-01T00:00:00Z, an ordinary valuation date.
	static let midLife = Date(timeIntervalSinceReferenceDate: 804_556_800)

	/// 2030-01-01T00:00:00Z, after maturity: a legitimate date with nothing left to pay.
	static let afterMaturity = Date(timeIntervalSinceReferenceDate: 915_148_800)

	/// The semiannual coupon dates from 2024-07-01 to 2029-01-01.
	static let semiannualCouponSeconds: [Double] = [
		741_484_800, 757_382_400, 773_020_800, 788_918_400, 804_556_800,
		820_454_400, 836_092_800, 851_990_400, 867_715_200, 883_612_800
	]

	/// 1 January of 2025 to 2029: the amortizing bond's annual coupon and principal dates.
	static let annualSeconds: [Double] = [757_382_400, 788_918_400, 820_454_400, 851_990_400, 883_612_800]

	static var unanswerable: [(String, Double)] { CalendarDomainSafetyTests.unanswerable }

	static func bond(issue: Date = issue, maturity: Date = maturity) throws -> Bond<Double> {
		try Bond(faceValue: 1_000, couponRate: 0.05, maturityDate: maturity,
				 paymentFrequency: .semiAnnual, issueDate: issue)
	}

	static func amortization(firstDate: Date? = nil) -> [AmortizationPayment<Double>] {
		var dates = annualSeconds.map { Date(timeIntervalSinceReferenceDate: $0) }
		if let firstDate { dates[0] = firstDate }
		return dates.map { AmortizationPayment(date: $0, principalAmount: 200) }
	}

	static func amortizing(issue: Date = issue, maturity: Date = maturity,
						   schedule: [AmortizationPayment<Double>] = amortization()) throws -> AmortizingBond<Double> {
		try AmortizingBond(faceValue: 1_000, couponRate: 0.06, maturityDate: maturity,
						   paymentFrequency: .annual, issueDate: issue, amortizationSchedule: schedule)
	}

	/// The calendar refusal, naming the role of the date: not merely "it threw".
	static func isRefusal(_ error: any Error, role: String) -> Bool {
		guard case let BusinessMathError.invalidInput(message, _, _) = error else { return false }
		return message == "A date the Gregorian calendar cannot answer for was supplied as the \(role)"
	}

	static func seconds(_ flows: [BondCashFlow<Double>]) -> [Double] { flows.map { $0.date.timeIntervalSinceReferenceDate } }
	static func dates(_ flows: [BondCashFlow<Double>]) -> [Date] { flows.map { $0.date } }
	static func types(_ flows: [BondCashFlow<Double>]) -> [BondCashFlowType] { flows.map { $0.type } }
	static func amounts(_ flows: [BondCashFlow<Double>]) -> [Double] { flows.map { $0.amount } }
	static func allNaN(_ flows: [BondCashFlow<Double>]) -> Bool { flows.allSatisfy { $0.amount.isNaN } }

	// MARK: - Construction

	@Test("A bond on an unanswerable issue or maturity date throws, naming the date",
		  arguments: BondValuationDateTests.unanswerable)
	func bondConstructorThrows(name: String, seconds: Double) {
		let date = Date(timeIntervalSinceReferenceDate: seconds)
		#expect("issue \(name)") { _ = try Self.bond(issue: date) } throws: { Self.isRefusal($0, role: "issue date") }
		#expect("maturity \(name)") { _ = try Self.bond(maturity: date) } throws: { Self.isRefusal($0, role: "maturity date") }
	}

	@Test("An amortizing bond on an unanswerable date throws, naming the date",
		  arguments: BondValuationDateTests.unanswerable)
	func amortizingConstructorThrows(name: String, seconds: Double) {
		let date = Date(timeIntervalSinceReferenceDate: seconds)
		#expect("issue \(name)") { _ = try Self.amortizing(issue: date) } throws: { Self.isRefusal($0, role: "issue date") }
		#expect("maturity \(name)") { _ = try Self.amortizing(maturity: date) } throws: { Self.isRefusal($0, role: "maturity date") }
		#expect("amortization \(name)") {
			_ = try Self.amortizing(schedule: Self.amortization(firstDate: date))
		} throws: { Self.isRefusal($0, role: "amortization payment date") }
	}

	/// The control: the widest dates a caller is likely to use still build, and the faithful
	/// span's last second (506713-02-07T00:00:00Z) still walks to a finite schedule.
	@Test("The distant dates and the span's last second still build a bond")
	func distantDatesBuild() throws {
		let wide = try Bond<Double>(faceValue: 1_000, couponRate: 0.05, maturityDate: .distantFuture,
									paymentFrequency: .semiAnnual, issueDate: .distantPast)
		#expect(wide.maturityDate == .distantFuture)
		let lastSecond = Date(timeIntervalSinceReferenceDate: 15_927_175_497_600)
		let yearBefore = Date(timeIntervalSinceReferenceDate: 15_927_175_497_600 - 400 * 86_400)
		let edge = try Bond<Double>(faceValue: 1_000, couponRate: 0.05, maturityDate: lastSecond,
									paymentFrequency: .semiAnnual, issueDate: yearBefore)
		let flows = edge.cashFlowSchedule(asOf: yearBefore)
		// Three coupons of 25, counted back from maturity (at maturity and 6 and 12 months before;
		// 18 months before is before issue), and the principal. The forward walk before 2026-12-24
		// paid two, six and twelve months after issue, and lost the coupon at maturity.
		let check109: Bool = Self.amounts(flows) == [25, 25, 25, 1_000]
		#expect(check109)
		#expect(flows.last?.date == lastSecond)
	}

	// MARK: - Valuation date

	@Test("A bond valued as of an unanswerable date is NaN, and its yield refuses",
		  arguments: BondValuationDateTests.unanswerable)
	func bondValuationIsNaN(name: String, seconds: Double) throws {
		let asOf = Date(timeIntervalSinceReferenceDate: seconds)
		let bond = try Self.bond()
		let price: Double = bond.price(yield: 0.05, asOf: asOf)
		let macaulay: Double = bond.macaulayDuration(yield: 0.05, asOf: asOf)
		let modified: Double = bond.modifiedDuration(yield: 0.05, asOf: asOf)
		let convexity: Double = bond.convexity(yield: 0.05, asOf: asOf)
		#expect(price.isNaN, "price as of \(name): \(price)")
		#expect(macaulay.isNaN, "Macaulay as of \(name): \(macaulay)")
		#expect(modified.isNaN, "modified as of \(name): \(modified)")
		#expect(convexity.isNaN, "convexity as of \(name): \(convexity)")
		#expect("yield as of \(name)") {
			_ = try bond.yieldToMaturity(price: 950, asOf: asOf)
		} throws: { Self.isRefusal($0, role: "valuation date") }
	}

	@Test("An amortizing bond valued as of an unanswerable date is NaN, and its yield refuses",
		  arguments: BondValuationDateTests.unanswerable)
	func amortizingValuationIsNaN(name: String, seconds: Double) throws {
		let asOf = Date(timeIntervalSinceReferenceDate: seconds)
		let bond = try Self.amortizing()
		let price: Double = bond.price(yield: 0.06, asOf: asOf)
		let macaulay: Double = bond.macaulayDuration(yield: 0.06, asOf: asOf)
		let modified: Double = bond.modifiedDuration(yield: 0.06, asOf: asOf)
		let convexity: Double = bond.convexity(yield: 0.06, asOf: asOf)
		#expect(price.isNaN, "price as of \(name): \(price)")
		#expect(macaulay.isNaN, "Macaulay as of \(name): \(macaulay)")
		#expect(modified.isNaN, "modified as of \(name): \(modified)")
		#expect(convexity.isNaN, "convexity as of \(name): \(convexity)")
		#expect("yield as of \(name)") {
			_ = try bond.yieldToMaturity(price: 950, asOf: asOf)
		} throws: { Self.isRefusal($0, role: "valuation date") }
	}

	@Test("A zero-coupon bond's yield refuses an unanswerable valuation date",
		  arguments: BondValuationDateTests.unanswerable)
	func zeroCouponYieldRefuses(name: String, seconds: Double) throws {
		let date = Date(timeIntervalSinceReferenceDate: seconds)
		let ordinary = try ZeroCouponBond<Double>(faceValue: 1_000, maturityDate: Self.maturity, issueDate: Self.issue)
		#expect("as of \(name)") {
			_ = try ordinary.yieldToMaturity(price: 600, asOf: date)
		} throws: { Self.isRefusal($0, role: "valuation date") }
	}

	/// Measured on the code before this test: a zero-coupon bond accepted any date, and a NaN or
	/// `+.infinity` maturity gave an empty schedule (a price of NaN, but a sum of 0 over the flows).
	@Test("A zero-coupon bond on an unanswerable issue or maturity date throws, naming the date",
		  arguments: BondValuationDateTests.unanswerable)
	func zeroCouponConstructorThrows(name: String, seconds: Double) {
		let date = Date(timeIntervalSinceReferenceDate: seconds)
		#expect("issue \(name)") {
			_ = try ZeroCouponBond<Double>(faceValue: 1_000, maturityDate: Self.maturity, issueDate: date)
		} throws: { Self.isRefusal($0, role: "issue date") }
		#expect("maturity \(name)") {
			_ = try ZeroCouponBond<Double>(faceValue: 1_000, maturityDate: date, issueDate: Self.issue)
		} throws: { Self.isRefusal($0, role: "maturity date") }
	}

	// MARK: - Callable bonds

	/// Measured on the code before this suite (Linux, Swift 6.4.3; the trap also on macOS): `price` trapped (SIGILL, in
	/// `Int(_:)` of a non-finite interval) for a valuation date of NaN or either infinity; a date
	/// before the span priced at 0.00036 with an effective duration of 181. A call date the calendar
	/// cannot answer for matched no step of the tree, so the call was silently ignored: every such
	/// date priced the same 1,158.23 and answered an OAS of 0.0649. Such a call date is now refused
	/// by the constructor (`callableConstructorThrows`).
	@Test("A callable bond valued as of an unanswerable date is NaN",
		  arguments: BondValuationDateTests.unanswerable)
	func callableIsNaN(name: String, seconds: Double) throws {
		let date = Date(timeIntervalSinceReferenceDate: seconds)
		let bond = try Self.bond()
		// 2027-01-01T00:00:00Z.
		let ordinaryCall = CallProvision<Double>(date: Date(timeIntervalSinceReferenceDate: 820_454_400), callPrice: 1_020)
		let ordinary = try CallableBond(bond: bond, callSchedule: [ordinaryCall])

		let price: Double = ordinary.price(riskFreeRate: 0.03, spread: 0.01, volatility: 0.01, asOf: date)
		let duration: Double = ordinary.effectiveDuration(riskFreeRate: 0.03, spread: 0.01, volatility: 0.01, asOf: date)
		let option: Double = ordinary.callOptionValue(riskFreeRate: 0.03, spread: 0.01, volatility: 0.01, asOf: date)
		#expect(price.isNaN, "price as of \(name): \(price)")
		#expect(duration.isNaN, "effective duration as of \(name): \(duration)")
		#expect(option.isNaN, "call option value as of \(name): \(option)")
		#expect("OAS as of \(name)") {
			_ = try ordinary.optionAdjustedSpread(marketPrice: 990, riskFreeRate: 0.03, volatility: 0.01, asOf: date)
		} throws: { Self.isRefusal($0, role: "valuation date") }
	}

	@Test("A callable bond with a call date the calendar cannot answer for throws, naming it",
		  arguments: BondValuationDateTests.unanswerable)
	func callableConstructorThrows(name: String, seconds: Double) throws {
		let date = Date(timeIntervalSinceReferenceDate: seconds)
		let bond = try Self.bond()
		// 2027-01-01T00:00:00Z, then the unanswerable date: the second provision is the one named.
		let good = CallProvision<Double>(date: Date(timeIntervalSinceReferenceDate: 820_454_400), callPrice: 1_020)
		#expect("call on \(name)") {
			_ = try CallableBond(bond: bond, callSchedule: [good, CallProvision<Double>(date: date, callPrice: 1_010)])
		} throws: { Self.isRefusal($0, role: "call date") }
	}

	// MARK: - Cash-flow schedules

	@Test("A bond's schedule as of an unanswerable date lists every flow, each amount NaN",
		  arguments: BondValuationDateTests.unanswerable)
	func bondScheduleIsPoisoned(name: String, seconds: Double) throws {
		let asOf = Date(timeIntervalSinceReferenceDate: seconds)
		let flows = try Self.bond().cashFlowSchedule(asOf: asOf)
		let expectedSeconds: [Double] = Self.semiannualCouponSeconds + [883_612_800]
		let expectedTypes: [BondCashFlowType] = Array(repeating: .coupon, count: 10) + [.principal]
		let check175: Bool = Self.seconds(flows) == expectedSeconds
		#expect(check175, "as of \(name)")
		let check177: Bool = Self.types(flows) == expectedTypes
		#expect(check177, "as of \(name)")
		let check179: Bool = Self.allNaN(flows)
		#expect(check179, "as of \(name): \(Self.amounts(flows))")
	}

	@Test("An amortizing bond's schedule as of an unanswerable date lists every flow, each amount NaN",
		  arguments: BondValuationDateTests.unanswerable)
	func amortizingScheduleIsPoisoned(name: String, seconds: Double) throws {
		let asOf = Date(timeIntervalSinceReferenceDate: seconds)
		let flows = try Self.amortizing().cashFlowSchedule(asOf: asOf)
		var expectedSeconds: [Double] = []
		for second in Self.annualSeconds { expectedSeconds += [second, second] }
		let coupons: [Double] = Self.seconds(flows.filter { $0.type == .coupon })
		let principals: [Double] = Self.seconds(flows.filter { $0.type == .principal })
		let check192: Bool = Self.seconds(flows) == expectedSeconds
		#expect(check192, "as of \(name)")
		let annualBits: [UInt64] = Self.annualSeconds.map { $0.bitPattern }
		let couponBits: [UInt64] = coupons.map { $0.bitPattern }
		let principalBits: [UInt64] = principals.map { $0.bitPattern }
		#expect(couponBits == annualBits, "as of \(name)")
		#expect(principalBits == annualBits, "as of \(name)")
		let check196: Bool = Self.allNaN(flows)
		#expect(check196, "as of \(name): \(Self.amounts(flows))")
	}

	@Test("A zero-coupon schedule as of an unanswerable date is one NaN principal",
		  arguments: BondValuationDateTests.unanswerable)
	func zeroCouponScheduleIsPoisoned(name: String, seconds: Double) throws {
		let date = Date(timeIntervalSinceReferenceDate: seconds)
		let ordinary = try ZeroCouponBond<Double>(faceValue: 1_000, maturityDate: Self.maturity, issueDate: Self.issue)
		let byValuation = ordinary.cashFlowSchedule(asOf: date)
		let check208: Bool = Self.dates(byValuation) == [Self.maturity]
		#expect(check208, "as of \(name)")
		let check210: Bool = Self.types(byValuation) == [.principal]
		#expect(check210, "as of \(name)")
		let check212: Bool = Self.allNaN(byValuation)
		#expect(check212, "as of \(name): \(Self.amounts(byValuation))")
	}

	/// The control: a valuation date after maturity is a real date with nothing left to pay. The
	/// schedule is empty and the price is exactly zero, as before, for both coupon bonds.
	@Test("A bond valued after maturity has an empty schedule and a price of exactly zero")
	func maturedBondIsEmpty() throws {
		let bond = try Self.bond()
		let amortizing = try Self.amortizing()
		#expect(bond.cashFlowSchedule(asOf: Self.afterMaturity).count == 0)
		#expect(amortizing.cashFlowSchedule(asOf: Self.afterMaturity).count == 0)
		let price: Double = bond.price(yield: 0.05, asOf: Self.afterMaturity)
		let amortizingPrice: Double = amortizing.price(yield: 0.06, asOf: Self.afterMaturity)
		#expect(price.bitPattern == Double(0).bitPattern, "got \(price)")
		#expect(amortizingPrice.bitPattern == Double(0).bitPattern, "got \(amortizingPrice)")
	}

	/// The control: an ordinary valuation date still answers the measured schedule.
	@Test("A bond valued mid-life keeps its remaining flows")
	func midLifeScheduleUnchanged() throws {
		let flows = try Self.bond().cashFlowSchedule(asOf: Self.midLife)
		// Coupons strictly after 2026-07-01: five, then the principal.
		let expectedSeconds: [Double] = Array(Self.semiannualCouponSeconds.suffix(5)) + [883_612_800]
		let check243: Bool = Self.seconds(flows) == expectedSeconds
		#expect(check243)
		let check245: Bool = Self.amounts(flows) == [25, 25, 25, 25, 25, 1_000]
		#expect(check245)
	}
}
