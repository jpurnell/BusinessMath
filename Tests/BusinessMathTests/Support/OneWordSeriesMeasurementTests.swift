import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// A measurement, not a check: how far a one-word series is from the two-word one, how often the mixed evaluation (two-word
/// head, one-word tail) and the all-two-word evaluation round to different `Double`s, and how often a Ziv test on the mixed
/// value would have to fall back. The grid is fixed (120 whole and half-integer shapes, 400 arguments each, and the benchmark
/// rows' series arguments); nothing is drawn. Runs only where `SERIES_PROBE` is set, and prints two lines. The figures and what
/// they mean are in `Scripts/reference-fixtures/evidence/2026-12-28_one_word_series/ANALYSIS.md`.
@Suite("Incomplete gamma series: one word against two, measured")
struct OneWordSeriesMeasurementTests {
	static func units(_ a: Double, _ b: Double) -> Double {
		let x = a.bitPattern, y = b.bitPattern
		return Double(x > y ? x - y : y - x)
	}

	@Test("seriesprobe", .enabled(if: ProcessInfo.processInfo.environment["SERIES_PROBE"] != nil))
	func seriesProbe() throws {
		let arithmetic = DoubleWordArithmetic<Double>()
		var points: [(Double, Double)] = []
		var shape: Double = 0.5
		while shape <= 60 {
			for i in 1...400 {
				let fraction: Double = Double(i) / 400
				let x: Double = fraction * (shape + 1) * 0.999
				points.append((shape, x))
			}
			shape += 0.5
		}
		// The benchmark rows' series arguments: Gamma(2.5; 1.5), chi-squared 4 and 15, Poisson cdf through Q.
		let rows: [(Double, Double)] = [(2.5, 0.5), (2.5, 2.5 / 1.5), (2.5, 4.25 / 1.5), (2, 0.25), (2, 1.125), (2, 2.375), (7.5, 3.25), (7.5, 6.125)]
		var cases = 0, mixedDiffers = 0, zivFallback = 0, oneWithinOne = 0, oneAccepted = 0
		var worstOne: Double = 0, sumOne: Double = 0
		var rowFallback = 0
		let width: Double = 0x1.2p-59 // 2^-58.9: the tail's S ε / 128 (2^-59) and the two-word parts (2^-67)
		for (index, (a, x)) in (rows + points).enumerated() {
			let factor = arithmetic.recurrenceFactor(DoubleWord(high: x, low: 0))
			guard let term = DoubleDiscrete.gammaStepTerm(shape: a, argument: factor.word) else { continue }
			guard let mixed = incompleteGammaOverStepTerm(a: a, x: factor, arithmetic: arithmetic, iterationLimit: nil, oneWordTail: true),
				case .lower(let mixedRatio) = mixed,
				let exact = incompleteGammaOverStepTerm(a: a, x: factor, arithmetic: arithmetic, iterationLimit: nil, oneWordTail: false),
				case .lower(let exactRatio) = exact,
				let single = incompleteGammaOverStepTerm(a: a, x: x, iterationLimit: nil),
				case .lower(let singleRatio) = single else { continue }
			let vMixed: Double = arithmetic.collapsed(arithmetic.multiply(term, mixedRatio))
			let vTwo: Double = arithmetic.collapsed(arithmetic.multiply(term, exactRatio))
			let vOne: Double = arithmetic.collapsed(arithmetic.multiply(term, singleRatio))
			guard vTwo > 0x1p-900, vTwo < 1 else { continue }
			cases += 1
			if vMixed.bitPattern != vTwo.bitPattern { mixedDiffers += 1 }
			// Ziv's test on the mixed value as a two-word number: does the whole enclosure round to one Double?
			let mixedWord = arithmetic.collapsedWord(arithmetic.multiply(term, mixedRatio))
			let slack: Double = mixedWord.high * width
			let low: Double = mixedWord.high + (mixedWord.low - slack)
			let high: Double = mixedWord.high + (mixedWord.low + slack)
			if low.bitPattern != high.bitPattern {
				zivFallback += 1
				if index < rows.count { rowFallback += 1 }
			}
			let apart = Self.units(vOne, vTwo)
			worstOne = Swift.max(worstOne, apart)
			sumOne += apart
			if apart <= 1 { oneWithinOne += 1 }
			// The one-word value with the narrowest enclosure any per-operation bound allows it: two roundings of half a unit.
			let oneLow: Double = vOne - vOne.ulp
			let oneHigh: Double = vOne + vOne.ulp
			if oneLow.bitPattern == oneHigh.bitPattern { oneAccepted += 1 }
		}
		print("SERIESP cases \(cases) mixed!=two \(mixedDiffers) zivFallback \(zivFallback) rowFallback \(rowFallback) of \(rows.count)")
		print("SERIESP one-word: worst \(worstOne) units, mean \(sumOne / Double(cases)), within one unit \(oneWithinOne), accepted by a one-unit enclosure \(oneAccepted)")
	}
}
