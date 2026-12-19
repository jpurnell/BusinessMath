//
//  regularizedLowerIncompleteGamma.swift
//  BusinessMath
//
//  Promoted 2026-09-04 from a private function inside chiSquaredCDF.swift, where it
//  was computed correctly and reachable by nothing. It is the shared kernel under
//  the gamma, Erlang and chi-squared families, and — through its inverse — under
//  their quantiles too.
//

import Foundation
import Numerics

/// The regularized lower incomplete gamma function, P(a, x).
///
/// ```
/// P(a, x) = γ(a, x) / Γ(a)
/// ```
///
/// P is the CDF of a gamma distribution with shape `a` and unit scale, so it is a
/// probability: it rises monotonically from 0 at `x = 0` to 1 as `x → ∞`. Several
/// distributions are a change of variable away from it —
///
/// | Distribution | In terms of P |
/// |---|---|
/// | Gamma(shape *k*, scale *θ*) | `P(k, x/θ)` |
/// | Erlang(*k*, *β*) | `P(k, x/β)`, integer *k* |
/// | Chi-squared(*ν*) | `P(ν/2, x/2)` |
///
/// ## Method
///
/// Two representations, split where each converges quickly. The split is the standard
/// treatment for this function; the continued fraction is evaluated by the modified
/// Lentz recurrence (Lentz 1976; Thompson and Barnett 1986), whose `b`/`c`/`d`/`h`
/// are that method's own notation:
///
/// - **Series** for `x < a + 1`, summing `Γ(a)xⁿ/Γ(a+1+n)`.
/// - **Continued fraction** for `x ≥ a + 1`, evaluated by Lentz's algorithm on the
///   *upper* function Q(a, x) and returned as `1 - Q`.
///
/// Both stop when a term (series) or a Lentz factor (continued fraction) is within
/// `T.ulpOfOne` of converged, so the iteration runs to the precision of `T` and not to a
/// `Double`'s. Both are capped at a number of terms derived from the type and the shape
/// (`incompleteFunctionIterationBudget(shape:)`, which grows with `sqrt(a)`); the cap is a
/// backstop, not the expected path, and **reaching it returns `T.nan`**, never the last partial
/// sum. The series-or-fraction split at `x = a + 1` is the method of Numerical Recipes (§6.2,
/// `gser` and `gcf`); Boost's `gamma_p` chooses among more expansions, which this does not.
///
/// ## Accuracy
///
/// Agrees with `scipy.special.gammainc` to better than 1e-12 across shapes from 0.5
/// to 50 and both branches — see `SpecialFunctionsTests`. In `RealDecimal128` it agrees with
/// mpmath to about 30 digits (the prefactor `x^a e^-x / Γ(a)` is formed in log space, so its
/// error is that of `a log x - x - log Γ(a)`, a few units in the last place times the
/// magnitude of those terms); the measured table is in `project/plans/DECIMAL_READINESS.md`.
///
/// - Parameters:
///   - a: The shape parameter. Must be positive; a non-positive `a` returns `T.nan`
///     rather than a plausible-looking number.
///   - x: The upper limit of integration. Must be non-negative.
/// - Returns: P(a, x) in [0, 1], or `T.nan` for invalid input or if the expansion did not
///   converge within its cap.
///
/// ## See Also
/// - ``inverseRegularizedLowerIncompleteGamma(p:a:)``
/// - ``regularizedIncompleteBeta(x:a:b:)``
public func regularizedLowerIncompleteGamma<T: Real>(a: T, x: T) -> T {
	regularizedLowerIncompleteGamma(a: a, x: x, iterationLimit: nil)
}

/// P(a, x) with the iteration cap supplied, so that the failure path can be reached by a test
/// without a shape too large to compute. `nil` derives the cap from the type and the shape.
func regularizedLowerIncompleteGamma<T: Real>(a: T, x: T, iterationLimit: Int?) -> T {
	guard a > T.zero, !a.isNaN, a.isFinite else { return T.nan }
	// Both halves of this guard answer `nan`, and here that is right rather than the
	// one-guard-two-questions shape contract §4 forbids. This is the special function, whose
	// domain is the integral's: γ(a, x) is not defined for a negative upper limit, so "below
	// zero" and "unreadable" really are the same answer. The *distribution* built on it is a
	// different contract — ``gammaCDF(_:shape:scale:)`` owes 0 below its support and answers
	// it there, before calling this.
	guard x >= T.zero, !x.isNaN else { return T.nan }

	if x == T.zero { return T.zero }
	// `+infinity` only; a negative infinity failed the guard above. The whole mass lies below
	// it, so P is 1 — contract §3.6, an infinity kept rather than screened.
	if x.isInfinite { return T(1) }

	let limit: Int = iterationLimit ?? incompleteFunctionIterationBudget(shape: a)
	let branchPoint: T = a + T(1)
	if x < branchPoint {
		guard let lower = gammaSeries(a: a, x: x, maxIterations: limit) else { return T.nan }
		return lower
	}
	guard let upper = gammaContinuedFraction(a: a, x: x, maxIterations: limit) else { return T.nan }
	return T(1) - upper
}

/// P(a, y) for `y = x * inverseScale`, with `y` supplied by the caller and the product kept for the case where `y` is not exact.
///
/// A cumulative distribution function of a scaled gamma (a gamma, an Erlang, a chi-squared) evaluates `P(a, x / θ)`. Once
/// `y = x / θ` is smaller than the smallest normal number it has fewer than 53 significant bits: `y` is *rounded*, to a
/// subnormal or to zero, and `P` inherits the error as `a` times the relative rounding of `y`. The case that found it:
/// chi-squared with 0.0592 degrees of freedom at `x` = 77 units of 2^-1074 (3.8e-322) gave 2.99864e-10 for 2.99980e-10, a
/// relative error of 3.9e-4, and at `x` = one unit `x / 2` rounded to zero and the answer was 0 for 0.0242.
///
/// Below the smallest normal number the series has one term that matters:
/// `P(a, y) = y^a e^(-y) / Γ(a + 1) · (1 + y / (a + 1) + …)`, and `e^(-y)` and the sum's later terms differ from one by
/// at most `y`, under `T.leastNormalMagnitude` and so far below `T.ulpOfOne` (2.2e-308 against 2.2e-16 in `Double`, 1e-6143
/// against 1e-34 in `RealDecimal128`) that they are dropped without changing the answer in its last place. The power is then
/// formed from `x` and `inverseScale` separately, `x^a · (inverseScale^a / Γ(a + 1))`, so no rounded `y` enters.
///
/// - Parameters:
///   - a: The shape; positive and finite.
///   - x: The argument before scaling.
///   - scaled: `x` scaled the way the caller has always scaled it (`x / 2`, `x / scale`, `x * inverseScale`), used unchanged
///     whenever it is a normal number, so the answer there is bit-identical to calling ``regularizedLowerIncompleteGamma(a:x:)``.
///   - inverseScale: The factor that takes `x` to `scaled`.
/// - Returns: P(a, scaled), or `nan` where ``regularizedLowerIncompleteGamma(a:x:)`` would answer `nan`.
@usableFromInline
func regularizedLowerIncompleteGamma<T: Real>(a: T, x: T, scaled: T, inverseScale: T) -> T {
	guard a > T.zero, a.isFinite, x > T.zero, x.isFinite, inverseScale > T.zero, inverseScale.isFinite else {
		return regularizedLowerIncompleteGamma(a: a, x: scaled)
	}
	guard scaled < T.leastNormalMagnitude else { return regularizedLowerIncompleteGamma(a: a, x: scaled) }
	let power: T = T.pow(x, a)
	let logRate: T = T.log(inverseScale)
	let logGammaTerm: T = T.logGamma(a + T(1))
	let exponent: T = a * logRate - logGammaTerm
	let factor: T = T.exp(exponent)
	let product: T = power * factor
	if power > T.zero, factor > T.zero, product.isFinite { return product }
	// The power or the factor left the range of `T` although their product need not have (a large shape with a small
	// argument): the same value from one exponential of the summed logarithms.
	let logX: T = T.log(x)
	let logArgument: T = logX + logRate
	let logValue: T = a * logArgument - logGammaTerm
	return T.exp(logValue)
}

/// The regularized **upper** incomplete gamma function, Q(a, x) = 1 − P(a, x).
///
/// This is the survival function of a unit-scale gamma: the probability of exceeding
/// `x`. It is published alongside P rather than left to the caller to subtract,
/// because `1 - P(a, x)` is worthless in the far upper tail — when P is 1 − 1e-12,
/// the subtraction keeps three digits of a quantity that Q computes to full
/// precision. ``inverseRegularizedLowerIncompleteGamma(p:a:)`` depends on that
/// distinction to invert the upper tail at all.
///
/// The branch is the mirror of P's: continued fraction where it converges quickly,
/// series subtracted from one where it does not.
///
/// - Parameters:
///   - a: The shape parameter. Must be positive.
///   - x: The lower limit of integration. Must be non-negative.
/// - Returns: Q(a, x) in [0, 1], or `T.nan` for invalid input or if the expansion did not
///   converge within its cap.
///
/// ## See Also
/// - ``regularizedLowerIncompleteGamma(a:x:)``
public func regularizedUpperIncompleteGamma<T: Real>(a: T, x: T) -> T {
	regularizedUpperIncompleteGamma(a: a, x: x, iterationLimit: nil)
}

/// Q(a, x) with the iteration cap supplied; see `regularizedLowerIncompleteGamma(a:x:iterationLimit:)`.
func regularizedUpperIncompleteGamma<T: Real>(a: T, x: T, iterationLimit: Int?) -> T {
	guard a > T.zero, !a.isNaN, a.isFinite else { return T.nan }
	guard x >= T.zero, !x.isNaN else { return T.nan }

	if x == T.zero { return T(1) }
	if x.isInfinite { return T.zero }

	let limit: Int = iterationLimit ?? incompleteFunctionIterationBudget(shape: a)
	let branchPoint: T = a + T(1)
	if x < branchPoint {
		guard let lower = gammaSeries(a: a, x: x, maxIterations: limit) else { return T.nan }
		return T(1) - lower
	}
	guard let upper = gammaContinuedFraction(a: a, x: x, maxIterations: limit) else { return T.nan }
	return upper
}

/// Series expansion of P(a, x), used where `x < a + 1`.
///
/// ```
/// P(a, x) = e^(-x) · x^a / Γ(a) · Σ_{n≥0} xⁿ / (a(a+1)…(a+n))
/// ```
///
/// The prefactor is formed in log space so that a large `a` cannot overflow `x^a`
/// before the division by `Γ(a)` brings it back into range.
///
/// - Returns: P(a, x), or `nil` if the series has not converged within the iteration cap.
private func gammaSeries<T: Real>(a: T, x: T, maxIterations: Int) -> T? {
	let epsilon: T = T.ulpOfOne

	var sum: T = T(1) / a
	var term: T = T(1) / a

	var converged = false
	for n in 1...maxIterations {
		let denominator: T = a + T(n)
		term *= x / denominator
		sum += term
		let magnitude: T = abs(sum) * epsilon
		if abs(term) < magnitude {
			converged = true
			break
		}
	}
	guard converged else { return nil }

	let logPower: T = a * T.log(x)
	let logPrefix: T = logPower - x - T.logGamma(a)
	return sum * T.exp(logPrefix)
}

/// Continued fraction for the regularized *upper* incomplete gamma, Q(a, x) = 1 - P(a, x),
/// used where `x ≥ a + 1`. Evaluated by Lentz's algorithm.
///
/// - Returns: Q(a, x), or `nil` if the fraction has not converged within the iteration cap.
private func gammaContinuedFraction<T: Real>(a: T, x: T, maxIterations: Int) -> T? {
	let epsilon: T = T.ulpOfOne
	let tiny: T = T.ulpOfOne * T.ulpOfOne

	// The prefix `x^a e^(-x) / Γ(a)` multiplies a fraction `h` that is at most one for `x ≥ a + 1`. Below the smallest
	// subnormal number (the normal minimum times two epsilons) the product is zero whatever `h` is, and the fraction need
	// not be iterated: for `x` above half of `T.greatestFiniteMagnitude` its first term `1/(x + 1 - a)` is itself subnormal,
	// so the recurrence loses its digits, does not reach `epsilon` and the answer was `nan` where the tail is 0.
	let smallestExponent: T = T.log(T.leastNormalMagnitude) + 2 * T.log(epsilon)
	let earlyPower: T = a * T.log(x)
	let earlyPrefix: T = earlyPower - x - T.logGamma(a)
	if earlyPrefix < smallestExponent { return T.zero }

	var b: T = x + T(1) - a
	var c: T = T(1) / tiny
	var d: T = T(1) / b
	var h: T = d
	var converged = false

	for i in 1...maxIterations {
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

		let deviation: T = delta - T(1)
		if abs(deviation) < epsilon {
			converged = true
			break
		}
	}
	guard converged else { return nil }

	let logPower: T = a * T.log(x)
	let logPrefix: T = logPower - x - T.logGamma(a)
	return T.exp(logPrefix) * h
}
