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

	@Test("Rates at or below −100% a period keep the textbook formulas")
	func ratesAtOrBelowMinusOne() {
		// r = −1.5, n = 2, pv = 1000, fv = 500: g = 0.25, PMT = (−375 + 750)/(−0.75) = −500; B₁ = 0.
		#expect(payment(presentValue: 1000.0, rate: -1.5, periods: 2, futureValue: 500) == -500)
		#expect(interestPayment(rate: -1.5, period: 2, totalPeriods: 2, presentValue: 1000.0, futureValue: 500) == 0)
		#expect(principalPayment(rate: -1.5, period: 2, totalPeriods: 2, presentValue: 1000.0, futureValue: 500) == -500)
		// r = −1, n = 3, pv = 1000, fv = 500: g = 0, PMT = −500; B₁ = 500, interest −500.
		#expect(payment(presentValue: 1000.0, rate: -1, periods: 3, futureValue: 500) == -500)
		#expect(interestPayment(rate: -1, period: 2, totalPeriods: 3, presentValue: 1000.0, futureValue: 500) == -500)
		#expect(principalPayment(rate: -1, period: 2, totalPeriods: 3, presentValue: 1000.0, futureValue: 500) == 0)
		// Annuity factors at r = −1.5: ((−0.5)² − 1)/(−1.5) = 0.5, (1 − (−0.5)^−2)/(−1.5) = 2.
		#expect(futureValueAnnuity(payment: 100.0, rate: -1.5, periods: 2) == 50)
		#expect(presentValueAnnuity(payment: 100.0, rate: -1.5, periods: 2) == 200)
		#expect(futureValueAnnuity(payment: 100.0, rate: -1.5, periods: 3, type: .due) == -37.5)
		#expect(presentValueAnnuity(payment: 100.0, rate: -1.5, periods: 3, type: .due) == 300)
	}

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
			(0, 12, 60, "start 0"), (13, 12, 60, "start after end"), (50, 61, 60, "end beyond the term"), (1, 1, 0, "no term")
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
