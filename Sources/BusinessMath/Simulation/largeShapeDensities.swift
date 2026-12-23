//
//  largeShapeDensities.swift
//  BusinessMath
//

import Foundation
import Numerics

/// `ln(y^a e^(-y) / Γ(a)) - ln x` for a gamma-family density `prefix(a, y) / x` at `x`, where the shape `a` is above
/// ``saddlePointShapeThreshold()``; `nil` below it, where the caller's own expression stands (and keeps its bits).
///
/// The gamma density at `x` with scale `θ` is `y^(a-1) e^(-y) / (θ Γ(a)) = prefix(a, y) / x` for `y = x/θ`; the chi-squared is the
/// same with `y = x/2` and `a = ν/2`; the Pearson V (inverse gamma) is the same with `y = β/x`. The saddle-point prefix
/// ``logGammaPrefix(a:x:)`` is a sum of numbers of order one where the direct form sums three of size `a ln a`.
///
/// - Parameters:
///   - a: The shape.
///   - y: The scaled argument.
///   - x: The argument of the density.
@usableFromInline
func logGammaDensityLargeShape<T: Real>(shape a: T, scaled y: T, argument x: T) -> T? {
	let threshold: T = saddlePointShapeThreshold()
	guard a > threshold, y > T.zero, y.isFinite, x > T.zero, x.isFinite else { return nil }
	let prefix: T = logGammaPrefix(a: a, x: y)
	return prefix - T.log(x)
}

/// The log of the beta density `x^(a-1) (1-x)^(b-1) / B(a, b)` by Loader's binomial form, for `a - 1` and `b - 1` both above
/// ``saddlePointShapeThreshold()``; `nil` otherwise.
///
/// `B(a, b)⁻¹ x^(a-1) (1-x)^(b-1) = (a + b - 1) · P(a - 1 | n = a + b - 2, p = x)`, the binomial mass at `a - 1` successes of
/// `n = a + b - 2` trials, which Loader (2000) writes
/// `exp(stirlerr(n) - stirlerr(k) - stirlerr(n - k) - bd0(k, n p) - bd0(n - k, n q)) / sqrt(2π k (n - k) / n)`
/// with `q = 1 - p`. Each term is of order one where the density is not negligible, where `lnΓ(a) + lnΓ(b) - lnΓ(a + b)` is three
/// numbers of size `a ln a`.
///
/// - Parameters:
///   - a: The first shape.
///   - b: The second shape.
///   - x: The argument, in (0, 1).
///   - complement: `1 - x`, from the caller where it knows it more accurately than the subtraction does.
///   - belowThreshold: `true` for a density (the shifted Stirling remainder costs a few hundred operations, too many for the
///     incomplete beta's prefactor, which calls this every time) in a wide type: the form is then used from `a - 1` and `b - 1` of 3.
@usableFromInline
func logBetaDensityLargeShape<T: Real>(a: T, b: T, x: T, complement: T, belowThreshold: Bool = false) -> T? {
	let threshold: T = saddlePointShapeThreshold()
	let one: T = 1
	let successes: T = a - one
	let failures: T = b - one
	// A wide type (a threshold in the hundreds) takes the form from `a - 1` of 3 when the caller asks: its Stirling remainder below
	// the threshold is `stirlingRemainderShifted(_:)`. A narrow one (`Double`, 32) keeps its threshold, and its bits.
	let floor: T = belowThreshold && threshold > T(100) ? T(3) : threshold
	guard successes > floor, failures > floor, x > T.zero, complement > T.zero else { return nil }
	let trials: T = successes + failures
	let remainders: T = stirlingRemainderAnywhere(trials) - stirlingRemainderAnywhere(successes) - stirlingRemainderAnywhere(failures)
	let meanSuccesses: T = trials * x
	let meanFailures: T = trials * complement
	let deviances: T = binomialDeviance(a: successes, x: meanSuccesses) + binomialDeviance(a: failures, x: meanFailures)
	let width: T = 2 * T.pi * successes * failures / trials
	let halfLog: T = T.log(width) / 2
	let afterRemainders: T = remainders - deviances
	let logMass: T = afterRemainders - halfLog
	return logMass + T.log(trials + one)
}

/// `lnΓ(h + 1/2) - lnΓ(h)` for `h` above ``saddlePointShapeThreshold()``, without the subtraction of two numbers of size `h ln h`.
///
/// From Stirling's series `lnΓ(z) = (z - 1/2) ln z - z + (1/2) ln 2π + S(z)`:
/// `lnΓ(h + 1/2) - lnΓ(h) = (1/2) ln h + h ln(1 + 1/(2h)) - 1/2 + S(h + 1/2) - S(h)`, every term of order one or smaller.
/// Student's *t* density needs it at `h = ν/2`.
///
/// `S(z) = stirlerr(z)` at `z`; `stirlingRemainder` is exact to `ε` for arguments above the threshold, as both `h` and `h + 1/2` are.
@usableFromInline
func logGammaHalfStep<T: Real>(_ h: T) -> T? {
	let threshold: T = saddlePointShapeThreshold()
	guard h > threshold else { return nil }
	let one: T = 1
	let half: T = one / 2
	let logH: T = T.log(h)
	let reciprocal: T = half / h
	let stepped: T = h * T.log(onePlus: reciprocal)
	let remainderGap: T = stirlingRemainder(h + half) - stirlingRemainder(h)
	let afterLog: T = logH / 2 + stepped
	let afterHalf: T = afterLog - half
	return afterHalf + remainderGap
}


/// `lnΓ(a) - lnΓ(a + b)` for `a` above ``saddlePointShapeThreshold()`` and any positive `b`, without the subtraction of two numbers of
/// size `a ln a`; `nil` below the threshold.
///
/// From Stirling's series `lnΓ(z) = (z - 1/2) ln z - z + (1/2) ln 2π + S(z)`, with `S = stirlerr` (``stirlingRemainder(_:)``, exact to
/// `ε` above the threshold, where both `a` and `a + b` are):
///
/// `lnΓ(a) - lnΓ(a + b) = -(a - 1/2) ln(1 + b/a) - b ln(a + b) + b + S(a) - S(a + b)`,
///
/// whose terms are of size `b ln(a + b)`, not `a ln a`. At `a` = 2,400 and `b` = 20 the three log gammas of the direct form are of size
/// 1.6e4 and carry an absolute error of a few times 1e-12 (their rounding, and the last bit of the platform's `lgamma`), which the
/// non-central F's mixture took as a relative error of 2.5e-12 in every term; this form's terms are of size 160.
@usableFromInline
func logGammaDifferenceAtLargeShape<T: Real>(a: T, b: T) -> T? {
	let threshold: T = saddlePointShapeThreshold()
	guard a > threshold, b > T.zero, b.isFinite else { return nil }
	let half: T = 1 / T(2)
	let ratio: T = b / a
	let shiftedShape: T = a - half
	let logRatio: T = T.log(onePlus: ratio)
	let first: T = shiftedShape * logRatio
	let total: T = a + b
	let second: T = b * T.log(total)
	let remainders: T = stirlingRemainder(a) - stirlingRemainder(total)
	let powers: T = first + second
	let shifted: T = b - powers
	return shifted + remainders
}

/// `lnΓ(a) - lnΓ(a + b)` for any `a >= 3` and positive `b`: the Stirling form of ``logGammaDifferenceAtLargeShape(a:b:)`` with
/// ``stirlingRemainderAnywhere(_:)``, so a wide type has it from a shape of 3 and not only above its threshold (1,500 or so in
/// `RealDecimal128`, where the direct form's two log gammas are of size 1e4 and carry an absolute error of 1e-30). Above the
/// threshold every operation is that function's, in the same order; `nil` below 3.
///
/// - Parameters:
///   - a: The first shape, at least 3.
///   - b: The increment, positive and finite.
@usableFromInline
func logGammaDifferenceFromThree<T: Real>(a: T, b: T) -> T? {
	guard a >= T(3), b > T.zero, b.isFinite else { return nil }
	let half: T = 1 / T(2)
	let ratio: T = b / a
	let shiftedShape: T = a - half
	let logRatio: T = T.log(onePlus: ratio)
	let first: T = shiftedShape * logRatio
	let total: T = a + b
	let second: T = b * T.log(total)
	let remainders: T = stirlingRemainderAnywhere(a) - stirlingRemainderAnywhere(total)
	let powers: T = first + second
	let shifted: T = b - powers
	return shifted + remainders
}

/// `stirlerr(a)` for any `a >= 3`: ``stirlingRemainder(_:)`` above ``saddlePointShapeThreshold()``, and the shifted form below it.
@usableFromInline
func stirlingRemainderAnywhere<T: Real>(_ a: T) -> T {
	let threshold: T = saddlePointShapeThreshold()
	guard a > threshold else { return stirlingRemainderShifted(a) }
	return stirlingRemainder(a)
}

/// `stirlerr(a) = lnΓ(a + 1) - ((a + 1/2) ln a - a + (1/2) ln 2π)` for `a >= 3` below ``saddlePointShapeThreshold()``, to the type's
/// precision (the value is about `1/(12a)`).
///
/// Stirling's series at `a` is asymptotic and its first omitted term is not below `ε` until `a` is about 1,200 in
/// `RealDecimal128`. The series at 40 or more needs 13 terms for 2e-39 (`B₂ⱼ/(2j(2j - 1))` for `j` = 1 to 13), and the shift from `a`
/// to there is exact in the recurrence
///
/// `stirlerr(z) = stirlerr(z + 1) + g(z)`, `g(z) = (z + 1/2) ln(1 + 1/z) - 1 = u²/3 + u⁴/5 + u⁶/7 + ...` with `u = 1/(2z + 1)`,
///
/// where `g` is a sum of positive terms (`atanh(u)/u - 1`): no cancellation, though `g` is 1/(12 z²) and a direct `(z + 1/2) ln(1 +
/// 1/z) - 1` would lose all its digits to one. At most 37 shifts for `a` of 3.
@usableFromInline
func stirlingRemainderShifted<T: Real>(_ a: T) -> T {
	let target: T = 40
	var z: T = a
	var shifts: T = 0
	let one: T = 1
	while z < target {
		let u: T = one / (2 * z + one)
		let squared: T = u * u
		var term: T = squared
		var sum: T = 0
		for k in 1...60 {
			let piece: T = term / T(2 * k + 1)
			let next: T = sum + piece
			if next == sum { break }
			sum = next
			term *= squared
		}
		shifts += sum
		z += one
	}
	// Stirling's series at `z`, coefficients `B₂ⱼ/(2j(2j - 1))`, by Horner in `1/z²`.
	let numerators: [Int] = [1, -1, 1, -1, 1, -691, 1, -3617, 43867, -174611, 77683, -236364091, 657931]
	let denominators: [Int] = [12, 360, 1260, 1680, 1188, 360360, 156, 122400, 244188, 125400, 5796, 1506960, 300]
	let inverseSquare: T = one / (z * z)
	var accumulated: T = 0
	var index: Int = numerators.count - 1
	while index >= 0 {
		let coefficient: T = T(numerators[index]) / T(denominators[index])
		let scaled: T = accumulated * inverseSquare
		accumulated = coefficient + scaled
		index -= 1
	}
	let leading: T = accumulated / z
	return leading + shifts
}

/// The log of the beta density by Loader's binomial form for an argument held as two words, `x = upper` and `1 - x = lower`, from
/// `a - 1` and `b - 1` of 3 in any type; `nil` below that.
///
/// The form of ``logBetaDensityLargeShape(a:b:x:complement:belowThreshold:)`` takes the means `n x` and `n (1 - x)` of the two
/// binomial deviances as rounded products, and the deviance is a function of `k - n x`, a difference of two numbers of size `n`
/// that is itself of size `sqrt(n)` where the density is not negligible: one unit in the last place of `n x` (1e-10 at
/// `n` = 5.5e5) is a relative 1e-14 of that difference and twice that of the deviance, which is the whole error of an F distribution
/// function at (1e6, 1e5) degrees of freedom (5.8e-14). Here the means are exact products carried to two words.
func logBetaDensityLargeShapeWords<T: Real>(a: T, b: T, upper: DoubleWord<T>, lower: DoubleWord<T>, minimumShape floor: T = 3) -> T? {
	let one: T = 1
	let successes: T = a - one
	let failures: T = b - one
	guard successes > floor, failures > floor, upper.high > T.zero, lower.high > T.zero else { return nil }
	let trials: T = successes + failures
	let remainders: T = stirlingRemainderAnywhere(trials) - stirlingRemainderAnywhere(successes) - stirlingRemainderAnywhere(failures)
	let arithmetic = DoubleWordArithmetic<T>()
	let meanSuccesses = arithmetic.multiply(upper, trials)
	let meanFailures = arithmetic.multiply(lower, trials)
	let deviances: T = binomialDeviance(a: successes, mean: meanSuccesses) + binomialDeviance(a: failures, mean: meanFailures)
	let width: T = 2 * T.pi * successes * failures / trials
	let halfLog: T = T.log(width) / 2
	let afterRemainders: T = remainders - deviances
	let logMass: T = afterRemainders - halfLog
	return logMass + T.log(trials + one)
}

/// `a ln(a/x) + x - a` for `x` held as two words: the deviance, by the series in `(a - x)/(a + x)` out to `|a - x| < (a + x)/2` (a
/// quarter of the squared ratio per term, 60 terms at most in 34 digits), where ``binomialDeviance(a:x:)`` takes it only to a tenth.
///
/// Beyond a tenth the direct form sums `a ln(a/x)` and `x - a`, each of size `a`, to a deviance of size `(x - a)²/2a`, and at a shape
/// of 500 and eight deviations that is 1e-13 of the density.
func binomialDeviance<T: Real>(a: T, mean: DoubleWord<T>) -> T {
	let x: T = mean.high
	let sum: T = a + x
	let gap = DoubleWord<T>.exactDifference(a, x)
	let correction: T = gap.low - mean.low
	let difference: T = gap.high + correction
	let half: T = T(1) / T(2)
	guard abs(difference) < sum * half else {
		let ratio: T = a / x
		let logRatio: T = T.log(ratio)
		let scaled: T = a * logRatio
		return scaled + x - a
	}
	var v: T = difference / sum
	var s: T = difference * v
	guard abs(s) >= T.leastNormalMagnitude else { return s }
	var ej: T = 2 * a * v
	v = v * v
	for j in 1...1000 {
		ej *= v
		let next: T = s + ej / T(2 * j + 1)
		if next == s { return next }
		s = next
	}
	let ratio: T = a / x
	let logRatio: T = T.log(ratio)
	let scaled: T = a * logRatio
	return scaled + x - a
}

/// ``logBetaDensityLargeShape(a:b:x:complement:belowThreshold:)`` for a caller that has `x` exactly (a position the user gave) and,
/// optionally, `1 - x` more accurately than the subtraction: the argument is held as two words
/// (``logBetaDensityLargeShapeWords(a:b:upper:lower:minimumShape:)``), so the density is right to the type's precision and not to
/// `sqrt(n)` times it where it is far from the mode. Above the saddle-point threshold in any type, and from `a - 1` of 3 in a wide
/// one when `belowThreshold`; `nil` below that.
@usableFromInline
func logBetaDensityExact<T: Real>(a: T, b: T, x: T, complement: T?, belowThreshold: Bool) -> T? {
	let threshold: T = saddlePointShapeThreshold()
	let floor: T = belowThreshold && threshold > T(100) ? T(3) : threshold
	let words = betaArgumentWords(x: x, complement: complement)
	return logBetaDensityLargeShapeWords(a: a, b: b, upper: words.upper, lower: words.lower, minimumShape: floor)
}

/// The log of the F density `d₁^(d₁/2) d₂^(d₂/2) x^(d₁/2 - 1) / ((d₁ x + d₂)^((d₁+d₂)/2) B(d₁/2, d₂/2))` by Loader's form, for the beta
/// of `d₁ x/(d₁ x + d₂)` held as two words and the Jacobian `d₁ d₂/(d₁ x + d₂)²`; `nil` where the form does not apply (the shapes
/// as ``logBetaDensityExact(a:b:x:complement:belowThreshold:)``, or a product that overflows).
@usableFromInline
func logFisherDensityExact<T: Real>(df1: T, df2: T, x: T, belowThreshold: Bool) -> T? {
	let threshold: T = saddlePointShapeThreshold()
	let floor: T = belowThreshold && threshold > T(100) ? T(3) : threshold
	guard let words = fisherArgumentWords(scaledArgument: x, firstDegrees: df1, secondDegrees: df2, minimumShape: 0) else { return nil }
	let half1: T = df1 / 2
	let half2: T = df2 / 2
	guard let density = logBetaDensityLargeShapeWords(a: half1, b: half2, upper: words.upper, lower: words.lower, minimumShape: floor) else { return nil }
	// `d₁ x + d₂ = d₂ / (1 - x_beta)`: the logarithm of the second word of the pair.
	let ratio: T = words.lower.low / words.lower.high
	let logGap: T = T.log(words.lower.high) + T.log(onePlus: ratio)
	let logTotal: T = T.log(df2) - logGap
	let jacobian: T = T.log(df1) + T.log(df2) - 2 * logTotal
	return density + jacobian
}
