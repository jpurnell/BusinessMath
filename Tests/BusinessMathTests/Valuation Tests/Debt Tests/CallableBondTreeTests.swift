import Testing
import Foundation
@testable import BusinessMath

/// The callable-bond tree against an independent implementation of its documented model.
///
/// `Fixtures/callableBondTree.json` is written by `Scripts/reference-fixtures/generate_callable_bond_tree.py`:
/// the model stated on ``CallableBond/price(riskFreeRate:spread:volatility:asOf:steps:)``, written out
/// in mpmath at 50 digits, for ten fixed bonds (no draws). The fixture also carries the coupon
/// schedule, generated there as the library generates it, and the first check is that the
/// library's schedule is that one.
///
/// What was wrong before (2026-12-24, reproduced bit for bit in Python by
/// `Scripts/reference-fixtures/callable_tree_before.py`): a five-year 5% bond with no call in
/// effect priced 1,158.23 against 1,046.56 for its flows discounted continuously at the same rate.
/// Each coupon was matched to every step within one step's length of it, so it was counted at two
/// steps (13 of 13 coupons); the rate was floored at 0.1%; time was seconds over 365.25 days, not the
/// bond's day count; a call capped the value *including* the coupon paid on that date; and
/// `callOptionValue` subtracted the tree from `Bond.price` at the same number read as a semiannual
/// yield, so it measured compounding, not the option (-109.32 in the probe).
@Suite("Callable bond tree against an independent oracle")
struct CallableBondTreeTests {

	struct Call: Decodable { let date: Double; let price: String }
	struct Flow: Decodable { let date: Double; let amount: String }
	struct Case: Decodable {
		let name: String
		let issue: Double
		let maturity: Double
		let asOf: Double
		let couponRate: String
		let periodsPerYear: Int
		let face: String
		let calls: [Call]
		let riskFreeRate: String
		let spread: String
		let volatility: String
		let steps: Int
		let flows: [Flow]
		let price: String
		let noCallPrice: String
		let callOptionValue: String
		let effectiveDuration: String
		let marketPrice: String
		let optionAdjustedSpread: String
	}
	struct Fixture: Decodable { let cases: [Case] }
	struct FixtureMissing: Error {}
	struct BadNumber: Error { let text: String }

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "callableBondTree", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "callableBondTree", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	static func number(_ text: String) throws -> Double {
		guard let value = Double(text) else { throw BadNumber(text: text) }
		return value
	}

	static func frequency(_ perYear: Int) -> PaymentFrequency {
		switch perYear {
		case 12: return .monthly
		case 4: return .quarterly
		case 1: return .annual
		default: return .semiAnnual
		}
	}

	static func instruments(_ item: Case) throws -> (bond: Bond<Double>, callable: CallableBond<Double>, plain: CallableBond<Double>) {
		let bond = try Bond<Double>(faceValue: try number(item.face), couponRate: try number(item.couponRate),
									maturityDate: Date(timeIntervalSinceReferenceDate: item.maturity),
									paymentFrequency: frequency(item.periodsPerYear),
									issueDate: Date(timeIntervalSinceReferenceDate: item.issue))
		var calls: [CallProvision<Double>] = []
		for call in item.calls {
			calls.append(CallProvision(date: Date(timeIntervalSinceReferenceDate: call.date), callPrice: try number(call.price)))
		}
		return (bond, try CallableBond(bond: bond, callSchedule: calls), try CallableBond(bond: bond, callSchedule: []))
	}

	static func relative(_ value: Double, _ expected: Double) -> Double {
		let gap: Double = abs(value - expected)
		let scale: Double = Swift.max(abs(expected), 1)
		return gap / scale
	}

	// MARK: - Ceilings
	//
	// Measured 2026-12-24 with `bondprobe oracle` (Swift 6.4.3; arm64 macOS and x86_64 Linux agree to
	// the last bit except one OAS, an ulp apart). Each ceiling is about twice the worst case measured.

	/// Price and no-call price, relative to the oracle: measured 3.04e-15 (the 200-step no-call price).
	static let priceCeiling: Double = 6e-15
	/// Option value, absolute error over the no-call price: it is the difference of two prices of about
	/// 1,000, so it carries their rounding, not its own size's. Measured 1.48e-15 (200 steps); relative to
	/// the option itself that is 1.6e-14 there and 2.3e-13 where the option is 3.89.
	static let optionCeiling: Double = 3e-15
	/// Effective duration, relative: measured 1.57e-14 (a difference of two prices over 2 P h, h = 0.01).
	static let durationCeiling: Double = 3e-14
	/// OAS, absolute, in rate units: measured 1.65e-16.
	static let spreadCeiling: Double = 4e-16
	/// The volatility-free tree against `Bond.price` at the equivalent yield, relative: measured 2.10e-15.
	static let zeroVolatilityCeiling: Double = 4e-15

	// MARK: - Tests

	@Test("The fixture has its ten cases, and the library generates the same schedules")
	func schedulesMatch() throws {
		let cases = try Self.fixture().cases
		#expect(cases.count == 10)
		for item in cases {
			let bond = try Self.instruments(item).bond
			let flows = bond.cashFlowSchedule(asOf: Date(timeIntervalSinceReferenceDate: item.asOf))
			let dates: [Double] = flows.map { $0.date.timeIntervalSinceReferenceDate }
			let amounts: [Double] = flows.map { $0.amount }
			let expectedDates: [Double] = item.flows.map { $0.date }
			let expectedAmounts: [Double] = try item.flows.map { try Self.number($0.amount) }
			let dateBits: [UInt64] = dates.map { $0.bitPattern }
			let expectedDateBits: [UInt64] = expectedDates.map { $0.bitPattern }
			let amountBits: [UInt64] = amounts.map { $0.bitPattern }
			let expectedAmountBits: [UInt64] = expectedAmounts.map { $0.bitPattern }
			#expect(dateBits == expectedDateBits, "\(item.name)")
			#expect(amountBits == expectedAmountBits, "\(item.name)")
		}
	}

	@Test("Callable price, no-call price and option value match the oracle")
	func pricesMatch() throws {
		for item in try Self.fixture().cases {
			let (_, callable, plain) = try Self.instruments(item)
			let asOf = Date(timeIntervalSinceReferenceDate: item.asOf)
			let rate: Double = try Self.number(item.riskFreeRate)
			let spread: Double = try Self.number(item.spread)
			let sigma: Double = try Self.number(item.volatility)
			let price: Double = callable.price(riskFreeRate: rate, spread: spread, volatility: sigma, asOf: asOf, steps: item.steps)
			let noCall: Double = plain.price(riskFreeRate: rate, spread: spread, volatility: sigma, asOf: asOf, steps: item.steps)
			let option: Double = callable.callOptionValue(riskFreeRate: rate, spread: spread, volatility: sigma,
														  asOf: asOf, steps: item.steps)
			let priceError: Double = Self.relative(price, try Self.number(item.price))
			let noCallError: Double = Self.relative(noCall, try Self.number(item.noCallPrice))
			let optionGap: Double = abs(option - (try Self.number(item.callOptionValue)))
			let optionError: Double = optionGap / (try Self.number(item.noCallPrice))
			#expect(priceError <= Self.priceCeiling, "\(item.name): price \(price), error \(priceError)")
			#expect(noCallError <= Self.priceCeiling, "\(item.name): no-call price \(noCall), error \(noCallError)")
			#expect(optionError <= Self.optionCeiling, "\(item.name): option \(option), error \(optionError)")
		}
	}

	@Test("Effective duration matches the oracle")
	func durationMatches() throws {
		for item in try Self.fixture().cases {
			let callable = try Self.instruments(item).callable
			let duration: Double = callable.effectiveDuration(
				riskFreeRate: try Self.number(item.riskFreeRate), spread: try Self.number(item.spread),
				volatility: try Self.number(item.volatility), asOf: Date(timeIntervalSinceReferenceDate: item.asOf),
				steps: item.steps)
			let expected: Double = try Self.number(item.effectiveDuration)
			let gap: Double = abs(duration - expected)
			let error: Double = gap / Swift.max(abs(expected), 1)
			#expect(error <= Self.durationCeiling, "\(item.name): \(duration) against \(expected)")
		}
	}

	@Test("The option-adjusted spread recovers the oracle's root")
	func spreadMatches() throws {
		for item in try Self.fixture().cases {
			let callable = try Self.instruments(item).callable
			let spread: Double = try callable.optionAdjustedSpread(
				marketPrice: try Self.number(item.marketPrice), riskFreeRate: try Self.number(item.riskFreeRate),
				volatility: try Self.number(item.volatility), asOf: Date(timeIntervalSinceReferenceDate: item.asOf),
				steps: item.steps)
			let expected: Double = try Self.number(item.optionAdjustedSpread)
			let error: Double = abs(spread - expected)
			#expect(error <= Self.spreadCeiling, "\(item.name): \(spread) against \(expected)")
		}
	}

	/// An issuer's call can only take value from the holder: the option is never negative.
	@Test("The call option value is never negative")
	func optionNeverNegative() throws {
		let spreads: [Double] = [-0.02, 0, 0.01, 0.03, 0.08]
		for item in try Self.fixture().cases {
			let callable = try Self.instruments(item).callable
			for spread in spreads {
				let option: Double = callable.callOptionValue(
					riskFreeRate: try Self.number(item.riskFreeRate), spread: spread,
					volatility: try Self.number(item.volatility), asOf: Date(timeIntervalSinceReferenceDate: item.asOf),
					steps: item.steps)
				#expect(option >= 0, "\(item.name) at spread \(spread): \(option)")
			}
		}
	}

	/// With no volatility and no call the tree discounts each flow at `exp(-r t)`, which is
	/// `Bond.price` at the yield `m (exp(r / m) - 1)` compounded `m` times a year.
	@Test("With no volatility and no call the tree is Bond.price at the equivalent yield")
	func zeroVolatilityIsBondPrice() throws {
		// (issue, maturity, as of) as seconds of UTC midnights; coupon; frequency; r + spread.
		let bonds: [(Double, Double, Double, Double, PaymentFrequency, Double)] = [
			(726_969_600, 1_042_588_800, 726_969_600, 0.06, .semiAnnual, 0.05),   // 2024-01-15 to 2034-01-15
			(726_969_600, 947_894_400, 762_998_400, 0.05, .quarterly, 0.035),      // to 2031-01-15, as of 2025-03-07
			(726_969_600, 821_664_000, 726_969_600, 0.04, .monthly, 0.01),         // to 2027-01-15
			(726_969_600, 884_822_400, 758_592_000, 0.01, .annual, -0.005)         // to 2029-01-15, as of 2025-01-15
		]
		for (issue, maturity, asOfSeconds, coupon, frequency, rate) in bonds {
			let bond = try Bond<Double>(faceValue: 1_000, couponRate: coupon,
										maturityDate: Date(timeIntervalSinceReferenceDate: maturity),
										paymentFrequency: frequency, issueDate: Date(timeIntervalSinceReferenceDate: issue))
			let asOf = Date(timeIntervalSinceReferenceDate: asOfSeconds)
			let tree: Double = try CallableBond(bond: bond, callSchedule: []).price(
				riskFreeRate: rate, spread: 0, volatility: 0, asOf: asOf)
			let perYear = Double(frequency.periodsPerYear)
			let growth: Double = Foundation.exp(rate / perYear)
			let equivalentYield: Double = perYear * (growth - 1)
			let expected: Double = bond.price(yield: equivalentYield, asOf: asOf)
			let error: Double = Self.relative(tree, expected)
			#expect(error <= Self.zeroVolatilityCeiling, "\(frequency) at \(rate): tree \(tree), bond \(expected)")
		}
	}

	@Test("A tree of no steps is NaN, not a price")
	func noStepsIsNaN() throws {
		let item = try #require(try Self.fixture().cases.first)
		let callable = try Self.instruments(item).callable
		let asOf = Date(timeIntervalSinceReferenceDate: item.asOf)
		let zero: Double = callable.price(riskFreeRate: 0.03, spread: 0.02, volatility: 0.01, asOf: asOf, steps: 0)
		let negative: Double = callable.price(riskFreeRate: 0.03, spread: 0.02, volatility: 0.01, asOf: asOf, steps: -3)
		#expect(zero.isNaN, "\(zero)")
		#expect(negative.isNaN, "\(negative)")
	}

	/// A bond callable now at 1,120 cannot trade above 1,120, and at 1,120 every spread low enough
	/// for the call to bind prices it there, so no single spread answers.
	@Test("An OAS the market price cannot determine is refused")
	func undeterminedSpreadRefused() throws {
		let cases = try Self.fixture().cases
		let item = try #require(cases.first { $0.name.hasPrefix("call due now") })
		let callable = try Self.instruments(item).callable
		let asOf = Date(timeIntervalSinceReferenceDate: item.asOf)
		for market in [1_120.0, 1_130.0] {
			#expect("market \(market)") {
				_ = try callable.optionAdjustedSpread(marketPrice: market, riskFreeRate: 0.02, volatility: 0.01,
													  asOf: asOf, steps: item.steps)
			} throws: { error in
				guard case let BusinessMathError.invalidInput(message, _, _) = error else { return false }
				return message == "The market price is at or above the price at which the bond can be called now, so no spread is determined"
			}
		}
		for market in [Double.nan, 0, -5] {
			#expect("market \(market)") {
				_ = try callable.optionAdjustedSpread(marketPrice: market, riskFreeRate: 0.02, volatility: 0.01,
													  asOf: asOf, steps: item.steps)
			} throws: { error in
				guard case let BusinessMathError.invalidInput(message, _, _) = error else { return false }
				return message == "The market price must be a positive finite number"
			}
		}
	}
}
