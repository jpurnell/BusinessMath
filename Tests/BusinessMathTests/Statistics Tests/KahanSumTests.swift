//
//  KahanSumTests.swift
//  BusinessMath
//
//  Added 2026-12-31.
//

import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// `kahanSum` keeps the low-order bits a left-to-right sum drops, and an overflowing sum is infinite.
///
/// Its documentation claimed it "prevents overflow" and that the sum of a hundred copies of 1e308 is "a finite
/// value". Neither is possible — the exact sum, 1e310, has no `Double` — and the function returned NaN there: the
/// compensation became `∞ − ∞`. A NaN reads as "no data"; the IEEE answer to an overflowing sum is infinity.
@Suite("Compensated summation")
struct KahanSumTests {

	@Test("Small terms that a left-to-right sum drops are kept")
	func keepsLowOrderBits() {
		// 1 + 10 × 1e-16: the exact sum of these Doubles, rounded once, is 1.000000000000001 (Python
		// math.fsum agrees); a left-to-right sum returns 1.0, each 1e-16 being below half an ulp of 1.
		let values: [Double] = [1.0] + Array(repeating: 1e-16, count: 10)
		let naive: Double = values.reduce(0, +)
		#expect(naive == 1.0, "the left-to-right sum this test exists to beat")
		#expect(kahanSum(values) == 1.000000000000001)
	}

	@Test("A sum that overflows is infinite, not NaN")
	func overflowIsInfinite() {
		let large: [Double] = Array(repeating: 1e308, count: 100)
		#expect(kahanSum(large) == Double.infinity, "got \(kahanSum(large))")
		let negative: [Double] = Array(repeating: -1e308, count: 100)
		#expect(kahanSum(negative) == -Double.infinity, "got \(kahanSum(negative))")
	}

	@Test("A NaN term, or infinities of both signs, is NaN")
	func nanStaysNaN() {
		#expect(kahanSum([1.0, Double.nan, 2.0]).isNaN)
		#expect(kahanSum([Double.infinity, -Double.infinity]).isNaN)
		#expect(kahanSum([Double]()) == 0)
	}
}
