//
//  CreditSpreadClampTests.swift
//  BusinessMath
//
//  `CreditSpreadModel.creditSpread` and `CreditCurve.hazardRate` each carried a clamp that
//  turned an out-of-range true value into a plausible number.
//

import Testing
import Foundation
@testable import BusinessMath

/// The two clamps, and what each one was hiding.
///
/// `creditSpread` floored `1 - PD x LGD x T` at 0.0001 before taking the logarithm. Whenever the
/// expected loss over the horizon reached 99.99% the answer was `-ln(0.0001) / T`, about
/// 9.2 / T, whatever the true loss was: 5 years at 9.2 / 5 = 184%, a spread that looks like a
/// distressed name rather than a formula that has left its domain. At exactly 100% the true
/// spread is infinite, and beyond it the logarithm has no real value.
///
/// `hazardRate` floored the loss given default at 0.01. A recovery of 99.5% (true LGD 0.005)
/// reported half the true hazard rate, and a recovery of 100% or more (no loss, so a positive
/// spread is not invertible) reported `spread / 0.01`, a hazard rate for a quote that has none.
@Suite("Credit spread clamps do not hide the true value")
struct CreditSpreadClampTests {

	@Test("A horizon loss just below the old floor gives its own spread, not the floor's")
	func spreadBelowOldFloorIsTheRealOne() {
		let model = CreditSpreadModel<Double>()
		// 1 - 0.0999999 x 10 = 1.0e-6 (the old floor was 1.0e-4).
		let pd = 0.0999999
		let argument = 1.0 - pd * 10.0
		let expected = -Foundation.log(argument) / 10.0
		let spread = model.creditSpread(defaultProbability: pd, recoveryRate: 0.0, maturity: 10.0)
		#expect(abs(spread - expected) < 1e-12)
		#expect(spread > 1.3, "the floor answered 0.921")
	}

	@Test("Total expected loss over the horizon is an infinite spread")
	func spreadAtTotalLossIsInfinite() {
		let model = CreditSpreadModel<Double>()
		// 0.1 x 10 is exactly 1.0, so the argument of the logarithm is exactly zero.
		let spread = model.creditSpread(defaultProbability: 0.1, recoveryRate: 0.0, maturity: 10.0)
		#expect(spread.isInfinite && spread > 0.0)
	}

	@Test("An expected loss above 100% of the horizon has no spread")
	func spreadBeyondTotalLossIsNotANumber() {
		let model = CreditSpreadModel<Double>()
		let spread = model.creditSpread(defaultProbability: 0.5, recoveryRate: 0.0, maturity: 20.0)
		#expect(spread.isNaN)
	}

	@Test("A NaN default probability is NaN, not the floor's spread")
	func nanProbabilityPropagates() {
		let model = CreditSpreadModel<Double>()
		let spread = model.creditSpread(defaultProbability: .nan, recoveryRate: 0.4, maturity: 5.0)
		#expect(spread.isNaN)
	}

	@Test("An ordinary spread is unchanged")
	func ordinarySpreadUnchanged() {
		let model = CreditSpreadModel<Double>()
		let expected = -Foundation.log(1.0 - 0.02 * 0.6 * 5.0) / 5.0
		let spread = model.creditSpread(defaultProbability: 0.02, recoveryRate: 0.4, maturity: 5.0)
		#expect(abs(spread - expected) < 1e-15)
	}

	private func curve(recovery: Double) -> CreditCurve<Double> {
		let spreads = TimeSeries(periods: [Period.year(2025)], values: [0.02])
		return CreditCurve(spreads: spreads, recoveryRate: recovery)
	}

	@Test("A recovery near 100% gives the hazard rate its loss given default implies")
	func hazardNearFullRecoveryIsTheRealOne() {
		// LGD = 0.005, so spread / LGD = 4.0; the floor at 0.01 answered 2.0.
		let hazard = curve(recovery: 0.995).hazardRate(maturity: 3.0)
		#expect(abs(hazard - 4.0) < 1e-9)
	}

	@Test("Full or impossible recovery leaves no hazard rate to report")
	func hazardWithoutLossGivenDefaultIsNotANumber() {
		#expect(curve(recovery: 1.0).hazardRate(maturity: 3.0).isNaN)
		#expect(curve(recovery: 1.5).hazardRate(maturity: 3.0).isNaN)
		#expect(curve(recovery: .nan).hazardRate(maturity: 3.0).isNaN)
	}

	@Test("An ordinary hazard rate is unchanged")
	func ordinaryHazardUnchanged() {
		let hazard = curve(recovery: 0.4).hazardRate(maturity: 3.0)
		#expect(abs(hazard - 0.02 / 0.6) < 1e-15)
	}
}
