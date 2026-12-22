#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// Option H of `project/plans/proposals/PROPOSAL_decimal_speed.md`: the inverse incomplete gamma and beta hold the constant
/// `logΓ(a)` and `logB(a, b)` for the whole solve instead of recomputing it in every forward evaluation. The change must not move
/// one bit of any result.
///
/// Each function's output over a seeded grid (SwiftDeterminism's `SplitMix64`, seed per function, nothing else drawn) is folded
/// by FNV-1a over the raw bit patterns (`Double.bitPattern`, `Decimal128.bitPattern`), a thrown error folding a fixed marker
/// instead. The expected folds in ``HoistedConstantExpectedFolds`` were generated **before** the change, from the code on
/// `fix/conformance-batch-4` at 37760d57, by this same suite run with `OPTION_H_PRINT=1`; the suite is the generator, so no
/// throwaway script stands between the table and the grid it came from.
///
/// The grids: 2,000 draws per function in the shape range `[0.05, 60]` (log-uniform, which reaches both the direct sums and,
/// above `twoWordShapeFloor()`, the two-word beta) and probabilities in `[1e-6, 1 - 1e-6]`; plus a large-shape grid (shapes to
/// 3,000, which reaches the saddle-point forms) of 300 draws in `Double` and 40 in `RealDecimal128`.
@Suite("Option H: hoisting the loop-invariant logGamma is bit-identical", .timeLimit(testHangGuard))
struct HoistedConstantBitIdentityTests {

	static let printing: Bool = ProcessInfo.processInfo.environment["OPTION_H_PRINT"] != nil

	/// FNV-1a over 64-bit words.
	struct Fold {
		var state: UInt64 = 0xcbf29ce484222325
		var count = 0
		mutating func add(_ word: UInt64) {
			state = (state ^ word) &* 0x100000001b3
			count += 1
		}
		mutating func addMarker() { add(0xDEAD_BEEF_DEAD_BEEF) }
		var text: String { "\(String(state, radix: 16)):\(count)" }
	}

	static func unit(_ rng: inout SplitMix64) -> Double {
		Double(rng.next() >> 11) / 9007199254740992.0
	}

	static func logUniform(_ rng: inout SplitMix64, _ low: Double, _ high: Double) -> Double {
		let u: Double = unit(&rng)
		let span: Double = Double.log(high) - Double.log(low)
		let exponent: Double = Double.log(low) + u * span
		return Double.exp(exponent)
	}

	struct Draw {
		let p: Double
		let a: Double
		let b: Double
	}

	static func draws(seed: UInt64, count: Int, shapeLow: Double, shapeHigh: Double) -> [Draw] {
		var rng = SplitMix64(seed: seed)
		var out: [Draw] = []
		for _ in 0..<count {
			let u: Double = unit(&rng)
			let p: Double = 1e-6 + u * (1 - 2e-6)
			let a: Double = logUniform(&rng, shapeLow, shapeHigh)
			let b: Double = logUniform(&rng, shapeLow, shapeHigh)
			out.append(Draw(p: p, a: a, b: b))
		}
		return out
	}

	// MARK: Folds

	static func foldDouble(_ name: String, _ rows: [Draw], _ f: (Draw) throws -> Double) -> String {
		var fold = Fold()
		for row in rows {
			do { fold.add(try f(row).bitPattern) } catch { fold.addMarker() }
		}
		return fold.text
	}

	#if canImport(BusinessMathDecimal)
	@available(anyAppleOS 26.0, *)
	static func foldDecimal(_ rows: [Draw], _ f: (RealDecimal128, RealDecimal128, RealDecimal128) throws -> RealDecimal128) -> String {
		var fold = Fold()
		for row in rows {
			let p = RealDecimal128(shortest: row.p)
			let a = RealDecimal128(shortest: row.a)
			let b = RealDecimal128(shortest: row.b)
			do {
				let bits: UInt128 = try f(p, a, b).raw.bitPattern
				fold.add(UInt64(truncatingIfNeeded: bits))
				fold.add(UInt64(truncatingIfNeeded: bits >> 64))
			} catch { fold.addMarker() }
		}
		return fold.text
	}
	#endif

	static let mainDraws: [Draw] = draws(seed: 0x0A11, count: 2000, shapeLow: 0.05, shapeHigh: 60)
	static let largeDoubleDraws: [Draw] = draws(seed: 0x0A12, count: 300, shapeLow: 60, shapeHigh: 3000)
	static let largeDecimalDraws: [Draw] = draws(seed: 0x0A13, count: 40, shapeLow: 60, shapeHigh: 3000)

	/// Every function folded in `Double`, in the table's order.
	static func doubleFolds() -> [String: String] {
		var out: [String: String] = [:]
		for (label, rows) in [("main", mainDraws), ("large", largeDoubleDraws)] {
			out["double.\(label).invGammaLower"] = foldDouble("", rows) { try inverseRegularizedLowerIncompleteGamma(p: $0.p, a: $0.a) }
			out["double.\(label).invGammaUpper"] = foldDouble("", rows) { try inverseRegularizedUpperIncompleteGamma(q: $0.p, a: $0.a) }
			out["double.\(label).invBeta"] = foldDouble("", rows) { try inverseRegularizedIncompleteBeta(p: $0.p, a: $0.a, b: $0.b) }
			out["double.\(label).gammaLower"] = foldDouble("", rows) { regularizedLowerIncompleteGamma(a: $0.a, x: $0.b) }
			out["double.\(label).gammaUpper"] = foldDouble("", rows) { regularizedUpperIncompleteGamma(a: $0.a, x: $0.b) }
			out["double.\(label).beta"] = foldDouble("", rows) { try regularizedIncompleteBeta(x: $0.p, a: $0.a, b: $0.b) }
		}
		return out
	}

	#if canImport(BusinessMathDecimal)
	@available(anyAppleOS 26.0, *)
	static func decimalFolds() -> [String: String] {
		var out: [String: String] = [:]
		for (label, rows) in [("main", mainDraws), ("large", largeDecimalDraws)] {
			out["decimal.\(label).invGammaLower"] = foldDecimal(rows) { p, a, _ in try inverseRegularizedLowerIncompleteGamma(p: p, a: a) }
			out["decimal.\(label).invGammaUpper"] = foldDecimal(rows) { p, a, _ in try inverseRegularizedUpperIncompleteGamma(q: p, a: a) }
			out["decimal.\(label).invBeta"] = foldDecimal(rows) { p, a, b in try inverseRegularizedIncompleteBeta(p: p, a: a, b: b) }
		}
		return out
	}
	#endif

	static func report(_ folds: [String: String]) {
		for key in folds.keys.sorted() {
			print("OPTION_H_FOLD \"\(key)\": \"\(folds[key] ?? "")\",")
		}
	}

	@Test("Double: the folded bit patterns of the inverse and forward functions are those recorded before the change")
	func doubleBitIdentity() {
		let folds = Self.doubleFolds()
		if Self.printing { Self.report(folds) }
		for key in folds.keys.sorted() {
			#expect(folds[key] == HoistedConstantExpectedFolds.table[key], "\(key)")
		}
		#expect(folds.count == 12)
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: the folded bit patterns of the inverses are those recorded before the change")
	@available(anyAppleOS 26.0, *)
	func decimalBitIdentity() {
		let folds = Self.decimalFolds()
		if Self.printing { Self.report(folds) }
		for key in folds.keys.sorted() {
			#expect(folds[key] == HoistedConstantExpectedFolds.table[key], "\(key)")
		}
		#expect(folds.count == 6)
	}
	#endif

	@Test("The grids hold what they claim: 2,000 main draws, shapes spanning both sides of the large-shape floors")
	func gridsExercise() {
		#expect(Self.mainDraws.count == 2000)
		let aboveFloor = Self.mainDraws.filter { $0.a > 15 || $0.b > 15 }.count
		let belowFloor = Self.mainDraws.filter { $0.a < 1 && $0.b < 1 }.count
		#expect(aboveFloor > 200)
		#expect(belowFloor > 100)
		#expect(Self.largeDoubleDraws.allSatisfy { $0.a >= 60 && $0.b >= 60 })
	}
}
