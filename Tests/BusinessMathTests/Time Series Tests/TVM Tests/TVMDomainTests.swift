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
}
