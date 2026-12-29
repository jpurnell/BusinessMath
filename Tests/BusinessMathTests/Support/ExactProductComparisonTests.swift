import Foundation
import Numerics
import SwiftDeterminism
import Testing
import TestSupport
@testable import BusinessMath

/// The exact product by a fused multiply-add against the one by Dekker's splitting, both words compared bit for bit.
///
/// The derivation (`Scripts/reference-fixtures/evidence/2026-12-29_fma_exact_product/DERIVATION.md`) says the two are the same
/// two words wherever `fusedProductIsSafe` holds, and names the classes outside it where they are not. This holds the first to
/// zero disagreements and counts the second. Every operand is drawn from `DeterministicRNG` at a fixed seed or is one of a fixed
/// list. The fused form is the hardware instruction on arm64 and nothing else is asked of it; it is not even declared on any
/// other architecture, so this whole suite is compiled on arm64 only.
#if arch(arm64)
@Suite("Exact product: fused multiply-add against Dekker's splitting, bit for bit", .timeLimit(testHangGuard))
struct ExactProductComparisonTests {
	static let seed: UInt64 = 20261229
	static let arithmetic = DoubleWordArithmetic<Double>()

	static func bits(_ generator: inout DeterministicRNG) -> UInt64 { generator.next() }

	static func exponent(_ generator: inout DeterministicRNG, from low: Int, to high: Int) -> Int {
		low + Int(bits(&generator) % UInt64(high - low + 1))
	}

	/// A `Double` with a random 52-bit fraction and sign at the given exponent.
	static func full(_ generator: inout DeterministicRNG, exponent: Int) -> Double {
		let raw = bits(&generator)
		return Double(sign: raw & 1 == 0 ? .plus : .minus, exponent: exponent, significand: 1 + Double(raw >> 12) * 0x1p-52)
	}

	/// A `Double` whose significand has at most `width` bits, so that products of two of them are often exact.
	static func short(_ generator: inout DeterministicRNG, exponent: Int, width: Int) -> Double {
		let raw = bits(&generator)
		let whole: Double = Double(raw >> UInt64(64 - width) | 1)
		return Double(sign: raw & 2 == 0 ? .plus : .minus, exponent: exponent - width + 1, significand: whole)
	}

	/// What a pair is, for the tally outside the guard. The first that applies.
	static func classify(_ x: Double, _ y: Double) -> String {
		if x.isNaN || y.isNaN { return "a nan operand" }
		if x.isInfinite || y.isInfinite { return "an infinite operand" }
		if x == 0 || y == 0 { return "a zero operand" }
		let product = x * y
		if product.isInfinite { return "the product overflows" }
		if abs(x) >= 0x1p996 || abs(y) >= 0x1p996 { return "the splitting overflows (an operand of 2^996 or more), product finite" }
		if abs(x) > 0x1p960 || abs(y) > 0x1p960 { return "an operand between 2^960 and 2^996 (splitting still exact)" }
		if product == 0 { return "the product underflows to zero" }
		if Int(x.exponent) + Int(y.exponent) < -970 { return "exponents sum below -970 (the error is not representable)" }
		if abs(product) < 0x1p-960 { return "product below 2^-960, exponents sum -970 or more (still exact)" }
		return "product above 2^960 (still exact)"
	}

	struct Tally {
		var inside = 0
		var insideDisagree: [String] = []
		var outside: [String: (pairs: Int, agree: Int)] = [:]
	}

	static func compare(_ x: Double, _ y: Double, into tally: inout Tally) {
		let split = arithmetic.exactProductBySplitting(x, y)
		let fused = arithmetic.exactProductByFusedMultiplyAdd(x, y)
		let same = split.high.bitPattern == fused.high.bitPattern && split.low.bitPattern == fused.low.bitPattern
		if arithmetic.fusedProductIsSafe(x, y, product: x * y) {
			tally.inside += 1
			if !same, tally.insideDisagree.count < 5 {
				tally.insideDisagree.append("\(x.bitPattern) \(y.bitPattern): \(split.low.bitPattern) against \(fused.low.bitPattern)")
			}
			return
		}
		// Outside the guard two NaNs count as agreeing whatever their payloads: the library's `exactProduct` takes the split
		// form there, so nothing depends on it.
		let bothNaN = split.low.isNaN && fused.low.isNaN && (split.high.bitPattern == fused.high.bitPattern || (split.high.isNaN && fused.high.isNaN))
		let key = classify(x, y)
		var entry = tally.outside[key] ?? (0, 0)
		entry.pairs += 1
		if same || bothNaN { entry.agree += 1 }
		tally.outside[key] = entry
	}

	static let special: [Double] = [
		0, -0.0, 1, -1, 2, 0.5, 3, 1 + 0x1p-52, 1 - 0x1p-53, 0x1.fffffffffffffp0, 134_217_729, 134_217_728, 0x1p-27, 0x1p26 + 1,
		Double.leastNonzeroMagnitude, -Double.leastNonzeroMagnitude, Double.leastNormalMagnitude, 0x1.fffffffffffffp-1023,
		0x1p-960, 0x1.fffffffffffffp-961, 0x1p-480, 0x1.fffffffffffffp-481, 0x1p480, 0x1p960, 0x1.0000000000001p960,
		0x1.fffffffffffffp959, 0x1p995, 0x1p996, 0x1.fffffffffffffp996, 0x1p1000, Double.greatestFiniteMagnitude,
		-Double.greatestFiniteMagnitude, Double.infinity, -Double.infinity, Double.nan, 0x1p-485, 0x1p-486, 0x1p-500, 0x1p-537, 0x1p512
	]

	/// The pairs of one run: `scale` times the base counts drawn, and every pair of the fixed list.
	static func run(scale: Int) -> Tally {
		var generator = DeterministicRNG(seed: seed)
		var tally = Tally()
		for x in special { for y in special { compare(x, y, into: &tally) } }
		for _ in 0..<(40_000 * scale) {
			// Anywhere the guard can hold, and well past it on both sides.
			compare(full(&generator, exponent: exponent(&generator, from: -1022, to: 1023)),
				full(&generator, exponent: exponent(&generator, from: -1022, to: 1023)), into: &tally)
		}
		for _ in 0..<(40_000 * scale) {
			// Ordinary magnitudes: the hot path.
			compare(full(&generator, exponent: exponent(&generator, from: -64, to: 64)),
				full(&generator, exponent: exponent(&generator, from: -64, to: 64)), into: &tally)
		}
		for _ in 0..<(20_000 * scale) {
			// Few-bit significands: exactly representable products, and second words of zero.
			let width = 1 + Int(bits(&generator) % 30)
			compare(short(&generator, exponent: exponent(&generator, from: -400, to: 400), width: width),
				short(&generator, exponent: exponent(&generator, from: -400, to: 400), width: 1 + Int(bits(&generator) % 30)), into: &tally)
		}
		for _ in 0..<(20_000 * scale) {
			// Squares, and a number times its neighbour.
			let x = full(&generator, exponent: exponent(&generator, from: -470, to: 470))
			compare(x, x, into: &tally)
			compare(x, x.nextUp, into: &tally)
		}
		for _ in 0..<(20_000 * scale) {
			// The product within a few binades of the guard's two edges, from both sides.
			let edge = bits(&generator) & 1 == 0 ? -960 : 960
			let ex = exponent(&generator, from: -900, to: 900)
			let ey = edge - ex + exponent(&generator, from: -3, to: 3)
			guard ey >= -1022, ey <= 1023 else { continue }
			compare(full(&generator, exponent: ex), full(&generator, exponent: ey), into: &tally)
		}
		for _ in 0..<(20_000 * scale) {
			// One operand at the guard's limit or the splitting's, the product anywhere.
			let big = full(&generator, exponent: exponent(&generator, from: 955, to: 1000))
			compare(big, full(&generator, exponent: exponent(&generator, from: -1022, to: 40)), into: &tally)
		}
		for _ in 0..<(20_000 * scale) {
			// Subnormal operands, and products around the smallest normal number.
			let tiny = Double(bitPattern: bits(&generator) >> 12) * (bits(&generator) & 1 == 0 ? 1 : -1)
			compare(tiny, full(&generator, exponent: exponent(&generator, from: -60, to: 1000)), into: &tally)
			let ex = exponent(&generator, from: -1022, to: 0)
			compare(full(&generator, exponent: ex), full(&generator, exponent: -1000 - ex + exponent(&generator, from: -80, to: 80) < -1022 ? -1022 : Swift.min(1023, -1000 - ex + exponent(&generator, from: -80, to: 80))), into: &tally)
		}
		for _ in 0..<(20_000 * scale) {
			// Significands at the ends of a binade, where the splitting's own rounding is at its limits.
			let pattern = bits(&generator) % 4
			let m: Double = pattern == 0 ? 1 : pattern == 1 ? 0x1.fffffffffffffp0 : pattern == 2 ? 1 + 0x1p-26 : 0x1.fffffff8p0
			let other = full(&generator, exponent: exponent(&generator, from: -300, to: 300))
			compare(Double(sign: .plus, exponent: exponent(&generator, from: -300, to: 300), significand: m), other, into: &tally)
		}
		return tally
	}

	@Test("Inside the guard the two products are the same two words at every pair of a sample")
	func sampleAgrees() {
		let tally = Self.run(scale: 1)
		#expect(tally.inside >= 150_000, "\(tally.inside) pairs inside the guard")
		#expect(tally.insideDisagree.isEmpty, "they differ inside the guard: \(tally.insideDisagree)")
		#expect(tally.outside.count >= 8, "classes outside the guard: \(tally.outside.keys.sorted())")
	}

	/// The full comparison, and the table for the record. Runs where `EXACT_PRODUCT_COMPARISON` is set.
	@Test("Inside the guard the two products are the same two words at tens of millions of pairs",
		.enabled(if: ProcessInfo.processInfo.environment["EXACT_PRODUCT_COMPARISON"] != nil))
	func fullComparison() {
		let tally = Self.run(scale: 100)
		print("EXACTP inside the guard: \(tally.inside) pairs, \(tally.insideDisagree.count) disagreements \(tally.insideDisagree)")
		for key in tally.outside.keys.sorted() {
			let entry = tally.outside[key] ?? (0, 0)
			print("EXACTP outside: \(key): \(entry.pairs) pairs, same two words (or both nan) at \(entry.agree)")
		}
		#expect(tally.insideDisagree.isEmpty)
	}

	/// The fixed list alone, so the classes the derivation tabulates are each seen to behave as it says.
	@Test("Outside the guard the two forms differ exactly where the derivation says they may")
	func outsideClasses() {
		let a = Self.arithmetic
		// The splitting overflows; the fused form has the true error.
		let splitBig = a.exactProductBySplitting(0x1.8p1000, 0x1.4p-600)
		let fusedBig = a.exactProductByFusedMultiplyAdd(0x1.8p1000, 0x1.4p-600)
		#expect(splitBig.low.isNaN && fusedBig.low.isZero && splitBig.high.bitPattern == fusedBig.high.bitPattern)
		#expect(!a.fusedProductIsSafe(0x1.8p1000, 0x1.4p-600, product: 0x1.8p1000 * 0x1.4p-600))
		// Zeros of each sign: the leading words agree; the guard refuses them whatever the second words are.
		for (x, y) in [(0.0, 3.0), (-0.0, 3.0), (0.0, -3.0), (-0.0, -0.0)] {
			#expect(!a.fusedProductIsSafe(x, y, product: x * y))
			#expect(a.exactProductBySplitting(x, y).high.bitPattern == a.exactProductByFusedMultiplyAdd(x, y).high.bitPattern)
		}
		#expect(!a.fusedProductIsSafe(Double.nan, 1, product: Double.nan))
		#expect(!a.fusedProductIsSafe(Double.infinity, 1, product: Double.infinity))
		#expect(!a.fusedProductIsSafe(0x1p-500, 0x1p-500, product: 0x1p-1000))
		#expect(a.fusedProductIsSafe(0x1p-480, 0x1p-480, product: 0x1p-960))
		#expect(a.fusedProductIsSafe(0x1p960, 1, product: 0x1p960))
		#expect(!a.fusedProductIsSafe(0x1.0000000000001p960, 1, product: 0x1.0000000000001p960))
	}
}
#endif
