#if canImport(BusinessMathDecimal)
@testable import BusinessMathDecimal
import Foundation
import SwiftDeterminism
import Testing

/// Step 4 (2026-12-29, `WIDE_LIMBS.md`): each rewritten operation of ``Wide`` against the frozen copy of the old one
/// (``LegacyWide``), bit for bit: the sign, every limb and the exponent.
///
/// The operands are every pair of a list of edge cases, and drawn pairs from SwiftDeterminism (seed 20261229). The
/// number of drawn pairs is `BM_WIDE_DIFF_PAIRS` (default 200,000); the evidence run on Starscream sets it to millions.
@Suite("Wide: the rewritten operations against the old ones, bit for bit")
struct WideDifferentialTests {

	/// The drawn pairs per family.
	static var drawnPairs: Int {
		Int(ProcessInfo.processInfo.environment["BM_WIDE_DIFF_PAIRS"] ?? "") ?? 200_000
	}

	/// A ``Wide`` from limbs (least significant first), sign and exponent.
	@available(anyAppleOS 26.0, *)
	static func wide(_ limbs: [UInt32], negative: Bool = false, exponent: Int = 0) -> Wide {
		Wide(negative: negative, magnitude: Natural(limbs: limbs), exponent: exponent)
	}

	/// The same value as a ``LegacyWide``.
	@available(anyAppleOS 26.0, *)
	static func legacy(_ w: Wide) -> LegacyWide {
		LegacyWide(negative: w.negative, magnitude: LegacyNatural(limbs: w.magnitude.limbs), exponent: w.exponent)
	}

	/// Whether a result is the legacy result, field for field.
	@available(anyAppleOS 26.0, *)
	static func same(_ w: Wide, _ l: LegacyWide) -> Bool {
		w.negative == l.negative && w.magnitude.limbs == l.magnitude.limbs && w.exponent == l.exponent
	}

	/// The edge cases: zero, one, all-nines limbs (carries through every limb) at several lengths, powers of ten,
	/// short numbers, and the lengths at the fused path's capacity edge (18 limbs: 18 + 18 = 36) and past it.
	@available(anyAppleOS 26.0, *)
	static func edges() -> [Wide] {
		let nines: UInt32 = 999_999_999
		var list: [Wide] = [Wide.zero, Wide.one, wide([1], negative: true), wide([2]), wide([nines])]
		for count in [2, 3, 11, 12, 13, 17, 18, 19, 24] {
			list.append(wide([UInt32](repeating: nines, count: count), exponent: -9 * count))
			list.append(wide([UInt32](repeating: 0, count: count - 1) + [1], exponent: -9 * (count - 1)))
			list.append(wide([1] + [UInt32](repeating: 0, count: count - 2) + [nines], negative: true, exponent: 7))
		}
		for power in [1, 8, 9, 10, 99, 100, 101, 102] {
			let whole: Int = power / 9
			let rest: UInt32 = Natural.smallPowers[power % 9]
			list.append(wide([UInt32](repeating: 0, count: whole) + [rest], exponent: -power))
		}
		list.append(wide([5], exponent: -1))
		list.append(wide([123_456_789, 12], exponent: -12))
		return list
	}

	/// A drawn operand: 1 to 20 limbs, each uniform below 10^9 with a nonzero top, or one of the patterned kinds; a
	/// sign; an exponent from −400 to 400.
	@available(anyAppleOS 26.0, *)
	static func drawn(_ g: inout Xoshiro256StarStar) -> Wide {
		let count: Int = 1 + Int(g.uniform(below: 20))
		let kind: UInt64 = g.uniform(below: 8)
		var limbs: [UInt32] = []
		for index in 0..<count {
			switch kind {
			case 0: limbs.append(999_999_999)
			case 1: limbs.append(index == count - 1 ? UInt32(1 + g.uniform(below: 9)) : 0)
			default: limbs.append(UInt32(g.uniform(below: 1_000_000_000)))
			}
		}
		if limbs[count - 1] == 0 { limbs[count - 1] = 1 }
		let negative: Bool = g.uniform(below: 2) == 1
		let exponent: Int = Int(g.uniform(below: 801)) - 400
		return wide(limbs, negative: negative, exponent: exponent)
	}

	/// The mismatches of `operation` over every edge pair and `drawnPairs` drawn pairs, and how many pairs fit the
	/// fused path's capacity.
	@available(anyAppleOS 26.0, *)
	static func compare(label: String, _ new: (Wide, Wide) -> Wide, _ old: (LegacyWide, LegacyWide) -> LegacyWide)
		-> (mismatches: [String], pairs: Int, fused: Int) {
		var mismatches: [String] = []
		var pairs: Int = 0
		var fused: Int = 0
		func check(_ a: Wide, _ b: Wide) {
			pairs += 1
			if a.magnitude.limbs.count + b.magnitude.limbs.count <= Wide.fusedLimbs { fused += 1 }
			if !same(new(a, b), old(legacy(a), legacy(b))), mismatches.count < 5 {
				mismatches.append("\(label): \(a.magnitude.limbs)e\(a.exponent) with \(b.magnitude.limbs)e\(b.exponent)")
			}
		}
		let list: [Wide] = edges()
		for a in list { for b in list { check(a, b) } }
		var g: Xoshiro256StarStar = DeterministicContext.fixed(seed: 20_261_229).makeGenerator(for: "wide-diff:" + label)
		for _ in 0..<drawnPairs {
			let a: Wide = drawn(&g)
			let b: Wide = drawn(&g)
			check(a, b)
		}
		return (mismatches, pairs, fused)
	}

	/// The mismatches of a sum-like `operation` over every edge pair, every edge pair at exponent gaps of 99 to 105 either
	/// way (both sides of the early return), and `drawnPairs` drawn pairs whose second operand's exponent is the
	/// first's plus a gap uniform on −130…130, so that most are aligned and summed and some take the early return.
	@available(anyAppleOS 26.0, *)
	static func compareSums(label: String, _ new: (Wide, Wide) -> Wide, _ old: (LegacyWide, LegacyWide) -> LegacyWide)
		-> (mismatches: [String], pairs: Int) {
		var mismatches: [String] = []
		var pairs: Int = 0
		func check(_ a: Wide, _ b: Wide) {
			pairs += 1
			if !same(new(a, b), old(legacy(a), legacy(b))), mismatches.count < 5 {
				mismatches.append("\(label): \(a.negative ? "-" : "")\(a.magnitude.limbs)e\(a.exponent) with \(b.negative ? "-" : "")\(b.magnitude.limbs)e\(b.exponent)")
			}
		}
		let list: [Wide] = edges()
		for a in list {
			for b in list {
				check(a, b)
				check(a, b.negated)
				for gap in [-105, -104, -103, -102, -101, -100, -99, 0, 99, 100, 101, 102, 103, 104, 105] {
					check(a, wide(b.magnitude.limbs, negative: b.negative, exponent: a.exponent + gap))
				}
			}
			check(a, a.negated)
		}
		var g: Xoshiro256StarStar = DeterministicContext.fixed(seed: 20_261_229).makeGenerator(for: "wide-diff:" + label)
		for _ in 0..<drawnPairs {
			let a: Wide = drawn(&g)
			let b: Wide = drawn(&g)
			let gap: Int = Int(g.uniform(below: 261)) - 130
			check(a, wide(b.magnitude.limbs, negative: b.negative, exponent: a.exponent + gap))
		}
		return (mismatches, pairs)
	}

	@Test("Addition and subtraction equal the old ones, sign, limbs and exponent", .timeLimit(.minutes(30)))
	@available(anyAppleOS 26.0, *)
	func addition() {
		let sums = Self.compareSums(label: "add", { $0 + $1 }, { $0 + $1 })
		#expect(sums.mismatches.isEmpty, "\(sums.mismatches)")
		let differences = Self.compareSums(label: "subtract", { $0 - $1 }, { $0 - $1 })
		#expect(differences.mismatches.isEmpty, "\(differences.mismatches)")
		#expect(sums.pairs > 1_000 && differences.pairs > 1_000)
	}

	@Test("Division by a small whole number equals the old division, sign, limbs and exponent", .timeLimit(.minutes(30)))
	@available(anyAppleOS 26.0, *)
	func smallDivision() {
		let divisors: [UInt32] = [1, 2, 3, 5, 7, 9, 10, 11, 1_000, 999_999_999, 1_000_000_000, 1_000_000_007, 2_147_483_647,
								  4_294_967_295]
		var mismatches: [String] = []
		var checked: Int = 0
		func check(_ a: Wide, _ d: UInt32) {
			checked += 1
			if !Self.same(a.divided(bySmall: d), Self.legacy(a).divided(bySmall: d)), mismatches.count < 5 {
				mismatches.append("\(a.magnitude.limbs)e\(a.exponent) / \(d)")
			}
		}
		for a in Self.edges() { for d in divisors { check(a, d) } }
		var g: Xoshiro256StarStar = DeterministicContext.fixed(seed: 20_261_230).makeGenerator(for: "wide-diff:divide")
		for _ in 0..<Self.drawnPairs {
			let a: Wide = Self.drawn(&g)
			let d: UInt32 = g.uniform(below: 4) == 0 ? divisors[Int(g.uniform(below: UInt64(divisors.count)))]
				: UInt32(1 + g.uniform(below: UInt64(UInt32.max)))
			check(a, d)
		}
		// Magnitudes longer than the scratch holds after the lift (40 limbs) take the general path; one is checked here.
		check(Self.wide([UInt32](repeating: 999_999_999, count: 45), exponent: -400), 7)
		#expect(mismatches.isEmpty, "\(mismatches)")
		#expect(checked > 1_000)
	}

	@Test("Multiplication equals the old multiplication, sign, limbs and exponent", .timeLimit(.minutes(30)))
	@available(anyAppleOS 26.0, *)
	func multiplication() {
		let result = Self.compare(label: "multiply", { $0 * $1 }, { $0 * $1 })
		#expect(result.mismatches.isEmpty, "\(result.mismatches)")
		// Both paths are exercised: the fused one and the fallback past its capacity.
		#expect(result.fused > result.pairs / 2, "only \(result.fused) of \(result.pairs) pairs took the fused path")
		#expect(result.fused < result.pairs, "no pair took the fallback")
	}
}
#endif
