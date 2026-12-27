//
//  regularizedIncompleteBetaTwoWord.swift
//  BusinessMath
//
//  Created 2026-12-21. The incomplete beta at large shapes, with the argument and the continued fraction held to two words.
//

import Foundation
import Numerics
#if canImport(os)
import os

private let logger = Logger(subsystem: "com.businessmath", category: "regularizedIncompleteBetaTwoWord")
#endif

/// The larger shape above which ``regularizedIncompleteBeta(x:complement:a:b:iterationLimit:)`` holds its argument and its continued
/// fraction to two words of the working type: `(1/ε)^0.075`, 15 in `Double` and about 320 in `RealDecimal128`.
///
/// The value of the incomplete beta moves by about `a ε` (relative) with one unit in the last place of the argument and of each
/// coefficient of the continued fraction, so the answer is right to `a ε` at best, which is a few units in the last place for
/// shapes under this figure and `1e-15` in `Double` and `3e-32` in `RealDecimal128` at it. Below it the arithmetic is the
/// type's own, bit for bit as before.
@usableFromInline
func twoWordShapeFloor<T: Real>() -> T {
	let reciprocal: T = 1 / T.ulpOfOne
	let exponent: T = T(3) / T(40)
	return T.pow(reciprocal, exponent)
}

/// The incomplete beta where the shape is above ``twoWordShapeFloor()``.
///
/// The caller's `x` and `complement` are two roundings of one number. Whichever is at most a half is taken as the datum (a
/// complement `t²/(ν + t²)` of a Student *t* is the one with a small relative error) and the other is made from it
/// *exactly* as a pair of words, `1 - c = high + low`; the symmetry swap, the logarithms of the prefactor and the continued
/// fraction then all use the pair. Without a complement `x` is the datum and `1 - x` is the pair.
@_specialize(where T == Double)
func regularizedIncompleteBetaTwoWord<T: Real>(x: T, complement: T?, a: T, b: T, iterationLimit: Int?, logBetaOfShapes: T? = nil) throws -> T {
	let words = betaArgumentWords(x: x, complement: complement)
	return try incompleteBetaOfWords(upper: words.upper, lower: words.lower, a: a, b: b, iterationLimit: iterationLimit, logBetaOfShapes: logBetaOfShapes)
}

/// The argument of a beta as the two words `x = upper` and `1 - x = lower`, `upper + lower = 1`: the datum is `complement` where
/// that is given and under a half, and `x` otherwise; the other is made from it exactly.
func betaArgumentWords<T: Real>(x: T, complement: T?) -> (upper: DoubleWord<T>, lower: DoubleWord<T>) {
	let one: T = 1
	let half: T = one / 2
	if let given = complement, given < half {
		return (DoubleWord<T>.exactDifference(one, given), DoubleWord(high: given, low: 0))
	}
	return (DoubleWord(high: x, low: 0), DoubleWord<T>.exactDifference(one, x))
}

/// `I_x(a, b)` for an argument the caller holds as two words, `x = upper` and `1 - x = lower` (`upper + lower = 1` to the
/// words' own precision), for a shape above ``twoWordShapeFloor()`` where the single words would lose `a ε`.
///
/// A Student *t* has `x = ν/(ν + t²)` and `1 - x = t²/(ν + t²)`, an F has `d₂/(d₂ + d₁ f)` and `d₁ f/(d₁ f + d₂)`: each formed
/// from exact products and one quotient in two words, neither derived from the other by a subtraction of rounded numbers.
///
/// - Parameters:
///   - upper: The argument `x`.
///   - lower: `1 - x`.
///   - a: First shape parameter (a > 0).
///   - b: Second shape parameter (b > 0).
/// - Returns: `I_x(a, b)` in [0, 1].
/// - Throws: `BusinessMathError.calculationFailed` if the continued fraction has not converged within its iteration cap.
@_specialize(where T == Double)
func regularizedIncompleteBeta<T: Real>(upper: DoubleWord<T>, lower: DoubleWord<T>, a: T, b: T) throws -> T {
	guard a > T.zero, b > T.zero else {
		throw BusinessMathError.invalidInput(
			message: "Shape parameters must be positive",
			value: "a = \(a), b = \(b)", expectedRange: "(0, ∞)")
	}
	if lower.high <= T.zero { return T(1) }
	if upper.high <= T.zero { return T.zero }
	return try incompleteBetaOfWords(upper: upper, lower: lower, a: a, b: b, iterationLimit: nil, logBetaOfShapes: nil)
}

/// `I_x(a, b)` for `x = upper` and `1 - x = lower` given as words; `upper + lower = 1` exactly.
private func incompleteBetaOfWords<T: Real>(upper: DoubleWord<T>, lower: DoubleWord<T>, a: T, b: T, iterationLimit: Int?, logBetaOfShapes: T?) throws -> T {
	let one: T = 1
	let arithmetic = DoubleWordArithmetic<T>()
	let threshold: T = (a + one) / (a + b + 2)
	if upper.high > threshold {
		// `1 - I_(1-x)(b, a)`, the complement taken in two words before anything is rounded. Until 2026-12-25 the swapped value
		// was rounded to one word and then subtracted, so half a unit in its last place became `1 / I` times that in the
		// answer: 34 units in the last place in `Double` at `I` = 0.030 (`a` = 2.62, `b` = 0.052, `x` = 0.795).
		let swapped = try incompleteBetaScaled(
			upper: lower, lower: upper, a: b, b: a, iterationLimit: iterationLimit, arithmetic: arithmetic, mixed: true)
		let swappedValue: T = arithmetic.collapsed(swapped)
		let complement: T = arithmetic.collapsed(arithmetic.complement(swapped))
		// The mixed fraction is within `ε / 1024` of the two-word one, which is `ε / 32` of the complement only while the
		// complement is at least a thirty-second of the swapped value. Below that the fraction is taken again, all in two words.
		guard complement * T(32) < swappedValue else { return complement }
		let exact = try incompleteBetaScaled(
			upper: lower, lower: upper, a: b, b: a, iterationLimit: iterationLimit, arithmetic: arithmetic, mixed: false)
		return arithmetic.collapsed(arithmetic.complement(exact))
	}
	return arithmetic.collapsed(
		try incompleteBetaScaled(upper: upper, lower: lower, a: a, b: b, iterationLimit: iterationLimit, arithmetic: arithmetic, mixed: true))
}

/// `I_x(a, b)` by the continued fraction at `x = upper` itself (no swap), as a scaled two-word number.
private func incompleteBetaScaled<T: Real>(
	upper: DoubleWord<T>, lower: DoubleWord<T>, a: T, b: T, iterationLimit: Int?, arithmetic: DoubleWordArithmetic<T>, mixed: Bool
) throws -> ScaledWord<T> {
	let limit: Int = iterationLimit ?? incompleteFunctionIterationBudget(shape: Swift.max(a, b))
	let inner: DoubleWord<T>? = mixed ? continuedFractionBetaMixed(x: upper, a: a, b: b, maxIterations: limit, arithmetic: arithmetic) : nil
	guard let fraction = inner ?? continuedFractionBetaWords(x: upper, a: a, b: b, maxIterations: limit) else {
		throw BusinessMathError.calculationFailed(
			operation: "regularizedIncompleteBeta",
			reason: "The continued fraction did not converge within its iteration cap for a = \(a), b = \(b), x = \(upper.rounded)",
			suggestions: [
				"Shapes this large need more terms than the cap allows; approximate by the normal limit",
				"Check that the shape parameters are not an overflowed intermediate"
			]
		)
	}

	// The prefactor `x^a (1 - x)^b / (a B(a, b))` is the step term of the incomplete beta's recurrence, formed without the
	// exponential of a large number at any shapes.
	let term = try walkBetaStepTerm(a: a, b: b, x: upper, y: lower, arithmetic: arithmetic)
	return arithmetic.multiply(term, fraction)
}

/// `ln(word)`, from the leading word's logarithm and the first-order term of the correction.
@inlinable
func wordLogarithm<T: Real>(_ word: DoubleWord<T>) -> T {
	let ratio: T = word.low / word.high
	let correction: T = T.log(onePlus: ratio)
	return T.log(word.high) + correction
}

/// The continued fraction of ``continuedFractionBeta(x:a:b:maxIterations:)``, every recurrence held to two words.
///
/// The same Lentz recurrence, with each coefficient formed from exact two-word shapes and the argument `x` a word. It stops when
/// a factor is within `ε/1024` of one (the single-word form stops at `ε`), which two words can resolve.
///
/// - Returns: The fraction rounded to the working type, or `nil` if it has not converged within `maxIterations` terms.
func continuedFractionBetaTwoWord<T: Real>(x: DoubleWord<T>, a: T, b: T, maxIterations: Int) -> T? {
	continuedFractionBetaWords(x: x, a: a, b: b, maxIterations: maxIterations)?.rounded
}

/// ``continuedFractionBetaTwoWord(x:a:b:maxIterations:)`` with both words of the fraction.
func continuedFractionBetaWords<T: Real>(x: DoubleWord<T>, a: T, b: T, maxIterations: Int) -> DoubleWord<T>? {
	let arithmetic = DoubleWordArithmetic<T>()
	let epsilon: T = T.ulpOfOne / 1024
	let tinyValue: T = T.ulpOfOne * T.ulpOfOne
	let one = DoubleWord<T>(high: 1, low: 0)
	let tiny = DoubleWord<T>(high: tinyValue, low: 0)

	let sum = DoubleWord<T>.exactSum(a, b)
	let plusOne = DoubleWord<T>.exactSum(a, 1)
	let minusOne = DoubleWord<T>.exactDifference(a, 1)

	var c = one
	let numerator0 = arithmetic.multiply(sum, x)
	let ratio0 = arithmetic.divide(numerator0, plusOne)
	var d = arithmetic.subtract(one, ratio0)
	if abs(d.high) < tinyValue { d = tiny }
	d = arithmetic.reciprocal(d)
	var h = d

	for m in 1...maxIterations {
		let mT: T = T(m)
		let doubled: T = 2 * mT

		// Even-indexed coefficient: m (b - m) x / ((a + 2m - 1)(a + 2m)).
		let gap = DoubleWord<T>.exactDifference(b, mT)
		let gapTimes = arithmetic.multiply(gap, mT)
		let evenNumerator = arithmetic.multiply(gapTimes, x)
		let evenLeft = arithmetic.add(minusOne, doubled)
		let evenRight = DoubleWord<T>.exactSum(a, doubled)
		let evenDenominator = arithmetic.multiply(evenLeft, evenRight)
		let evenCoefficient = arithmetic.divide(evenNumerator, evenDenominator)

		d = arithmetic.add(arithmetic.multiply(evenCoefficient, d), 1)
		if abs(d.high) < tinyValue { d = tiny }
		c = arithmetic.add(arithmetic.divide(evenCoefficient, c), 1)
		if abs(c.high) < tinyValue { c = tiny }
		d = arithmetic.reciprocal(d)
		h = arithmetic.multiply(h, arithmetic.multiply(d, c))

		// Odd-indexed coefficient: -(a + m)(a + b + m) x / ((a + 2m)(a + 2m + 1)).
		let oddLeft = DoubleWord<T>.exactSum(a, mT)
		let oddRight = arithmetic.add(sum, mT)
		let oddProduct = arithmetic.multiply(oddLeft, oddRight)
		let oddNumerator = arithmetic.negate(arithmetic.multiply(oddProduct, x))
		let oddDenominatorRight = arithmetic.add(plusOne, doubled)
		let oddDenominator = arithmetic.multiply(evenRight, oddDenominatorRight)
		let oddCoefficient = arithmetic.divide(oddNumerator, oddDenominator)

		d = arithmetic.add(arithmetic.multiply(oddCoefficient, d), 1)
		if abs(d.high) < tinyValue { d = tiny }
		c = arithmetic.add(arithmetic.divide(oddCoefficient, c), 1)
		if abs(c.high) < tinyValue { c = tiny }
		d = arithmetic.reciprocal(d)

		let delta = arithmetic.multiply(d, c)
		h = arithmetic.multiply(h, delta)

		let distance: T = (delta.high - 1) + delta.low
		if abs(distance) < epsilon {
			return h
		}
	}
	return nil
}

/// `x = ν/(ν + t²)` and `1 - x = t²/(ν + t²)` of a Student *t* as two words, or `nil` where the single-word forms stand (a
/// shape `ν/2` at or under `minimumShape`, which is ``twoWordShapeFloor()`` unless the caller gives another, `t²` that overflows
/// or is not a normal number, or a `t` too large for the splitting of its square).
///
/// `t²` is an exact product, `ν + t²` an exact sum rounded once to two words, and the smaller of `x` and `1 - x` the quotient; the
/// other is its complement in two words.
func studentTArgumentWords<T: Real>(t: T, degreesOfFreedom nu: T, minimumShape: T? = nil) -> (upper: DoubleWord<T>, lower: DoubleWord<T>)? {
	let halfShape: T = nu / 2
	let shapeFloor: T = minimumShape ?? twoWordShapeFloor()
	guard halfShape > shapeFloor else { return nil }
	let arithmetic = DoubleWordArithmetic<T>()
	let limit: T = T.sqrt(T.greatestFiniteMagnitude) / (2 * arithmetic.splitter)
	let floor: T = T.leastNormalMagnitude / (T.ulpOfOne * T.ulpOfOne)
	let squared: T = t * t
	guard abs(t) < limit, squared.isFinite, squared > floor, nu.isFinite else { return nil }
	let square = arithmetic.exactProduct(t, t)
	let total = arithmetic.add(square, nu)
	return primaryAndComplement(numerator: square, total: total, other: DoubleWord(high: nu, low: 0), arithmetic: arithmetic)
}

/// `x = other/total` and `1 - x = numerator/total` where `numerator + other = total`: the smaller of the two quotients is formed by a division, and
/// the other is its complement.
private func primaryAndComplement<T: Real>(numerator: DoubleWord<T>, total: DoubleWord<T>, other: DoubleWord<T>,
											arithmetic: DoubleWordArithmetic<T>) -> (upper: DoubleWord<T>, lower: DoubleWord<T>) {
	let one = DoubleWord<T>(high: 1, low: 0)
	if numerator.high <= other.high {
		let lower = arithmetic.divide(numerator, total)
		return (arithmetic.subtract(one, lower), lower)
	}
	let upper = arithmetic.divide(other, total)
	return (upper, arithmetic.subtract(one, upper))
}

/// `x = d₁ f/(d₁ f + d₂)` and `1 - x = d₂/(d₁ f + d₂)` of an F variate as two words, or `nil` where the single-word forms stand (both
/// half degrees of freedom at or under ``twoWordShapeFloor()``, or a product that is not finite or is not a normal number).
func fisherArgumentWords<T: Real>(scaledArgument f: T, firstDegrees d1: T, secondDegrees d2: T,
								  minimumShape: T? = nil) -> (upper: DoubleWord<T>, lower: DoubleWord<T>)? {
	let half1: T = d1 / 2
	let half2: T = d2 / 2
	let floor: T = minimumShape ?? twoWordShapeFloor()
	guard Swift.max(half1, half2) > floor else { return nil }
	let arithmetic = DoubleWordArithmetic<T>()
	let product: T = d1 * f
	let smallest: T = T.leastNormalMagnitude / (T.ulpOfOne * T.ulpOfOne)
	let limit: T = T.greatestFiniteMagnitude / (4 * arithmetic.splitter)
	guard product.isFinite, product > smallest, product < limit, f.isFinite else { return nil }
	let scaled = arithmetic.exactProduct(d1, f)
	let total = arithmetic.add(scaled, d2)
	return primaryAndComplement(numerator: DoubleWord(high: d2, low: 0), total: total, other: scaled, arithmetic: arithmetic)
}

/// The Pearson VI (beta-prime) cdf `I_(x / (x + β))(α₁, α₂)` with its argument in two words, or `nil` where the two-word argument
/// cannot be formed (`x` within `1 / ε²` of the smallest normal number or `x + β` near the largest) or the incomplete beta has no
/// answer.
///
/// `x / (x + β)` rounded to one word moves the incomplete beta by the argument's rounding times `a x (1 - x)`-fold: 7.85e-15
/// relative at shapes of 500 and a cdf of 1.6e-12, where the function itself was within 0.66 units in the last place of the
/// incomplete beta at the rounded argument (measured 2026-12-24). `x + β` is an exact sum of two numbers, so the quotient and its
/// complement are two words (``fisherArgumentWords(scaledArgument:firstDegrees:secondDegrees:minimumShape:)`` with one and `β`
/// degrees of freedom is this map).
@usableFromInline
@_specialize(where T == Double)
func pearson6DistributionByWords<T: Real>(x: T, beta: T, alpha1: T, alpha2: T) -> T? {
	guard let words = fisherArgumentWords(scaledArgument: x, firstDegrees: T(1), secondDegrees: beta, minimumShape: T.zero) else {
		return nil
	}
	do {
		return try regularizedIncompleteBeta(upper: words.upper, lower: words.lower, a: alpha1, b: alpha2)
	} catch {
		// The one-word form answers, or reports, in the caller; why this one had no answer is kept.
		#if canImport(os)
		logger.warning("Pearson6: the two-word distribution function had no answer and the one-word form is used: \(error, privacy: .public)")
		#endif
		return nil
	}
}

/// The incomplete beta's continued fraction `1 / g_0`, `g_k = 1 + d_(k+1) / g_(k+1)`, evaluated from its tail with all but its
/// outermost levels in one word; `nil` wherever a bound below cannot be established (the caller's two-word Lentz evaluation then
/// answers). `d_(2m) = m (b - m) x / ((a + 2m - 1)(a + 2m))` and `d_(2m+1) = -(a + m)(a + b + m) x / ((a + 2m)(a + 2m + 1))`, the
/// coefficients of ``continuedFractionBetaTwoWord(x:a:b:maxIterations:)``; they change sign, so nothing here leans on a sign.
///
/// 1. **The coefficients from level `2M` on.** Take a whole `M >= max(b, 1)`. For `m >= M`: `m / (a + 2m) < 1/2`;
///    `(m - b) / (a + 2m - 1)` rises to 1/2 if `a + 2b >= 1` and falls otherwise, so it is at most `e_M`, 1/2 or its value at `M`;
///    `(a + m) / (a + 2m)` falls to 1/2, so it is at most its value `u_M` at `M`; and `(a + b + m) / (a + 2m + 1)` falls to 1/2
///    if `a + 2b >= 1` and rises to it otherwise, so it is at most `v_M`, its value at `M` or 1/2. Hence
///    `|d_k| <= D = x max(e_M / 2, u_M v_M)` for every `k >= 2M`, and `D` tends to `x / 4` as `M` grows. `M` is the first with
///    `D <= (1 + x) / 8`, half way from `x / 4` to 1/4.
/// 2. **The tails from level `2M` on (Worpitzky).** Write `D = t (1 - t)` with `t < 1/2`. If `|w - 1| <= t` and `|d| <= D` then
///    `|d / w| <= t (1 - t) / (1 - t) = t`, so `1 + d / w` is within `t` of one again: every tail from `2M` on, of the fraction and
///    of any truncation of it, lies in `[1 - t, 1 + t]`. On that interval `w -> 1 + d / w` moves two points together by the factor
///    `|d| / (w1 w2) <= D / (1 - t)² = t / (1 - t) = r < 1`. Truncating at `N` (taking `g_N` as one, within `t` of the truth)
///    therefore moves `g_(2M)` by at most `t r^(N - 2M)`.
/// 3. **Every level, by a carried bound.** Suppose the computed `ĝ_(k+1) > 0` is within the relative `E_(k+1) <= 2^-20` of the
///    truncated fraction's `g_(k+1)`. The one-word coefficient is within `8 ε` of `d_(k+1)` (seven roundings and the second word of
///    `x`), so the computed quotient `q̂` is within `|q̂| (1.001 E_(k+1) + 9 ε)` of `d_(k+1) / g_(k+1)`, and `ĝ_k = fl(1 + q̂)`, if it is
///    positive, is within the relative `E_k = ρ̂_k (1.001 E_(k+1) + 9 ε) + 0.501 ε` of `g_k`, where `ρ̂_k = |q̂| / ĝ_k` is a computed
///    number (taken 4 ε high). `E_N = 0`. The evaluation refuses (`nil`) if a level is not positive or a bound passes `2^-20`.
///    The same `ρ̂_k`, a thousandth higher, bounds the true damping `|d_(k+1)| / (g_k g_(k+1))` of level `k`.
/// 4. **Truncation.** By 2 and 3 the truncated `g_0` is within the relative `t r^(N - 2M) / (1 - t) · ρ̂_0 … ρ̂_(2M-1)` of the
///    fraction's; `N` is taken so that `r^(N - 2M + 1)` is under `ε^(3/2)`, and the evaluation refuses unless the whole product is.
/// 5. **Two words from level `K` up.** `K` is the first level with `E_K ρ̂_0 … ρ̂_(K-1) <= ε / 1024`; levels `K - 1` to `0` are
///    evaluated in two words from the one-word `ĝ_K` with the two-word coefficients of the Lentz evaluation.
///
/// `localInflation` multiplies the rounding terms of 3 and is one everywhere but in the test that makes the bound refuse.
func continuedFractionBetaMixed<T: Real>(
	x: DoubleWord<T>, a: T, b: T, maxIterations: Int, arithmetic: DoubleWordArithmetic<T>, localInflation: T = 1
) -> DoubleWord<T>? {
	let one: T = 1
	let two: T = 2
	let half: T = one / two
	let epsilon: T = T.ulpOfOne
	let argument: T = x.high
	guard argument > T.zero, argument < one, a > T.zero, b > T.zero, a.isFinite, b.isFinite else { return nil }
	let upward: T = one + T(16) * epsilon
	// 1: M and D.
	let rising = a + two * b >= one
	var bound: T = one
	var firstLevel = 0
	var start = 1
	if let whole = wholeNumberFloor(b), whole + 1 > start { start = whole + 1 }
	guard start <= maxIterations else { return nil }
	let target: T = (one + argument) / T(8)
	for m in start...maxIterations {
		let count: T = T(m)
		let even: T = rising ? half : Swift.max(half, (count - b) / (a + two * count - one))
		let oddFirst: T = (a + count) / (a + two * count)
		let oddSecond: T = rising ? (a + b + count) / (a + two * count + one) : half
		let candidate: T = argument * Swift.max(even * half, oddFirst * oddSecond) * upward
		if candidate <= target {
			bound = candidate
			firstLevel = 2 * m
			break
		}
	}
	guard firstLevel > 0, bound < one / T(4) else { return nil }
	// 2: t and r, each rounded upwards.
	let root: T = T.sqrt(one - T(4) * bound)
	let radius: T = (one - root) / two * upward
	guard radius > T.zero, radius < half else { return nil }
	let contraction: T = radius / (one - radius) * upward
	let truncation: T = epsilon * T.sqrt(epsilon)
	let extra: T = T.log(truncation) / T.log(contraction)
	guard extra.isFinite, let beyond = wholeNumberFloor(extra), firstLevel + beyond + 1 <= 2 * maxIterations else { return nil }
	let levels = firstLevel + beyond + 1

	/// `d_j` in one word.
	func coefficient(_ j: Int) -> T {
		let count: T = T(j / 2)
		let doubled: T = two * count
		if j % 2 == 0 {
			let numerator: T = count * (b - count) * argument
			return numerator / ((a + doubled - one) * (a + doubled))
		}
		let numerator: T = (a + count) * (a + b + count) * argument
		return -numerator / ((a + doubled) * (a + doubled + one))
	}

	// 3: every level in one word, with its damping and its error bound.
	let ceiling: T = one / T(1 << 20)
	var values = [T](repeating: one, count: levels + 1)
	var damping = [T](repeating: T.zero, count: levels)
	var errors = [T](repeating: T.zero, count: levels + 1)
	for k in stride(from: levels - 1, through: 0, by: -1) {
		let quotient: T = coefficient(k + 1) / values[k + 1]
		let level: T = one + quotient
		guard level > T.zero, level.isFinite else { return nil }
		values[k] = level
		damping[k] = abs(quotient) / level * (one + T(4) * epsilon)
		let carried: T = errors[k + 1] * T(1001) / T(1000) + T(9) * epsilon * localInflation
		errors[k] = damping[k] * carried + T(501) * epsilon * localInflation / T(1000)
		guard errors[k] <= ceiling else { return nil }
	}
	// 4: the truncation, through the certified damping of the levels below 2M.
	let inflation: T = one + one / T(1024)
	var lowProduct: T = one
	for k in 0..<firstLevel { lowProduct = lowProduct * damping[k] * inflation }
	let reached: T = T.pow(contraction, T(levels - firstLevel)) * radius / (one - radius)
	guard reached * lowProduct * upward <= truncation else { return nil }
	// 5: the first level whose error, damped by the levels above it, is under ε / 1024.
	let allowed: T = epsilon / T(1024)
	var above: T = one
	var switchLevel = levels
	for k in 0...levels {
		if errors[k] * above <= allowed {
			switchLevel = k
			break
		}
		if k < levels { above = above * damping[k] * inflation }
	}
	let unit = DoubleWord<T>(high: 1, low: 0)
	let sum = DoubleWord<T>.exactSum(a, b)
	var level = DoubleWord<T>(high: values[switchLevel], low: 0)
	for k in stride(from: switchLevel - 1, through: 0, by: -1) {
		let j = k + 1
		let count: T = T(j / 2)
		let doubled: T = two * count
		let evenRight = DoubleWord<T>.exactSum(a, doubled)
		let coefficientWord: DoubleWord<T>
		if j % 2 == 0 {
			let gap = DoubleWord<T>.exactDifference(b, count)
			let numerator = arithmetic.multiply(arithmetic.multiply(gap, count), x)
			let evenLeft = arithmetic.add(DoubleWord<T>.exactDifference(a, one), doubled)
			coefficientWord = arithmetic.divide(numerator, arithmetic.multiply(evenLeft, evenRight))
		} else {
			let product = arithmetic.multiply(DoubleWord<T>.exactSum(a, count), arithmetic.add(sum, count))
			let numerator = arithmetic.negate(arithmetic.multiply(product, x))
			let oddRight = arithmetic.add(DoubleWord<T>.exactSum(a, one), doubled)
			coefficientWord = arithmetic.divide(numerator, arithmetic.multiply(evenRight, oddRight))
		}
		level = arithmetic.add(unit, arithmetic.divide(coefficientWord, level))
	}
	return arithmetic.reciprocal(level)
}
