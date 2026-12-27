//
//  DoubleBitsSweep.swift
//  DecimalSweep
//
//  Created 2026-12-27. `decimal-sweep double-bits`: the bit patterns of the distribution and special-function entry points in
//  `Double`, at a fixed grid, for showing that a change of specialization changed no value.
//

import BusinessMath
import Foundation
import Numerics

/// A fixed sweep of the `Double` entry points whose specialization may change: one line per call, `name arguments bits`, the
/// result as 16 hex digits (a throw is `THREW`). Nothing is drawn; the grid is the product of the lists below. Run it from a
/// release build of two trees and compare the output byte for byte:
///
/// ```
/// swift run -c release decimal-sweep double-bits > bits.txt
/// ```
///
/// A release build is the one that matters: a debug build does not specialize, so there the two trees run the same generic code.
enum DoubleBitsSweep {
	static let shapes: [Double] = [0.5, 1, 2.5, 4, 7.5, 15, 40.25, 120]
	static let seconds: [Double] = [0.75, 4, 22.5]
	static let probabilities: [Double] = [0.0078125, 0.03125, 0.25, 0.5, 0.875, 0.984375]
	static let multiples: [Double] = [0.25, 0.75, 1, 1.5, 3]
	static let fractions: [Double] = [0.015625, 0.2, 0.5, 0.8125, 0.96875]
	static let degrees: [Int] = [1, 2, 4, 5, 15, 30, 120]
	static let counts: [Int] = [0, 1, 2, 5, 12, 30, 80]
	static let means: [Double] = [0.5, 3.5, 20.25, 64, 250.5]

	static func hex(_ value: Double) -> String {
		let digits = String(value.bitPattern, radix: 16)
		return String(repeating: "0", count: 16 - digits.count) + digits
	}

	static func line(_ name: String, _ arguments: [Double], _ body: () throws -> Double) -> String {
		let shown = arguments.map { "\($0)" }.joined(separator: " ")
		do {
			return "\(name) \(shown) \(hex(try body()))"
		} catch {
			return "\(name) \(shown) THREW"
		}
	}

	static func specialFunctions(_ emit: (String) -> Void) {
		for a in shapes {
			for m in multiples {
				let x: Double = a * m
				emit(line("gammaP", [a, x]) { regularizedLowerIncompleteGamma(a: a, x: x) })
				emit(line("gammaQ", [a, x]) { regularizedUpperIncompleteGamma(a: a, x: x) })
				emit(line("gammaCDF", [x, a, 1.5]) { gammaCDF(x * 1.5, shape: a, scale: 1.5) })
			}
			for p in probabilities {
				emit(line("inverseGammaP", [p, a]) { try inverseRegularizedLowerIncompleteGamma(p: p, a: a) })
				emit(line("inverseGammaQ", [p, a]) { try inverseRegularizedUpperIncompleteGamma(q: p, a: a) })
				emit(line("gammaQuantile", [p, a, 1.5]) { try gammaQuantile(p: p, shape: a, scale: 1.5) })
			}
			for b in seconds {
				emit(line("logBeta", [a, b]) { logBeta(a, b) })
				for x in fractions {
					emit(line("betaI", [x, a, b]) { try regularizedIncompleteBeta(x: x, a: a, b: b) })
					emit(line("betaCDF", [x, a, b]) { try betaCDF(x: x, alpha: a, beta: b) })
				}
				for p in probabilities {
					emit(line("inverseBetaI", [p, a, b]) { try inverseRegularizedIncompleteBeta(p: p, a: a, b: b) })
				}
			}
		}
		for df in degrees {
			let count: Double = Double(df)
			for m in multiples {
				let x: Double = count * m
				emit(line("chiSquaredCDF", [x, count]) { try chiSquaredCDF(x: x, df: df) })
				emit(line("chiSquaredPDF", [x, count]) { try chiSquaredPDF(x: x, df: df) })
				emit(line("tCDF", [m, count]) { try tCDF(t: m, df: df) })
				emit(line("tCDF", [-m, count]) { try tCDF(t: -m, df: df) })
				emit(line("studentTPDF", [m, count]) { try studentTPDF(t: m, df: df) })
				emit(line("fCDF", [m, count, 7]) { try fCDF(f: m, df1: df, df2: 7) })
				emit(line("erlangCDF", [x, count, 2]) { erlangCDF(x * 2, k: df, beta: 2) })
			}
			for p in probabilities {
				emit(line("tQuantile", [p, count]) { try tQuantile(p: p, df: df) })
				emit(line("fQuantile", [p, count, 7]) { try fQuantile(p: p, df1: df, df2: 7) })
				emit(line("erlangQuantile", [p, count, 2]) { try erlangQuantile(p: p, k: df, beta: 2) })
			}
		}
	}

	static func continuous<D: ContinuousDistribution>(_ name: String, _ parameters: [Double], _ distribution: D, points: [Double],
		_ emit: (String) -> Void) where D.T == Double {
		for x in points {
			emit(line(name + ".pdf", parameters + [x]) { distribution.pdf(x) })
			emit(line(name + ".cdf", parameters + [x]) { distribution.cdf(x) })
		}
		for p in probabilities {
			emit(line(name + ".quantile", parameters + [p]) { distribution.quantile(p) })
		}
	}

	static func distributions(_ emit: (String) -> Void) {
		for a in shapes {
			let points: [Double] = multiples.map { a * 1.5 * $0 }
			if let gamma = DistributionGamma<Double>(shape: a, scale: 1.5) {
				for x in points {
					emit(line("Gamma.pdf", [a, x]) { gamma.pdf(x) })
					emit(line("Gamma.cdf", [a, x]) { gamma.cdf(x) })
				}
				for p in probabilities { emit(line("Gamma.quantile", [a, p]) { gamma.quantile(p) }) }
			}
			for b in seconds {
				let beta = DistributionBeta<Double>(alpha: a, beta: b)
				for x in fractions {
					emit(line("Beta.pdf", [a, b, x]) { beta.pdf(x) })
					emit(line("Beta.cdf", [a, b, x]) { beta.cdf(x) })
				}
				for p in probabilities { emit(line("Beta.quantile", [a, b, p]) { beta.quantile(p) }) }
				if let pearson6 = DistributionPearson6<Double>(alpha1: a, alpha2: b, beta: 2) {
					continuous("Pearson6", [a, b], pearson6, points: multiples, emit)
				}
			}
			if let pearson5 = DistributionPearson5<Double>(alpha: a, beta: 2) {
				continuous("Pearson5", [a], pearson5, points: multiples, emit)
			}
			if let chi = DistributionChiSquared<Double>(realDegreesOfFreedom: 2 * a) {
				for m in multiples {
					let x: Double = 2 * a * m
					emit(line("ChiSquaredReal.pdf", [2 * a, x]) { chi.pdf(x) })
					emit(line("ChiSquaredReal.cdf", [2 * a, x]) { chi.cdf(x) })
				}
				for p in probabilities { emit(line("ChiSquaredReal.quantile", [2 * a, p]) { chi.quantile(p) }) }
			}
			if let student = DistributionStudentT<Double>(degreesOfFreedom: 2 * a) {
				continuous("StudentT", [2 * a], student, points: multiples + multiples.map { -$0 }, emit)
			}
		}
		for df in degrees {
			let count: Double = Double(df)
			let chi = DistributionChiSquared<Double>(degreesOfFreedom: df)
			for m in multiples {
				let x: Double = count * m
				emit(line("ChiSquared.pdf", [count, x]) { chi.pdf(x) })
				emit(line("ChiSquared.cdf", [count, x]) { chi.cdf(x) })
			}
			for p in probabilities { emit(line("ChiSquared.quantile", [count, p]) { chi.quantile(p) }) }
			if let erlang = DistributionErlang<Double>(stages: df, scale: 2) {
				continuous("Erlang", [count], erlang, points: multiples.map { count * 2 * $0 }, emit)
			}
			let t = DistributionT<Double>(degreesOfFreedom: df)
			let f = DistributionF<Double>(df1: df, df2: 7)
			for m in multiples {
				emit(line("T.pdf", [count, m]) { t.pdf(m) })
				emit(line("T.cdf", [count, -m]) { t.cdf(-m) })
				emit(line("F.pdf", [count, m]) { f.pdf(m) })
				emit(line("F.cdf", [count, m]) { f.cdf(m) })
			}
			for p in probabilities {
				emit(line("T.quantile", [count, p]) { t.quantile(p) })
				emit(line("F.quantile", [count, p]) { f.quantile(p) })
			}
		}
		for mean in means {
			guard let poisson = DistributionPoisson<Double>(lambda: mean) else { continue }
			for k in counts {
				let count: Double = Double(k)
				emit(line("Poisson.pmf", [mean, count]) { poisson.pmf(k) })
				emit(line("Poisson.cdf", [mean, count]) { poisson.cdf(k) })
				emit(line("poissonSurvival", [mean, count]) { try poissonSurvival(k: k, lambda: mean) })
			}
			for p in probabilities { emit(line("Poisson.quantile", [mean, p]) { Double(poisson.quantile(p)) }) }
		}
	}

	/// Writes the whole sweep; returns the process exit code.
	static func run(output: (String) -> Void) -> Int32 {
		var lines = 0
		let emit: (String) -> Void = { text in
			lines += 1
			output(text)
		}
		specialFunctions(emit)
		distributions(emit)
		output("# \(lines) lines")
		return 0
	}
}
