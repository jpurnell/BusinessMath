//
//  TVMDomainTests.swift
//  BusinessMath
//
//  Added 2026-12-31: the time-value functions at the edges of their domains.
//

import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// What the time-value functions return outside the domain the stable forms cover.
///
/// Rates at or below −100% a period keep the textbook formulas (owner decision, 2026-12-31): the stable forms take
/// `log1p(r)`, which has no value there. Each expected value below is the textbook formula evaluated in exact rational
/// arithmetic (Python `fractions`) and is exactly representable, and every intermediate of the floating-point
/// evaluation is exact too, so the comparison is IEEE equality (`isEqual(to:)`), deliberately exact.
@Suite("Time-value functions at the edges of their domains")
struct TVMDomainTests {

	/// Whether two values are the same number, by IEEE equality (a deliberate exact comparison: every expected value
	/// here is a textbook value that is exactly representable, and every step that computes it is exact).
	static func same<T: Real>(_ got: T, _ expected: T) -> Bool { got.isEqual(to: expected) }

	/// Below −100% the textbook formulas have values whenever the term is whole: `(1 + r)^n` is a product of `n`
	/// factors. `Double` used to take that power as a real power of a negative base, which is NaN; it now takes the
	/// whole-number power, as `RealDecimal128` always did, so both types return the textbook value (owner decision,
	/// 2026-12-31: textbook results wherever representable). Expected values: exact rational arithmetic.
	@Test("Rates at or below −100% a period give the textbook values: Double")
	func ratesAtOrBelowMinusOneDouble() {
		// r = −1.5, n = 2, pv = 1000, fv = 500: g = 0.25, PMT = (−375 + 750)/(−0.75) = −500; B₁ = 0.
		#expect(Self.same(payment(presentValue: 1000.0, rate: -1.5, periods: 2, futureValue: 500), -500.0))
		#expect(Self.same(interestPayment(rate: -1.5, period: 2, totalPeriods: 2, presentValue: 1000.0, futureValue: 500), 0.0))
		#expect(Self.same(principalPayment(rate: -1.5, period: 2, totalPeriods: 2, presentValue: 1000.0, futureValue: 500), -500.0))
		#expect(Self.same(cumulativeInterest(rate: -1.5, startPeriod: 1, endPeriod: 2, totalPeriods: 2,
											 presentValue: 1000.0, futureValue: 500), -1500.0))
		// ((−0.5)² − 1)/(−1.5) = 0.5, (1 − (−0.5)⁻²)/(−1.5) = 2; due, n = 3: 0.75·(−0.5), (−6)·(−0.5).
		#expect(Self.same(futureValueAnnuity(payment: 100.0, rate: -1.5, periods: 2), 50.0))
		#expect(Self.same(presentValueAnnuity(payment: 100.0, rate: -1.5, periods: 2), 200.0))
		#expect(Self.same(futureValueAnnuity(payment: 100.0, rate: -1.5, periods: 3, type: .due), -37.5))
		#expect(Self.same(presentValueAnnuity(payment: 100.0, rate: -1.5, periods: 3, type: .due), 300.0))
		// 1000·(−0.5)² = 250; 1000/(−0.5)³ = −8000.
		#expect(Self.same(futureValue(presentValue: 1000.0, rate: -1.5, periods: 2), 250.0))
		#expect(Self.same(presentValue(futureValue: 1000.0, rate: -1.5, periods: 3), -8000.0))
		// MIRR at a −150% finance rate: outflows −100 + (−40)/(−0.5) = −20; inflow 180; √(180/20) − 1 = 2.
		let mirrValue: Double? = try? mirr(cashFlows: [-100, -40, 180], financeRate: -1.5, reinvestmentRate: 0)
		#expect(mirrValue.map { Self.same($0, 2.0) } == true, "mirr at −150%: \(String(describing: mirrValue))")
		// r = −1, n = 3, pv = 1000, fv = 500: g = 0, PMT = −500; B₁ = 500, interest −500, principal 0.
		#expect(Self.same(payment(presentValue: 1000.0, rate: -1, periods: 3, futureValue: 500), -500.0))
		#expect(Self.same(interestPayment(rate: -1, period: 2, totalPeriods: 3, presentValue: 1000.0, futureValue: 500), -500.0))
		#expect(Self.same(principalPayment(rate: -1, period: 2, totalPeriods: 3, presentValue: 1000.0, futureValue: 500), 0.0))
		// (0² − 1)/(−1) = 1, and (1 − 0⁻²)/(−1) = +∞: the present value of an annuity at −100% diverges.
		#expect(Self.same(futureValueAnnuity(payment: 100.0, rate: -1, periods: 2), 100.0))
		#expect(Self.same(presentValueAnnuity(payment: 100.0, rate: -1, periods: 2), Double.infinity))
	}

	/// `DebtInstrument.effectiveAnnualRate()` calls `effectiveRate`'s body directly (its frequency is positive by
	/// construction) instead of discarding a thrown error; the body returns NaN, not a number, for the non-positive
	/// frequency only the throwing entry point can be given.
	@Test("effectiveRate's body is the same computation, and NaN where the entry point would throw")
	func effectiveRateBody() throws {
		let direct: Double = effectiveRateValue(nominalRate: 0.12, periodsPerYear: 12)
		let checked: Double = try effectiveRate(nominalRate: 0.12, periodsPerYear: 12)
		#expect(direct.isEqual(to: checked), "deliberate IEEE equality: the same computation, \(direct) against \(checked)")
		let refused: Double = effectiveRateValue(nominalRate: 0.12, periodsPerYear: 0)
		#expect(refused.isNaN, "a frequency of 0 has no effective rate, got \(refused)")
	}

	/// A negative term moves a value the other way in time: the future value `n < 0` periods ahead is the value
	/// `|n|` periods earlier, `pv·(1 + r)^n`, and the present value of an amount due `n < 0` periods ago is
	/// `fv·(1 + r)^|n|`. Both are textbook values (the formulas hold for every whole `n`), so both are returned; a
	/// term of 0 returns the amount itself. These returned the amount unchanged for every `n ≤ 0` until 2026-12-31.
	@Test("A negative term compounds the other way; a zero term leaves the amount")
	func negativeTerms() {
		#expect(Self.same(futureValue(presentValue: 1000.0, rate: 0.25, periods: -2), 640.0))
		#expect(Self.same(presentValue(futureValue: 1000.0, rate: 0.25, periods: -2), 1562.5))
		#expect(Self.same(futureValue(presentValue: 1000.0, rate: 0.25, periods: 0), 1000.0))
		#expect(Self.same(presentValue(futureValue: 1000.0, rate: 0.25, periods: 0), 1000.0))
	}
}

#if canImport(BusinessMathDecimal)
import BusinessMathDecimal

/// `RealDecimal128`'s `pow` takes a whole exponent as repeated multiplication, so below −100% the textbook formulas
/// return their exact rational values (and did on `main`).
@Suite("Time-value functions at the edges of their domains in RealDecimal128")
struct TVMDomainDecimalTests {

	@Test("Rates at or below −100% a period give the textbook values: RealDecimal128")
	@available(anyAppleOS 26.0, *)
	func ratesAtOrBelowMinusOneDecimal() throws {
		let rate: RealDecimal128 = try #require(RealDecimal128("-1.5"))
		let pv: RealDecimal128 = 1000
		let fv: RealDecimal128 = 500
		let hundred: RealDecimal128 = 100
		#expect(TVMDomainTests.same(payment(presentValue: pv, rate: rate, periods: 2, futureValue: fv), -500))
		#expect(TVMDomainTests.same(interestPayment(rate: rate, period: 2, totalPeriods: 2, presentValue: pv, futureValue: fv), 0))
		#expect(TVMDomainTests.same(principalPayment(rate: rate, period: 2, totalPeriods: 2, presentValue: pv, futureValue: fv), -500))
		#expect(TVMDomainTests.same(futureValueAnnuity(payment: hundred, rate: rate, periods: 2), 50))
		#expect(TVMDomainTests.same(presentValueAnnuity(payment: hundred, rate: rate, periods: 2), 200))
		let dueFuture: RealDecimal128 = try #require(RealDecimal128("-37.5"))
		#expect(TVMDomainTests.same(futureValueAnnuity(payment: hundred, rate: rate, periods: 3, type: .due), dueFuture))
		#expect(TVMDomainTests.same(presentValueAnnuity(payment: hundred, rate: rate, periods: 3, type: .due), 300))
		#expect(TVMDomainTests.same(futureValue(presentValue: pv, rate: rate, periods: 2), 250))
		#expect(TVMDomainTests.same(presentValue(futureValue: pv, rate: rate, periods: 3), -8000))
		let minusOne: RealDecimal128 = -1
		#expect(TVMDomainTests.same(payment(presentValue: pv, rate: minusOne, periods: 3, futureValue: fv), -500))
		#expect(TVMDomainTests.same(interestPayment(rate: minusOne, period: 2, totalPeriods: 3, presentValue: pv, futureValue: fv), -500))
		let quarter: RealDecimal128 = try #require(RealDecimal128("0.25"))
		let earlier: RealDecimal128 = futureValue(presentValue: pv, rate: quarter, periods: -2)
		#expect(TVMDomainTests.same(earlier, 640))
	}
}
#endif

@Suite("Time-value functions with terms that do not exist")
struct TVMTermDomainTests {

	/// A term or period that does not exist has no payment, interest or principal. These returned 0 — a plausible
	/// amount — and now return NaN (owner decision, 2026-12-31), following `cagr`'s convention for an argument the
	/// function cannot answer. One period beyond the term keeps its documented 0 (no payment falls there), and an
	/// annuity of zero payments is worth exactly 0.
	@Test("A term or period that does not exist is NaN, not 0")
	func invalidTermsAreNaN() {
		#expect(payment(presentValue: 10_000.0, rate: 0.05, periods: 0).isNaN)
		#expect(payment(presentValue: 10_000.0, rate: 0.05, periods: -12).isNaN)
		#expect(payment(presentValue: 10_000.0, rate: 0.0, periods: 0).isNaN)
		#expect(interestPayment(rate: 0.004, period: 0, totalPeriods: 60, presentValue: 10_000.0).isNaN)
		#expect(interestPayment(rate: 0.004, period: -1, totalPeriods: 60, presentValue: 10_000.0).isNaN)
		#expect(interestPayment(rate: 0.004, period: 1, totalPeriods: 0, presentValue: 10_000.0).isNaN)
		#expect(principalPayment(rate: 0.004, period: 0, totalPeriods: 60, presentValue: 10_000.0).isNaN)
		#expect(principalPayment(rate: 0.004, period: 1, totalPeriods: -60, presentValue: 10_000.0).isNaN)
		let beyondInterest: Double = interestPayment(rate: 0.004, period: 61, totalPeriods: 60, presentValue: 10_000.0)
		let beyondPrincipal: Double = principalPayment(rate: 0.004, period: 61, totalPeriods: 60, presentValue: 10_000.0)
		#expect(TVMDomainTests.same(beyondInterest, 0.0), "one period beyond the term keeps its 0: a repaid loan carries no balance")
		#expect(TVMDomainTests.same(beyondPrincipal, 0.0), "one period beyond the term keeps its 0: a repaid loan carries no balance")
	}

	/// A cumulative range that is not inside `1...totalPeriods`, or runs backwards, returned 0 for the whole call — also
	/// when part of it lay inside the term, so real interest was dropped. Now NaN.
	@Test("A cumulative range outside the term is NaN, not 0")
	func invalidRangesAreNaN() {
		let ranges: [(start: Int, end: Int, total: Int, label: String)] = [
			(0, 12, 60, "start 0"), (13, 11, 60, "start more than one after end"), (50, 61, 60, "end beyond the term"), (1, 1, 0, "no term")
		]
		for range in ranges {
			let interest: Double = cumulativeInterest(rate: 0.004, startPeriod: range.start, endPeriod: range.end,
													  totalPeriods: range.total, presentValue: 10_000.0)
			let principal: Double = cumulativePrincipal(rate: 0.004, startPeriod: range.start, endPeriod: range.end,
														totalPeriods: range.total, presentValue: 10_000.0)
			#expect(interest.isNaN, "cumulativeInterest, \(range.label): got \(interest)")
			#expect(principal.isNaN, "cumulativePrincipal, \(range.label): got \(principal)")
		}
	}

	/// An empty range — `endPeriod == startPeriod − 1`, inside `0...totalPeriods` — sums nothing, and an empty sum is 0.
	/// The businessMathMCP loan tool computes the balance before a period as `pv − cumulativePrincipal(1, start − 1)`,
	/// which at `start = 1` is this range (the 2026-12-31 re-review).
	@Test("An empty range sums to exactly 0; a range beyond it is still NaN")
	func emptyRangeIsZero() {
		let ranges: [(start: Int, end: Int)] = [(1, 0), (31, 30), (61, 60)]
		for range in ranges {
			let interest: Double = cumulativeInterest(rate: 0.004, startPeriod: range.start, endPeriod: range.end,
													  totalPeriods: 60, presentValue: 10_000.0)
			let principal: Double = cumulativePrincipal(rate: 0.004, startPeriod: range.start, endPeriod: range.end,
														totalPeriods: 60, presentValue: 10_000.0)
			#expect(TVMDomainTests.same(interest, 0.0), "cumulativeInterest(\(range.start), \(range.end)): got \(interest)")
			#expect(TVMDomainTests.same(principal, 0.0), "cumulativePrincipal(\(range.start), \(range.end)): got \(principal)")
		}
		let invalid: [(start: Int, end: Int, total: Int)] = [(0, -1, 60), (62, 61, 60), (5, 3, 60), (1, 0, 0)]
		for range in invalid {
			let principal: Double = cumulativePrincipal(rate: 0.004, startPeriod: range.start, endPeriod: range.end,
														totalPeriods: range.total, presentValue: 10_000.0)
			#expect(principal.isNaN, "cumulativePrincipal(\(range.start), \(range.end), n \(range.total)): got \(principal)")
		}
	}

	@Test("An annuity of a negative number of payments, or of a NaN payment, is NaN; of none, exactly 0")
	func annuityTerms() {
		#expect(futureValueAnnuity(payment: 100.0, rate: 0.05, periods: -3).isNaN)
		#expect(presentValueAnnuity(payment: 100.0, rate: 0.05, periods: -3).isNaN)
		#expect(futureValueAnnuity(payment: Double.nan, rate: 0.05, periods: 0).isNaN)
		#expect(presentValueAnnuity(payment: Double.nan, rate: 0.05, periods: 0).isNaN)
		#expect(TVMDomainTests.same(futureValueAnnuity(payment: 100.0, rate: 0.05, periods: 0), 0.0))
		#expect(TVMDomainTests.same(presentValueAnnuity(payment: 100.0, rate: 0.05, periods: 0), 0.0))
		#expect(TVMDomainTests.same(futureValueAnnuity(payment: 0.0, rate: 0.05, periods: 0), 0.0))
	}
}
