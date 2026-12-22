//
//  CreditCurveMaturityTests.swift
//  BusinessMath
//
//  `CreditCurve.spread(maturity:)` took its node positions from the calendar (annual periods
//  became 2025, 2026, ...; quarters became quarter counts / 4), so any realistic maturity in
//  years was below the first node and the curve answered the first spread for every query.
//

import Testing
import Foundation
@testable import BusinessMath

/// A node sits at the end of its period, measured in years from the start of the curve's first
/// period. Annual 2025, 2026, 2027, 2028 are therefore nodes at 1, 2, 3 and 4 years; every
/// expected value below is that arithmetic done by hand.
@Suite("CreditCurve.spread(maturity:) measures maturity from the curve's own start")
struct CreditCurveMaturityTests {

	private func spread(_ curve: CreditCurve<Double>, _ maturity: Double) -> Double {
		curve.spread(maturity: maturity)
	}

	private func annual() -> CreditCurve<Double> {
		CreditCurve(
			spreads: TimeSeries(
				periods: [.year(2025), .year(2026), .year(2027), .year(2028)],
				values: [0.01, 0.02, 0.04, 0.05]),
			recoveryRate: 0.4)
	}

	@Test("Annual calendar periods: on a node, between nodes")
	func annualNodesAndInterpolation() {
		let curve = annual()
		#expect(abs(spread(curve, 1.0) - 0.01) < 1e-12)
		#expect(abs(spread(curve, 2.0) - 0.02) < 1e-12)
		#expect(abs(spread(curve, 3.0) - 0.04) < 1e-12)
		#expect(abs(spread(curve, 4.0) - 0.05) < 1e-12)
		#expect(abs(spread(curve, 1.5) - 0.015) < 1e-12)
		#expect(abs(spread(curve, 2.5) - 0.03) < 1e-12)
		#expect(abs(spread(curve, 3.5) - 0.045) < 1e-12)
	}

	@Test("A realistic maturity no longer answers the first spread")
	func realisticMaturityIsNotTheFirstSpread() {
		// 3.0 used to be below the first node (2025) and returned 0.01.
		#expect(spread(annual(), 3.0) > 0.03)
	}

	@Test("Before the first node the curve is flat at the first spread; zero is allowed")
	func beforeFirstNodeIsFlat() {
		#expect(abs(spread(annual(), 0.5) - 0.01) < 1e-12)
		#expect(abs(spread(annual(), 0.0) - 0.01) < 1e-12)
	}

	@Test("Beyond the last node the curve is flat at the last spread (documented rule)")
	func beyondLastNodeIsFlat() {
		#expect(abs(spread(annual(), 4.5) - 0.05) < 1e-12)
		#expect(abs(spread(annual(), 30.0) - 0.05) < 1e-12)
	}

	@Test("A negative maturity has no spread")
	func negativeMaturityIsNaN() {
		#expect(spread(annual(), -0.5).isNaN)
	}

	@Test("Quarterly periods: nodes at 0.25, 0.5, 0.75 and 1 year")
	func quarterly() {
		let curve = CreditCurve<Double>(
			spreads: TimeSeries(
				periods: (1...4).map { Period.quarter(year: 2025, quarter: $0) },
				values: [0.01, 0.02, 0.03, 0.04]),
			recoveryRate: 0.4)
		#expect(abs(spread(curve, 0.25) - 0.01) < 1e-12)
		#expect(abs(spread(curve, 0.5) - 0.02) < 1e-12)
		#expect(abs(spread(curve, 1.0) - 0.04) < 1e-12)
		#expect(abs(spread(curve, 0.625) - 0.025) < 1e-12)
		#expect(abs(spread(curve, 5.0) - 0.04) < 1e-12)
	}

	@Test("Monthly periods: nodes at 1, 2 and 3 months")
	func monthly() {
		let curve = CreditCurve<Double>(
			spreads: TimeSeries(
				periods: (1...3).map { Period.month(year: 2025, month: $0) },
				values: [0.01, 0.03, 0.05]),
			recoveryRate: 0.4)
		#expect(abs(spread(curve, 1.0 / 12.0) - 0.01) < 1e-12)
		#expect(abs(spread(curve, 2.0 / 12.0) - 0.03) < 1e-12)
		#expect(abs(spread(curve, 1.5 / 12.0) - 0.02) < 1e-12)
		#expect(abs(spread(curve, 2.5 / 12.0) - 0.04) < 1e-12)
	}

	@Test("Tenor-labelled periods (year 1, 3, 5, 10) keep their documented meaning")
	func tenorLabelledPeriods() {
		let curve = CreditCurve<Double>(
			spreads: TimeSeries(
				periods: [.year(1), .year(3), .year(5), .year(10)],
				values: [0.005, 0.012, 0.018, 0.025]),
			recoveryRate: 0.4)
		#expect(abs(spread(curve, 3.0) - 0.012) < 1e-12)
		#expect(abs(spread(curve, 2.0) - 0.0085) < 1e-12)
		#expect(abs(spread(curve, 7.5) - 0.0215) < 1e-12)
	}

	@Test("Hazard rate and cumulative default probability follow the interpolated spread")
	func derivedQuantitiesUseTheInterpolatedSpread() {
		// Spread at 2.5 years is 0.03; LGD 0.6 gives hazard 0.05.
		#expect(abs(annual().hazardRate(maturity: 2.5) - 0.05) < 1e-12)
		let expected = 1.0 - Foundation.exp(-0.05 * 2.5)
		#expect(abs(annual().cumulativeDefaultProbability(maturity: 2.5) - expected) < 1e-12)
	}
}
