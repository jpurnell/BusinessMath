import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// `DoubleDiscrete`: its tables against independent two-word computations, its exponential against the series, each of its
/// probabilities against the general evaluation it stands in for and against mpmath (`Fixtures/discrete<Family>.json`,
/// `negativeBinomialPMF.json`), and its refusals.
///
/// The bound proved on `DoubleDiscrete` is 0.5001 units in the last place, so against the reference rounded to a `Double` a
/// result is that `Double` or, where the exact value is within `2^-14` of a unit of a midpoint, its neighbour: at most one unit
/// from the rounded reference, and almost never that.
@Suite("Discrete probabilities in Double by tabulated constants and whole powers", .timeLimit(testHangGuard))
struct DoubleDiscreteTests {
	typealias Word = DoubleWord<Double>

	static let arithmetic = DoubleWordArithmetic<Double>()

	/// `|a / b - 1|` for two-word numbers, in one word (the difference is formed in two).
	static func relativeGap(_ a: Word, _ b: Word) -> Double {
		let difference = arithmetic.subtract(a, b)
		return abs(difference.high / b.high)
	}

	/// How many `Double`s apart two positive finite numbers are.
	static func unitsApart(_ a: Double, _ b: Double) -> UInt64 {
		let x = a.bitPattern
		let y = b.bitPattern
		return x > y ? x - y : y - x
	}

	@Test("The mode terms and their reciprocals multiply to one, and the first is 1/e")
	func modeTermsAreConsistent() {
		let one = Word(high: 1, low: 0)
		var worst: Double = 0
		for k in 0...DoubleDiscrete.largestCount {
			let product = Self.arithmetic.multiply(DoubleDiscrete.word(TwoWordTables.modeTerms, k), DoubleDiscrete.word(TwoWordTables.inverseModeTerms, k))
			worst = Swift.max(worst, Self.relativeGap(product, one))
		}
		#expect(worst <= 0x1p-100, "worst |S(k) / S(k) - 1| is \(worst)")
		let inverseEuler = Self.arithmetic.reciprocal(Self.arithmetic.eulerWord())
		let first: Double = Self.relativeGap(DoubleDiscrete.word(TwoWordTables.modeTerms, 1), inverseEuler)
		#expect(first <= 0x1p-100, "S(1) against 1/e: \(first)")
	}

	/// `S(k + 1) / S(k) = (1 + 1/k)^k / e`: each entry from the one before by a power the table had no part in.
	@Test("Each mode term is the one before times (1 + 1/k)^k / e")
	func modeTermsFollowTheirRecurrence() throws {
		let inverseEuler = Self.arithmetic.reciprocal(Self.arithmetic.eulerWord())
		var worst: Double = 0
		for k in 1..<DoubleDiscrete.largestCount {
			let count: Double = Double(k)
			let step = Self.arithmetic.divide(Word(high: count + 1, low: 0), count)
			let raised = try #require(DoubleDiscrete.power(step, k))
			let factor = Self.arithmetic.multiply(raised, inverseEuler)
			let expected = Self.arithmetic.multiply(DoubleDiscrete.word(TwoWordTables.modeTerms, k), factor)
			worst = Swift.max(worst, Self.relativeGap(DoubleDiscrete.word(TwoWordTables.modeTerms, k + 1), expected))
		}
		// The power's own bound at k = 1,023 is 1,023 · 10 u² = 2^-92.7.
		#expect(worst <= 0x1p-90, "worst gap between S(k + 1) and S(k) (1 + 1/k)^k / e is \(worst)")
	}

	/// `S(a + 1) / S(a) = (1 + 1/a)^a / e` at a half-integer `a` too, and `S(1/2) = sqrt(2 / (π e))`.
	@Test("Each half-integer mode term is the one before times (1 + 1/a)^a / e, and the first is sqrt(2 / (π e))")
	func halfModeTermsFollowTheirRecurrence() throws {
		let inverseEuler = Self.arithmetic.reciprocal(Self.arithmetic.eulerWord())
		let two = Word(high: 2, low: 0)
		let first = Self.arithmetic.squareRoot(Self.arithmetic.multiply(Self.arithmetic.divide(two, Self.arithmetic.piWord()), inverseEuler))
		#expect(Self.relativeGap(DoubleDiscrete.word(TwoWordTables.halfModeTerms, 0), first) <= 0x1p-98)
		var worst: Double = 0
		for k in 0..<1023 {
			let a: Double = Double(k) + 0.5
			let step = Self.arithmetic.divide(Word(high: a + 1, low: 0), a)
			let raised = try #require(DoubleDiscrete.power(step, k))
			let rooted = Self.arithmetic.multiply(raised, Self.arithmetic.squareRoot(step))
			let factor = Self.arithmetic.multiply(rooted, inverseEuler)
			let expected = Self.arithmetic.multiply(DoubleDiscrete.word(TwoWordTables.halfModeTerms, k), factor)
			worst = Swift.max(worst, Self.relativeGap(DoubleDiscrete.word(TwoWordTables.halfModeTerms, k + 1), expected))
		}
		#expect(worst <= 0x1p-90, "worst gap between S(a + 1) and S(a) (1 + 1/a)^a / e is \(worst)")
	}

	@Test("The roots of two: the 128th power of each is two to its index, and ln 2 / 128 is in two words")
	func rootsAndLogarithm() throws {
		var worst: Double = 0
		for j in 0..<128 {
			let raised = try #require(DoubleDiscrete.power(DoubleDiscrete.word(TwoWordTables.rootsOfTwo, j), 128))
			let expected = Word(high: Double(sign: .plus, exponent: j, significand: 1), low: 0)
			worst = Swift.max(worst, Self.relativeGap(raised, expected))
		}
		#expect(worst <= 0x1p-95, "worst |root^128 / 2^j - 1| is \(worst)")
		let step = Word(high: Double(bitPattern: TwoWordTables.logTwoOver128High), low: Double(bitPattern: TwoWordTables.logTwoOver128Low))
		let whole = Self.arithmetic.multiply(step, 128.0)
		let logTwo = try #require(Self.arithmetic.logarithm(Word(high: 2, low: 0)))
		// C2 is one word: C1 + C2 is ln 2 / 128 to 2^-53 |C2| = 1.2e-29, which is 2^-88.6 of it.
		let gap: Double = Self.relativeGap(whole, logTwo)
		#expect(gap <= 0x1p-88, "128 (C1 + C2) against ln 2: \(gap)")
		#expect(abs(step.low) <= 0x1p-34 * step.high)
		// 35 significant bits: the low 18 of the leading word's 53 are zero.
		#expect(TwoWordTables.logTwoOver128High & 0x3ffff == 0)
	}

	/// The series of `DoubleWordArithmetic.exponentialScaled` shares nothing with the table-and-polynomial form.
	@Test("The exponential agrees with the two-word series to 2^-66 from -700 to 700")
	func exponentialAgainstTheSeries() throws {
		var worst: Double = 0
		var worstAt: Double = 0
		var cases = 0
		var x: Double = -700
		while x <= 700 {
			for low in [0.0, x.ulp / 4, -x.ulp / 3] {
				let argument = Word(high: x, low: low)
				let fast = try #require(DoubleDiscrete.exponential(argument))
				let scale: Double = Double(sign: .plus, exponent: fast.exponent, significand: 1)
				let value = Word(high: fast.word.high * scale, low: fast.word.low * scale)
				let slow = Self.arithmetic.collapsedWord(Self.arithmetic.exponentialScaled(argument))
				let gap: Double = Self.relativeGap(value, slow)
				if gap > worst {
					worst = gap
					worstAt = x
				}
				cases += 1
			}
			x += 0.7133
		}
		#expect(cases >= 5000)
		#expect(worst <= 0x1p-66, "worst relative gap \(worst) at \(worstAt)")
		#expect(worst > 0x1p-80, "a gap of \(worst) says the two are one computation")
		#expect(DoubleDiscrete.exponential(Word(high: 1100.5, low: 0)) == nil)
		#expect(DoubleDiscrete.exponential(Word(high: Double.nan, low: 0)) == nil)
	}

	/// The general evaluation of each probability, as it was before `DoubleDiscrete` stood in front of it.
	static func generalPoisson(_ k: Int, _ mean: Double) -> Double? {
		let word = Word(high: mean, low: 0)
		if k == 0 { return arithmetic.collapsed(poissonWeightScaled(count: 0, mean: word, arithmetic: arithmetic)) }
		return incompleteGammaStepTermScaled(shape: Double(k), argument: word, arithmetic: arithmetic).map { arithmetic.collapsed($0) }
	}

	static func generalBinomial(_ n: Int, _ k: Int, _ p: Double) -> Double? {
		let success = Word(high: p, low: 0)
		let failure = Word.exactDifference(1, p)
		return binomialProbabilityScaled(trials: n, successes: k, success: success, failure: failure, arithmetic: arithmetic).map { arithmetic.collapsed($0) }
	}

	@Test("Poisson: within one unit of the general evaluation everywhere it answers, and nearly always the same Double")
	func poissonAgainstGeneral() throws {
		var cases = 0
		var differing = 0
		var worst: UInt64 = 0
		var worstAt = ""
		for mean in [0.0625, 0.4, 1.0, 3.5, 7.0, 20.25, 64.0, 99.9, 150.0, 512.0, 1000.25, 1024.0] {
			for k in [0, 1, 2, 3, 7, 12, 22, 30, 64, 100, 150, 255, 256, 600, 1000, 1024] {
				guard let fast = DoubleDiscrete.poisson(count: k, mean: mean) else { continue }
				let general: Double = try #require(Self.generalPoisson(k, mean))
				let apart = Self.unitsApart(fast, general)
				cases += 1
				if apart > 0 { differing += 1 }
				if apart > worst {
					worst = apart
					worstAt = "(\(k), \(mean)): \(fast) against \(general)"
				}
			}
		}
		#expect(cases >= 120, "\(cases) cases answered")
		#expect(worst <= 1, "worst \(worst) units at \(worstAt)")
		#expect(differing * 20 <= cases, "\(differing) of \(cases) differ")
	}

	@Test("Binomial: within one unit of the general evaluation everywhere it answers")
	func binomialAgainstGeneral() throws {
		var cases = 0
		var differing = 0
		var worst: UInt64 = 0
		var worstAt = ""
		for n in [1, 2, 5, 20, 60, 67, 150, 500, 1000, 1024] {
			for p in [0.001953125, 0.1, 0.25, 0.4375, 0.5, 0.7, 0.9375, 0.998046875] {
				for k in Set([0, 1, n / 4, n / 2, Int(Double(n) * p), n - 1, n]).sorted() where k >= 0 && k <= n {
					guard let fast = DoubleDiscrete.binomial(trials: n, successes: k, p: p) else { continue }
					let general: Double = try #require(Self.generalBinomial(n, k, p))
					let apart = Self.unitsApart(fast, general)
					cases += 1
					if apart > 0 { differing += 1 }
					if apart > worst {
						worst = apart
						worstAt = "(\(n), \(k), \(p)): \(fast) against \(general)"
					}
				}
			}
		}
		#expect(cases >= 250, "\(cases) cases answered")
		#expect(worst <= 1, "worst \(worst) units at \(worstAt)")
		#expect(differing * 20 <= cases, "\(differing) of \(cases) differ")
	}

	/// Every case of the mpmath fixtures that `DoubleDiscrete` answers, against the reference rounded to a `Double`.
	static func againstFixtures() throws -> (answered: Int, differing: Int, worst: UInt64, worstAt: String, byFunction: [String: Int]) {
		var answered = 0
		var differing = 0
		var worst: UInt64 = 0
		var worstAt = ""
		var byFunction: [String: Int] = [:]
		for (family, function) in DiscreteProbabilityFixtureTests.functions {
			for item in try DiscreteProbabilityFixtureTests.fixture(family).cases where item.function == function && item.belowDouble != true {
				let a = item.arguments
				func whole(_ index: Int) -> Int { Int(a[index]) ?? -1 }
				func real(_ index: Int) -> Double { Double(a[index]) ?? Double.nan }
				let fast: Double?
				switch function {
				case "binomialPMF": fast = DoubleDiscrete.binomial(trials: whole(0), successes: whole(1), p: real(2))
				case "poissonPMF": fast = DoubleDiscrete.poisson(count: whole(0), mean: real(1))
				case "poissonCDF": fast = DoubleDiscrete.poissonLowerTail(through: whole(0), mean: real(1))
				case "poissonSurvival": fast = DoubleDiscrete.poissonUpperTail(from: whole(0), mean: real(1))
				case "hypergeometricPMF": fast = DoubleDiscrete.hypergeometric(total: whole(0), marked: whole(1), draws: whole(2), count: whole(3))
				case "geometricPMF": fast = DoubleDiscrete.geometric(trials: whole(1), p: real(0))
				default: fast = nil
				}
				guard let got = fast, let expected = Double(item.value) else { continue }
				answered += 1
				byFunction[function, default: 0] += 1
				let apart = unitsApart(got, expected)
				if apart > 0 { differing += 1 }
				if apart > worst {
					worst = apart
					worstAt = "\(function) \(a): \(got) against \(expected)"
				}
			}
		}
		return (answered, differing, worst, worstAt, byFunction)
	}

	@Test("Every fixture case it answers is the reference's Double or its neighbour")
	func fixturesWithinOneUnit() throws {
		let measured = try Self.againstFixtures()
		#expect(measured.answered >= 500, "\(measured.answered) cases answered: \(measured.byFunction)")
		for function in ["binomialPMF", "poissonPMF", "poissonCDF", "poissonSurvival", "hypergeometricPMF", "geometricPMF"] {
			let answered: Int = try #require(measured.byFunction[function], "\(function): no case answered")
			#expect(answered >= 20, "\(function): \(answered) cases answered")
		}
		#expect(measured.worst <= 1, "worst \(measured.worst) units at \(measured.worstAt)")
		#expect(measured.differing * 50 <= measured.answered, "\(measured.differing) of \(measured.answered) are the neighbour")
	}

	/// The general step term, by Stirling's remainder and scaled powers, shares only the two-word primitives with this one.
	@Test("The gamma step term at a whole shape agrees with the general one to 2^-64, and is refused at any other shape")
	func gammaStepTermAgainstGeneral() throws {
		var worst: Double = 0
		var worstAt = ""
		var cases = 0
		for shape in [0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 5.0, 7.5, 17.0, 31.5, 40.0, 41.0, 100.0, 320.5, 693.0, 693.5, 1023.5, 1024.0] {
			for ratio in [0.03125, 0.5, 0.9, 1.0, 1.1, 2.0, 12.0] {
				let x: Double = shape * ratio
				guard x <= 1024 else { continue }
				let argument = Word(high: x, low: x.ulp / 5)
				// A term below 2^-900 is refused, and the general form answers ((1/32)^1024 at the far end of this grid).
				guard let fast = DoubleDiscrete.gammaStepTerm(shape: shape, argument: argument) else { continue }
				let prepared = try #require(GammaStepTermShape(shape, arithmetic: Self.arithmetic))
				let general = try #require(incompleteGammaStepTermScaled(prepared: prepared, argument: argument, arithmetic: Self.arithmetic))
				let quotient = Self.arithmetic.divide(fast, general)
				let gap: Double = abs(Self.arithmetic.collapsed(quotient) - 1)
				let fine = Self.arithmetic.add(Self.arithmetic.collapsedWord(quotient), -1.0)
				let exactGap: Double = abs(fine.high)
				#expect(gap < 1e-10)
				if exactGap > worst {
					worst = exactGap
					worstAt = "(\(shape), \(x))"
				}
				cases += 1
			}
		}
		#expect(cases >= 95, "\(cases) cases answered")
		// Against mpmath at six of these (2026-12-25): this term is 2^-71.9 to 2^-75.9 from exact, and the general one 2^-65.3 at
		// shapes of 1 and 3 (parts of its Stirling remainder are one word) and 2^-72 to 2^-82 from 17 up. The gap is the general
		// term's.
		#expect(worst <= 0x1p-64, "worst relative gap \(worst) at \(worstAt)")
		#expect(DoubleDiscrete.gammaStepTerm(shape: 2.25, argument: Word(high: 2, low: 0)) == nil)
		#expect(DoubleDiscrete.gammaStepTerm(shape: 0.25, argument: Word(high: 2, low: 0)) == nil)
		#expect(DoubleDiscrete.gammaStepTerm(shape: 0, argument: Word(high: 2, low: 0)) == nil)
		#expect(DoubleDiscrete.gammaStepTerm(shape: 1025, argument: Word(high: 2, low: 0)) == nil)
		#expect(DoubleDiscrete.gammaStepTerm(shape: 5, argument: Word(high: 1025, low: 0)) == nil)
	}

	@Test("It refuses what its tables and its range do not reach")
	func refusals() {
		#expect(DoubleDiscrete.poisson(count: 1025, mean: 1000) == nil)
		#expect(DoubleDiscrete.poisson(count: 5, mean: 1024.5) == nil)
		#expect(DoubleDiscrete.poisson(count: 5, mean: 0) == nil)
		#expect(DoubleDiscrete.poisson(count: 5, mean: Double.nan) == nil)
		#expect(DoubleDiscrete.poisson(count: -1, mean: 3) == nil)
		// (1e-10 / 1000)^1000 is far below the smallest Double.
		#expect(DoubleDiscrete.poisson(count: 1000, mean: 1e-10) == nil)
		#expect(DoubleDiscrete.binomial(trials: 1025, successes: 5, p: 0.5) == nil)
		#expect(DoubleDiscrete.binomial(trials: 10, successes: 5, p: 1) == nil)
		#expect(DoubleDiscrete.binomial(trials: 10, successes: 5, p: 0) == nil)
		#expect(DoubleDiscrete.binomial(trials: 1000, successes: 999, p: 0.001953125) == nil)
		#expect(DoubleDiscrete.negativeBinomial(failures: 1000, successes: 25, p: 0.5) == nil)
		#expect(DoubleDiscrete.hypergeometric(total: 1025, marked: 10, draws: 10, count: 1) == nil)
		#expect(DoubleDiscrete.geometric(trials: 100_000, p: 0.5) == nil)
		#expect(DoubleDiscrete.poissonLowerTail(through: 129, mean: 50) == nil)
		#expect(DoubleDiscrete.poissonUpperTail(from: 5, mean: 100.5) == nil)
	}

	/// What the public functions return where `DoubleDiscrete` refuses is the general evaluation's value, bit for bit.
	@Test("Where it refuses, the public function is the general evaluation")
	func refusalFallsThrough() throws {
		let poissonOutside: Double = poisson(1000, µ: 1e-10)
		#expect(poissonOutside.bitPattern == (try #require(Self.generalPoisson(1000, 1e-10))).bitPattern)
		let binomialOutside: Double = binomialPMF(n: 2000, k: 700, p: 0.3)
		#expect(binomialOutside.bitPattern == (try #require(Self.generalBinomial(2000, 700, 0.3))).bitPattern)
		let inside: Double = poisson(7, µ: 3.5)
		#expect(inside.bitPattern == (try #require(DoubleDiscrete.poisson(count: 7, mean: 3.5))).bitPattern)
	}
}
