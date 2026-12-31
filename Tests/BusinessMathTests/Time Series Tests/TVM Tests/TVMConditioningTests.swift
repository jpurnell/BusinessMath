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
