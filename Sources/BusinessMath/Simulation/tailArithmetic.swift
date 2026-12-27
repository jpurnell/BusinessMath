//
//  tailArithmetic.swift
//  BusinessMath
//

import Foundation
import Numerics

/// `log(1 - exp(t))` for `t < 0`, without forming the `1 - exp(t)` that cancels.
///
/// For `t` close to zero `exp(t)` is within an ulp of one and the subtraction keeps almost nothing, so the logarithm is
/// taken of `-expm1(t)`, which has full relative precision there. For `t` below `-ln 2` the exponential is small and
/// `log1p(-exp(t))` is the accurate form. The switch is the one Mächler's note on `log1mexp` derives.
///
/// - Parameter t: A negative number. Zero gives `-infinity` and a positive number gives `nan`, as the logarithm of a
///   non-positive number does.
@usableFromInline
func logOneMinusExp<T: Real>(_ t: T) -> T {
	let two: T = 2
	let cutoff: T = -T.log(two)
	if t > cutoff {
		let difference: T = -T.expMinusOne(t)
		return T.log(difference)
	}
	let exponential: T = T.exp(t)
	return T.log(onePlus: -exponential)
}

/// `log(first * second)` for positive factors, from the product when the product is a normal number and from the sum of the
/// logarithms when it is not.
///
/// A product (or quotient: pass the reciprocal) below `T.leastNormalMagnitude` has fewer than `T.significandBitCount + 1`
/// significant bits, so it is rounded, to a subnormal or to zero, and every power of it inherits the rounding as that power
/// times a relative error of up to one half. `log(first) + log(second)` has an error of an epsilon of the *sum*, which is the
/// size of the logarithms (at most 745 in `Double`), and no rounding of the product. Above the normal range the product's own
/// logarithm is the better one (no cancellation between two large logarithms), so it is kept, bit for bit.
///
/// - Parameters:
///   - first: A positive factor.
///   - second: A positive factor.
///   - product: `first * second`, formed by the caller exactly as it always was.
/// - Returns: The logarithm of the true product, `-infinity` where `product` is zero and a factor is not positive.
@usableFromInline
func logOfScaledProduct<T: Real>(_ first: T, _ second: T, product: T) -> T {
	guard product < T.leastNormalMagnitude, first > T.zero, second > T.zero else { return T.log(product) }
	let firstLog: T = T.log(first)
	let secondLog: T = T.log(second)
	return firstLog + secondLog
}

/// `base^exponent` for a `base` that `logOfScaledProduct(_:_:product:)` read: `pow(base, exponent)` when `base` is a normal
/// number, and `exp(exponent * logBase)` from the logarithm of the unrounded value when it is not.
///
/// - Parameters:
///   - base: The rounded product the caller has.
///   - logBase: The logarithm of the unrounded product, from `logOfScaledProduct(_:_:product:)`.
///   - exponent: The power.
@usableFromInline
func powerOfScaledProduct<T: Real>(_ base: T, logBase: T, exponent: T) -> T {
	guard base < T.leastNormalMagnitude, logBase.isFinite else { return T.pow(base, exponent) }
	let logPower: T = exponent * logBase
	return T.exp(logPower)
}

/// `log(numerator / denominator)` for positive operands, from the quotient when it is a normal number and from the difference
/// of the logarithms when it is not. The quotient case of `logOfScaledProduct(_:_:product:)`, for a divisor the caller has
/// not inverted.
///
/// - Parameters:
///   - numerator: A positive number.
///   - denominator: A positive number.
///   - quotient: `numerator / denominator`, formed by the caller exactly as it always was.
@usableFromInline
func logOfScaledQuotient<T: Real>(_ numerator: T, _ denominator: T, quotient: T) -> T {
	guard quotient < T.leastNormalMagnitude, numerator > T.zero, denominator > T.zero else { return T.log(quotient) }
	let numeratorLog: T = T.log(numerator)
	let denominatorLog: T = T.log(denominator)
	return numeratorLog - denominatorLog
}

/// The regularized incomplete beta `I_x(a, b)` for an argument below the smallest normal number, from the logarithm of the
/// argument rather than the argument.
///
/// For `x` under `T.leastNormalMagnitude` the series `I_x(a, b) = x^a / (a B(a, b)) · (1 + a(1 - b)x / (a + 1) + …)` has one
/// term that matters: the next differs from one by at most `a |1 - b| x / (a + 1)`, under `x` times a shape, which is far below
/// `T.ulpOfOne` (2.2e-308 against 2.2e-16 in `Double`). The value is `exp(a · log x + log Γ(a + b) - log Γ(a + 1) - log Γ(b))`.
///
/// It exists because the argument of the incomplete beta is itself a quotient (`d₁f / (d₁f + d₂)`, `y / (1 + y)`) and a
/// quotient that small has been rounded to a subnormal or to zero before the beta sees it: the F distribution's cdf at
/// `f` of one unit (5e-324) with (1, 2) degrees of freedom was 0 for 1.57e-162.
///
/// - Parameters:
///   - a: The first shape; positive and finite.
///   - b: The second shape; positive and finite.
///   - logArgument: The logarithm of the unrounded argument, which must be below `log(T.leastNormalMagnitude)`.
/// - Returns: `I_x(a, b)`.
@usableFromInline
@_specialize(where T == Double)
func regularizedIncompleteBetaBelowNormal<T: Real>(a: T, b: T, logArgument: T) -> T {
	let sum: T = a + b
	let logLeading: T = a * logArgument
	let gammaSum: T = T.logGamma(sum)
	let gammaA: T = T.logGamma(a + T(1))
	let gammaB: T = T.logGamma(b)
	let afterSum: T = logLeading + gammaSum
	let afterA: T = afterSum - gammaA
	let logValue: T = afterA - gammaB
	return T.exp(logValue)
}
