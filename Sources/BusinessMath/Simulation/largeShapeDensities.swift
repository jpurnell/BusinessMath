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
@usableFromInline
func logBetaDensityLargeShape<T: Real>(a: T, b: T, x: T, complement: T) -> T? {
	let threshold: T = saddlePointShapeThreshold()
	let one: T = 1
	let successes: T = a - one
	let failures: T = b - one
	guard successes > threshold, failures > threshold, x > T.zero, complement > T.zero else { return nil }
	let trials: T = successes + failures
	let remainders: T = stirlingRemainder(trials) - stirlingRemainder(successes) - stirlingRemainder(failures)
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
