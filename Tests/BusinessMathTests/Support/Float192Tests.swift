#if canImport(BusinessMathDecimal)
@testable import BusinessMathDecimal
import DecimalCore
import Foundation
import SwiftDeterminism
import Testing
import TestSupport

/// The contract of `Float192`: every operation is its exact result rounded toward zero to 192 bits.
///
/// The error bounds of the fast paths are derived from that contract and nothing else, so it is checked
/// here exactly, not to a tolerance. The reference is `Natural`, the whole-number type under `Wide`
/// (base 10^9, schoolbook), which shares no code with `Float192`: each test forms the exact result as a
/// whole number and asserts that the returned significand `R` satisfies `R·2^s ≤ exact < (R + 1)·2^s` for
/// the shift `s` the returned exponent implies. That is the definition of rounding toward zero.
///
/// The operands are every combination of the carry-pattern words (0, 1, 2^63, 2^64 − 1) and seeded
/// random words (`Xoshiro256StarStar`, seed in each test), some thinned to long runs of zeros or ones.
/// A debug build makes 10^7 pairs impractical in the suite; the pairs here are a few tens of thousands
/// per operation, and the function-level evidence (`check_fast_path.py`, a million arguments against
/// mpmath) exercises the same code on values no table of patterns holds.
@Suite("Float192 arithmetic contracts")
struct Float192Tests {

	/// The whole number `h·2^128 + m·2^64 + l`.
	@available(anyAppleOS 26.0, *)
	static func whole(_ h: UInt64, _ m: UInt64, _ l: UInt64) -> Natural {
		let base: Natural = Natural(UInt128(1) << 64)
		let upper: Natural = Natural(h).multiplied(by: base).adding(Natural(m))
		return upper.multiplied(by: base).adding(Natural(l))
	}

	/// The significand of a value as a whole number.
	@available(anyAppleOS 26.0, *)
	static func significand(_ x: Float192) -> Natural { whole(x.high, x.middle, x.low) }

	/// `2^k` for `k ≥ 0`.
	@available(anyAppleOS 26.0, *)
	static func powerOfTwo(_ k: Int) -> Natural {
		var result: Natural = Natural(UInt64(1))
		var rest: Int = k
		let chunk: Natural = Natural(UInt128(1) << 64)
		while rest >= 64 {
			result = result.multiplied(by: chunk)
			rest -= 64
		}
		return result.multiplied(by: Natural(UInt64(1) << UInt64(rest)))
	}

	/// Whether `r·scale ≤ exact < (r + 1)·scale`: `r` is `exact / scale` rounded down.
	@available(anyAppleOS 26.0, *)
	static func isFloor(_ r: Natural, scale: Natural, of exact: Natural) -> Bool {
		let lower: Natural = r.multiplied(by: scale)
		let upper: Natural = r.adding(Natural(UInt64(1))).multiplied(by: scale)
		return Natural.compare(lower, exact) <= 0 && Natural.compare(exact, upper) < 0
	}

	/// Whether a nonzero value is normalised.
	@available(anyAppleOS 26.0, *)
	static func isNormalised(_ x: Float192) -> Bool { x.high >> 63 == 1 }

	/// The carry-pattern values: 64 significands from the extreme words, each normalised.
	@available(anyAppleOS 26.0, *)
	static func patterns() -> [Float192] {
		let tops: [UInt64] = [1 << 63, (1 << 63) + 1, 0xC000_0000_0000_0000, UInt64.max]
		let words: [UInt64] = [0, 1, 1 << 63, UInt64.max]
		var all: [Float192] = []
		for top in tops {
			for middle in words {
				for low in words {
					all.append(Float192(negative: false, exponent: 0, high: top, middle: middle, low: low))
				}
			}
		}
		return all
	}

	/// A word that is random, or random thinned to runs of zeros, or filled to runs of ones.
	static func word(_ generator: inout Xoshiro256StarStar) -> UInt64 {
		let kind: UInt64 = generator.uniform(below: 4)
		let first: UInt64 = generator.next()
		if kind == 0 { return first & generator.next() & generator.next() }
		if kind == 1 { return first | generator.next() | generator.next() }
		return first
	}

	/// `count` seeded random values with exponents in `-spread...spread` and either sign.
	@available(anyAppleOS 26.0, *)
	static func randoms(_ count: Int, seed: UInt64, spread: UInt64 = 300) -> [Float192] {
		var generator = Xoshiro256StarStar(seed: seed)
		var all: [Float192] = []
		for _ in 0..<count {
			let high: UInt64 = word(&generator) | (1 << 63)
			let middle: UInt64 = word(&generator)
			let low: UInt64 = word(&generator)
			let exponent: Int = Int(generator.uniform(below: 2 * spread + 1)) - Int(spread)
			let negative: Bool = generator.uniform(below: 2) == 1
			all.append(Float192(negative: negative, exponent: exponent, high: high, middle: middle, low: low))
		}
		return all
	}

	// MARK: - Multiplication

	/// Whether `a.multiplied(by: b)` is the exact product rounded toward zero.
	@available(anyAppleOS 26.0, *)
	static func productIsFloor(_ a: Float192, _ b: Float192) -> Bool {
		let result: Float192 = a.multiplied(by: b)
		let drop: Int = result.exponent - a.exponent - b.exponent
		guard isNormalised(result), drop == 0 || drop == -1, result.negative == (a.negative != b.negative) else { return false }
		let exact: Natural = significand(a).multiplied(by: significand(b))
		return isFloor(significand(result), scale: powerOfTwo(192 + drop), of: exact)
	}

	@Test("A product is the exact product rounded toward zero", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func multiplication() {
		var failures: Int = 0
		let fixed: [Float192] = Self.patterns()
		for a in fixed {
			for b in fixed where !Self.productIsFloor(a, b) { failures += 1 }
		}
		let drawn: [Float192] = Self.randoms(40_000, seed: 20_261_221)
		var index: Int = 0
		while index + 1 < drawn.count {
			if !Self.productIsFloor(drawn[index], drawn[index + 1]) { failures += 1 }
			index += 2
		}
		#expect(failures == 0, "products that are not the exact product rounded toward zero")
		let zero: Float192 = Float192.zero.multiplied(by: Float192.one)
		#expect(zero.isZero)
	}

	@Test("A product with a whole number is exact, then rounded toward zero", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func multiplicationBySmall() {
		var generator = Xoshiro256StarStar(seed: 20_261_222)
		var factors: [UInt64] = [1, 2, 3, 10, 0xFFFF_FFFF, 1 << 32, 1 << 63, UInt64.max]
		for _ in 0..<40 { factors.append(Self.word(&generator)) }
		var failures: Int = 0
		for a in Self.patterns() + Self.randoms(2_000, seed: 20_261_223) {
			for factor in factors where factor != 0 {
				let result: Float192 = a.multiplied(bySmall: factor)
				let shift: Int = result.exponent - a.exponent
				let exact: Natural = Self.significand(a).multiplied(by: Natural(factor))
				let shapeHolds: Bool = Self.isNormalised(result) && shift >= 0 && shift <= 64 && result.negative == a.negative
				if !shapeHolds || !Self.isFloor(Self.significand(result), scale: Self.powerOfTwo(Swift.max(shift, 0)), of: exact) {
					failures += 1
				}
			}
		}
		#expect(failures == 0, "products with a whole number that are not rounded toward zero")
		let byZero: Float192 = Float192.one.multiplied(bySmall: 0)
		#expect(byZero.isZero)
	}

	// MARK: - Division by a whole number

	@Test("A quotient by a whole number is the exact quotient rounded toward zero", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func divisionBySmall() {
		var generator = Xoshiro256StarStar(seed: 20_261_224)
		var divisors: [UInt64] = [1, 2, 3, 7, 10, 0xFFFF_FFFF, 1 << 32, (1 << 32) + 1, 1 << 63, UInt64.max]
		for _ in 0..<20 { divisors.append(Self.word(&generator) | 1) }
		for _ in 0..<20 { divisors.append((Self.word(&generator) >> 33) | 1) }
		var failures: Int = 0
		for a in Self.patterns() + Self.randoms(2_000, seed: 20_261_225) {
			for divisor in divisors {
				let result: Float192 = a.divided(bySmall: divisor)
				let shift: Int = a.exponent - result.exponent
				guard Self.isNormalised(result), shift >= 0, shift <= 64, result.negative == a.negative else {
					failures += 1
					continue
				}
				// result ≤ a/d < result + one unit: R·d ≤ A·2^shift < (R + 1)·d.
				let exact: Natural = Self.significand(a).multiplied(by: Self.powerOfTwo(shift))
				if !Self.isFloor(Self.significand(result), scale: Natural(divisor), of: exact) { failures += 1 }
			}
		}
		#expect(failures == 0, "quotients that are not the exact quotient rounded toward zero")
	}

	// MARK: - Addition and subtraction

	/// Whether `a.adding(b)` is the exact sum rounded toward zero, with the right sign.
	@available(anyAppleOS 26.0, *)
	static func sumIsFloor(_ a: Float192, _ b: Float192) -> Bool {
		let result: Float192 = a.adding(b)
		let base: Int = Swift.min(a.exponent, b.exponent)
		let first: Natural = significand(a).multiplied(by: powerOfTwo(a.exponent - base))
		let second: Natural = significand(b).multiplied(by: powerOfTwo(b.exponent - base))
		let order: Int = Natural.compare(first, second)
		let exact: Natural
		let negative: Bool
		if a.negative == b.negative {
			exact = first.adding(second)
			negative = a.negative
		} else if order >= 0 {
			exact = first.subtracting(second)
			negative = a.negative
		} else {
			exact = second.subtracting(first)
			negative = b.negative
		}
		if exact.isZero { return result.isZero && !result.negative }
		guard isNormalised(result), result.negative == negative else { return false }
		let shift: Int = result.exponent - base
		if shift >= 0 { return isFloor(significand(result), scale: powerOfTwo(shift), of: exact) }
		// The result's last place is below both operands': nothing was dropped, so it is exact.
		return Natural.compare(significand(result), exact.multiplied(by: powerOfTwo(-shift))) == 0
	}

	@Test("A sum or difference is exact, then rounded toward zero, however much cancels", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func additionAndSubtraction() {
		var failures: Int = 0
		// Every pattern against every pattern at exponent gaps that put the smaller one inside, at the
		// edge of, and beyond the guard word, with like and unlike signs.
		let gaps: [Int] = [0, 1, 2, 63, 64, 65, 127, 128, 129, 191, 192, 193, 255, 256, 257, 300]
		let fixed: [Float192] = Self.patterns()
		for (index, a) in fixed.enumerated() {
			let b: Float192 = fixed[(index * 7 + 3) % fixed.count]
			for gap in gaps {
				let lower: Float192 = b.scaled(byPowerOfTwo: -gap)
				if !Self.sumIsFloor(a, lower) { failures += 1 }
				if !Self.sumIsFloor(a, lower.negated) { failures += 1 }
				if !Self.sumIsFloor(lower.negated, a) { failures += 1 }
			}
		}
		for a in fixed {
			for b in fixed {
				if !Self.sumIsFloor(a, b.negated) { failures += 1 }
				if !Self.sumIsFloor(a, b) { failures += 1 }
			}
		}
		let drawn: [Float192] = Self.randoms(20_000, seed: 20_261_226, spread: 140)
		var index: Int = 0
		while index + 1 < drawn.count {
			if !Self.sumIsFloor(drawn[index], drawn[index + 1]) { failures += 1 }
			index += 2
		}
		// Near-cancellation: operands that agree in their leading words.
		let close: [Float192] = Self.randoms(4_000, seed: 20_261_227, spread: 2)
		index = 0
		while index + 1 < close.count {
			var twin: Float192 = close[index]
			twin.low = close[index + 1].low
			twin.negative = !close[index].negative
			if !Self.sumIsFloor(close[index], twin) { failures += 1 }
			twin.middle = close[index + 1].middle
			if !Self.sumIsFloor(close[index], twin) { failures += 1 }
			if !Self.sumIsFloor(close[index], twin.scaled(byPowerOfTwo: -1)) { failures += 1 }
			index += 2
		}
		#expect(failures == 0, "sums that are not the exact sum rounded toward zero")
		let difference: Float192 = Float192.one.subtracting(Float192.one)
		#expect(difference.isZero)
		#expect(!difference.negative)
	}

	// MARK: - Reciprocal

	@Test("A reciprocal is within 2^-188 of the exact one", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func reciprocal() {
		var failures: Int = 0
		for x in Self.patterns() + Self.randoms(6_000, seed: 20_261_228) {
			let inverse: Float192 = x.reciprocal()
			// x·(1/x) = P·2^(ex + ez − 384) for the product P of the significands, so P is near 2^place.
			let place: Int = 384 - x.exponent - inverse.exponent
			guard place >= 380, place <= 386, inverse.negative == x.negative else {
				failures += 1
				continue
			}
			let product: Natural = Self.significand(x).multiplied(by: Self.significand(inverse))
			let unit: Natural = Self.powerOfTwo(place)
			let above: Bool = Natural.compare(product, unit) >= 0
			let gap: Natural = above ? product.subtracting(unit) : unit.subtracting(product)
			if Natural.compare(gap, Self.powerOfTwo(place - 188)) > 0 { failures += 1 }
		}
		#expect(failures == 0, "reciprocals further than 2^-188 from exact")
	}

	// MARK: - Conversions and small operations

	@Test("Whole numbers convert exactly")
	@available(anyAppleOS 26.0, *)
	func wholeNumbers() {
		var generator = Xoshiro256StarStar(seed: 20_261_229)
		var failures: Int = 0
		var values: [UInt128] = [1, 2, 3, 10, UInt128(UInt64.max), UInt128(1) << 64, UInt128.max, UInt128(1) << 127]
		for _ in 0..<500 {
			let upper: UInt128 = UInt128(Self.word(&generator)) << 64
			values.append((upper | UInt128(Self.word(&generator))) >> UInt128(generator.uniform(below: 128)))
		}
		for value in values where value != 0 {
			let wide: Float192 = Float192(value)
			let places: Int = 192 - wide.exponent
			let matches: Bool = places >= 0
				&& Natural.compare(Self.significand(wide), Natural(value).multiplied(by: Self.powerOfTwo(Swift.max(places, 0)))) == 0
			if !Self.isNormalised(wide) || !matches { failures += 1 }
			if value <= UInt128(UInt64.max) {
				let narrow: Float192 = Float192(UInt64(truncatingIfNeeded: value))
				if narrow != wide { failures += 1 }
			}
		}
		#expect(failures == 0, "whole numbers that did not convert exactly")
		let none: Float192 = Float192(UInt64(0))
		#expect(none.isZero)
	}

	@Test("The Double approximation of a small whole number is that number")
	@available(anyAppleOS 26.0, *)
	func approximation() {
		let three: Double = Float192(UInt64(3)).approximation
		let minusHalf: Double = Float192.half.negated.approximation
		let big: Double = Float192(UInt64(1) << 40).scaled(byPowerOfTwo: 100).approximation
		let zero: Double = Float192.zero.approximation
		let expectedThree: UInt64 = Double(3).bitPattern
		let expectedMinusHalf: UInt64 = Double(-0.5).bitPattern
		let expectedBig: UInt64 = Double(sign: .plus, exponent: 140, significand: 1).bitPattern
		let expectedZero: UInt64 = Double(0).bitPattern
		#expect(three.bitPattern == expectedThree)
		#expect(minusHalf.bitPattern == expectedMinusHalf)
		#expect(big.bitPattern == expectedBig)
		#expect(zero.bitPattern == expectedZero)
	}

	// MARK: - Fixed191

	@Test("A fixed-point product is the exact product rounded down to a unit", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func fixedPointProduct() throws {
		var generator = Xoshiro256StarStar(seed: 20_261_230)
		var failures: Int = 0
		for small in Self.randoms(8_000, seed: 20_261_231, spread: 40) {
			// An argument below 2^-6: push the exponent down into range.
			let t: Float192 = small.scaled(byPowerOfTwo: -6 - small.exponent - Int(generator.uniform(below: 60)))
			let argument = try #require(Fixed191.Argument(t))
			let units: Natural = Self.whole(argument.high, argument.middle, argument.low)
			// The argument is the significand shifted right by −6 − exponent, rounded down.
			let shift: Int = -6 - t.exponent
			if !Self.isFloor(units, scale: Self.powerOfTwo(shift), of: Self.significand(t)) { failures += 1 }
			if argument.negative != t.negative { failures += 1 }
			let value: Fixed191 = Fixed191(high: Self.word(&generator), middle: Self.word(&generator), low: Self.word(&generator))
			let product: Fixed191 = value.multiplied(by: argument)
			let exact: Natural = Self.whole(value.high, value.middle, value.low).multiplied(by: units)
			let got: Natural = Self.whole(product.high, product.middle, product.low)
			if !Self.isFloor(got, scale: Self.powerOfTwo(198), of: exact) { failures += 1 }
		}
		#expect(failures == 0, "fixed-point products that are not rounded down to a unit")
	}

	@Test("Fixed-point sums are exact, and refuse to leave the range")
	@available(anyAppleOS 26.0, *)
	func fixedPointSums() throws {
		let one: Fixed191 = Fixed191(high: 1 << 63, middle: 0, low: 0)
		let unit: Fixed191 = Fixed191(high: 0, middle: 0, low: 1)
		let almostTwo: Fixed191 = Fixed191(high: UInt64.max, middle: UInt64.max, low: UInt64.max)
		let carried: Fixed191 = try #require(Fixed191(high: 0, middle: UInt64.max, low: UInt64.max).adding(unit))
		let expectedCarry: Fixed191 = Fixed191(high: 1, middle: 0, low: 0)
		#expect(carried == expectedCarry)
		let borrowed: Fixed191 = try #require(one.subtracting(unit))
		let expectedBorrow: Fixed191 = Fixed191(high: (1 << 63) - 1, middle: UInt64.max, low: UInt64.max)
		#expect(borrowed == expectedBorrow)
		let overflowed: Fixed191? = almostTwo.adding(unit)
		let underflowed: Fixed191? = unit.subtracting(one)
		#expect(overflowed == nil)
		#expect(underflowed == nil)
		let oneAsFloat: Float192 = one.float
		let unitAsFloat: Float192 = unit.float
		let expectedUnit: Float192 = Float192.one.scaled(byPowerOfTwo: -191)
		#expect(oneAsFloat == Float192.one)
		#expect(unitAsFloat == expectedUnit)
	}

	@Test("A series refuses an argument that is not small, and an empty table")
	@available(anyAppleOS 26.0, *)
	func seriesRefusals() {
		let table: [Fixed191] = Float192Constants.exponentialSeries
		let tooLarge: Float192 = Float192.one.scaled(byPowerOfTwo: -5)
		let refused: Float192? = Fixed191.series(table, at: tooLarge)
		let empty: Float192? = Fixed191.series([], at: Float192.zero)
		#expect(refused == nil)
		#expect(empty == nil)
		// At zero the sum is the constant term, exactly.
		let atZero: Float192? = Fixed191.series(table, at: Float192.zero)
		let one: Float192? = Float192.one
		#expect(atZero == one)
	}

	// MARK: - The table fact the logarithm's bound quotes

	@Test("Every interval of the logarithm's table reduces its mantissa to within 2^-8 of one")
	@available(anyAppleOS 26.0, *)
	func logarithmTableReduces() {
		let multipliers: [UInt64] = Float192Constants.logarithmMultipliers
		#expect(multipliers.count == 128)
		#expect(Float192Constants.logarithmOffsets.count == 128)
		// m·n/2^16 − 1 is linear in m, so its extremes over [1 + i/128, 1 + (i + 1)/128) are at the ends:
		// |(128 + i)·n − 128·2^16| and |(129 + i)·n − 128·2^16|, in units of 1/(128·2^16). 2^-8 of one is
		// 32768 of those units; the derivation needs only 2^-7.9.
		let one: Int = 128 * 65_536
		var worst: Int = 0
		for (index, multiplier) in multipliers.enumerated() {
			let n: Int = Int(multiplier)
			let atLow: Int = Swift.abs((128 + index) * n - one)
			let atHigh: Int = Swift.abs((129 + index) * n - one)
			worst = Swift.max(worst, atLow, atHigh)
		}
		#expect(worst < 32_768, "largest |m·n/2^16 − 1| is \(worst) of 2^-23")
		#expect(worst > 30_000, "the table is as coarse as the bound says, so the bound is not idle")
	}
}
#endif
