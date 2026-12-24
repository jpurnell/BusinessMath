#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// The pieces the non-central chi-squared and t walks are built from since 2026-12-23: gamma functions and powers at whole numbers
/// of halves, the deviance of Loader's forms in two words, division of two words by one, the exact half, and the incomplete gamma
/// without its prefactor.
///
/// Every expectation is a closed form or an identity that does not call the function under test: a factorial, `Γ(1/2)² = π`,
/// `Γ(z + 1/2) / Γ(z)` from the two exact products, `D(4, 1) - 4 D(2, 1) = 1` for the deviance `D(a, m) = a ln(a/m) + m - a`,
/// `P(1, x) = 1 - e^-x`.
@Suite("Helpers of the non-central walks", .timeLimit(testHangGuard))
struct NonCentralWalkHelperTests {

	/// `|got - expected|` in units of `expected`'s rounding, `ulpOfOne` times its size.
	static func units<T: Real>(_ got: T, _ expected: T) -> T {
		let gap: T = abs(got - expected)
		let unit: T = abs(expected) * T.ulpOfOne
		return gap / unit
	}

	@Test("Γ of a whole number is the factorial, exactly")
	func wholeGamma() throws {
		var factorial: Double = 1
		for n in 1...8 {
			if n > 1 { factorial *= Double(n - 1) }
			let got: Double = try #require(gammaOfHalfInteger(Double(n)))
			#expect(got.bitPattern == factorial.bitPattern, "Γ(\(n)) = \(got), not \(factorial)")
		}
	}

	@Test("Γ of a half-integer: Γ(1/2)² = π and Γ(7/2) = (15/8) √π")
	func halfGamma() throws {
		let root: Double = try #require(gammaOfHalfInteger(0.5))
		let square: Double = root * root
		#expect(Self.units(square, Double.pi) <= 2, "Γ(1/2)² = \(square)")
		let sevenHalves: Double = try #require(gammaOfHalfInteger(3.5))
		let expected: Double = 1.875 * Double.pi.squareRoot()
		#expect(Self.units(sevenHalves, expected) <= 2, "Γ(7/2) = \(sevenHalves), expected \(expected)")
	}

	@Test("Γ refuses what is not a whole number of halves up to 8", arguments: [0.0, 0.25, 8.5, -1.0, 3.3])
	func gammaRefuses(z: Double) {
		let got: Double? = gammaOfHalfInteger(z)
		#expect(got == nil, "Γ(\(z)) answered \(String(describing: got))")
	}

	/// Stirling's branch (`z >= 3`) against the two exact products, which share nothing with it. Measured 2026-12-23: at most one
	/// unit in the last place in `Double`.
	@Test("Γ(z + 1/2) / Γ(z) by Stirling agrees with the exact products", arguments: [3.0, 3.5, 4.0, 5.5, 7.0, 7.5])
	func halfStepRatio(z: Double) throws {
		let upper: Double = try #require(gammaOfHalfInteger(z + 0.5))
		let lower: Double = try #require(gammaOfHalfInteger(z))
		let expected: Double = upper / lower
		let got: Double = try #require(gammaHalfStepRatio(z))
		#expect(Self.units(got, expected) <= 3, "ratio at \(z): \(got), expected \(expected)")
	}

	@Test("Γ(z + s) / Γ(z) at a small step: products and the half-step")
	func ratioAtSmallStep() throws {
		let whole: Double = try #require(gammaRatioAtSmallStep(5.0, step: 3.0))
		#expect(whole.bitPattern == (210.0).bitPattern, "Γ(8) / Γ(5) = \(whole)")
		let same: Double = try #require(gammaRatioAtSmallStep(5.0, step: 0.0))
		#expect(same.bitPattern == (1.0).bitPattern)
		// Γ(4.5) / Γ(2) = Γ(4.5), and Γ(2.5) / Γ(3) = Γ(2.5) / 2.
		let nineHalves: Double = try #require(gammaOfHalfInteger(4.5))
		let up: Double = try #require(gammaRatioAtSmallStep(2.0, step: 2.5))
		#expect(Self.units(up, nineHalves) <= 3, "Γ(4.5) / Γ(2) = \(up), expected \(nineHalves)")
		let fiveHalves: Double = try #require(gammaOfHalfInteger(2.5))
		let down: Double = try #require(gammaRatioAtSmallStep(3.0, step: -0.5))
		#expect(Self.units(down, fiveHalves / 2) <= 3, "Γ(2.5) / Γ(3) = \(down)")
		let refused: Double? = gammaRatioAtSmallStep(5.0, step: 0.3)
		#expect(refused == nil)
	}

	/// The two-word content of a power: `(1/3)^k · 3^k = 1` to about `ε²`, where one word leaves `k ε`.
	static func powerResidual<T: Real>(_ type: T.Type, exponent: Int) -> T? {
		let arithmetic = DoubleWordArithmetic<T>()
		let third = arithmetic.divide(DoubleWord<T>(high: 1, low: 0), T(3))
		guard let power = powerOfWord(third, exponent: T(exponent), arithmetic: arithmetic) else { return nil }
		var scale: T = 1
		for _ in 0..<exponent { scale *= 3 }
		let product = arithmetic.multiply(power, scale)
		let head: T = product.high - 1
		return abs(head + product.low)
	}

	@Test("A power of a two-word number is right to two words", arguments: [1, 2, 7, 20, 33])
	func powerOfTwoWords(exponent: Int) throws {
		let residual: Double = try #require(Self.powerResidual(Double.self, exponent: exponent))
		let bound: Double = 64 * Double(exponent) * Double.ulpOfOne * Double.ulpOfOne
		#expect(residual <= bound, "(1/3)^\(exponent) 3^\(exponent) - 1 = \(residual)")
	}

	@Test("A whole power of a whole number is exact, and a half power squares to the whole one")
	func powerExactAndHalf() throws {
		let arithmetic = DoubleWordArithmetic<Double>()
		let three = DoubleWord<Double>(high: 3, low: 0)
		let fifth = try #require(powerOfWord(three, exponent: 5.0, arithmetic: arithmetic))
		#expect(fifth.high.bitPattern == (243.0).bitPattern)
		#expect(fifth.low.bitPattern == (0.0).bitPattern)
		// (0.3^(5/2))² = 0.3^5, both in two words.
		let base = arithmetic.divide(DoubleWord<Double>(high: 3, low: 0), 10.0)
		let halfPower = try #require(powerOfWord(base, exponent: 2.5, arithmetic: arithmetic))
		let wholePower = try #require(powerOfWord(base, exponent: 5.0, arithmetic: arithmetic))
		let squared = arithmetic.multiply(halfPower, halfPower)
		let gap = arithmetic.subtract(squared, wholePower)
		let relative: Double = abs(gap.high + gap.low) / wholePower.high
		#expect(relative <= 64 * Double.ulpOfOne * Double.ulpOfOne, "relative gap \(relative)")
		let refused = powerOfWord(base, exponent: 0.3, arithmetic: arithmetic)
		#expect(refused == nil)
	}

	@Test("A power of a number too small to split is the one-word product, not nan")
	func powerUnsplittable() throws {
		let arithmetic = DoubleWordArithmetic<Double>()
		let tiny: Double = 1e-305
		#expect(!arithmetic.canSplitWithReciprocal(tiny))
		let square = try #require(powerOfWord(DoubleWord<Double>(high: tiny, low: 0), exponent: 1.5, arithmetic: arithmetic))
		let expected: Double = tiny * tiny.squareRoot()
		#expect(square.high.bitPattern == expected.bitPattern, "\(square.high), expected \(expected)")
	}

	/// `D(4, 1) - 4 D(2, 1) - 1` in two words: zero for the true deviance (`8 ln 2 - 3 - 4 (2 ln 2 - 1) = 1`).
	static func devianceIdentity<T: Real>(_ type: T.Type) -> T? {
		let arithmetic = DoubleWordArithmetic<T>()
		let one = DoubleWord<T>(high: 1, low: 0)
		guard let wide = binomialDevianceWord(a: T(4), mean: one, arithmetic: arithmetic),
			let narrow = binomialDevianceWord(a: T(2), mean: one, arithmetic: arithmetic)
		else { return nil }
		let scaled = arithmetic.multiply(narrow, T(4))
		let gap = arithmetic.subtract(wide, scaled)
		let head: T = gap.high - 1
		return abs(head + gap.low)
	}

	@Test("The deviance in two words satisfies D(4, 1) - 4 D(2, 1) = 1 to two words")
	func devianceTwoWords() throws {
		let residual: Double = try #require(Self.devianceIdentity(Double.self))
		// Measured 2026-12-23: 0 in `Double`. One word leaves about 1e-15.
		#expect(residual <= 256 * Double.ulpOfOne * Double.ulpOfOne, "residual \(residual)")
		let arithmetic = DoubleWordArithmetic<Double>()
		// D(2, 1) = 2 ln 2 - 1, in one word.
		let narrow = try #require(binomialDevianceWord(a: 2.0, mean: DoubleWord<Double>(high: 1, low: 0), arithmetic: arithmetic))
		let expected: Double = 2 * Double.log(2) - 1
		#expect(Self.units(narrow.high, expected) <= 4, "D(2, 1) = \(narrow.high), expected \(expected)")
		// Equal arguments: no deviance. Arguments a factor of 100 apart: the series is refused, not run.
		let none = try #require(binomialDevianceWord(a: 7.0, mean: DoubleWord<Double>(high: 7, low: 0), arithmetic: arithmetic))
		#expect(none.high.bitPattern == (0.0).bitPattern)
		let refused = binomialDevianceWord(a: 100.0, mean: DoubleWord<Double>(high: 1, low: 0), arithmetic: arithmetic)
		#expect(refused == nil)
	}

	@Test("Two words divided by one: (1/3) · 3 = 1 to two words")
	func divisionByOneWord() {
		let arithmetic = DoubleWordArithmetic<Double>()
		let third = arithmetic.divide(DoubleWord<Double>(high: 1, low: 0), 3.0)
		#expect(third.high.bitPattern == (1.0 / 3.0).bitPattern)
		// 1/3 is 0x1.5555555555555p-2 and a second word of 0x1.5555555555555p-56.
		#expect(third.low.bitPattern == (0x1.5555555555555p-56).bitPattern, "second word \(third.low)")
		let back = arithmetic.multiply(third, 3.0)
		let head: Double = back.high - 1
		let residual: Double = abs(head + back.low)
		#expect(residual <= 4 * Double.ulpOfOne * Double.ulpOfOne, "residual \(residual)")
	}

	@Test("A recurrence factor too large or too small to split is one word")
	func factorFallsBack() {
		let arithmetic = DoubleWordArithmetic<Double>()
		for value in [1e305, 1e-305] {
			let factor = arithmetic.recurrenceFactor(DoubleWord<Double>(high: value, low: 0))
			#expect(!factor.twoWords)
			let scaled = arithmetic.scale(DoubleWord<Double>(high: 0.5, low: 0), by: factor, over: 2.0)
			let expected: Double = 0.5 * value / 2.0
			#expect(scaled.high.bitPattern == expected.bitPattern)
			#expect(!scaled.low.isNaN)
		}
		let ordinary = arithmetic.recurrenceFactor(DoubleWord<Double>(high: 3, low: 0))
		#expect(ordinary.twoWords)
		#expect(ordinary.inverse.low.bitPattern == (0x1.5555555555555p-56).bitPattern, "second word \(ordinary.inverse.low)")
	}

	@Test("Half of a Double is exact: the second word is zero", arguments: [3.0, 2370.1642199483117, 1e-300, Double.leastNormalMagnitude, 1.7e308])
	func halfOfDouble(value: Double) {
		let arithmetic = DoubleWordArithmetic<Double>()
		let word = exactHalf(of: value, rounded: value / 2, arithmetic: arithmetic)
		#expect(word.high.bitPattern == (value / 2).bitPattern)
		#expect(word.low.bitPattern == (0.0).bitPattern)
	}

	/// `P(1, x) = 1 - e^-x` and the step term `t(1) = x e^-x`: the series' multiple is `(e^x - 1) / x`, the fraction's is `1 / x`.
	@Test("The incomplete gamma as a multiple of its step term, against the closed form at a shape of one")
	func gammaOverStepTerm() throws {
		let series = try #require(incompleteGammaOverStepTerm(a: 1.0, x: 0.5))
		guard case .lower(let lower) = series else {
			Issue.record("x = 0.5 below a + 1 = 2 takes the series")
			return
		}
		let expectedLower: Double = Double.expMinusOne(0.5) / 0.5
		#expect(Self.units(lower, expectedLower) <= 4, "\(lower), expected \(expectedLower)")
		let fraction = try #require(incompleteGammaOverStepTerm(a: 1.0, x: 5.0))
		guard case .upper(let upper) = fraction else {
			Issue.record("x = 5 above a + 1 = 2 takes the continued fraction")
			return
		}
		#expect(Self.units(upper, 0.2) <= 4, "\(upper), expected 0.2")
		// A tail below the smallest subnormal number is zero, without iterating; outside the domain there is no answer.
		let vanished = try #require(incompleteGammaOverStepTerm(a: 2.0, x: 1e300))
		guard case .upper(let zero) = vanished else {
			Issue.record("x = 1e300 takes the continued fraction")
			return
		}
		#expect(zero.bitPattern == (0.0).bitPattern)
		#expect(incompleteGammaOverStepTerm(a: 0.0, x: 1.0) == nil)
		#expect(incompleteGammaOverStepTerm(a: 1.0, x: Double.infinity) == nil)
	}

	/// The expression `poissonProbability(count:mean:)` evaluated at a count of zero until 2026-12-23, `exp(0 · ln h - h - lnΓ(1))`:
	/// not a number at a mean of zero, and otherwise the number it returns now, so the non-central F, which shares the function,
	/// did not move.
	static func formerProbabilityOfNone<T: Real>(mean h: T) -> T {
		let count: T = 0
		let scaledLog: T = count * T.log(h)
		let logFactorial: T = T.logGamma(count + 1)
		let exponent: T = scaledLog - h - logFactorial
		return T.exp(exponent)
	}

	@Test("The Poisson probability of no events is e^-h: one at a mean of zero, and unchanged at a positive mean")
	func poissonAtZeroCount() {
		let atZero: Double = poissonProbability(count: 0, mean: 0.0)
		#expect(atZero.bitPattern == (1.0).bitPattern, "\(atZero)")
		let former: Double = Self.formerProbabilityOfNone(mean: 0.0)
		#expect(former.isNaN, "the former expression at a mean of zero was \(former)")
		for mean in [1e-300, 0.001, 0.5, 0.999] {
			let now: Double = poissonProbability(count: 0, mean: mean)
			let before: Double = Self.formerProbabilityOfNone(mean: mean)
			#expect(now.bitPattern == before.bitPattern, "mean \(mean): \(now), formerly \(before)")
			#expect(now.bitPattern == Double.exp(-mean).bitPattern)
		}
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: a power and the deviance are right to two words")
	@available(anyAppleOS 26.0, *)
	func decimalTwoWords() throws {
		let unit: RealDecimal128 = RealDecimal128.ulpOfOne * RealDecimal128.ulpOfOne
		let power: RealDecimal128 = try #require(Self.powerResidual(RealDecimal128.self, exponent: 20))
		#expect(power <= 20_000 * unit, "(1/3)^20 3^20 - 1 = \(power)")
		let deviance: RealDecimal128 = try #require(Self.devianceIdentity(RealDecimal128.self))
		#expect(deviance <= 20_000 * unit, "D(4, 1) - 4 D(2, 1) - 1 = \(deviance)")
	}

	@Test("RealDecimal128: the Poisson probability of no events is the number the former expression gave")
	@available(anyAppleOS 26.0, *)
	func decimalPoissonAtZeroCount() throws {
		for text in ["1e-300", "0.001", "0.5", "0.999"] {
			let mean: RealDecimal128 = try #require(RealDecimal128(text))
			let now: RealDecimal128 = poissonProbability(count: 0, mean: mean)
			let before: RealDecimal128 = Self.formerProbabilityOfNone(mean: mean)
			#expect(now.isEqual(to: before), "mean \(text): \(now), formerly \(before)")
		}
	}

	/// A 34-digit decimal with an odd last digit has a half of 35 digits: the second word is the 35th, and twice the two words is the
	/// number exactly.
	@Test("RealDecimal128: half of a 34-digit number with an odd last digit keeps its 35th digit")
	@available(anyAppleOS 26.0, *)
	func halfOfDecimal() throws {
		let value: RealDecimal128 = try #require(RealDecimal128("2370.164219948311901583582295172889"))
		let arithmetic = DoubleWordArithmetic<RealDecimal128>()
		let word = exactHalf(of: value, rounded: value / 2, arithmetic: arithmetic)
		let expectedLow: RealDecimal128 = try #require(RealDecimal128("5e-31"))
		#expect(abs(word.low).isEqual(to: expectedLow), "second word \(word.low)")
		let doubledHigh: RealDecimal128 = word.high + word.high
		let remainder: RealDecimal128 = value - doubledHigh
		#expect(remainder.isEqual(to: word.low + word.low), "2 high + 2 low is not the number")
		let even: RealDecimal128 = try #require(RealDecimal128("5708.125"))
		let exact = exactHalf(of: even, rounded: even / 2, arithmetic: arithmetic)
		#expect(exact.low.isEqual(to: 0), "second word \(exact.low)")
	}
	#endif
}
