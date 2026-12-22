#if canImport(BusinessMathDecimal)
@testable import BusinessMathDecimal
import DecimalCore
import Foundation
import SwiftDeterminism
import Testing
import TestSupport

/// The acceptance test probed at its edges, with every acceptance verified exactly.
///
/// `ZivRounding.decide` accepts a value `v` with a bound only if every number the bound allows rounds to the
/// same 34 digits. That is a statement about two exact numbers, the ends of the allowed interval, and it can
/// be checked without trusting any of the arithmetic under test: the ends are rationals, and "rounds to this
/// coefficient at this exponent" is a pair of whole-number inequalities. `Natural` does the whole numbers.
///
/// The values are built to sit where the test could be wrong: fractions one unit either side of the window's
/// edges, exactly at one half, at zero and just under one; coefficients at `10^33`, `10^33 + 1`, `10^34 − 2`
/// and `10^34 − 1`; bounds of both kinds from 70 to 199 bits; values moved to other decades through the
/// table of powers of ten (so the scaling multiply and its rounding are in play); decimal shifts either way;
/// both signs. The draws are from `Xoshiro256StarStar` with the seed below.
@Suite("Ziv rounding: every acceptance at the window's edges is exactly right")
struct ZivDecisionProbeTests {

	/// `numerator × 2^two × 10^ten`, a positive rational with whole-number parts.
	@available(anyAppleOS 26.0, *)
	struct Scaled {
		var numerator: Natural
		var two: Int
		var ten: Int

		/// The whole number `numerator × 2^(two − baseTwo) × 10^(ten − baseTen)`, for bases no larger than the exponents.
		func lifted(baseTwo: Int, baseTen: Int) -> Natural {
			let binary: Natural = numerator.multiplied(by: Float192Tests.powerOfTwo(two - baseTwo))
			return binary.shiftedLeft(digits: ten - baseTen)
		}

		/// −1, 0 or 1 as `a` is below, equal to or above `b`.
		static func compare(_ a: Scaled, _ b: Scaled) -> Int {
			let baseTwo: Int = Swift.min(a.two, b.two)
			let baseTen: Int = Swift.min(a.ten, b.ten)
			return Natural.compare(a.lifted(baseTwo: baseTwo, baseTen: baseTen), b.lifted(baseTwo: baseTwo, baseTen: baseTen))
		}
	}

	/// Whether every `f` the bound allows around `value` has `|f| × 10^shift` strictly inside the set of
	/// numbers that round, half to even at 34 digits, to `coefficient × 10^exponent`.
	///
	/// That set is `((2c − 1)/2, (2c + 1)/2) × 10^exponent`, except below `c = 10^33`, where the numbers
	/// under it have a last place ten times finer and the lower end is `(2·10^34 − 1)/2 × 10^(exponent − 1)`.
	///
	/// The allowed `f` for `|v − f| ≤ 2^-β|f|` are `v·2^β/(2^β + 1)` to `v·2^β/(2^β − 1)`; for
	/// `|v − f| ≤ 2^ρ` they are `v − 2^ρ` to `v + 2^ρ`. Each comparison below is one of those ends against one
	/// end of the set, cross-multiplied so that no division is needed.
	@available(anyAppleOS 26.0, *)
	static func isSound(
		value: Float192, bound: ZivRounding.Bound, shift: Int, coefficient: UInt128, exponent: Int
	) -> Bool {
		let significand: Natural = Float192Tests.significand(value)
		let one: Natural = Natural(UInt64(1))
		let two: Natural = Natural(UInt64(2))
		let twiceCoefficient: Natural = Natural(coefficient).multiplied(by: two)
		let bottom: Bool = coefficient == ZivRounding.tenTo33
		let lowerNumerator: Natural = bottom
			? Natural(ZivRounding.tenTo34).multiplied(by: two).subtracting(one) : twiceCoefficient.subtracting(one)
		let lowerTen: Int = bottom ? exponent - 1 : exponent
		let upperNumerator: Natural = twiceCoefficient.adding(one)
		// Both ends of the set carry a factor 1/2: it is moved to the other side as a factor 2 (two + 1).
		switch bound {
		case .relative(let bits):
			let scale: Natural = Float192Tests.powerOfTwo(bits)
			// v·2^β·10^shift·2 > lower·(2^β + 1), and v·2^β·10^shift·2 < upper·(2^β − 1).
			let left = Scaled(numerator: significand, two: value.exponent - 192 + bits + 1, ten: shift)
			let low = Scaled(numerator: lowerNumerator.multiplied(by: scale.adding(one)), two: 0, ten: lowerTen)
			let high = Scaled(numerator: upperNumerator.multiplied(by: scale.subtracting(one)), two: 0, ten: exponent)
			return Scaled.compare(left, low) > 0 && Scaled.compare(left, high) < 0
		case .absolute(let power):
			// v ± 2^ρ = (M·2^(e − 192 − t) ± 2^(ρ − t))·2^t with t the smaller of the two exponents.
			let base: Int = Swift.min(value.exponent - 192, power)
			let lifted: Natural = significand.multiplied(by: Float192Tests.powerOfTwo(value.exponent - 192 - base))
			let radius: Natural = Float192Tests.powerOfTwo(power - base)
			guard Natural.compare(lifted, radius) > 0 else { return false }
			let least = Scaled(numerator: lifted.subtracting(radius), two: base + 1, ten: shift)
			let most = Scaled(numerator: lifted.adding(radius), two: base + 1, ten: shift)
			let low = Scaled(numerator: lowerNumerator, two: 0, ten: lowerTen)
			let high = Scaled(numerator: upperNumerator, two: 0, ten: exponent)
			return Scaled.compare(least, low) > 0 && Scaled.compare(most, high) < 0
		}
	}

	/// Where a probe's fraction was put, relative to the undecided window of half-width `R` units.
	enum Placement: UInt64, CaseIterable {
		/// `2^63 − R − 1 − j`: the last fractions that may round down.
		case belowWindow
		/// `2^63 + R + j`: the first fractions that may round up.
		case aboveWindow
		/// One half exactly, or one unit either side of it.
		case atHalf
		/// Beside zero: an exactly representable value and its neighbours.
		case atZero
		/// Just under one.
		case underOne
		/// `R ± j`: the edge of the refusal at the bottom of a decade.
		case atBottomEdge
		/// Anywhere.
		case anywhere
	}

	@Test("No accepted value could have rounded otherwise, and the window is no wider than derived", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func acceptancesAreSound() {
		var generator = Xoshiro256StarStar(seed: 20_261_222_001)
		let half: UInt64 = 1 << 63
		let ten18: UInt64 = 1_000_000_000_000_000_000
		var accepted: Int = 0
		var declined: Int = 0
		var unsound: [String] = []
		var missed: [String] = []
		var mustAccept: Int = 0
		var halfDecided: Int = 0
		var scaledAccepted: Int = 0
		for _ in 0..<24_000 {
			// The coefficient: a decade edge, or anywhere in the decade.
			var whole: UInt128
			switch generator.uniform(below: 6) {
			case 0: whole = ZivRounding.tenTo33
			case 1: whole = ZivRounding.tenTo33 + 1
			case 2: whole = ZivRounding.tenTo34 - 1
			case 3: whole = ZivRounding.tenTo34 - 2
			default:
				let upper: UInt128 = UInt128(generator.uniform(below: 9_000_000_000_000_000)) * UInt128(ten18)
				whole = ZivRounding.tenTo33 + upper + UInt128(generator.uniform(below: ten18))
			}
			// The bound, and the half-width R the derivation gives for it.
			let relative: Bool = generator.uniform(below: 3) != 0
			let gamma: Int = 70 + Int(generator.uniform(below: 130))
			let bitLength: Int = 128 - whole.leadingZeroBitCount
			let h: Int = bitLength + 64 - gamma
			let decidable: Bool = h <= 61
			let window: UInt64 = h >= 0 && h <= 61 ? (UInt64(1) << UInt64(h)) + 1 : 1
			let jitter: UInt64 = generator.uniform(below: 3)
			let placement: Placement = Placement.allCases[Int(generator.uniform(below: UInt64(Placement.allCases.count)))]
			var fraction: UInt64
			switch placement {
			case .belowWindow: fraction = half - window - 1 - jitter
			case .aboveWindow: fraction = half + window + jitter
			case .atHalf: fraction = half + jitter - 1
			case .atZero: fraction = jitter
			case .underOne: fraction = UInt64.max - jitter
			case .atBottomEdge: fraction = window + jitter - 1
			case .anywhere: fraction = generator.next()
			}
			let negative: Bool = generator.uniform(below: 2) == 1
			// whole + fraction/2^64, exactly: at most 113 + 64 bits.
			let upperWord: UInt64 = UInt64(truncatingIfNeeded: whole >> 64)
			let lowerWord: UInt64 = UInt64(truncatingIfNeeded: whole)
			var value: Float192 = Float192.normalized(negative: negative, exponent: 192, 0, upperWord, lowerWord, fraction)
			// One time in three, move it to another decade through the table: decide must then scale it back
			// with a rounded power of ten, and its own account of that error is what is being tested.
			var moved: Bool = false
			if generator.uniform(below: 3) == 0 {
				let decades: Int = Int(generator.uniform(below: 281)) - 140
				if decades != 0, let power = ZivRounding.powerOfTen(decades) {
					value = value.multiplied(by: power)
					moved = true
				}
			}
			let shift: Int = generator.uniform(below: 2) == 0 ? 0 : Int(generator.uniform(below: 201)) - 100
			let bound: ZivRounding.Bound = relative
				? ZivRounding.Bound.relative(bits: gamma) : ZivRounding.Bound.absolute(exponent: value.exponent - 1 - gamma)
			let decision = ZivRounding.decide(value, bound: bound, decimalShift: shift)
			let label: String = "\(placement) whole \(whole) fraction \(fraction) \(bound) shift \(shift) moved \(moved)"
			guard let result = decision.value else {
				declined += 1
				// An unmoved value whose fraction is clear of the window by the derivation's own count must
				// be decided: the window is not allowed to be wider than documented.
				let clear: Bool = placement == .belowWindow || placement == .aboveWindow
				if clear, !moved, decidable { missed.append(label) }
				continue
			}
			accepted += 1
			if moved { scaledAccepted += 1 }
			if fraction == half, !moved { halfDecided += 1 }
			if (placement == .belowWindow || placement == .aboveWindow), !moved, decidable { mustAccept += 1 }
			let coefficient: UInt128 = result.significandBitPattern
			let exponent: Int = Int(result.exponentBitPattern) - ZivRounding.exponentBias
			let signMatches: Bool = (result.sign == .minus) == negative
			let shaped: Bool = coefficient >= ZivRounding.tenTo33 && coefficient < ZivRounding.tenTo34
			if !signMatches || !shaped
				|| !Self.isSound(value: value.magnitude, bound: bound, shift: shift, coefficient: coefficient, exponent: exponent) {
				unsound.append(label + " gave \(result)")
			}
		}
		#expect(unsound.isEmpty, "\(unsound.count) acceptances that the bound does not justify: \(unsound.prefix(3))")
		#expect(missed.isEmpty, "\(missed.count) values clear of the window were declined: \(missed.prefix(3))")
		// One unit either side of a tie can be decided by a bound tight enough (R is 1 from 177 bits up at
		// 113), and those are among the acceptances verified above. An exact tie cannot be, by any bound.
		#expect(halfDecided == 0, "\(halfDecided) exact ties were decided")
		// The probe has to reach both outcomes, the window's edge, and the scaling path.
		#expect(accepted >= 6_000, "only \(accepted) acceptances")
		#expect(declined >= 6_000, "only \(declined) refusals")
		#expect(mustAccept >= 1_500, "only \(mustAccept) acceptances at the window's edge")
		#expect(scaledAccepted >= 1_000, "only \(scaledAccepted) acceptances of a value scaled through the table")
	}

	@Test("The exact check itself can fail: it rejects a neighbouring coefficient and an interval that reaches a tie")
	@available(anyAppleOS 26.0, *)
	func theCheckCanFail() {
		// 10^33 + 7 + 1/4 with a relative bound of 2^-175 rounds to 10^33 + 7 and to nothing else.
		let whole: UInt128 = ZivRounding.tenTo33 + 7
		let quarter: UInt64 = 1 << 62
		let value: Float192 = Float192.normalized(
			negative: false, exponent: 192, 0, UInt64(truncatingIfNeeded: whole >> 64), UInt64(truncatingIfNeeded: whole), quarter)
		let tight: ZivRounding.Bound = ZivRounding.Bound.relative(bits: 175)
		let right: Bool = Self.isSound(value: value, bound: tight, shift: 0, coefficient: whole, exponent: 0)
		let neighbour: Bool = Self.isSound(value: value, bound: tight, shift: 0, coefficient: whole + 1, exponent: 0)
		let wrongDecade: Bool = Self.isSound(value: value, bound: tight, shift: 0, coefficient: whole, exponent: 1)
		// 10^33 is 2^109.66, so a relative 2^-110 is 0.79 of a last place here: the interval reaches the tie
		// a quarter above the value. (2^-112 is 0.2 and would not.)
		let loose: ZivRounding.Bound = ZivRounding.Bound.relative(bits: 110)
		let reachesTie: Bool = Self.isSound(value: value, bound: loose, shift: 0, coefficient: whole, exponent: 0)
		// The same in absolute form: 2^-3 is inside the quarter, 2^-1 is not.
		let insideQuarter: Bool = Self.isSound(
			value: value, bound: ZivRounding.Bound.absolute(exponent: -3), shift: 0, coefficient: whole, exponent: 0)
		let pastQuarter: Bool = Self.isSound(
			value: value, bound: ZivRounding.Bound.absolute(exponent: -1), shift: 0, coefficient: whole, exponent: 0)
		#expect(right)
		#expect(!neighbour)
		#expect(!wrongDecade)
		#expect(!reachesTie)
		#expect(insideQuarter)
		#expect(!pastQuarter)
	}
}
#endif
