//
//  Iterations.swift
//  DecimalBench
//
//  Iteration counts for the incomplete gamma's series and continued fraction, and for the window of
//  the non-central chi-squared's Poisson mixture, from copies of tree A's loops (45a6ae7d,
//  `regularizedLowerIncompleteGamma.swift` and `nonCentralChiSquaredCDF.swift`) with a counter
//  added. The library is not edited. Each copy's answer is compared with the library's, so a copy
//  that drifted from the code it counts is visible. Tree B (the residuals head) rewrote both loops in
//  two-word arithmetic; these copies are of tree A only, and tree B's work is read from `count`.
//

import BusinessMath
#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics

/// Tree A's iteration budget, copied (`iterationBudget.swift`), for shapes up to 100.
func budgetCopy<T: Real>(_: T.Type) -> Int {
	let digits: Int = -Int(T.ulpOfOne.exponent)
	let bitsPerDigit: Int = T.radix == 2 ? 1 : (T.radix == 10 ? 4 : 8)
	let precisionRatio: Int = Swift.max((digits * bitsPerDigit + 51) / 52, 1)
	return (200 + 160) * precisionRatio
}

/// Tree A's series of P(a, x), with the number of terms. The prefix is tree A's below the saddle-point
/// threshold (`a ln x - x - lnΓ(a)`), which is every shape used here (all under 32).
func seriesCopy<T: Real>(a: T, x: T) -> (value: T, terms: Int) {
	let epsilon: T = T.ulpOfOne
	var sum: T = T(1) / a
	var term: T = T(1) / a
	var terms = 0
	for n in 1...budgetCopy(T.self) {
		let denominator: T = a + T(n)
		term *= x / denominator
		sum += term
		terms = n
		let magnitude: T = abs(sum) * epsilon
		if abs(term) < magnitude { break }
	}
	let logPower: T = a * T.log(x)
	let logPrefix: T = logPower - x - T.logGamma(a)
	return (sum * T.exp(logPrefix), terms)
}

/// Tree A's continued fraction of Q(a, x) by Lentz's algorithm, with the number of levels.
func fractionCopy<T: Real>(a: T, x: T) -> (value: T, levels: Int) {
	let epsilon: T = T.ulpOfOne
	let tiny: T = T.ulpOfOne * T.ulpOfOne
	var b: T = x + T(1) - a
	var c: T = T(1) / tiny
	var d: T = T(1) / b
	var h: T = d
	var levels = 0
	for i in 1...budgetCopy(T.self) {
		let iT = T(i)
		let numerator: T = -iT * (iT - a)
		b += T(2)
		let dScaled: T = numerator * d
		d = dScaled + b
		if abs(d) < tiny { d = tiny }
		let cScaled: T = numerator / c
		c = b + cScaled
		if abs(c) < tiny { c = tiny }
		d = T(1) / d
		let delta: T = d * c
		h *= delta
		levels = i
		let deviation: T = delta - T(1)
		if abs(deviation) < epsilon { break }
	}
	let logPower: T = a * T.log(x)
	let logPrefix: T = logPower - x - T.logGamma(a)
	return (T.exp(logPrefix) * h, levels)
}

/// Tree A's window of the Poisson mixture: the terms above the mode (`top - mode`) and the terms walked
/// below it. The upward count depends on the weights only through their ratios, as in the library. The
/// downward stopping test compares the geometric tail with `ulpOfOne / 16` of the running sum; the copy
/// forms each central cdf with the library's public `regularizedLowerIncompleteGamma` rather than the
/// library's recurrence, so its sum agrees with the library's to rounding, and the count can differ
/// from the library's only where the test lands within rounding of its threshold.
func windowCopy<T: Real>(x: T, df: Int, lambda: T) -> (above: Int, below: Int, total: Int, value: T) {
	let h: T = lambda / T(2)
	let y: T = x / T(2)
	let shape: T = T(df) / T(2)
	var mode = 0
	while T(mode + 1) <= h { mode += 1 }
	let cutoff: T = T.ulpOfOne / T(16)
	let one: T = 1
	// Up: as the library, with the mode's weight taken as 1 (every quantity in the test is proportional to it).
	var top = mode
	var topWeight: T = one
	for _ in 0...100_000 {
		let next: T = T(top + 1)
		let nextWeight: T = topWeight * h / next
		let ratio: T = h / T(top + 2)
		let gap: T = one - ratio
		guard gap > T.zero else { break }
		let tail: T = nextWeight / gap
		if tail < cutoff * one { break }
		top += 1
		topWeight = nextWeight
	}
	// The mode's true weight, h^mode e^-h / mode!, so the sum is the mixture's value.
	let logMode: T = T(mode) * T.log(h) - h - T.logGamma(T(mode + 1))
	let modeWeight: T = T.exp(logMode)
	var weight: T = topWeight * modeWeight
	var sum: T = T.zero
	var index = top
	var below = 0
	for _ in 0...top {
		let shapeHere: T = shape + T(index)
		let central: T = regularizedLowerIncompleteGamma(a: shapeHere, x: y)
		sum += weight * central
		if index == 0 { break }
		if index <= mode {
			let nextWeight: T = weight * T(index) / h
			let ratio: T = T(index - 1) / h
			let gap: T = one - ratio
			if gap > T.zero, sum > T.zero {
				let tail: T = nextWeight / gap
				if tail < cutoff * sum { break }
			}
			below += 1
		}
		weight = weight * T(index) / h
		index -= 1
	}
	return (top - mode, below, top - index + 1, sum)
}

#if canImport(BusinessMathDecimal)
func runIterations() -> Int32 {
	print("# Copies of tree A's loops (45a6ae7d). 'library' is the library's own answer in the tree this binary was built against;")
	print("# 'agrees' is |copy - library| / |library|. In tree A the series and fraction copies are expected to agree exactly.")
	print("function,a_or_x,x_or_df,lambda,double_count,decimal_count,count_ratio,double_agrees,decimal_agrees")
	let series: [(String, String)] = [("2.5", "1.25"), ("5", "3.5"), ("12.5", "8"), ("30", "22.5")]
	let fraction: [(String, String)] = [("2.5", "6"), ("5", "9.5"), ("12.5", "20"), ("30", "42.5")]
	func agree<T: BenchReal>(_ copy: T, _ library: T) -> String {
		let diff: T = abs(copy - library)
		let rel: T = library == T.zero ? diff : diff / abs(library)
		return String(format: "%.2e", rel.asDouble)
	}
	for (sa, sx) in series {
		let d = seriesCopy(a: Double(sa) ?? .nan, x: Double(sx) ?? .nan)
		let xa: RealDecimal128 = RealDecimal128(sa) ?? .nan
		let xx: RealDecimal128 = RealDecimal128(sx) ?? .nan
		let x = seriesCopy(a: xa, x: xx)
		let libD = regularizedLowerIncompleteGamma(a: Double(sa) ?? .nan, x: Double(sx) ?? .nan)
		let libX = regularizedLowerIncompleteGamma(a: xa, x: xx)
		print("gammaP.series,\(sa),\(sx),,\(d.terms),\(x.terms),\(String(format: "%.2f", Double(x.terms) / Double(d.terms))),\(agree(d.value, libD)),\(agree(x.value, libX))")
	}
	for (sa, sx) in fraction {
		let d = fractionCopy(a: Double(sa) ?? .nan, x: Double(sx) ?? .nan)
		let xa: RealDecimal128 = RealDecimal128(sa) ?? .nan
		let xx: RealDecimal128 = RealDecimal128(sx) ?? .nan
		let x = fractionCopy(a: xa, x: xx)
		let libD = regularizedUpperIncompleteGamma(a: Double(sa) ?? .nan, x: Double(sx) ?? .nan)
		let libX = regularizedUpperIncompleteGamma(a: xa, x: xx)
		print("gammaQ.fraction,\(sa),\(sx),,\(d.levels),\(x.levels),\(String(format: "%.2f", Double(x.levels) / Double(d.levels))),\(agree(d.value, libD)),\(agree(x.value, libX))")
	}
	let chi: [(String, String)] = [("8.5", "2.25"), ("15.75", "5.5"), ("30.5", "12.25"), ("45", "20.5")]
	for (sx, sl) in chi {
		let d = windowCopy(x: Double(sx) ?? .nan, df: 10, lambda: Double(sl) ?? .nan)
		let xv: RealDecimal128 = RealDecimal128(sx) ?? .nan
		let xl: RealDecimal128 = RealDecimal128(sl) ?? .nan
		let x = windowCopy(x: xv, df: 10, lambda: xl)
		let libD = (try? nonCentralChiSquaredCDF(x: Double(sx) ?? .nan, df: 10, lambda: Double(sl) ?? .nan)) ?? .nan
		let libX = (try? nonCentralChiSquaredCDF(x: xv, df: 10, lambda: xl)) ?? .nan
		print("nonCentralChi2.window_above_mode,\(sx),10,\(sl),\(d.above),\(x.above),\(String(format: "%.2f", Double(x.above) / Double(max(d.above, 1)))),,")
		print("nonCentralChi2.window_below_mode,\(sx),10,\(sl),\(d.below),\(x.below),\(String(format: "%.2f", Double(x.below) / Double(max(d.below, 1)))),,")
		print("nonCentralChi2.window_terms,\(sx),10,\(sl),\(d.total),\(x.total),\(String(format: "%.2f", Double(x.total) / Double(max(d.total, 1)))),\(agree(d.value, libD)),\(agree(x.value, libX))")
	}
	return 0
}
#endif
