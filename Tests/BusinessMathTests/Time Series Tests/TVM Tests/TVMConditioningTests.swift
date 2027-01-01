//
//  TVMConditioningTests.swift
//  BusinessMath
//
//  Added 2026-12-31. The time-value formulas against an exact reference and a proven error bound.
//

import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// The time-value functions whose formulas cancelled, held to a proven error bound.
///
/// `Fixtures/tvmConditioning.json` (from `Scripts/reference-fixtures/generate_tvm_conditioning.py`) holds,
/// for each case, the exact value from mpmath at 120 digits and the largest error the formulas can make
/// there, derived from the elementary functions' bounds and the count of roundings
/// (`Scripts/reference-fixtures/evidence/2026-12-31_tvm_conditioning/README.md`, "Error bounds"). The bound
/// scales with the size of the terms a formula adds, so a case whose answer is small because large terms
/// cancel is allowed exactly the error that cancellation brings. Nothing here comes from the code under test.
///
/// The `Double` references are the exact values at the `Double`s nearest the numerals, which is what
/// `Double(String)` hands the function, so input rounding is not counted against it.
///
/// Before 2026-12-31 `payment` subtracted one from `(1 + r)^n` and lost `log10(1/(r·n))` digits, and the
/// balance behind `interestPayment` was the difference of two numbers of size `pv·(1 + r)^k`, which loses
/// every digit at large growth. These tests failed on that code in both types; the failures are recorded
/// in the evidence README.
@Suite("Time-value formulas hold their proven error bounds")
struct TVMConditioningTests {

	struct Side: Decodable {
		let value: String
		let bound: String
	}

	struct Case: Decodable {
		let function: String
		let `class`: String
		let arguments: [String: String]
		let decimal: Side?
		let binary: Side?
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "tvmConditioning", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "tvmConditioning", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The functions the fixture covers; each is checked on its own so a failure names it.
	static let functions: [String] = [
		"payment", "interestPayment", "principalPayment", "cumulativeInterest", "cumulativePrincipal",
		"futureValueAnnuity", "presentValueAnnuity", "mirr", "nominalRate", "effectiveRate",
		"equivalentRate", "cagr", "periodsToGrow", "numberOfPeriods", "annuityResidual"
	]

	/// Calls the function a case names, in type `T`; `nil` when an argument does not parse or the call throws.
	static func evaluate<T: Real>(_ item: Case, _ read: (String) -> T?) -> T? {
		let a: [String: String] = item.arguments
		func number(_ key: String) -> T? { a[key].flatMap(read) }
		func whole(_ key: String) -> Int? { a[key].flatMap { Int($0) } }
		let type: AnnuityType = a["type"] == "due" ? .due : .ordinary
		switch item.function {
		case "payment":
			guard let pv = number("pv"), let r = number("r"), let n = whole("n"), let fv = number("fv") else { return nil }
			return payment(presentValue: pv, rate: r, periods: n, futureValue: fv, type: type)
		case "interestPayment", "principalPayment":
			guard let pv = number("pv"), let r = number("r"), let n = whole("n"), let fv = number("fv"),
				let k = whole("k") else { return nil }
			if item.function == "interestPayment" {
				return interestPayment(rate: r, period: k, totalPeriods: n, presentValue: pv, futureValue: fv, type: type)
			}
			return principalPayment(rate: r, period: k, totalPeriods: n, presentValue: pv, futureValue: fv, type: type)
		case "cumulativeInterest", "cumulativePrincipal":
			guard let pv = number("pv"), let r = number("r"), let n = whole("n"), let fv = number("fv"),
				let s = whole("s"), let e = whole("e") else { return nil }
			if item.function == "cumulativeInterest" {
				return cumulativeInterest(rate: r, startPeriod: s, endPeriod: e, totalPeriods: n,
										  presentValue: pv, futureValue: fv, type: type)
			}
			return cumulativePrincipal(rate: r, startPeriod: s, endPeriod: e, totalPeriods: n,
									   presentValue: pv, futureValue: fv, type: type)
		case "futureValueAnnuity", "presentValueAnnuity":
			guard let pmt = number("pmt"), let r = number("r"), let n = whole("n") else { return nil }
			if item.function == "futureValueAnnuity" {
				return futureValueAnnuity(payment: pmt, rate: r, periods: n, type: type)
			}
			return presentValueAnnuity(payment: pmt, rate: r, periods: n, type: type)
		case "mirr":
			guard let flowText = a["flows"], let fr = number("fr"), let rr = number("rr") else { return nil }
			let flows: [T] = flowText.split(separator: ",").compactMap { read(String($0)) }
			return try? mirr(cashFlows: flows, financeRate: fr, reinvestmentRate: rr)
		case "nominalRate", "effectiveRate":
			guard let rate = number("rate"), let k = number("periodsPerYear") else { return nil }
			if item.function == "nominalRate" { return try? nominalRate(effectiveRate: rate, periodsPerYear: k) }
			return try? effectiveRate(nominalRate: rate, periodsPerYear: k)
		case "equivalentRate", "cagr":
			guard let n = number("periods"), let pv = number("pv"), let fv = number("fv") else { return nil }
			if item.function == "cagr" { return cagr(beginningValue: pv, endingValue: fv, years: n) }
			return try? equivalentRate(periods: n, presentValue: pv, futureValue: fv)
		case "periodsToGrow":
			guard let r = number("r"), let pv = number("pv"), let fv = number("fv") else { return nil }
			return try? periodsToGrow(rate: r, presentValue: pv, futureValue: fv)
		case "numberOfPeriods":
			guard let r = number("r"), let pmt = number("pmt"), let pv = number("pv"), let fv = number("fv") else { return nil }
			return try? numberOfPeriods(rate: r, payment: pmt, presentValue: pv, futureValue: fv, type: type)
		case "annuityResidual":
			guard let r = number("r"), let n = number("n"), let pmt = number("pmt"), let pv = number("pv"),
				let fv = number("fv") else { return nil }
			return annuityResidual(rate: r, periods: n, payment: pmt, presentValue: pv, futureValue: fv, type: type)
		default:
			return nil
		}
	}

	/// The cases of `function` whose error exceeds the bound, described; and how many were checked.
	static func violations<T: Real>(
		of function: String,
		in fixture: Fixture,
		side: (Case) -> Side?,
		read: (String) -> T?
	) -> (checked: Int, failures: [String], worstRatio: T) {
		var checked: Int = 0
		var failures: [String] = []
		var worst: T = T.zero
		for item in fixture.cases where item.function == function {
			guard let reference = side(item) else { continue }
			guard let expected: T = read(reference.value), let allowed: T = read(reference.bound) else {
				failures.append("\(item.class) \(item.arguments): reference did not parse")
				continue
			}
			checked += 1
			guard let got: T = evaluate(item, read), got.isFinite else {
				failures.append("\(item.class) \(item.arguments): no finite result")
				continue
			}
			let gap: T = abs(got - expected)
			let ratio: T = gap / allowed
			if ratio > worst { worst = ratio }
			if !(gap <= allowed) {
				failures.append("\(item.class) \(item.arguments): got \(got), exact \(reference.value), error \(gap) > bound \(allowed)")
			}
		}
		return (checked, failures, worst)
	}

	/// A zero-coupon bond 7,300 days (twenty ACT/365 years) from maturity, at two prices just under par.
	///
	/// Each reference is `(face/price)^(1/20) − 1` from mpmath at 80 digits at the `Double` inputs; each bound
	/// is `u·[(1 + y)/20 + 6.17·|y|]` (the ratio's rounding, divided by the term, and the stable root's own
	/// error) plus half a unit in the last place of the reference. `(face/price)^(1/20) − 1` by `pow` misses by
	/// up to a unit of 1, which is twenty times the first term.
	static let zeroCouponCases: [(price: Double, yield: String, bound: String)] = [
		(999.99, "0.0000005000026250174828846487627830624772571459", "5.55151889537e-18"),
		(999.999999, "0.00000000004999999990001213527930530278614784274813", "5.551120712e-18")
	]

	@Test("Double: a zero-coupon yield near zero is within its proven bound")
	func zeroCouponYield() throws {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
		let asOf: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
		let maturity: Date = try #require(calendar.date(byAdding: .day, value: 7_300, to: asOf))
		let bond = try ZeroCouponBond<Double>(faceValue: 1_000, maturityDate: maturity, issueDate: asOf)
		for item in Self.zeroCouponCases {
			let got: Double = try bond.yieldToMaturity(price: item.price, asOf: asOf)
			let expected: Double = try #require(Double(item.yield))
			let allowed: Double = try #require(Double(item.bound))
			let gap: Double = abs(got - expected)
			#expect(gap <= allowed, "price \(item.price): got \(got), exact \(item.yield), error \(gap) > \(allowed)")
		}
	}

	/// One value and its bound, for the sites of the same cancellation outside the time-value directory.
	///
	/// Each reference is mpmath at 80 digits at the `Double` inputs; each bound is the count of roundings
	/// times `u·|value|` (stated per case) plus half a unit in the last place. Each subtracted from one a
	/// quantity within 1e-8 of one, or took the logarithm of one, and so missed by about `u/1e-8`.
	/// The distance of `got` from the reference, and the bound it must not exceed. Each test asserts on it with its
	/// own `#expect`.
	static func deviation(_ got: Double, _ exact: String, _ bound: String) throws -> (gap: Double, allowed: Double) {
		let expected: Double = try #require(Double(exact))
		let allowed: Double = try #require(Double(bound))
		let gap: Double = abs(got - expected)
		return (gap, allowed)
	}

	@Test("Double: the same cancellation outside the time-value directory is gone")
	func sameClassSites() throws {
		// 1 − e^(−λt), λ = 3e-9, t = 2.5: 3u (the product, expm1).
		let hazard = ConstantHazardRate<Double>(hazardRate: 3e-9)
		let got1: Double = hazard.defaultProbability(time: 2.5)
		let check1 = try Self.deviation(got1, "0.000000007499999971875000020436553329940289484291", "3.32518573377e-24")
		#expect(check1.gap <= check1.allowed, "defaultProbability: got \(got1), error \(check1.gap) > \(check1.allowed)")
		// −ln(1 − PD·(1 − R)·T)/T, PD = 1e-8, R = 0.4, T = 5: 8u.
		let spread: Double = CreditSpreadModel<Double>().creditSpread(defaultProbability: 1e-8, recoveryRate: 0.4,
																	   maturity: 5)
		let got2: Double = spread
		let check2 = try Self.deviation(got2, "0.000000006000000090000001703490797660463210135383", "5.74266664707e-24")
		#expect(check2.gap <= check2.allowed, "creditSpread: got \(got2), error \(check2.gap) > \(check2.allowed)")
		// 1 − (1 − e^(−sT))/(PD·T), s = 1e-9, PD = 2e-4, T = 1: u·(5·LGD + |R|).
		let recovery: Double = RecoveryModel<Double>().impliedRecoveryRate(spread: 1e-9, defaultProbability: 0.0002,
																			 maturity: 1)
		let got3: Double = recovery
		let check3 = try Self.deviation(got3, "0.9999950000000024999999273673896888758184", "1.66535840675e-16")
		#expect(check3.gap <= check3.allowed, "impliedRecoveryRate: got \(got3), error \(check3.gap) > \(check3.allowed)")
		// 1000·(1 − (1 + r)^−12)/r, r = 1e-9: presentValueAnnuity's 13u.
		let got4: Double = leasePaymentsPV(periodicPayment: 1_000, periods: 12, discountRate: 1e-9)
		let check4 = try Self.deviation(got4, "11999.99992200000036399999377703591600217", "1.82289920023e-11")
		#expect(check4.gap <= check4.allowed, "leasePaymentsPV: got \(got4), error \(check4.gap) > \(check4.allowed)")
		// (1 + r/12)^12 − 1, r = 1e-9: effectiveRate's (κ + 10)u, κ ≈ 1.
		let start = Date(timeIntervalSince1970: 1_767_225_600)
		let loan = DebtInstrument(principal: 1_000, interestRate: 1e-9, startDate: start,
								  maturityDate: start.addingTimeInterval(86_400 * 365), paymentFrequency: .monthly,
								  amortizationType: .levelPayment)
		let got5: Double = loan.effectiveAnnualRate()
		let check5 = try Self.deviation(got5, "0.000000001000000000458333395742239663043334954912", "1.32464422886e-24")
		#expect(check5.gap <= check5.allowed, "effectiveAnnualRate: got \(got5), error \(check5.gap) > \(check5.allowed)")
	}

	/// Inputs at the edge of the domain whose results the 2026-12-31 review found changed by the stable forms.
	/// Each keeps the old result unless the new one is the correct value, as stated per case.
	@Test("Double: edge inputs keep their old results, or take the correct one")
	func edgeInputs() throws {
		// An infinite finance rate: the t = 0 outflow is discounted by (1 + r)^0 = 1 and nothing else is
		// negative, so MIRR is √(110/100) − 1 (mpmath; bound u·[(1 + v)/2·1.1 + 6.2·v] + ½ ulp). The stable
		// power turned (∞)^0 into NaN and threw.
		let infiniteFinance: Double = try mirr(cashFlows: [-100, 50, 60], financeRate: .infinity, reinvestmentRate: 0)
		let got6: Double = infiniteFinance
		let check6 = try Self.deviation(got6, "0.04880884817015154699145351367993759847527", "1.03e-16")
		#expect(check6.gap <= check6.allowed, "mirr, finance rate ∞: got \(got6), error \(check6.gap) > \(check6.allowed)")
		// Compounding without limit is continuous: e^0.05 − 1 (mpmath; bound 3u + ½ ulp). Old: 0 for every rate.
		let continuous: Double = try effectiveRate(nominalRate: 0.05, periodsPerYear: .infinity)
		let got7: Double = continuous
		let check7 = try Self.deviation(got7, "0.05127109637602404261538107713462985449284", "2.05461730064e-17")
		#expect(check7.gap <= check7.allowed, "effectiveRate, ∞: got \(got7), error \(check7.gap) > \(check7.allowed)")
		let continuousZero: Double = try effectiveRate(nominalRate: 0, periodsPerYear: .infinity)
		#expect(continuousZero.isEqual(to: 0), "deliberate IEEE equality: a zero nominal rate compounds to exactly zero, got \(continuousZero)")
		// ∞^0 has no value to improve on; the old 0 is kept bit for bit.
		let unbounded: Double = try equivalentRate(periods: .infinity, presentValue: 100, futureValue: .infinity)
		#expect(unbounded.isEqual(to: 0), "deliberate IEEE equality: equivalentRate(∞ periods, fv ∞) keeps its old 0, got \(unbounded)")
		// cagr refuses an infinite span before any arithmetic (its own guard, unchanged): NaN, as before.
		let unboundedGrowth: Double = cagr(beginningValue: 100, endingValue: .infinity, years: .infinity)
		#expect(unboundedGrowth.isNaN, "cagr over an infinite span is NaN, as before, got \(unboundedGrowth)")
		// The root of a negative ratio has no real value at any term, one year included (old: NaN).
		let negativeOneYear: Double = cagr(beginningValue: 100, endingValue: -5, years: 1)
		#expect(negativeOneYear.isNaN, "cagr to a negative value over one year is NaN, got \(negativeOneYear)")
	}

	/// The same cancellation in the stochastic processes: `1 − e^(−2κdt)` and `1 − φ^(2dt)`, `1 − φ²`.
	///
	/// Each reference is mpmath at 80 digits at the `Double` inputs; each bound is the count of roundings
	/// times `u·|value|` plus half an ulp (variance 7u; one step of OU or Hull-White 6u; AR(1) step 8u, its
	/// stationary variance 5u). Every old form missed by about `u/(2κdt)` = `u/2e-9` or `u/(1 − φ)` = `u/1e-7`.
	@Test("Double: the same cancellation in the stochastic processes is gone")
	func stochasticSites() throws {
		let ou = OrnsteinUhlenbeck(name: "ou", speed: 1e-6, longRunMean: 0, volatility: 0.2)
		let got8: Double = ou.variance(at: 1e-3)
		let check8 = try Self.deviation(got8, "0.00003999999996000000530022602932667600979375", "3.44744109218e-20")
		#expect(check8.gap <= check8.allowed, "OrnsteinUhlenbeck.variance: got \(got8), error \(check8.gap) > \(check8.allowed)")
		let got9: Double = ou.step(from: 0, dt: 1e-3, normalDraws: 1.5)
		let check9 = try Self.deviation(got9, "0.009486832975761722133087746565759753736176", "7.18686916513e-18")
		#expect(check9.gap <= check9.allowed, "OrnsteinUhlenbeck.step: got \(got9), error \(check9.gap) > \(check9.allowed)")
		let hullWhite = HullWhiteProcess(name: "hw", meanReversionSpeed: 1e-6, longRunLevel: 0, volatility: 0.2)
		let got10: Double = hullWhite.step(from: 0, dt: 1e-3, normalDraws: 1.5)
		let check10 = try Self.deviation(got10, "0.009486832975761722133087746565759753736176", "7.18686916513e-18")
		#expect(check10.gap <= check10.allowed, "HullWhiteProcess.step: got \(got10), error \(check10.gap) > \(check10.allowed)")
		let ar = try #require(AutoregressiveOne(name: "ar", persistence: 0.9999999, longRunMean: 0, shockVolatility: 0.01))
		// dt = 0.3, not 0.5: at 0.5, pow(fl(φ²), 0.5) recovers φ exactly and the old remainder hid its error.
		let got11: Double = ar.step(from: 0, dt: 0.3, normalDraws: 1.25)
		let check11 = try Self.deviation(got11, "0.006846532208443206199407083929968681117978", "6.51462954094e-18")
		#expect(check11.gap <= check11.allowed, "AutoregressiveOne.step: got \(got11), error \(check11.gap) > \(check11.allowed)")
		let got12: Double = ar.stationaryVariance
		let check12 = try Self.deviation(got12, "500.0000252631791948534533527434900211996", "3.05977785588e-13")
		#expect(check12.gap <= check12.allowed, "AutoregressiveOne.stationaryVariance: got \(got12), error \(check12.gap) > \(check12.allowed)")
	}

	@Test("Double: every case is within its proven bound", arguments: functions)
	func doubleWithinBound(function: String) throws {
		let fixture: Fixture = try Self.fixture()
		let result = Self.violations(of: function, in: fixture, side: { $0.binary }, read: { Double($0) })
		#expect(result.checked >= 10, "\(function): only \(result.checked) cases")
		#expect(result.failures.isEmpty,
				"\(function): \(result.failures.count) of \(result.checked) over the bound; first: \(result.failures.prefix(3).joined(separator: " | "))")
	}
}

#if canImport(BusinessMathDecimal)
import BusinessMathDecimal

@Suite("Time-value formulas hold their proven error bounds in RealDecimal128")
struct TVMConditioningDecimalTests {

	/// As ``TVMConditioningTests/zeroCouponCases``, at the decimal inputs; the bound's own-error term is
	/// `3.78·|y|` (`log` correctly rounded, `expMinusOne` within half a unit).
	static let zeroCouponCases: [(price: String, yield: String, bound: String)] = [
		("999.99", "0.0000005000026250179376367745453741683596928457", "2.5001032506e-35"),
		("999.999999", "0.00000000005000000002625000001793750001367734376108", "2.50000251008e-35")
	]

	@Test("RealDecimal128: the same cancellation outside the time-value directory is gone")
	@available(anyAppleOS 26.0, *)
	func sameClassSites() throws {
		func deviation(_ got: RealDecimal128, _ exact: String, _ bound: String) throws -> (gap: RealDecimal128, allowed: RealDecimal128) {
			let expected: RealDecimal128 = try #require(RealDecimal128(exact))
			let allowed: RealDecimal128 = try #require(RealDecimal128(bound))
			let gap: RealDecimal128 = abs(got - expected)
			return (gap, allowed)
		}
		let three: RealDecimal128 = try #require(RealDecimal128("3E-9"))
		let hazard = ConstantHazardRate<RealDecimal128>(hazardRate: three)
		let time: RealDecimal128 = try #require(RealDecimal128("2.5"))
		let got13: RealDecimal128 = hazard.defaultProbability(time: time)
		let check13 = try deviation(got13, "0.000000007499999971875000070312499868164062697754", "8.00000797187e-42")
		#expect(check13.gap <= check13.allowed, "defaultProbability: got \(got13), error \(check13.gap) > \(check13.allowed)")
		let pd: RealDecimal128 = try #require(RealDecimal128("1E-8"))
		let recoveryRate: RealDecimal128 = try #require(RealDecimal128("0.4"))
		let spread: RealDecimal128 = CreditSpreadModel<RealDecimal128>().creditSpread(
			defaultProbability: pd, recoveryRate: recoveryRate, maturity: 5)
		let got14: RealDecimal128 = spread
		let check14 = try deviation(got14, "0.000000006000000090000001800000040500000972000024", "2.450002486e-41")
		#expect(check14.gap <= check14.allowed, "creditSpread: got \(got14), error \(check14.gap) > \(check14.allowed)")
		let tiny: RealDecimal128 = try #require(RealDecimal128("1E-9"))
		let small: RealDecimal128 = try #require(RealDecimal128("0.0002"))
		let recovery: RealDecimal128 = RecoveryModel<RealDecimal128>().impliedRecoveryRate(
			spread: tiny, defaultProbability: small, maturity: 1)
		let got15: RealDecimal128 = recovery
		let check15 = try deviation(got15, "0.999995000000002499999999166666666875", "5.5001055001e-34")
		#expect(check15.gap <= check15.allowed, "impliedRecoveryRate: got \(got15), error \(check15.gap) > \(check15.allowed)")
	}

	@Test("RealDecimal128: a zero-coupon yield near zero is within its proven bound")
	@available(anyAppleOS 26.0, *)
	func zeroCouponYield() throws {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
		let asOf: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
		let maturity: Date = try #require(calendar.date(byAdding: .day, value: 7_300, to: asOf))
		let bond = try ZeroCouponBond<RealDecimal128>(faceValue: 1_000, maturityDate: maturity, issueDate: asOf)
		for item in Self.zeroCouponCases {
			let price: RealDecimal128 = try #require(RealDecimal128(item.price))
			let got: RealDecimal128 = try bond.yieldToMaturity(price: price, asOf: asOf)
			let expected: RealDecimal128 = try #require(RealDecimal128(item.yield))
			let allowed: RealDecimal128 = try #require(RealDecimal128(item.bound))
			let gap: RealDecimal128 = abs(got - expected)
			#expect(gap <= allowed, "price \(item.price): got \(got), exact \(item.yield), error \(gap) > \(allowed)")
		}
	}

	@Test("RealDecimal128: every case is within its proven bound", arguments: TVMConditioningTests.functions)
	@available(anyAppleOS 26.0, *)
	func decimalWithinBound(function: String) throws {
		let fixture: TVMConditioningTests.Fixture = try TVMConditioningTests.fixture()
		let result = TVMConditioningTests.violations(of: function, in: fixture, side: { $0.decimal },
													 read: { RealDecimal128($0) })
		#expect(result.checked >= 10, "\(function): only \(result.checked) cases")
		#expect(result.failures.isEmpty,
				"\(function): \(result.failures.count) of \(result.checked) over the bound; first: \(result.failures.prefix(3).joined(separator: " | "))")
	}
}
#endif
