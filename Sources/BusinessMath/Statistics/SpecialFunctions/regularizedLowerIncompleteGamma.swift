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
@_specialize(exported: true, where T == Double)
public func regularizedLowerIncompleteGamma<T: Real>(a: T, x: T) -> T {
	regularizedLowerIncompleteGamma(a: a, x: x, iterationLimit: nil)
}

/// P(a, x) with the iteration cap supplied, so that the failure path can be reached by a test
/// without a shape too large to compute. `nil` derives the cap from the type and the shape.
@_specialize(where T == Double)
func regularizedLowerIncompleteGamma<T: Real>(a: T, x: T, iterationLimit: Int?) -> T {
	regularizedLowerIncompleteGamma(a: a, x: x, iterationLimit: iterationLimit, logGammaOfShape: nil)
}

/// P(a, x) where the caller already holds `T.logGamma(a)`, so an iteration that evaluates P at many `x` for one shape
/// forms it once.
///
/// The value is exactly the one ``regularizedLowerIncompleteGamma(a:x:)`` returns: `logGammaPrefix` uses the supplied number
/// where it would have computed `T.logGamma(a)`, in the same expression, so every floating-point operation is unchanged.
///
/// - Parameters:
///   - logGammaOfShape: `T.logGamma(a)`, or `nil` to have it computed.
@_specialize(where T == Double)
func regularizedLowerIncompleteGamma<T: Real>(
	a: T, x: T, iterationLimit: Int?, logGammaOfShape: T?, preparedShape: GammaStepTermShape<T>? = nil
) -> T {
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

	guard let parts = incompleteGammaParts(a: a, x: x, iterationLimit: iterationLimit, preparedShape: preparedShape) else { return T.nan }
	return parts.lower
}

/// P(a, x) and Q(a, x) together, each formed without a subtraction where it is the small one: the step term
/// ``incompleteGammaStepTermScaled(shape:argument:arithmetic:)`` times the series (below `a + 1`) or the continued fraction (above),
/// both summed in two words; `nil` where the expansion has not converged within its cap. The product is carried with its exponent
/// apart and rounded once, so a result under the smallest normal number is the correctly rounded subnormal.
///
/// Until 2026-12-24 the prefactor `x^a e^(-x) / Γ(a)` was the exponential of a logarithm (`a ln x - x - lnΓ(a)` below the
/// saddle-point threshold, a one-word deviance above it) and the expansions were summed in one word. On `centralIncomplete.json`
/// that measured up to 6,891 units in the last place in `Double` (`Q(5000, 7828.4375)`) and 60,767 in `RealDecimal128`
/// (`P(693.5, 2^-16)`).
@_specialize(where T == Double)
func incompleteGammaParts<T: Real>(
	a: T, x: T, iterationLimit: Int?, preparedShape: GammaStepTermShape<T>? = nil
) -> (lower: T, upper: T)? {
	let arithmetic = DoubleWordArithmetic<T>()
	let factor = arithmetic.recurrenceFactor(DoubleWord(high: x, low: 0))
	guard let expansion = incompleteGammaOverStepTerm(
		a: a, x: factor, arithmetic: arithmetic, iterationLimit: iterationLimit, oneWordTail: true) else {
		return nil
	}
	// The parts of the step term that depend on the shape alone, where the caller holds them (a solver, whose every evaluation
	// is at one shape): the same term, without forming them again.
	let prepared: ScaledWord<T>? = preparedShape.flatMap {
		incompleteGammaStepTermScaled(prepared: $0, argument: factor.word, arithmetic: arithmetic)
	}
	let term = prepared ?? walkGammaStepTerm(shape: a, argument: factor.word, arithmetic: arithmetic)
	switch expansion {
	case .lower(let ratio):
		let lower = arithmetic.multiply(term, ratio)
		let lowerValue: T = arithmetic.collapsed(lower)
		let upperValue: T = arithmetic.collapsed(arithmetic.complement(lower))
		// The one-word tail leaves the series within `ε / 128` of itself, which is `ε / 16` of the complement only while the
		// complement is at least an eighth of `P`. Below that the series is summed again, all of it in two words.
		if upperValue * T(8) < lowerValue {
			guard let exact = incompleteGammaOverStepTerm(a: a, x: factor, arithmetic: arithmetic, iterationLimit: iterationLimit),
				case .lower(let exactRatio) = exact else { return nil }
			let exactLower = arithmetic.multiply(term, exactRatio)
			return (arithmetic.collapsed(exactLower), arithmetic.collapsed(arithmetic.complement(exactLower)))
		}
		return (lowerValue, upperValue)
	case .upper(let ratio):
		let upper = arithmetic.multiply(term, ratio)
		return (arithmetic.collapsed(arithmetic.complement(upper)), arithmetic.collapsed(upper))
	}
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
@_specialize(where T == Double)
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
@_specialize(exported: true, where T == Double)
public func regularizedUpperIncompleteGamma<T: Real>(a: T, x: T) -> T {
	regularizedUpperIncompleteGamma(a: a, x: x, iterationLimit: nil)
}

/// Q(a, x) with the iteration cap supplied; see `regularizedLowerIncompleteGamma(a:x:iterationLimit:)`.
@_specialize(where T == Double)
func regularizedUpperIncompleteGamma<T: Real>(a: T, x: T, iterationLimit: Int?) -> T {
	regularizedUpperIncompleteGamma(a: a, x: x, iterationLimit: iterationLimit, logGammaOfShape: nil)
}

/// Q(a, x) where the caller already holds `T.logGamma(a)`; see
/// `regularizedLowerIncompleteGamma(a:x:iterationLimit:logGammaOfShape:)`.
@_specialize(where T == Double)
func regularizedUpperIncompleteGamma<T: Real>(
	a: T, x: T, iterationLimit: Int?, logGammaOfShape: T?, preparedShape: GammaStepTermShape<T>? = nil
) -> T {
	guard a > T.zero, !a.isNaN, a.isFinite else { return T.nan }
	guard x >= T.zero, !x.isNaN else { return T.nan }

	if x == T.zero { return T(1) }
	if x.isInfinite { return T.zero }

	guard let parts = incompleteGammaParts(a: a, x: x, iterationLimit: iterationLimit, preparedShape: preparedShape) else { return T.nan }
	return parts.upper
}

/// `Σ_{n≥0} xⁿ / (a(a+1)…(a+n))`, the series of P(a, x) without its prefactor `x^a e^(-x) / Γ(a)`; `nil` if it has not converged
/// within the iteration cap.
private func gammaSeriesSum<T: Real>(a: T, x: T, maxIterations: Int) -> T? {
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
	return sum
}

/// The incomplete gamma as a multiple of the step term `t(a) = x^a e^(-x) / Γ(a + 1)` of its recurrence
/// `P(a, x) = P(a + 1, x) + t(a)`.
///
/// `P(a, x) = t(a) · a Σ` for the series and `Q(a, x) = t(a) · a h` for the continued fraction, because the prefactor both share,
/// `x^a e^(-x) / Γ(a)`, is `a t(a)`. A caller that has `t(a)` to better accuracy than the prefactor's logarithm gives (the
/// non-central chi-squared's mixture, which forms it by multiplications from where its logarithm is of order one) takes the
/// incomplete gamma from this: below the saddle-point threshold the prefactor is `exp(a ln x - x - lnΓ(a))`, three numbers of
/// size `a ln a`, which cost that mixture 1,447 units in the last place of `RealDecimal128` at a shape of 693.
enum IncompleteGammaOverStepTerm<Value> {
	/// `P(a, x) / t(a)`, where the series is the expansion (`x < a + 1`).
	case lower(Value)
	/// `Q(a, x) / t(a)`, where the continued fraction is.
	case upper(Value)
}

/// The expansion of the incomplete gamma at `(a, x)` without its prefactor: see ``IncompleteGammaOverStepTerm``. The split, the
/// stopping rules and the iteration cap are those of ``regularizedLowerIncompleteGamma(a:x:)``; `nil` where that answers `nan`
/// (an expansion that has not converged) or for arguments outside `a > 0`, `0 < x < ∞`.
@_specialize(where T == Double)
func incompleteGammaOverStepTerm<T: Real>(a: T, x: T, iterationLimit: Int? = nil) -> IncompleteGammaOverStepTerm<T>? {
	guard a > T.zero, a.isFinite, x > T.zero, x.isFinite else { return nil }
	let limit: Int = iterationLimit ?? incompleteFunctionIterationBudget(shape: a)
	let branchPoint: T = a + T(1)
	if x < branchPoint {
		guard let sum = gammaSeriesSum(a: a, x: x, maxIterations: limit) else { return nil }
		return .lower(a * sum)
	}
	// As in the continued fraction of Q itself: where the prefactor is below the smallest subnormal number the tail is zero, and the
	// fraction (which for an `x` near the largest finite number does not converge) is not iterated.
	let epsilon: T = T.ulpOfOne
	let smallestExponent: T = T.log(T.leastNormalMagnitude) + 2 * T.log(epsilon)
	let prefix: T = logGammaPrefix(a: a, x: x, logGammaOfShape: nil)
	if prefix < smallestExponent { return .upper(T.zero) }
	guard let fraction = gammaContinuedFractionFactor(a: a, x: x, maxIterations: limit) else { return nil }
	return .upper(a * fraction)
}

/// The continued fraction of Q(a, x) without its prefactor `x^a e^(-x) / Γ(a)`, by Lentz's algorithm; `nil` if it has not converged
/// within the iteration cap.
private func gammaContinuedFractionFactor<T: Real>(a: T, x: T, maxIterations: Int) -> T? {
	let epsilon: T = T.ulpOfOne
	let tiny: T = T.ulpOfOne * T.ulpOfOne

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
	return h
}

/// The shape above which the saddle-point forms (``logGammaPrefix(a:x:)``, the beta and Student *t* densities of
/// `largeShapeDensities.swift`) replace the direct sums of log gamma functions: `1.2 (1/ε)^(1/11)`, 32 in `Double` and about 1,200 in
/// `RealDecimal128`. Above it the first omitted term of Stirling's series, `691/(360360 a^11)`, is below `T.ulpOfOne`.
@usableFromInline
func saddlePointShapeThreshold<T: Real>() -> T {
	let one: T = 1
	let reciprocalEpsilon: T = one / T.ulpOfOne
	let exponent: T = one / T(11)
	let root: T = T.pow(reciprocalEpsilon, exponent)
	let factor: T = T(6) / T(5)
	return factor * root
}

/// `stirlerr(a) = lnΓ(a + 1) - ((a + 1/2) ln a - a + (1/2) ln 2π)` for `a` above ``saddlePointShapeThreshold()``:
/// `1/(12a) - 1/(360a³) + 1/(1260a⁵) - 1/(1680a⁷) + 1/(1188a⁹)`.
@usableFromInline
@_specialize(where T == Double)
func stirlingRemainder<T: Real>(_ a: T) -> T {
	let one: T = 1
	let squared: T = a * a
	let fifth: T = one / T(1188)
	let fourth: T = (one / T(1680)) - fifth / squared
	let third: T = (one / T(1260)) - fourth / squared
	let second: T = (one / T(360)) - third / squared
	let inner: T = (one / T(12)) - second / squared
	return inner / a
}

/// `log(x^a e^(-x) / Γ(a))`, the prefix of both the series and the continued fraction.
///
/// Written `a ln x - x - lnΓ(a)` it is three numbers of size `a ln a` (3e5 at `a` = 15,000, 5e5 at 50,000) whose sum is of
/// order one, so each carries a rounding error of `a ln a · ε` into the exponent and the incomplete gamma has a relative error of
/// that size: 2.0e-11 at `a` = 15,000 and 3.9e-11 at 50,000 in `Double`, measured by `LargeShapeGammaTests` (the 10.03 digits of
/// the chi-squared cdf at 1000 <= df < 1e5 in the seeded sweep).
///
/// For a large `a` Loader's saddle-point form is used instead (Loader 2000, "Fast and accurate computation of binomial
/// probabilities"): `x^a e^(-x) / Γ(a + 1) = exp(-stirlerr(a) - bd0(a, x)) / √(2π a)`, with `Γ(a) = Γ(a + 1) / a`. Both
/// `stirlerr(a)` (the Stirling remainder, about `1/(12a)`) and `bd0(a, x) = a ln(a/x) + x - a` (the deviance, of order
/// `(x - a)²/(2a)`) are small where the answer is not negligible, and `bd0` is summed as a series in `(a - x)/(a + x)` close to
/// the mean, where the direct form cancels.
///
/// The form is used only where its Stirling series, truncated after the `1/a^9` term, is accurate to below `T.ulpOfOne`: the
/// first omitted term is `691/(360360 a^11)`, so `a` above `1.2 (1/ε)^(1/11)` (32 in `Double`, about 1,200 in `RealDecimal128`).
/// Below that the original expression is returned unchanged, bit for bit.
@usableFromInline
@_specialize(where T == Double)
func logGammaPrefix<T: Real>(a: T, x: T) -> T {
	logGammaPrefix(a: a, x: x, logGammaOfShape: nil)
}

/// `logGammaPrefix(a:x:)` where `T.logGamma(a)` is already known to the caller (the unit-scale gamma's solver holds it for the
/// whole iteration). Below the saddle-point threshold the supplied number replaces the call in the same expression, so the
/// result is bit-identical; above it the number is not used.
@usableFromInline
@_specialize(where T == Double)
func logGammaPrefix<T: Real>(a: T, x: T, logGammaOfShape: T?) -> T {
	let threshold: T = saddlePointShapeThreshold()
	guard a > threshold, x > T.zero, x.isFinite else {
		let logPower: T = a * T.log(x)
		let logGammaA: T = logGammaOfShape ?? T.logGamma(a)
		return logPower - x - logGammaA
	}
	let stirling: T = stirlingRemainder(a)
	let deviance: T = binomialDeviance(a: a, x: x)
	let twoPiA: T = 2 * T.pi * a
	let halfLog: T = T.log(twoPiA) / 2
	let logA: T = T.log(a)
	// log(x^a e^-x / Γ(a)) = log a + log(x^a e^-x / Γ(a + 1)), because Γ(a + 1) = a Γ(a).
	let afterDeviance: T = logA - stirling
	let afterRoot: T = afterDeviance - halfLog
	return afterRoot - deviance
}

/// `a ln(a/x) + x - a`, the deviance that `logGammaPrefix(a:x:)` needs, without the cancellation of its three terms near `x = a`.
@usableFromInline
@_specialize(where T == Double)
func binomialDeviance<T: Real>(a: T, x: T) -> T {
	let sum: T = a + x
	let difference: T = a - x
	let tenth: T = sum / T(10)
	guard abs(difference) < tenth else {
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
	// The series terms fall by `v²` (under 1/121) each; a bound of 1000 is far beyond the count that reaches `ulpOfOne`.
	for j in 1...1000 {
		ej *= v
		let next: T = s + ej / T(2 * j + 1)
		if next == s { return next }
		s = next
	}
	// Not converged: the direct form, whose error here is the cancellation the series avoids but is not wrong.
	let ratio: T = a / x
	let logRatio: T = T.log(ratio)
	let scaled: T = a * logRatio
	return scaled + x - a
}

/// ``incompleteGammaOverStepTerm(a:x:)`` for an argument held as two words, with the series and the continued fraction summed in
/// two words.
///
/// In one word both expansions carry the rounding of a thousand or more operations at a large shape, and each stops when a term
/// or a Lentz factor is within `ε`, with what it has not summed still to come. Where the mixture's window is narrow the central
/// cdf at its top is most of the answer and takes all of that: the non-central chi-squared at `(21629.3125, 20000, 1000)`, whose
/// top is the continued fraction at a shape of 10,807, measured 60 units in the last place of `RealDecimal128` with the one-word
/// expansion and 13 with this one, nothing else changed (2026-12-23). Here both run until a term or a Lentz factor is within
/// `ε^(3/2)`, so the result is right to about `ε` of the term it multiplies. Where `x` cannot be split
/// (``DoubleWordArithmetic/canSplitWithReciprocal(_:)``) the one-word expansion answers.
///
/// **The series' tail in one word (`oneWordTail`).** The series' terms are `t_n = t_(n-1) x / (a + n)`, positive, with ratios
/// `r_n = x / (a + n) < 1` that fall with `n` (the series is taken only below `a + 1`). From the term `t_m` on, the terms may be
/// carried in one word and added to the two-word sum, and the sum is then off by at most `S ε / 128` (`S` the sum, `ε` the
/// type's `ulpOfOne`), provided the switch is made only where `336 r t_m <= S_m (1 - r)²` for `r = x / (a + m + 1)`:
///
/// - One step in one word, `τ_k = fl(fl(τ_(k-1) x_h) / fl(a + k))`, has four roundings of at most `ε / 2` each (the product, the
///   sum `a + k`, the quotient, and `x_h` for the two words of `x`), and the first term `τ_m` is the leading word of `t_m`, one
///   more. So `τ_(m+j) = t_(m+j) (1 + θ_j)` with `|θ_j| <= (1 + ε/2)^(4j + 1) - 1 <= 1.01 (4j + 1) ε / 2` for every `j` up to
///   the iteration budget (`(4j + 1) ε / 2` is under 1/100 until `j` is `1 / (200 ε)`, 2e13 in `Double`).
/// - `t_(m+j) <= t_m r^j`, because the ratios fall. So the tail's error is at most
///   `1.01 (ε / 2) t_m Σ_(j>=1) (4j + 1) r^j = 1.01 (ε / 2) t_m (4 r / (1 - r)² + r / (1 - r)) <= 2.525 ε t_m r / (1 - r)²`.
/// - With `336 r t_m <= S_m (1 - r)²` that is at most `S_m ε / 133`, and `S_m <= S`. The 4% between 133 and 128 covers the
///   rounding of the test itself (three one-word operations) and of adding each one-word term into the two-word sum (`ε²` each).
///
/// A caller that also takes the complement `1 - P` must not take it where `1 - P < P / 8`: there the same absolute error is more
/// than `ε / 16` of the complement. ``incompleteGammaParts(a:x:iterationLimit:)`` checks that and sums again in two words.
func incompleteGammaOverStepTerm<T: Real>(
	a: T, x factor: RecurrenceFactor<T>, arithmetic: DoubleWordArithmetic<T>, iterationLimit: Int? = nil, oneWordTail: Bool = false
) -> IncompleteGammaOverStepTerm<DoubleWord<T>>? {
	let x: T = factor.word.high
	guard a > T.zero, a.isFinite, x > T.zero, x.isFinite else { return nil }
	guard factor.twoWords, arithmetic.canSplitWithReciprocal(a) else {
		guard let single = incompleteGammaOverStepTerm(a: a, x: x, iterationLimit: iterationLimit) else { return nil }
		switch single {
		case .lower(let ratio): return .lower(DoubleWord(high: ratio, low: 0))
		case .upper(let ratio): return .upper(DoubleWord(high: ratio, low: 0))
		}
	}
	let limit: Int = iterationLimit ?? incompleteFunctionIterationBudget(shape: a)
	let epsilon: T = T.ulpOfOne
	let tolerance: T = epsilon * T.sqrt(epsilon)
	let one = DoubleWord<T>(high: 1, low: 0)
	let branchPoint: T = a + T(1)
	if x < branchPoint {
		// P(a, x) / t(a) = 1 + x/(a + 1) + x²/((a + 1)(a + 2)) + …
		var term = one
		var sum = one
		for n in 1...limit {
			// `a + n` as two words: rounded to one it is half a unit in the last place of every term from here on, for a shape
			// that is not a whole number of small binary fractions, and that is the sum's error. Harmless in `P`, and 72 times
			// itself in `Q = 1 - P` at `P` = 0.986: 22 units in the last place in `Double` at a shape of 0.055 (measured
			// 2026-12-25 on the drawn shapes of `hoistedConstantDraws.json`).
			let divisor = DoubleWord<T>.exactSum(a, T(n))
			term = arithmetic.divide(arithmetic.multiply(term, factor.word), divisor)
			sum = arithmetic.add(sum, term)
			if term.high < sum.high * tolerance { return .lower(sum) }
			guard oneWordTail, n < limit else { continue }
			// 336 r t_m <= S_m (1 - r)², with r the next ratio: see "The series' tail in one word" above.
			let ratio: T = x / (a + T(n + 1))
			let gap: T = T(1) - ratio
			let weighed: T = T(336) * ratio * term.high
			let allowance: T = sum.high * gap * gap
			guard gap > T.zero, weighed <= allowance else { continue }
			var tail: T = term.high
			for k in (n + 1)...limit {
				tail = tail * x / (a + T(k))
				sum = arithmetic.add(sum, tail)
				if tail < sum.high * tolerance { return .lower(sum) }
			}
			return nil
		}
		return nil
	}
	let smallestExponent: T = T.log(T.leastNormalMagnitude) + 2 * T.log(epsilon)
	let prefix: T = logGammaPrefix(a: a, x: x, logGammaOfShape: nil)
	if prefix < smallestExponent { return .upper(DoubleWord(high: 0, low: 0)) }
	if oneWordTail, factor.word.low == T.zero,
		let mixed = gammaContinuedFractionMixed(a: a, x: x, arithmetic: arithmetic, limit: limit) {
		return .upper(arithmetic.multiply(mixed, a))
	}
	// Q(a, x) / t(a) = a h, with h the continued fraction of Q by Lentz's algorithm, as in ``regularizedUpperIncompleteGamma(a:x:)``.
	let tinyValue: T = epsilon * epsilon
	let tiny = DoubleWord<T>(high: tinyValue, low: 0)
	var b = arithmetic.add(arithmetic.add(factor.word, T(1)), -a)
	var c = DoubleWord<T>(high: 1 / tinyValue, low: 0)
	var d = arithmetic.reciprocal(b)
	var h = d
	for i in 1...limit {
		let count: T = T(i)
		// -i (i - a) = i (a - i), with `a - i` two words.
		let numerator = arithmetic.multiply(DoubleWord<T>.exactDifference(a, count), count)
		b = arithmetic.add(b, T(2))
		d = arithmetic.add(arithmetic.multiply(numerator, d), b)
		if abs(d.high) < tinyValue { d = tiny }
		c = arithmetic.add(b, arithmetic.divide(numerator, c))
		if abs(c.high) < tinyValue { c = tiny }
		d = arithmetic.reciprocal(d)
		let delta = arithmetic.multiply(d, c)
		h = arithmetic.multiply(h, delta)
		let deviation: T = (delta.high - 1) + delta.low
		if abs(deviation) < tolerance { return .upper(arithmetic.multiply(h, a)) }
	}
	return nil
}

/// The incomplete gamma's continued fraction `h = 1 / f_0` for `x >= a + 1`, evaluated from its tail with all but its outermost
/// levels in one word; `nil` where the number of levels its bounds ask for is past `limit` (the caller's two-word Lentz
/// evaluation then answers).
///
/// `f_i = b_i + a_(i+1) / f_(i+1)` with `b_i = x + 2i + 1 - a` and `a_i = i (a - i)`, the fraction of
/// ``regularizedUpperIncompleteGamma(a:x:)``. What the evaluation relies on, each proved here:
///
/// 1. **Every level is positive.** `b_i >= 2i + 2 > 0` because `x >= a + 1`. For `i + 1 <= a` the numerator is not negative,
///    so `f_i >= b_i`. For `i + 1 > a`, if `f_(i+1) >= x + i + 1` then `(i + 1) / f_(i+1) < 1` and
///    `f_i >= b_i - (i + 1 - a) = x + i`. The truncated tail starts at `f_N = b_N >= x + N`, so by induction
///    `f_i >= x + i` for every `i >= a - 1`.
/// 2. **A level damps the error below it.** A relative error `e` in `f_(i+1)` is a relative `ρ_i e` in `f_i`, with
///    `ρ_i = |a_(i+1)| / (f_(i+1) f_i)`. For `i + 1 <= a` that is `(f_i - b_i) / f_i < 1`. For `i + 1 > a` it is at most
///    `ρ̄_i = (i + 1)(i + 1 - a) / ((x + i + 1)(x + i))`, by 1, and both factors of that are under one (`1 - a < x`).
/// 3. **Truncation.** Stopping at `N` replaces the true `f_N` by `b_N`, off by `|a_(N+1)| / f_(N+1) <= N + 1 - a < x + N`: a
///    relative error under one, which reaches `f_0` multiplied by `ρ_0 ρ_1 … ρ_(N-1) <= ρ̄_0 … ρ̄_(N-1)` (where `i + 1 <= a`, `ρ̄_i` is
///    `a_(i+1)` over `b_i` times the lower bound of `f_(i+1)` from 1, or one if that is less). `N` is the first count at which that product,
///    rounded upwards, is under `ε^(3/2)`, the two-word evaluation's own tolerance.
/// 4. **One word below level `K`.** One level in one word has local relative error at most `4.1 ε`: `b_i` is two roundings and
///    `b_i / f_i <= 1 + ρ_i`, the quotient is three (the two of `a_(i+1)` and the division) times `ρ_i`, and the sum is one,
///    so `ε (1 + ρ_i) + 1.5 ε ρ_i + ε / 2 <= 4 ε`, with 2.5% for second order. So the computed `f_i` has relative error
///    `E_i <= ρ_i E_(i+1) + 4.1 ε`, `E_N = ε`, a bound the evaluation carries with it, using `ρ_i` from the computed levels
///    inflated by `2^-10` (the levels' own error is under `2^-12` while `N` is under `1 / (2^14 ε)`, which `limit` is far below).
/// 5. **Two words from level `K` up.** `K` is the first level with `E_K ρ_0 … ρ_(K-1) <= ε / 256`. Levels `K - 1` to `0` are
///    then evaluated in two words from the one-word `f_K`, exactly as the two-word evaluation forms them, so `f_0` is within
///    `ε / 256` of the two-word value of the same truncated fraction, and `ε / 256 + ε^(3/2)` of the fraction.
///
/// The continued fraction is taken only where `Q < 1/2 < P`, so the same absolute error is under `ε / 256` of `P` too.
func gammaContinuedFractionMixed<T: Real>(a: T, x: T, arithmetic: DoubleWordArithmetic<T>, limit: Int) -> DoubleWord<T>? {
	let one: T = 1
	let two: T = 2
	let epsilon: T = T.ulpOfOne
	guard x >= a + one, x.isFinite, a > T.zero else { return nil }
	let truncation: T = epsilon * T.sqrt(epsilon)
	let upward: T = one + T(4) * epsilon
	// Whether 3's count can be within `limit` at all, before counting: beyond `a` the bounds multiply to about
	// `((x + N) / x)^-(2x + a - 1)`, which is under the tolerance at `N = x (exp(-ln(tolerance) / (2x + a - 1)) - 1)`. For a
	// small `x` that is far past any budget (the bound is loose there, where the fraction itself converges quickly), and the
	// count would be run to `limit` for nothing. This saves time only: a count that is started is still held to `limit`.
	let needed: T = -T.log(truncation) / (two * x + a - one)
	guard needed < T(64), x * T.expMinusOne(needed) <= T(limit) else { return nil }
	// 3: the number of levels.
	var product: T = one
	var levels = 0
	for i in 0..<limit {
		let next: T = T(i + 1)
		let bound: T
		if next > a {
			let first: T = next / (x + next)
			let second: T = (next - a) / (x + T(i))
			bound = first * second
		} else {
			// f_i >= b_i here; f_(i+1) >= b_(i+1) if its own numerator is not negative, and x + i + 1 otherwise.
			let lower: T = x + T(2 * i + 1) - a
			let upper: T = next + one <= a ? lower + two : x + next
			bound = Swift.min(one, next * (a - next) / (lower * upper))
		}
		product = product * bound * upward
		if product <= truncation {
			levels = i + 1
			break
		}
	}
	guard levels > 0 else { return nil }
	// 4: every level in one word, with its damping and its error bound.
	let inflation: T = one + one / T(1024)
	let local: T = T(41) * epsilon / T(10)
	var values = [T](repeating: T.zero, count: levels + 1)
	var damping = [T](repeating: T.zero, count: levels)
	var errors = [T](repeating: T.zero, count: levels + 1)
	values[levels] = x + T(2 * levels + 1) - a
	errors[levels] = epsilon
	for i in stride(from: levels - 1, through: 0, by: -1) {
		let next: T = T(i + 1)
		let numerator: T = next * (a - next)
		let below: T = values[i + 1]
		let level: T = (x + T(2 * i + 1) - a) + numerator / below
		guard level > T.zero, level.isFinite else { return nil }
		values[i] = level
		damping[i] = abs(numerator) / (below * level) * inflation
		errors[i] = damping[i] * errors[i + 1] + local
	}
	// 5: the first level whose error, damped by the levels above it, is under ε / 256.
	let allowed: T = epsilon / T(256)
	var above: T = one
	var switchLevel = levels
	for k in 0...levels {
		if errors[k] * above <= allowed {
			switchLevel = k
			break
		}
		if k < levels { above = above * damping[k] * upward }
	}
	let base = arithmetic.add(arithmetic.add(DoubleWord<T>(high: x, low: 0), one), -a)
	var level = DoubleWord<T>(high: values[switchLevel], low: 0)
	for i in stride(from: switchLevel - 1, through: 0, by: -1) {
		let next: T = T(i + 1)
		let numerator = arithmetic.multiply(DoubleWord<T>.exactDifference(a, next), next)
		let offset = arithmetic.add(base, T(2 * i))
		level = arithmetic.add(offset, arithmetic.divide(numerator, level))
	}
	return arithmetic.reciprocal(level)
}
