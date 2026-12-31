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
		// Deliberate IEEE equality: both values are exact Doubles, and the claim is that the sum is that Double.
		let compensated: Double = kahanSum(values)
		#expect(naive.isEqual(to: 1.0), "the left-to-right sum this test exists to beat")
		#expect(compensated.isEqual(to: 1.000000000000001), "got \(compensated)")
	}

	@Test("A sum that overflows is infinite, not NaN")
	func overflowIsInfinite() {
		let large: [Double] = Array(repeating: 1e308, count: 100)
		#expect(kahanSum(large).isEqual(to: Double.infinity), "got \(kahanSum(large))")
		let negative: [Double] = Array(repeating: -1e308, count: 100)
		#expect(kahanSum(negative).isEqual(to: -Double.infinity), "got \(kahanSum(negative))")
	}

	@Test("A NaN term, or infinities of both signs, is NaN")
	func nanStaysNaN() {
		#expect(kahanSum([1.0, Double.nan, 2.0]).isNaN)
		#expect(kahanSum([Double.infinity, -Double.infinity]).isNaN)
		#expect(kahanSum([Double]()).isEqual(to: 0))
	}

	/// A partial sum can overflow although the total is representable. Before 2026-12-31 (evening) such a sum was
	/// infinite; now the terms are scaled by an exact power of the radix and summed again, so a representable total is
	/// returned. Expected values are exact: each is a sum of the given Doubles that is itself a Double.
	@Test("A representable total is returned even when a partial sum overflows")
	func representableTotalAfterPartialOverflow() {
		// Deliberate IEEE equality: each expected total is the exact sum of the terms, itself a Double.
		#expect(kahanSum([1e308, 1e308, -1e308]).isEqual(to: 1e308))
		#expect(kahanSum([1.5e308, 1.5e308, -1.5e308, -1.5e308]).isEqual(to: 0))
		#expect(kahanSum([-1e308, -1e308, 1e308, 2.5]).isEqual(to: -1e308))
	}

	/// The mean of values that are each representable is representable; their sum need not be.
	@Test("The mean and the sum of squared deviations survive an overflowing sum")
	func meanAndSquaresAfterOverflow() {
		// Deliberate IEEE equality: the mean of identical Doubles is that Double, and their deviations are exactly 0.
		#expect(mean([1e308, 1e308]).isEqual(to: 1e308))
		#expect(mean([1.7e308, 1.7e308, 1.7e308]).isEqual(to: 1.7e308))
		#expect(sumOfSquaredAvgDiff([1.7e308, 1.7e308]).isEqual(to: 0))
		// A true overflow stays infinite: the squared deviations of ±1e200 are 1e400 each.
		#expect(sumOfSquaredAvgDiff([1e200, -1e200]).isEqual(to: Double.infinity))
	}
}

#if canImport(BusinessMathDecimal)
import BusinessMathDecimal

@Suite("Compensated summation in RealDecimal128")
struct KahanSumDecimalTests {

	@Test("A representable total is returned even when a partial sum overflows: RealDecimal128")
	@available(anyAppleOS 26.0, *)
	func representableTotalAfterPartialOverflow() throws {
		let big: RealDecimal128 = try #require(RealDecimal128("9E6144"))
		// Deliberate IEEE equality, as in the Double test.
		#expect(kahanSum([big, big, -big]).isEqual(to: big))
		#expect(mean([big, big]).isEqual(to: big))
		#expect(sumOfSquaredAvgDiff([big, big]).isEqual(to: 0))
	}
}
#endif
