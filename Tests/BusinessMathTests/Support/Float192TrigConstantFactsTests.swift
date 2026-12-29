#if canImport(BusinessMathDecimal)
@testable import BusinessMathDecimal
import Foundation
import Testing

/// The facts about the trigonometric fast path's constants that its derivation quotes
/// (`Scripts/reference-fixtures/evidence/2026-12-29_decimal_measure/TRIG_FAST_PATH.md`), re-derived from the committed
/// tables, as ``Float192ConstantFactsTests`` does for the exponential, the logarithm and Stirling's series.
///
/// `generate_float192_constants.py --check` asserts the same facts with mpmath when the tables are generated; that does
/// not run where the tests run. Here:
///
/// - every rational coefficient is checked to be the nearest 192-bit significand to its exact value, in whole numbers
///   (`Natural`);
/// - `π/2` is checked against the 111-digit π of ``WideConstants``, and each `atan(i/64)` against the ``Wide``
///   inverse tangent, with the reference's own error allowed for;
/// - the truncation facts are inequalities between whole numbers;
/// - the Horner figures are recomputed from the tables by the derivation's recurrence.
///
/// Each check is a function of the table it is given, and the last test hands each one a copy with a single unit
/// changed, so the checks are shown to be able to fail.
@Suite("Float192 constants: the trigonometric fast path's table facts")
struct Float192TrigConstantFactsTests {

	// MARK: Checks, as functions of the table checked

	/// Whether `v` is the nearest 192-bit significand to `numerator / denominator` (a positive rational), with
	/// `slack` added to the allowed distance, in the units of the comparison below.
	///
	/// With `v = s·2^(e−192)`, `v` is nearest when `|s − q·2^(192−e)| ≤ 1/2`, that is
	/// `|2·s·D − 2·N·2^(192−e)| ≤ D`. A reference that is itself within `θ` units of its last digit adds
	/// `2·θ·2^(192−e)` to the right-hand side, which the caller passes as `slack`.
	@available(anyAppleOS 26.0, *)
	static func isNearest(_ v: Float192, numerator: Natural, denominator: Natural, slack: Natural = Natural()) -> Bool {
		guard !v.isZero, v.exponent <= 192, v.high >> 63 == 1 else { return false }
		let s: Natural = Float192Tests.significand(v)
		let left: Natural = s.multiplied(by: denominator).multiplied(bySmall: 2)
		let right: Natural = numerator.multiplied(by: Float192Tests.powerOfTwo(192 - v.exponent)).multiplied(bySmall: 2)
		let above: Bool = Natural.compare(left, right) >= 0
		let gap: Natural = above ? left.subtracting(right) : right.subtracting(left)
		return Natural.compare(gap, denominator.adding(slack)) <= 0
	}

	/// The number of entries of `table` that are not the nearest value to `sign_j / divisor(j)`, with the sign
	/// alternating from `+` at `j = 0`.
	@available(anyAppleOS 26.0, *)
	static func wrongAlternating(_ table: [Float192], divisor: (Int) -> Natural) -> Int {
		var wrong: Int = 0
		for (j, coefficient) in table.enumerated() {
			let signRight: Bool = coefficient.negative == !j.isMultiple(of: 2)
			let one: Natural = Natural(UInt64(1))
			if !signRight || !isNearest(coefficient.magnitude, numerator: one, denominator: divisor(j)) { wrong += 1 }
		}
		return wrong
	}

	/// Whether `halfPi` is the nearest value to π/2, against `WideConstants.pi` (111 digits, within one unit of its
	/// last digit).
	@available(anyAppleOS 26.0, *)
	static func halfPiIsNearest(_ halfPi: Float192) -> Bool {
		let pi: Wide = WideConstants.pi
		guard pi.exponent < 0, !halfPi.isZero else { return false }
		// π/2 = (M + θ)/(2·10^k), |θ| ≤ 1, with M the digits and k the places.
		let places: Int = -pi.exponent
		let denominator: Natural = Natural(UInt64(2)).shiftedLeft(digits: places)
		let slack: Natural = Float192Tests.powerOfTwo(192 - halfPi.exponent).multiplied(bySmall: 2)
		return isNearest(halfPi, numerator: pi.magnitude, denominator: denominator, slack: slack)
	}

	/// The number of entries of an `atan(i/64)` table (65 of them) that are not the nearest value, against the ``Wide``
	/// inverse tangent. That reference carries 100 digits; it is allowed `10^-90` relative, far below the half unit
	/// of `2^-192` (about `10^-58`) that the check resolves, and far above its own error.
	@available(anyAppleOS 26.0, *)
	static func wrongArctangentTable(_ table: [Float192]) -> Int {
		guard table.count == 65 else { return 65 }
		var wrong: Int = table[0].isZero ? 0 : 1
		for i in 1...64 {
			// i/64 exactly: i × 0.015625.
			let argument: Wide = Wide(UInt64(i) * 15_625, exponent: -6)
			let reference: Wide = DecimalMath.arctangentPositive(argument)
			guard !reference.negative, reference.exponent < 0, !table[i].isZero else {
				wrong += 1
				continue
			}
			let denominator: Natural = Natural(UInt64(1)).shiftedLeft(digits: -reference.exponent)
			// θ ≤ N·10^-90 + 1 units of the last digit.
			let theta: Natural = reference.magnitude.shiftedRight(digits: 90).adding(Natural(UInt64(1)))
			let slack: Natural = theta.multiplied(by: Float192Tests.powerOfTwo(192 - table[i].exponent)).multiplied(bySmall: 2)
			if !isNearest(table[i], numerator: reference.magnitude, denominator: denominator, slack: slack) { wrong += 1 }
		}
		return wrong
	}

	/// The derivation's Horner bound (in units of `u`) and slope bound of a table at `|t| ≤ t0`: `E_k ≤ t·E_{k+1} +
	/// (B_{k+1}·t + |c_k|/2 + B_k)` with `B_k = Σ_{j≥k} |c_j|·t^(j−k)`, and `Σ j·|c_j|·t^(j−1)`, in `Double`. The quoted
	/// figures have at least 0.06% to spare against these, against `Double`'s rounding of about 10^-15.
	@available(anyAppleOS 26.0, *)
	static func hornerBound(_ table: [Float192], at t: Double) -> (error: Double, slope: Double) {
		let magnitudes: [Double] = table.map { abs($0.approximation) }
		let n: Int = magnitudes.count - 1
		var partial: [Double] = [Double](repeating: 0, count: n + 2)
		var k: Int = n
		while k >= 0 {
			partial[k] = magnitudes[k] + partial[k + 1] * t
			k -= 1
		}
		var error: Double = 0
		k = n
		while k >= 0 {
			error = t * error + partial[k + 1] * t + magnitudes[k] / 2 + partial[k]
			k -= 1
		}
		var slope: Double = 0
		var power: Double = 1
		for j in 1...max(n, 1) {
			slope += Double(j) * magnitudes[j] * power
			power *= t
		}
		return (error, slope)
	}

	/// `n!`.
	@available(anyAppleOS 26.0, *)
	static func factorial(_ n: Int) -> Natural { Float192ConstantFactsTests.factorial(UInt32(n)) }

	// MARK: The committed tables

	@Test("π/2 is the nearest 192-bit value")
	@available(anyAppleOS 26.0, *)
	func halfPi() {
		#expect(Self.halfPiIsNearest(Float192Constants.halfPi))
	}

	@Test("The sine coefficients are (−1)^j/(2j + 1)! to the nearest, j = 0…21, and the first omitted term at |r| = 0.8 is below 2^-200")
	@available(anyAppleOS 26.0, *)
	func sineSeries() {
		let table: [Float192] = Float192Constants.sineSeries
		#expect(table.count == 22)
		#expect(Self.wrongAlternating(table) { Self.factorial(2 * $0 + 1) } == 0)
		// t^22/45! at t = 0.64 = 16/25 is below 2^-200 exactly when 16^22·2^200 < 25^22·45!.
		let left: Natural = Float192Tests.powerOfTwo(88 + 200)
		var right: Natural = Self.factorial(45)
		for _ in 0..<22 { right = right.multiplied(bySmall: 25) }
		let below: Bool = Natural.compare(left, right) < 0
		#expect(below)
		// And one term fewer would not do: t^21/43! is above 2^-200.
		let shorterLeft: Natural = Float192Tests.powerOfTwo(84 + 200)
		var shorterRight: Natural = Self.factorial(43)
		for _ in 0..<21 { shorterRight = shorterRight.multiplied(bySmall: 25) }
		let shorterIsEnough: Bool = Natural.compare(shorterLeft, shorterRight) < 0
		#expect(!shorterIsEnough)
	}

	@Test("The cosine coefficients are (−1)^j/(2j)! to the nearest, j = 0…22, and the first omitted term at |r| = 0.8 is below 2^-206")
	@available(anyAppleOS 26.0, *)
	func cosineSeries() {
		let table: [Float192] = Float192Constants.cosineSeries
		#expect(table.count == 23)
		#expect(Self.wrongAlternating(table) { Self.factorial(2 * $0) } == 0)
		// t^23/46! below 2^-206 exactly when 16^23·2^206 < 25^23·46!.
		let left: Natural = Float192Tests.powerOfTwo(92 + 206)
		var right: Natural = Self.factorial(46)
		for _ in 0..<23 { right = right.multiplied(bySmall: 25) }
		let below: Bool = Natural.compare(left, right) < 0
		#expect(below)
	}

	@Test("The inverse tangent's coefficients are (−1)^j/(2j + 1) to the nearest, j = 0…14, and the first omitted term at |z| = 2^-7 is below 2^-213")
	@available(anyAppleOS 26.0, *)
	func arctangentSeries() {
		let table: [Float192] = Float192Constants.arctangentSeries
		#expect(table.count == 15)
		#expect(Self.wrongAlternating(table) { Natural(UInt64(2 * $0 + 1)) } == 0)
		// t^15/31 at t = 2^-14 is 2^-210/31, below 2^-213 because 2^3 < 31; and 2^-196/29 is not.
		let tailIsBelow: Bool = Natural.compare(Float192Tests.powerOfTwo(3), Natural(UInt64(31))) < 0
		#expect(tailIsBelow)
		let shorterIsEnough: Bool = Natural.compare(Float192Tests.powerOfTwo(17), Natural(UInt64(29))) < 0
		#expect(!shorterIsEnough)
	}

	@Test("Each atan(i/64), i = 0…64, is the nearest 192-bit value to the Wide inverse tangent")
	@available(anyAppleOS 26.0, *)
	func arctangentTable() {
		#expect(Self.wrongArctangentTable(Float192Constants.arctangentTable) == 0)
	}

	@Test("The Horner and slope figures the derivation quotes hold for the committed tables")
	@available(anyAppleOS 26.0, *)
	func hornerFigures() {
		let sine = Self.hornerBound(Float192Constants.sineSeries, at: 0.64)
		let cosine = Self.hornerBound(Float192Constants.cosineSeries, at: 0.64)
		let arctangent = Self.hornerBound(Float192Constants.arctangentSeries, at: 0x1p-14)
		#expect(sine.error <= 1.90 && sine.slope <= 0.178, "sine: \(sine)")
		#expect(cosine.error <= 2.72 && cosine.slope <= 0.556, "cosine: \(cosine)")
		#expect(arctangent.error <= 1.501 && arctangent.slope <= 0.3334, "arctangent: \(arctangent)")
		// The reduction limit is no larger than 0.8: five times it is at most four.
		let limit: Float192 = DecimalFastPath.reducedArgumentLimit
		#expect(Float192(UInt64(4)).magnitudeIsAtLeast(limit.multiplied(bySmall: 5)))
	}

	// MARK: The checks can fail

	/// `table` with one unit added to the low word of entry `index`.
	@available(anyAppleOS 26.0, *)
	static func nudged(_ table: [Float192], at index: Int) -> [Float192] {
		var copy: [Float192] = table
		let v: Float192 = copy[index]
		copy[index] = Float192(negative: v.negative, exponent: v.exponent, high: v.high, middle: v.middle, low: v.low &+ 1)
		return copy
	}

	@Test("Each check rejects a table with one unit changed")
	@available(anyAppleOS 26.0, *)
	func checksCanFail() {
		let p: Float192 = Float192Constants.halfPi
		let nudgedPi: Float192 = Float192(negative: false, exponent: p.exponent, high: p.high, middle: p.middle, low: p.low &+ 1)
		#expect(!Self.halfPiIsNearest(nudgedPi), "a π/2 one unit off passed")
		for index in [0, 3, 21] {
			#expect(Self.wrongAlternating(Self.nudged(Float192Constants.sineSeries, at: index)) { Self.factorial(2 * $0 + 1) } == 1,
					"a sine table with entry \(index) one unit off passed")
		}
		for index in [1, 11, 22] {
			#expect(Self.wrongAlternating(Self.nudged(Float192Constants.cosineSeries, at: index)) { Self.factorial(2 * $0) } == 1,
					"a cosine table with entry \(index) one unit off passed")
		}
		for index in [2, 14] {
			#expect(Self.wrongAlternating(Self.nudged(Float192Constants.arctangentSeries, at: index)) { Natural(UInt64(2 * $0 + 1)) } == 1,
					"an inverse tangent series with entry \(index) one unit off passed")
		}
		for index in [1, 32, 64] {
			#expect(Self.wrongArctangentTable(Self.nudged(Float192Constants.arctangentTable, at: index)) == 1,
					"an atan table with entry \(index) one unit off passed")
		}
		// A sign flipped is caught, and so is a coefficient of the wrong size (the next factorial's).
		var flipped: [Float192] = Float192Constants.sineSeries
		flipped[5] = flipped[5].negated
		#expect(Self.wrongAlternating(flipped) { Self.factorial(2 * $0 + 1) } == 1)
		var inflated: [Float192] = Float192Constants.cosineSeries
		inflated[4] = inflated[4].multiplied(bySmall: 2)
		let looser = Self.hornerBound(inflated, at: 0.64)
		#expect(Self.wrongAlternating(inflated) { Self.factorial(2 * $0) } == 1)
		#expect(looser.slope > Self.hornerBound(Float192Constants.cosineSeries, at: 0.64).slope)
	}
}
#endif
