import Testing
import Foundation
@testable import BusinessMath

/// A bond valued on or after its last flow: nothing is left to pay.
///
/// The rule, stated once on ``BondLike``: the schedule is empty, the price is exactly zero (the
/// value of no flows), `yieldToMaturity` throws (no flow, no yield), and the durations and
/// convexity are NaN (a weighted average over nothing is undefined). `CallableBond` follows it:
/// price zero, option value zero, effective duration NaN, and its OAS throws.
///
/// Measured on the code before this suite (`bondprobe`, arm64 macOS and x86_64 Linux, Swift 6.4.3,
/// identical): `Bond` and `AmortizingBond` already priced 0.0, but their yield threw
/// `failedToConverge` naming the iteration; `ZeroCouponBond` at maturity priced 1,000 with a yield
/// of `inf` and durations of 0, and a month after it priced **1,055.63** (the face compounded
/// forward), yield -0.369, Macaulay duration -1.11; `CallableBond` priced the face value, 1,000,
/// with an option value of -1,000.
@Suite("A bond with nothing left to pay")
struct MaturedBondTests {

	/// 2024-01-01T00:00:00Z.
	static let issue = Date(timeIntervalSinceReferenceDate: 725_760_000)

	/// 2029-01-01T00:00:00Z.
	static let maturity = Date(timeIntervalSinceReferenceDate: 883_612_800)

	/// The valuation dates with nothing left: maturity itself, and 2030-01-01T00:00:00Z.
	static let maturedDates: [(String, Double)] = [("at maturity", 883_612_800), ("after maturity", 915_148_800)]

	static func isNoFlowsRefusal(_ error: any Error) -> Bool {
		guard case let BusinessMathError.invalidInput(message, _, _) = error else { return false }
		return message == "No cash flows remain after the valuation date"
	}

	static func bond() throws -> Bond<Double> {
		try Bond(faceValue: 1_000, couponRate: 0.05, maturityDate: maturity,
				 paymentFrequency: .semiAnnual, issueDate: issue)
	}

	@Test("A coupon bond after its last flow: empty, zero, no yield, NaN durations",
		  arguments: MaturedBondTests.maturedDates)
	func couponBond(name: String, seconds: Double) throws {
		let asOf = Date(timeIntervalSinceReferenceDate: seconds)
		let bond = try Self.bond()
		let flows = bond.cashFlowSchedule(asOf: asOf)
		let price: Double = bond.price(yield: 0.05, asOf: asOf)
		let macaulay: Double = bond.macaulayDuration(yield: 0.05, asOf: asOf)
		let modified: Double = bond.modifiedDuration(yield: 0.05, asOf: asOf)
		let convexity: Double = bond.convexity(yield: 0.05, asOf: asOf)
		#expect(flows.count == 0, "\(name)")
		#expect(price.bitPattern == Double(0).bitPattern, "\(name): \(price)")
		#expect(macaulay.isNaN, "\(name): \(macaulay)")
		#expect(modified.isNaN, "\(name): \(modified)")
		#expect(convexity.isNaN, "\(name): \(convexity)")
		#expect("yield \(name)") { _ = try bond.yieldToMaturity(price: 950, asOf: asOf) } throws: { Self.isNoFlowsRefusal($0) }
	}

	@Test("An amortizing bond after its last flow: empty, zero, no yield, NaN durations",
		  arguments: MaturedBondTests.maturedDates)
	func amortizingBond(name: String, seconds: Double) throws {
		let asOf = Date(timeIntervalSinceReferenceDate: seconds)
		// 1 January 2025 to 2029.
		let dates: [Double] = [757_382_400, 788_918_400, 820_454_400, 851_990_400, 883_612_800]
		let schedule = dates.map { AmortizationPayment<Double>(date: Date(timeIntervalSinceReferenceDate: $0), principalAmount: 200) }
		let bond = try AmortizingBond(faceValue: 1_000, couponRate: 0.06, maturityDate: Self.maturity,
									  paymentFrequency: .annual, issueDate: Self.issue, amortizationSchedule: schedule)
		let flows = bond.cashFlowSchedule(asOf: asOf)
		let price: Double = bond.price(yield: 0.06, asOf: asOf)
		let macaulay: Double = bond.macaulayDuration(yield: 0.06, asOf: asOf)
		let modified: Double = bond.modifiedDuration(yield: 0.06, asOf: asOf)
		let convexity: Double = bond.convexity(yield: 0.06, asOf: asOf)
		#expect(flows.count == 0, "\(name)")
		#expect(price.bitPattern == Double(0).bitPattern, "\(name): \(price)")
		#expect(macaulay.isNaN, "\(name): \(macaulay)")
		#expect(modified.isNaN, "\(name): \(modified)")
		#expect(convexity.isNaN, "\(name): \(convexity)")
		#expect("yield \(name)") { _ = try bond.yieldToMaturity(price: 950, asOf: asOf) } throws: { Self.isNoFlowsRefusal($0) }
	}

	@Test("A zero-coupon bond on or after maturity: empty, zero, no yield, NaN durations",
		  arguments: MaturedBondTests.maturedDates)
	func zeroCouponBond(name: String, seconds: Double) throws {
		let asOf = Date(timeIntervalSinceReferenceDate: seconds)
		let bond = try ZeroCouponBond<Double>(faceValue: 1_000, maturityDate: Self.maturity, issueDate: Self.issue)
		let flows = bond.cashFlowSchedule(asOf: asOf)
		let price: Double = bond.price(yield: 0.05, asOf: asOf)
		let macaulay: Double = bond.macaulayDuration(yield: 0.05, asOf: asOf)
		let modified: Double = bond.modifiedDuration(yield: 0.05, asOf: asOf)
		let convexity: Double = bond.convexity(yield: 0.05, asOf: asOf)
		#expect(flows.count == 0, "\(name)")
		#expect(price.bitPattern == Double(0).bitPattern, "\(name): \(price)")
		#expect(macaulay.isNaN, "\(name): \(macaulay)")
		#expect(modified.isNaN, "\(name): \(modified)")
		#expect(convexity.isNaN, "\(name): \(convexity)")
		#expect("yield \(name)") { _ = try bond.yieldToMaturity(price: 600, asOf: asOf) } throws: { Self.isNoFlowsRefusal($0) }
	}

	@Test("A callable bond after its last flow: zero price, zero option, NaN duration, no OAS",
		  arguments: MaturedBondTests.maturedDates)
	func callableBond(name: String, seconds: Double) throws {
		let asOf = Date(timeIntervalSinceReferenceDate: seconds)
		// 2027-01-01T00:00:00Z.
		let call = CallProvision<Double>(date: Date(timeIntervalSinceReferenceDate: 820_454_400), callPrice: 1_020)
		let callable = try CallableBond(bond: try Self.bond(), callSchedule: [call])
		let price: Double = callable.price(riskFreeRate: 0.03, spread: 0.01, volatility: 0.01, asOf: asOf)
		let option: Double = callable.callOptionValue(riskFreeRate: 0.03, spread: 0.01, volatility: 0.01, asOf: asOf)
		let duration: Double = callable.effectiveDuration(riskFreeRate: 0.03, spread: 0.01, volatility: 0.01, asOf: asOf)
		#expect(price.bitPattern == Double(0).bitPattern, "\(name): \(price)")
		#expect(option.bitPattern == Double(0).bitPattern, "\(name): \(option)")
		#expect(duration.isNaN, "\(name): \(duration)")
		#expect("OAS \(name)") {
			_ = try callable.optionAdjustedSpread(marketPrice: 990, riskFreeRate: 0.03, volatility: 0.01, asOf: asOf)
		} throws: { Self.isNoFlowsRefusal($0) }
	}
}
