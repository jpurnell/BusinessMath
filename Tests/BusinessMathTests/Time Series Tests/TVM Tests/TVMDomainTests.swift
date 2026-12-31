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
/// evaluation is exact too, so the comparison is `==`.
@Suite("Time-value functions at the edges of their domains")
struct TVMDomainTests {

	/// In `Double` the textbook formulas' `pow` of a negative base with a whole exponent is NaN (swift-numerics'
	/// `Double.pow(_:_:)` takes the real-valued power), so below −100% they return NaN, on `main` and here alike;
	/// at exactly −100% the base is 0 and they return numbers. The review's edge grid recorded the same results on
	/// both trees (`results/review-corpus/edge-diff-final.txt` has no transition for these).
	@Test("Rates at or below −100% a period keep the textbook formulas: Double")
	func ratesAtOrBelowMinusOneDouble() {
		#expect(payment(presentValue: 1000.0, rate: -1.5, periods: 2, futureValue: 500).isNaN)
		#expect(interestPayment(rate: -1.5, period: 2, totalPeriods: 2, presentValue: 1000.0, futureValue: 500).isNaN)
		#expect(principalPayment(rate: -1.5, period: 2, totalPeriods: 2, presentValue: 1000.0, futureValue: 500).isNaN)
		#expect(futureValueAnnuity(payment: 100.0, rate: -1.5, periods: 2).isNaN)
		#expect(presentValueAnnuity(payment: 100.0, rate: -1.5, periods: 2).isNaN)
		// r = −1, n = 3, pv = 1000, fv = 500: g = 0, PMT = −500; B₁ = 500, interest −500, principal 0.
		#expect(payment(presentValue: 1000.0, rate: -1, periods: 3, futureValue: 500) == -500)
		#expect(interestPayment(rate: -1, period: 2, totalPeriods: 3, presentValue: 1000.0, futureValue: 500) == -500)
		#expect(principalPayment(rate: -1, period: 2, totalPeriods: 3, presentValue: 1000.0, futureValue: 500) == 0)
		// (0² − 1)/(−1) = 1 and (1 − 0⁻²)/(−1) = +∞.
		#expect(futureValueAnnuity(payment: 100.0, rate: -1, periods: 2) == 100)
		#expect(presentValueAnnuity(payment: 100.0, rate: -1, periods: 2) == Double.infinity)
	}
}

#if canImport(BusinessMathDecimal)
import BusinessMathDecimal

/// `RealDecimal128`'s `pow` takes a whole exponent as repeated multiplication, so below −100% the textbook formulas
/// return their exact rational values (and did on `main`).
@Suite("Time-value functions at the edges of their domains in RealDecimal128")
struct TVMDomainDecimalTests {

	@Test("Rates at or below −100% a period keep the textbook formulas: RealDecimal128")
	@available(anyAppleOS 26.0, *)
	func ratesAtOrBelowMinusOneDecimal() throws {
		let rate: RealDecimal128 = try #require(RealDecimal128("-1.5"))
		let pv: RealDecimal128 = 1000
		let fv: RealDecimal128 = 500
		let hundred: RealDecimal128 = 100
		// r = −1.5, n = 2: g = 0.25, PMT = (−375 + 750)/(−0.75) = −500; B₁ = 0.
		#expect(payment(presentValue: pv, rate: rate, periods: 2, futureValue: fv) == -500)
		#expect(interestPayment(rate: rate, period: 2, totalPeriods: 2, presentValue: pv, futureValue: fv) == 0)
		#expect(principalPayment(rate: rate, period: 2, totalPeriods: 2, presentValue: pv, futureValue: fv) == -500)
		// ((−0.5)² − 1)/(−1.5) = 0.5 and (1 − (−0.5)⁻²)/(−1.5) = 2; due, n = 3: 0.75·(−0.5), (−6)·(−0.5).
		#expect(futureValueAnnuity(payment: hundred, rate: rate, periods: 2) == 50)
		#expect(presentValueAnnuity(payment: hundred, rate: rate, periods: 2) == 200)
		let dueFuture: RealDecimal128 = try #require(RealDecimal128("-37.5"))
		#expect(futureValueAnnuity(payment: hundred, rate: rate, periods: 3, type: .due) == dueFuture)
		#expect(presentValueAnnuity(payment: hundred, rate: rate, periods: 3, type: .due) == 300)
		let minusOne: RealDecimal128 = -1
		#expect(payment(presentValue: pv, rate: minusOne, periods: 3, futureValue: fv) == -500)
		#expect(interestPayment(rate: minusOne, period: 2, totalPeriods: 3, presentValue: pv, futureValue: fv) == -500)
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
		#expect(beyondInterest == 0, "one period beyond the term keeps its 0")
		#expect(beyondPrincipal == 0, "one period beyond the term keeps its 0")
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
			#expect(interest == 0, "cumulativeInterest(\(range.start), \(range.end)): got \(interest)")
			#expect(principal == 0, "cumulativePrincipal(\(range.start), \(range.end)): got \(principal)")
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
		#expect(futureValueAnnuity(payment: 100.0, rate: 0.05, periods: 0) == 0)
		#expect(presentValueAnnuity(payment: 100.0, rate: 0.05, periods: 0) == 0)
		#expect(futureValueAnnuity(payment: 0.0, rate: 0.05, periods: 0) == 0)
	}
}
