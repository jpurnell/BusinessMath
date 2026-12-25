#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// The pieces the non-central walks and the incomplete functions' step terms are built from since 2026-12-23: powers at whole
/// numbers of halves, the deviance of Loader's forms in two words, division of two words by one, the exact half, and the incomplete
/// gamma without its prefactor.
///
/// Every expectation is a closed form or an identity that does not call the function under test: `(1/3)^k 3^k = 1`,
/// `D(4, 1) - 4 D(2, 1) = 1` for the deviance `D(a, m) = a ln(a/m) + m - a`, `P(1, x) = 1 - e^-x`.
@Suite("Helpers of the non-central walks", .timeLimit(testHangGuard))
struct NonCentralWalkHelperTests {

	/// `|got - expected|` in units of `expected`'s rounding, `ulpOfOne` times its size.
	static func units<T: Real>(_ got: T, _ expected: T) -> T {
		let gap: T = abs(got - expected)
		let unit: T = abs(expected) * T.ulpOfOne
		return gap / unit
	}

	/// The two-word content of a scaled power: `(1/3)^k · 3^k = 1` to about `k ε²`, where one word leaves `k ε`; and `3^k` alone is
	/// far outside the type's range for the `k` used, which the carried exponent holds.
	static func powerResidual<T: Real>(_ type: T.Type, exponent: Int) -> T {
		let arithmetic = DoubleWordArithmetic<T>()
		let third = arithmetic.divide(DoubleWord<T>(high: 1, low: 0), T(3))
		let down = arithmetic.power(arithmetic.scaled(third), exponent)
		let up = arithmetic.power(arithmetic.scaled(T(3)), exponent)
		let product = arithmetic.collapsedWord(arithmetic.multiply(down, up))
		let head: T = product.high - 1
		return abs(head + product.low)
	}

	@Test("A scaled power is right to two words, at exponents whose powers the type cannot hold", arguments: [1, 7, 33, 700, 100_000])
	func scaledPower(exponent: Int) {
		let residual: Double = Self.powerResidual(Double.self, exponent: exponent)
		let bound: Double = 64 * Double(exponent) * Double.ulpOfOne * Double.ulpOfOne
		#expect(residual <= bound, "(1/3)^\(exponent) 3^\(exponent) - 1 = \(residual)")
		let arithmetic = DoubleWordArithmetic<Double>()
		// 3^100000 is 1.3e47712: its exponent is carried, and its collapse to a Double is infinity, not nan.
		let huge = arithmetic.power(arithmetic.scaled(3.0), 100_000)
		#expect(huge.exponent > 150_000, "carried exponent \(huge.exponent)")
		#expect(arithmetic.collapsed(huge).bitPattern == Double.infinity.bitPattern)
		let tiny = arithmetic.power(arithmetic.scaled(1.0 / 3.0), 100_000)
		#expect(arithmetic.collapsed(tiny).bitPattern == (0.0).bitPattern)
	}

	@Test("A whole power of a whole number is exact, a fractional power squares to the whole one, and a negative exponent is refused")
	func scaledPowerAtRealExponents() throws {
		let arithmetic = DoubleWordArithmetic<Double>()
		let fifth = try #require(arithmetic.power(arithmetic.scaled(3.0), exponent: 5.0))
		#expect(arithmetic.collapsed(fifth).bitPattern == (243.0).bitPattern)
		// (0.3^2.5)² = 0.3^5: the half power is the type's own power of the fraction, right to a unit or two in the last place.
		let base = arithmetic.scaled(arithmetic.divide(DoubleWord<Double>(high: 3, low: 0), 10.0))
		let halfPower = try #require(arithmetic.power(base, exponent: 2.5))
		let wholePower = try #require(arithmetic.power(base, exponent: 5.0))
		let squared: Double = arithmetic.collapsed(arithmetic.multiply(halfPower, halfPower))
		#expect(Self.units(squared, arithmetic.collapsed(wholePower)) <= 4, "\(squared)")
		#expect(arithmetic.power(base, exponent: -1.0) == nil)
	}

	@Test("Scaled sums align their exponents, and a term beyond the reach of two words is left out")
	func scaledSums() {
		let arithmetic = DoubleWordArithmetic<Double>()
		let big = arithmetic.power(arithmetic.scaled(2.0), 2000)
		let sameSize = arithmetic.add(big, big)
		// 2^2000 + 2^2000 = 2^2001: the ratio to 2^2000 is exactly two.
		#expect(arithmetic.ratio(sameSize, to: big).bitPattern == (2.0).bitPattern)
		let small = arithmetic.scaled(1.0)
		let unchanged = arithmetic.add(big, small)
		#expect(arithmetic.ratio(unchanged, to: big).bitPattern == (1.0).bitPattern)
		// 1 + 2^-60 needs the second word: (1 + 2^-60) - 1 = 2^-60 exactly.
		let fine = arithmetic.add(small, arithmetic.scaled(0x1p-60))
		let word = arithmetic.collapsedWord(fine)
		#expect(word.high.bitPattern == (1.0).bitPattern)
		#expect(word.low.bitPattern == (0x1p-60).bitPattern)
		let none = arithmetic.complement(small)
		#expect(arithmetic.collapsed(none).bitPattern == (0.0).bitPattern)
	}

	@Test("A subnormal result of a scaled product is the correctly rounded subnormal")
	func scaledSubnormal() {
		let arithmetic = DoubleWordArithmetic<Double>()
		// 2^-600 · 2^-470 · 3 = 3 · 2^-1070, a subnormal that is exact.
		let product = arithmetic.multiply(arithmetic.multiply(arithmetic.scaled(0x1p-600), arithmetic.scaled(0x1p-470)), 3.0)
		#expect(arithmetic.collapsed(product).bitPattern == (0x1.8p-1069).bitPattern)
	}

	@Test("Euler's e in two words: its first word is exp(1) and the pair squares to exp(2) to two words")
	func eulerInTwoWords() {
		let arithmetic = DoubleWordArithmetic<Double>()
		let e = arithmetic.eulerWord()
		#expect(e.high.bitPattern == Double.exp(1).bitPattern)
		// e = 2.71828182845904523536028747135266…: the second word is 1.4456468917292502e-16.
		#expect(e.low.bitPattern == (1.4456468917292502e-16).bitPattern, "second word \(e.low)")
	}

	@Test("π in two words: its first word is the type's π and its second is the next 53 bits")
	func piInTwoWords() {
		let arithmetic = DoubleWordArithmetic<Double>()
		let pi = arithmetic.piWord()
		#expect(pi.high.bitPattern == Double.pi.bitPattern)
		// π - 3.141592653589793115997963… = 1.2246467991473532e-16.
		#expect(pi.low.bitPattern == (1.2246467991473532e-16).bitPattern, "second word \(pi.low)")
	}

	/// `DoubleWordArithmetic.init()` takes `Double`'s constants as written and every other type's from a cache. The kept ones are
	/// the derived ones bit for bit, so a result cannot depend on whether the cache was warm. `Double`'s written second words are
	/// the correctly rounded ones (asserted in the two tests above); the derivation, itself two-word arithmetic, reaches them to
	/// `ε²` and not to the last bit of the second word, and `Double` has only ever used the written ones.
	@Test("The kept constants are the derived ones bit for bit, and Double's written ones are within ε² of the derived")
	func constantsAreTheDerivedOnes() throws {
		let written = DoubleWordArithmetic<Double>()
		let derived = DoubleWordArithmetic<Double>.derived()
		#expect(written.splitter.bitPattern == derived.splitter.bitPattern)
		#expect(written.pi.high.bitPattern == derived.pi.high.bitPattern)
		#expect(written.euler.high.bitPattern == derived.euler.high.bitPattern)
		let squaredUnit: Double = Double.ulpOfOne * Double.ulpOfOne
		let piGap: Double = abs(written.pi.low - derived.pi.low)
		let eulerGap: Double = abs(written.euler.low - derived.euler.low)
		#expect(piGap <= 16 * squaredUnit, "π's second words differ by \(piGap)")
		#expect(eulerGap <= 16 * squaredUnit, "e's second words differ by \(eulerGap)")
		#if canImport(BusinessMathDecimal)
		if #available(anyAppleOS 26.0, *) {
			let kept = DoubleWordArithmetic<RealDecimal128>()
			let again = DoubleWordArithmetic<RealDecimal128>()
			let fresh = DoubleWordArithmetic<RealDecimal128>.derived()
			for other in [again, fresh] {
				#expect(kept.splitter == other.splitter)
				#expect(kept.pi.high == other.pi.high && kept.pi.low == other.pi.low)
				#expect(kept.euler.high == other.euler.high && kept.euler.low == other.euler.low)
			}
			#expect(kept.splitter == RealDecimal128(sign: .plus, exponent: 17, significand: 1) + 1)
			#expect(kept.pi.high == RealDecimal128.pi)
			// π = 3.141592653589793238462643383279502 88419716939937510582…: the type's π rounds up to …503, and the second word
			// is what that overshoots by, -1.158028306006248941790250554076922e-34, here to `ε²` of π.
			let second: RealDecimal128 = try #require(RealDecimal128("-1.158028306006248941790250554076922e-34"))
			let secondGap: RealDecimal128 = abs(kept.pi.low - second)
			let squaredDecimalUnit: RealDecimal128 = RealDecimal128.ulpOfOne * RealDecimal128.ulpOfOne
			#expect(secondGap <= 16 * squaredDecimalUnit, "second word \(kept.pi.low)")
		}
		#endif
	}

	#if canImport(BusinessMathDecimal)
	/// Outside a binary type the exact product's second word is one fused multiply-add. It is the same word as Dekker's
	/// product, which every two-word result was measured with: 900 pairs of 34-digit numbers over 60 decades, formed here by
	/// arithmetic on fixed numerals, nothing drawn.
	@Test("RealDecimal128: the fused exact product is Dekker's product, word for word")
	@available(anyAppleOS 26.0, *)
	func fusedExactProductIsDekkers() throws {
		let arithmetic = DoubleWordArithmetic<RealDecimal128>()
		let third: RealDecimal128 = RealDecimal128(1) / 3
		let seventh: RealDecimal128 = RealDecimal128(1) / 7
		var nonzeroLow = 0
		var x: RealDecimal128 = try #require(RealDecimal128("1.234567890123456789012345678901234e-30"))
		for _ in 0..<30 {
			var y: RealDecimal128 = try #require(RealDecimal128("9.876543210987654321098765432109876e-30"))
			for _ in 0..<30 {
				let fused = arithmetic.exactProduct(x, y)
				let split = arithmetic.exactProductBySplitting(x, y)
				#expect(fused.high == split.high && fused.low == split.low, "\(x) · \(y): \(fused.low) against \(split.low)")
				if fused.low != 0 { nonzeroLow += 1 }
				y = y * 97 + seventh * y
			}
			x = -(x * 113) + third * x
		}
		#expect(nonzeroLow >= 850, "\(nonzeroLow) products with a second word")
	}
	#endif

	/// The incomplete gamma's series with its tail in one word against the same series all in two words: the bound proved in
	/// ``incompleteGammaOverStepTerm(a:x:arithmetic:iterationLimit:oneWordTail:)`` is `ε / 128` of the sum. Shapes from 1/4 to
	/// 20,000 and arguments from a thousandth of the shape to just under `a + 1`, where the terms fall slowest; nothing drawn.
	static func seriesTailGap<T: Real>(_ type: T.Type) -> (worst: T, switched: Int, cases: Int) {
		let arithmetic = DoubleWordArithmetic<T>()
		var worst: T = 0
		var switched = 0
		var cases = 0
		let shapes: [T] = [T(1) / T(4), T(1), T(5) / T(2), T(12), T(75) / T(2), T(150), T(1387) / T(2), T(5000), T(20000)]
		let fractions: [T] = [T(1) / T(1000), T(1) / T(8), T(1) / T(2), T(7) / T(8), T(63) / T(64), T(1)]
		for a in shapes {
			for fraction in fractions {
				let x: T = fraction * a + (fraction == T(1) ? T(15) / T(16) : T.zero)
				let factor = arithmetic.recurrenceFactor(DoubleWord(high: x, low: 0))
				guard let full = incompleteGammaOverStepTerm(a: a, x: factor, arithmetic: arithmetic),
					let mixed = incompleteGammaOverStepTerm(a: a, x: factor, arithmetic: arithmetic, oneWordTail: true),
					case .lower(let exact) = full, case .lower(let got) = mixed else { continue }
				cases += 1
				let difference = arithmetic.subtract(got, exact)
				let gap: T = abs(difference.high + difference.low) / exact.high
				if gap > T.zero { switched += 1 }
				worst = Swift.max(worst, gap)
			}
		}
		return (worst, switched, cases)
	}

	@Test("The gamma series with a one-word tail is within ε/128 of the two-word series")
	func seriesTailWithinItsBound() {
		let double = Self.seriesTailGap(Double.self)
		#expect(double.cases == 54, "\(double.cases) cases took the series")
		#expect(double.switched >= 30, "\(double.switched) cases differ, so few reached the one-word tail")
		#expect(double.worst <= Double.ulpOfOne / 128, "worst \(double.worst / Double.ulpOfOne) ε")
		#if canImport(BusinessMathDecimal)
		if #available(anyAppleOS 26.0, *) {
			let decimal = Self.seriesTailGap(RealDecimal128.self)
			#expect(decimal.cases == 54, "\(decimal.cases) cases took the series")
			#expect(decimal.switched >= 30, "\(decimal.switched) cases differ, so few reached the one-word tail")
			#expect(decimal.worst <= RealDecimal128.ulpOfOne / 128, "worst \(decimal.worst / RealDecimal128.ulpOfOne) ε")
		}
		#endif
	}

	/// The incomplete gamma's continued fraction with its inner levels in one word against the two-word Lentz evaluation: the
	/// bound proved in ``gammaContinuedFractionMixed(a:x:arithmetic:limit:)`` is `ε / 256 + ε^(3/2)`. Shapes from 1/4 to 20,000
	/// and arguments from `a + 1`, where the fraction converges slowest, to 30 times the shape; nothing drawn.
	static func continuedFractionGap<T: Real>(_ type: T.Type) -> (worst: T, mixed: Int, cases: Int) {
		let arithmetic = DoubleWordArithmetic<T>()
		var worst: T = 0
		var mixedCount = 0
		var cases = 0
		let shapes: [T] = [T(1) / T(4), T(1), T(5) / T(2), T(12), T(75) / T(2), T(150), T(1387) / T(2), T(5000), T(20000)]
		let multiples: [T] = [T(1), T(33) / T(32), T(5) / T(4), T(2), T(6), T(30)]
		for a in shapes {
			for multiple in multiples {
				let x: T = multiple * a + T(1)
				let factor = arithmetic.recurrenceFactor(DoubleWord(high: x, low: 0))
				let budget = incompleteFunctionIterationBudget(shape: a)
				guard let full = incompleteGammaOverStepTerm(a: a, x: factor, arithmetic: arithmetic),
					case .upper(let exact) = full, exact.high > T.zero else { continue }
				cases += 1
				guard let inner = gammaContinuedFractionMixed(a: a, x: x, arithmetic: arithmetic, limit: budget) else { continue }
				mixedCount += 1
				let got = arithmetic.multiply(inner, a)
				let difference = arithmetic.subtract(got, exact)
				worst = Swift.max(worst, abs(difference.high + difference.low) / exact.high)
			}
		}
		return (worst, mixedCount, cases)
	}

	@Test("The gamma continued fraction with one-word inner levels is within ε/128 of the two-word evaluation")
	func continuedFractionWithinItsBound() {
		let double = Self.continuedFractionGap(Double.self)
		#expect(double.cases >= 44, "\(double.cases) cases took the continued fraction")
		#expect(double.mixed >= 30, "\(double.mixed) of \(double.cases) cases were within the mixed evaluation's budget")
		#expect(double.worst <= Double.ulpOfOne / 128, "worst \(double.worst / Double.ulpOfOne) ε")
		#if canImport(BusinessMathDecimal)
		if #available(anyAppleOS 26.0, *) {
			let decimal = Self.continuedFractionGap(RealDecimal128.self)
			#expect(decimal.cases >= 44, "\(decimal.cases) cases took the continued fraction")
			#expect(decimal.mixed >= 30, "\(decimal.mixed) of \(decimal.cases) cases were within the mixed evaluation's budget")
			#expect(decimal.worst <= RealDecimal128.ulpOfOne / 128, "worst \(decimal.worst / RealDecimal128.ulpOfOne) ε")
		}
		#endif
	}

	/// A fractional power to two words: `(z^f)² = (z²)^f`, with `z²` the two-word square (an identity that does not touch `f`,
	/// whose double is not always a number of a decimal type), and `ln(z)` exponentiates back to `z`, both to a few `ε²`, where
	/// the type's own power left `ε`. Fractions that are neither
	/// zero nor a half, and words on both sides of one.
	static func fractionalPowerResidual<T: Real>(_ type: T.Type) -> (power: T, logarithm: T) {
		let arithmetic = DoubleWordArithmetic<T>()
		var worstPower: T = 0
		var worstLogarithm: T = 0
		let words: [T] = [T(1) / T(3), T(7) / T(9), T(10) / T(9), T(17) / T(7), T(1000) / T(3), T(1) / T(977)]
		let fractions: [T] = [T(1) / T(3), T(558875) / T(10_000_000), T(5) / T(7), T(15) / T(16), T(1) / T(1024)]
		for value in words {
			let word = arithmetic.divide(DoubleWord<T>(high: value, low: 0), T(3))
			if let logarithm = arithmetic.logarithm(word) {
				let back = arithmetic.collapsedWord(arithmetic.exponentialScaled(logarithm))
				let difference = arithmetic.subtract(back, word)
				worstLogarithm = Swift.max(worstLogarithm, abs(difference.high + difference.low) / word.high)
			} else {
				worstLogarithm = T.infinity
			}
			for fraction in fractions {
				let scaled = arithmetic.scaled(word)
				let squared = arithmetic.scaled(arithmetic.multiply(word, word))
				guard let first = arithmetic.power(scaled, whole: 0, fraction: fraction),
					let second = arithmetic.power(squared, whole: 0, fraction: fraction) else {
					worstPower = T.infinity
					continue
				}
				let product = arithmetic.collapsedWord(arithmetic.multiply(first, first))
				let expected = arithmetic.collapsedWord(second)
				let difference = arithmetic.subtract(product, expected)
				worstPower = Swift.max(worstPower, abs(difference.high + difference.low) / expected.high)
			}
		}
		return (worstPower, worstLogarithm)
	}

	@Test("A fractional power and a logarithm are right to two words")
	func fractionalPowerInTwoWords() {
		let double = Self.fractionalPowerResidual(Double.self)
		let squared: Double = Double.ulpOfOne * Double.ulpOfOne
		#expect(double.logarithm <= 64 * squared, "exp(ln w) - w = \(double.logarithm / squared) ε²")
		#expect(double.power <= 256 * squared, "(w^f)² - (w²)^f = \(double.power / squared) ε²")
		#if canImport(BusinessMathDecimal)
		if #available(anyAppleOS 26.0, *) {
			let decimal = Self.fractionalPowerResidual(RealDecimal128.self)
			let squaredDecimal: RealDecimal128 = RealDecimal128.ulpOfOne * RealDecimal128.ulpOfOne
			#expect(decimal.logarithm <= 64 * squaredDecimal, "exp(ln w) - w = \(decimal.logarithm / squaredDecimal) ε²")
			#expect(decimal.power <= 256 * squaredDecimal, "(w^f)² - (w²)^f = \(decimal.power / squaredDecimal) ε²")
		}
		#endif
	}

	/// Stirling's remainder with its leading parts in two words, against lnΓ where that is exact: at a whole number
	/// `stirlerr(n) = ln(n!) - ((n + 1/2) ln n - n + ln(2π)/2)`. The values are mpmath's at 60 digits, each as the nearest `Double`
	/// and what that leaves; the two-word remainder is within a thousandth of `ε` of them where the one-word one is within a few
	/// hundredths.
	@Test("Stirling's remainder in two words is within ε/1000 at 3, 4, 17 and 250")
	func stirlingRemainderInTwoWords() {
		let arithmetic = DoubleWordArithmetic<Double>()
		let cases: [(Double, Double, Double)] = [
			(3, 0.02767792568499834, 7.917435820236853e-19),
			(4, 0.020790672103765093, -2.5325724267208116e-19),
			(17, 0.004901395948434738, -2.3443950847392425e-19),
			(250, 0.00033333315555636824, 3.0303683086107297e-22)
		]
		for (shape, high, low) in cases {
			let got = arithmetic.stirlingCheck(shape)
			let offHigh: Double = got.high - high
			let gap: Double = abs(offHigh + (got.low - low))
			#expect(gap <= Double.ulpOfOne / 1000, "stirlerr(\(shape)): off by \(gap / Double.ulpOfOne) ε")
		}
	}

	/// The incomplete beta's continued fraction with its inner levels in one word against the two-word Lentz evaluation, whose
	/// own tolerance is `ε / 1024`: the bound proved in ``continuedFractionBetaMixed(x:a:b:maxIterations:arithmetic:localInflation:)``
	/// is `ε / 1024 + ε^(3/2)`, so the two are within `ε / 256`. Shapes from 1/4 to 5,000, with `a + 2b` on both sides of one, and
	/// arguments from a hundredth of the threshold `(a + 1) / (a + b + 2)` up to it; nothing drawn.
	static func betaFractionGap<T: Real>(_ type: T.Type) -> (worst: T, mixed: Int, cases: Int) {
		let arithmetic = DoubleWordArithmetic<T>()
		var worst: T = 0
		var mixedCount = 0
		var cases = 0
		let shapes: [(T, T)] = [
			(T(1) / T(4), T(1) / T(4)), (T(1) / T(3), T(1) / T(5)), (T(5) / T(2), T(1) / T(18)), (T(2), T(3)), (T(12), T(7) / T(2)),
			(T(7) / T(2), T(40)), (T(150), T(150)), (T(1387) / T(2), T(25)), (T(5000), T(3000))
		]
		let parts: [T] = [T(1) / T(100), T(1) / T(4), T(1) / T(2), T(7) / T(8), T(1)]
		for (a, b) in shapes {
			let threshold: T = (a + 1) / (a + b + 2)
			for part in parts {
				let x = DoubleWord<T>(high: part * threshold, low: 0)
				let budget = incompleteFunctionIterationBudget(shape: Swift.max(a, b))
				guard let exact = continuedFractionBetaWords(x: x, a: a, b: b, maxIterations: budget) else { continue }
				cases += 1
				guard let got = continuedFractionBetaMixed(x: x, a: a, b: b, maxIterations: budget, arithmetic: arithmetic) else { continue }
				mixedCount += 1
				let difference = arithmetic.subtract(got, exact)
				worst = Swift.max(worst, abs(difference.high + difference.low) / abs(exact.high))
			}
		}
		return (worst, mixedCount, cases)
	}

	@Test("The beta continued fraction with one-word inner levels is within ε/256 of the two-word evaluation")
	func betaFractionWithinItsBound() {
		let double = Self.betaFractionGap(Double.self)
		#expect(double.cases >= 40, "\(double.cases) cases converged in two words")
		#expect(double.mixed >= 20, "\(double.mixed) of \(double.cases) cases were answered by the mixed evaluation")
		#expect(double.worst <= Double.ulpOfOne / 256, "worst \(double.worst / Double.ulpOfOne) ε")
		#if canImport(BusinessMathDecimal)
		if #available(anyAppleOS 26.0, *) {
			let decimal = Self.betaFractionGap(RealDecimal128.self)
			#expect(decimal.cases >= 40, "\(decimal.cases) cases converged in two words")
			#expect(decimal.mixed >= 20, "\(decimal.mixed) of \(decimal.cases) cases were answered by the mixed evaluation")
			#expect(decimal.worst <= RealDecimal128.ulpOfOne / 256, "worst \(decimal.worst / RealDecimal128.ulpOfOne) ε")
		}
		#endif
	}

	/// The carried bound refuses where it cannot be established, and the caller's two-word evaluation answers instead: with the
	/// rounding terms multiplied by 2^40 the bound passes its ceiling of 2^-20 at once; and past the fraction's own range of
	/// arguments a level is not positive (`a` = 1, `b` = 20, `x` = 0.9: the outermost is `1 - 9.45 / g_1`).
	@Test("The beta fraction's carried bound refuses an inflated rounding and a level that is not positive")
	func betaFractionRefuses() {
		let arithmetic = DoubleWordArithmetic<Double>()
		let x = DoubleWord<Double>(high: 0.2, low: 0)
		let sound = continuedFractionBetaMixed(x: x, a: 2, b: 3, maxIterations: 360, arithmetic: arithmetic)
		#expect(sound.map { $0.high > 0 } == true, "the uninflated evaluation answers at (2, 3, 0.2)")
		let inflated = continuedFractionBetaMixed(x: x, a: 2, b: 3, maxIterations: 360, arithmetic: arithmetic, localInflation: 0x1p40)
		#expect(inflated.map { $0.high } == Double?.none, "an inflated rounding was not refused")
		let outside = continuedFractionBetaMixed(x: DoubleWord(high: 0.9, low: 0), a: 1, b: 20, maxIterations: 360, arithmetic: arithmetic)
		#expect(outside.map { $0.high } == Double?.none, "a level that is not positive was not refused")
	}

	@Test("A two-word square root squares back to its argument, and a two-word exponential of one is e")
	func rootAndExponential() {
		let arithmetic = DoubleWordArithmetic<Double>()
		let two = DoubleWord<Double>(high: 2, low: 0)
		let root = arithmetic.squareRoot(two)
		#expect(root.high.bitPattern == (2.0).squareRoot().bitPattern)
		let square = arithmetic.multiply(root, root)
		let head: Double = square.high - 2
		let residual: Double = abs(head + square.low)
		#expect(residual <= 8 * Double.ulpOfOne * Double.ulpOfOne, "sqrt(2)² - 2 = \(residual)")
		let e = arithmetic.exponential(DoubleWord<Double>(high: 1, low: 0))
		let reference = arithmetic.eulerWord()
		#expect(e.high.bitPattern == reference.high.bitPattern)
		let gap: Double = abs(e.low - reference.low)
		#expect(gap <= 8 * Double.ulpOfOne * Double.ulpOfOne, "second words differ by \(gap)")
		// e^(1/2) squared is e, to two words.
		let half = arithmetic.exponential(DoubleWord<Double>(high: 0.5, low: 0))
		let squared = arithmetic.multiply(half, half)
		let headOfSquare: Double = squared.high - reference.high
		let offset: Double = abs(headOfSquare + (squared.low - reference.low))
		#expect(offset <= 16 * Double.ulpOfOne * Double.ulpOfOne, "exp(1/2)² - e = \(offset)")
	}

	@Test("A half power is a two-word root: (10^-301)^(1/2) squared is 10^-301 to two words, at an odd carried exponent")
	func halfPowerInTwoWords() throws {
		let arithmetic = DoubleWordArithmetic<Double>()
		let base = arithmetic.power(arithmetic.scaled(arithmetic.divide(DoubleWord<Double>(high: 1, low: 0), 10.0)), 301)
		let root = try #require(arithmetic.power(base, whole: 0, fraction: 0.5))
		let back = arithmetic.multiply(root, root)
		let ratio = arithmetic.collapsedWord(arithmetic.divide(back, base))
		let head: Double = ratio.high - 1
		let residual: Double = abs(head + ratio.low)
		#expect(residual <= 64 * Double.ulpOfOne * Double.ulpOfOne, "root² / base - 1 = \(residual)")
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
	@Test("RealDecimal128: a scaled power is right to two words")
	@available(anyAppleOS 26.0, *)
	func decimalTwoWords() {
		let unit: RealDecimal128 = RealDecimal128.ulpOfOne * RealDecimal128.ulpOfOne
		let power: RealDecimal128 = Self.powerResidual(RealDecimal128.self, exponent: 700)
		#expect(power <= 700_000 * unit, "(1/3)^700 3^700 - 1 = \(power)")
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

extension DoubleWordArithmetic {
	/// ``stirlingRemainderWord(_:arithmetic:)`` at a one-word shape, for the test above.
	func stirlingCheck(_ shape: T) -> DoubleWord<T> {
		stirlingRemainderWord(DoubleWord(high: shape, low: 0), arithmetic: self)
	}
}
