//
//  inverseRegularizedLowerIncompleteGamma.swift
//  BusinessMath
//
//  Created 2026-09-04 as part of the distribution-contract phase.
//

import Foundation
import Numerics

/// The inverse of the regularized lower incomplete gamma function: solves `P(a, x) = p` for `x`.
///
/// This is the quantile function of a unit-scale gamma distribution, and through a
/// change of variable it is the quantile of every distribution built on P —
///
/// | Distribution | Quantile in terms of this |
/// |---|---|
/// | Gamma(shape *k*, scale *θ*) | `θ · P⁻¹(p, k)` |
/// | Erlang(*k*, *β*) | `β · P⁻¹(p, k)` |
/// | Chi-squared(*ν*) | `2 · P⁻¹(p, ν/2)` |
///
/// ## Method
///
/// Halley's method inside a bracket, with bisection whenever a Halley step would
/// leave it.
///
/// **Every quantity here is derived.** The textbook treatments open with a fitted
/// initial estimate — Wilson–Hilferty over a rational approximation to the normal
/// quantile, four or five decimal coefficients from a minimax fit. Those coefficients
/// cannot be derived from anything; they are the output of a curve fit, and reciting
/// them here would put five unexplainable numbers in a library that has no other kind.
///
/// They are also unnecessary. Their only job is to start the iteration somewhere
/// reasonable, and a bracket does that job with a number the distribution supplies
/// itself: **its mean, which for unit scale is the shape `a`.** Zero is always a valid
/// lower bound, because `P(a, 0) = 0` for every shape, so the bracket needs no lower
/// search at all — only doubling upward from the mean until the residual changes sign.
/// The iteration then converges from a worse starting point at the cost of a few extra
/// steps, and the code contains nothing a reader cannot check.
///
/// ## Stopping rule
///
/// A step under four units in the last place of `x` (`4 × T.ulpOfOne`) is converged, and that
/// is all the old code accepted. It is reachable only when the residual is computed to better
/// than the step it implies; a forward function good to a few units in the last place of a
/// probability gives steps of a few hundred, so at 34 digits the strict test was never met and
/// the loop ran to its cap, which in decimal is about 49,000 iterations. The rule that replaces
/// it: once a step is under `1024 × T.ulpOfOne` of `x` and has stopped shrinking by half, the
/// iteration is at the noise floor of the forward function, and the candidate is returned. A
/// quadratically converging step shrinks far faster than by half, so a step that has not is
/// noise. If neither test is met within the cap (the bisection bound), or if no bracket is
/// found, the function throws `BusinessMathError.calculationFailed` instead of returning the
/// last iterate, which is the policy of Boost's `gamma_p_inv` (an evaluation error past its
/// iteration limit). Halley's step is the one Numerical Recipes (§6.2, `invgammp`) takes, with a
/// bisection safeguard and without its fitted starting value. The noise-floor test is this code's
/// own, not a library's; the sweep in `project/plans/DECIMAL_READINESS.md` measures what it
/// returns.
///
/// ## Roots below the smallest normal number
///
/// For a small shape the root can be far below what the type holds (`a = 0.03`, `p = 1e-10` is 1e-331 in `Double`). The
/// iteration cannot run there, and the old code threw, which the quantiles turned into NaN. The correctly rounded value of such
/// a root is zero, or a subnormal where one is nearest, as `exp(-800)` is, and that is returned: it is read off the leading
/// term of the series, `P(a, x) = x^a / Γ(a + 1) · (1 + O(x))`, whose error is below the smallest normal number in relative terms
/// there, so `log x = (log P + log Γ(a + 1)) / a` is exact to rounding and the result is its exponential. A caller that scales the
/// root (a gamma's scale, a chi-squared's 2, Pearson V's `β / x`) forms the product from that logarithm
/// (`scaledInverseGammaQuantile`), so a root that underflowed does not drag an answer that is representable down with it.
///
/// ## Accuracy
///
/// Agrees with `scipy.special.gammaincinv` to better than 1e-9 relative across shapes
/// from 0.5 to 50 and probabilities from 1e-10 to 1 − 1e-10, tails included. This is a
/// root-found quantity and is held to a relative rather than absolute tolerance, as
/// permitted by §15.1 of the distribution-contract proposal. In `RealDecimal128` it is as
/// accurate as the forward function (see ``regularizedLowerIncompleteGamma(a:x:)``), about 30
/// digits; the table is in `project/plans/DECIMAL_READINESS.md`.
///
/// - Parameters:
///   - p: The probability, in the open interval (0, 1). The endpoints are excluded
///     because `P⁻¹(0, a)` is 0 only in the limit and `P⁻¹(1, a)` is infinite.
///   - a: The shape parameter. Must be positive.
/// - Returns: The `x` for which `P(a, x) == p`.
/// - Throws: `BusinessMathError.invalidInput` if `p` is outside (0, 1) or `a` is not positive;
///   `BusinessMathError.calculationFailed` if the iteration does not converge within its cap.
///
/// ## See Also
/// - ``regularizedLowerIncompleteGamma(a:x:)``
/// - ``regularizedUpperIncompleteGamma(a:x:)``
@_specialize(where T == Double)
public func inverseRegularizedLowerIncompleteGamma<T: Real>(p: T, a: T) throws -> T {
	guard !p.isNaN, p > T.zero, p < T(1) else {
		throw BusinessMathError.invalidInput(
			message: "Probability must lie in the open interval (0, 1)",
			value: "\(p)", expectedRange: "(0, 1)")
	}
	guard !a.isNaN, a.isFinite, a > T.zero else {
		throw BusinessMathError.invalidInput(
			message: "Shape parameter must be positive",
			value: "\(a)", expectedRange: "(0, ∞)")
	}
	return try inverseIncompleteGammaRoot(lower: p, a: a).value
}

/// The inverse of the regularized *upper* incomplete gamma function: solves `Q(a, x) = q` for `x`.
///
/// The same root as ``inverseRegularizedLowerIncompleteGamma(p:a:)`` at `p = 1 - q`, for a caller that holds the
/// upper-tail probability. Forming `1 - q` is the mistake this entry point exists to avoid: for `q` below
/// `T.ulpOfOne / 2` it is exactly one (the lower inverse then throws), and above that it keeps only
/// `epsilon / q` of the answer. The iteration already runs on `Q` whenever `q` is under one half, so this passes `q`
/// to it unchanged.
///
/// Pearson V is the case: `F(x) = Q(α, β/x)`, so its quantile at probability `p` is `β / Q⁻¹(p, α)`.
///
/// - Parameters:
///   - q: The upper-tail probability, in the open interval (0, 1).
///   - a: The shape parameter. Must be positive.
/// - Returns: The `x` for which `Q(a, x) == q`.
/// - Throws: `BusinessMathError.invalidInput` if `q` is outside (0, 1) or `a` is not positive;
///   `BusinessMathError.calculationFailed` if the iteration does not converge within its cap.
///
/// ## See Also
/// - ``inverseRegularizedLowerIncompleteGamma(p:a:)``
/// - ``regularizedUpperIncompleteGamma(a:x:)``
@_specialize(where T == Double)
public func inverseRegularizedUpperIncompleteGamma<T: Real>(q: T, a: T) throws -> T {
	guard !q.isNaN, q > T.zero, q < T(1) else {
		throw BusinessMathError.invalidInput(
			message: "Probability must lie in the open interval (0, 1)",
			value: "\(q)", expectedRange: "(0, 1)")
	}
	guard !a.isNaN, a.isFinite, a > T.zero else {
		throw BusinessMathError.invalidInput(
			message: "Shape parameter must be positive",
			value: "\(a)", expectedRange: "(0, ∞)")
	}
	return try inverseIncompleteGammaRoot(upper: q, a: a).value
}

/// `scale · P⁻¹(p, a)`: the quantile of a gamma-family variate of scale `scale`.
///
/// Where the unit-scale root is below the smallest normal number the product is formed from the root's logarithm
/// (`exp(log x + log scale)`), so a root that underflowed to zero or a subnormal does not carry its lost digits into an
/// answer that is itself representable (a scale of 1e300 turns a root of 1e-320 into 1e-20).
///
/// - Throws: As ``inverseRegularizedLowerIncompleteGamma(p:a:)``.
@usableFromInline
@_specialize(where T == Double)
internal func scaledInverseGammaQuantile<T: Real>(p: T, shape: T, scale: T) throws -> T {
	try validateGammaInverse(probability: p, shape: shape)
	let root: GammaRoot<T> = try inverseIncompleteGammaRoot(lower: p, a: shape)
	guard let logRoot = root.logValue else { return scale * root.value }
	let logScale: T = T.log(scale)
	let logAnswer: T = logRoot + logScale
	return T.exp(logAnswer)
}

/// `scale / Q⁻¹(q, a)`: the quantile of a variate whose distribution function is `Q(a, scale / x)` (Pearson V).
///
/// A root below the smallest normal number is a quotient that may still be representable (`β / 1e-320` is 1e320 for
/// `β = 1`, which overflows, but `β = 1e-300` gives 1e20), so it is formed from the logarithm,
/// `exp(log scale - log root)`. A root of exactly zero cannot occur: the logarithm is finite.
///
/// - Throws: As ``inverseRegularizedUpperIncompleteGamma(q:a:)``.
@usableFromInline
@_specialize(where T == Double)
internal func scaledReciprocalInverseUpperGammaQuantile<T: Real>(q: T, shape: T, scale: T) throws -> T {
	try validateGammaInverse(probability: q, shape: shape)
	let root: GammaRoot<T> = try inverseIncompleteGammaRoot(upper: q, a: shape)
	guard let logRoot = root.logValue else {
		guard root.value > T.zero else { return T.infinity }
		return scale / root.value
	}
	let logScale: T = T.log(scale)
	let logAnswer: T = logScale - logRoot
	return T.exp(logAnswer)
}

private func validateGammaInverse<T: Real>(probability: T, shape: T) throws {
	guard !probability.isNaN, probability > T.zero, probability < T(1) else {
		throw BusinessMathError.invalidInput(
			message: "Probability must lie in the open interval (0, 1)",
			value: "\(probability)", expectedRange: "(0, 1)")
	}
	guard !shape.isNaN, shape.isFinite, shape > T.zero else {
		throw BusinessMathError.invalidInput(
			message: "Shape parameter must be positive",
			value: "\(shape)", expectedRange: "(0, ∞)")
	}
}

/// The root of `P(a, x) = p` or `Q(a, x) = q`, with its logarithm where the root is too small to hold.
///
/// `logValue` is `nil` for every root a type can hold as a normal number. Below `T.leastNormalMagnitude` the iteration
/// below cannot run (its tolerance is relative to an `x` that has no digits left), and the root is instead read off
/// the leading term of the series, `P(a, x) = x^a / Γ(a + 1) · (1 - a x / (a + 1) + …)`. The correction is smaller
/// than `T.leastNormalMagnitude` in relative terms, so `log x = (log P + log Γ(a + 1)) / a` is the root's logarithm
/// to rounding. `value` is its exponential, which is the correctly rounded zero or subnormal the type can hold;
/// a caller that scales the root (a gamma's scale, a chi-squared's 2, Pearson V's `β / x`) uses `logValue` so the
/// scaled answer is not the product of a number that has already lost its digits.
internal struct GammaRoot<T: Real> {
	/// The root, rounded to `T`: zero or a subnormal where the true root is below the smallest normal number.
	let value: T
	/// `log` of the root, present only where the root is below `T.leastNormalMagnitude`.
	let logValue: T?
}

/// The root of `P(a, x) = p`, `p` in (0, 1), `a` positive and finite (checked by the caller).
internal func inverseIncompleteGammaRoot<T: Real>(lower p: T, a: T) throws -> GammaRoot<T> {
	// Above the median, iterate on Q(a, x) = 1 − p rather than P(a, x) = p. The two
	// are the same equation, but the residual `P(a, x) − p` subtracts two numbers that
	// are both within 1e-10 of 1, which leaves roughly six significant digits of a
	// quantity Q computes in full. The tail is where a risk model reads a quantile, so
	// this is not a corner case.
	let median: T = T(1) / T(2)
	if p > median {
		let complement: T = T(1) - p
		return try inverseIncompleteGammaRoot(target: complement, useUpperTail: true, a: a)
	}
	return try inverseIncompleteGammaRoot(target: p, useUpperTail: false, a: a)
}

/// The root of `Q(a, x) = q`, `q` in (0, 1), `a` positive and finite (checked by the caller).
internal func inverseIncompleteGammaRoot<T: Real>(upper q: T, a: T) throws -> GammaRoot<T> {
	// The same split as the lower entry: the tail under one half is iterated on directly, and only the other half
	// forms a complement (`1 - q` is then exact in binary, and at most one rounding in decimal).
	let median: T = T(1) / T(2)
	if q < median {
		return try inverseIncompleteGammaRoot(target: q, useUpperTail: true, a: a)
	}
	let complement: T = T(1) - q
	return try inverseIncompleteGammaRoot(target: complement, useUpperTail: false, a: a)
}

/// The iteration, on whichever tail `target` belongs to (`P(a, x) = target`, or `Q(a, x) = target` when
/// `useUpperTail`); `target` is at most one half.
private func inverseIncompleteGammaRoot<T: Real>(target: T, useUpperTail: Bool, a: T) throws -> GammaRoot<T> {
	// A root below the smallest normal number: read off the series, before the bracket search (whose first
	// residual is computed at the mean and whose bisection would collapse into the subnormals).
	let logGammaPlusOne: T = T.logGamma(a + T(1))
	let logLower: T = useUpperTail ? T.log(onePlus: -target) : T.log(target)
	let logEstimate: T = (logLower + logGammaPlusOne) / a
	let logSmallestNormal: T = T.log(T.leastNormalMagnitude)
	if logEstimate < logSmallestNormal {
		return GammaRoot(value: T.exp(logEstimate), logValue: logEstimate)
	}

	// The bracket. `P(a, 0) = 0` for every shape, so zero is a lower bound without
	// any search; the residual there is `-target`, which is negative by construction.
	// The upper end starts at the distribution's mean — `a`, for unit scale — and
	// doubles until the residual changes sign.
	//
	// Where the leading-term estimate is below `T.ulpOfOne` the estimate is already the root to the type's
	// precision (the neglected factor is `1 - a x / (a + 1)`, within `x` of one), and a bracket built from the
	// mean would take one bisection step per bit of the distance to it (about 20,000 for a root of 1e-3000 in
	// `RealDecimal128`, each a forward evaluation). The root is bracketed within a factor of two of the estimate
	// instead, and the iteration starts at the estimate; if the two residuals do not confirm that bracket the
	// search falls back to the mean.
	var low: T = T.zero
	var high: T = a
	var x: T = T.zero
	var seeded = false
	let logLeadingTermExact: T = T.log(T.ulpOfOne)
	// `logΓ(a)` is constant over the whole solve: the forward function and the density both read this one value.
	let logGammaA: T = T.logGamma(a)
	// The parts of the incomplete gamma's step term that depend on the shape alone are constant over the solve too: Stirling's
	// remainder and its exponential were a third of every forward evaluation in `RealDecimal128` (measured 2026-12-25).
	let preparedShape = GammaStepTermShape<T>(a, arithmetic: DoubleWordArithmetic<T>())
	if logEstimate < logLeadingTermExact {
		let estimate: T = T.exp(logEstimate)
		// A target below the smallest normal number has fewer digits than the type (one, at the least subnormal), so
		// the residual cannot resolve a root finer than the target's own rounding: P(a, x) = x^a / Γ(a + 1) rounds to
		// the same subnormal for a factor of two in x. The estimate, which carries no such rounding, is the answer.
		if target < T.leastNormalMagnitude {
			return GammaRoot(value: estimate, logValue: nil)
		}
		let below: T = estimate / T(2)
		let above: T = estimate * T(2)
		let errorBelow: T = gammaResidual(a: a, x: below, target: target, useUpperTail: useUpperTail, logGammaOfShape: logGammaA, preparedShape: preparedShape)
		let errorAbove: T = gammaResidual(a: a, x: above, target: target, useUpperTail: useUpperTail, logGammaOfShape: logGammaA, preparedShape: preparedShape)
		if errorBelow < T.zero, errorAbove >= T.zero {
			low = below
			high = above
			x = estimate
			seeded = true
		}
	}
	var expansions = 0
	var bracketFound = seeded
	let doublingLimit = exponentRangeInDoublings(of: T.self)
	while !seeded, expansions < doublingLimit {
		let residual = gammaResidual(a: a, x: high, target: target, useUpperTail: useUpperTail, logGammaOfShape: logGammaA, preparedShape: preparedShape)
		if residual >= T.zero {
			bracketFound = true
			break
		}
		low = high
		high *= T(2)
		expansions += 1
	}
	guard bracketFound else {
		throw BusinessMathError.calculationFailed(
			operation: "inverseRegularizedLowerIncompleteGamma",
			reason: "No upper bracket found for the \(useUpperTail ? "upper" : "lower") tail probability \(target), a = \(a) after \(doublingLimit) doublings",
			suggestions: ["Check that p and a are finite and not extreme"]
		)
	}

	// Convergence is measured in ulps of the running estimate rather than against a
	// fixed epsilon, so the same code is right for Float and for Double.
	// Convergence is measured in ulps of the running estimate, so the same code is
	// right for Float and for Double. The factor of four is the slack a safeguarded
	// iteration needs: the residual, the density and the division each cost up to half
	// an ulp, so demanding a step below one ulp would loop until the cap without ever
	// improving the answer.
	let relativeTolerance: T = T.ulpOfOne * T(4)
	let shapeMinusOne: T = a - T(1)
	if !seeded { x = low + (high - low) / T(2) }

	// The step size under which, once a step has stopped shrinking by half, the iteration is at the
	// noise floor of the forward function. See "Stopping rule" above.
	let noiseCeiling: T = T.ulpOfOne * T(1024)
	let iterationLimit = bisectionStepsToFullPrecision(of: T.self)
	var previousStep: T = T.infinity
	var bracketClosed = false
	for _ in 0..<iterationLimit {
		let error: T = gammaResidual(a: a, x: x, target: target, useUpperTail: useUpperTail, logGammaOfShape: logGammaA, preparedShape: preparedShape)
		if error > T.zero { high = x } else { low = x }

		// The density of the unit-scale gamma: P′(a, x) = x^(a−1) e^(−x) / Γ(a),
		// formed in log space so a large shape cannot overflow the power.
		let logPower: T = shapeMinusOne * T.log(x)
		let logDensity: T = logPower - x - logGammaA
		let density: T = T.exp(logDensity)

		var step: T
		if density > T.zero, density.isFinite {
			let newtonStep: T = error / density

			// Halley's correction. P″/P′ is (a−1)/x − 1, and the product is capped at
			// one so a large Newton step cannot drive the denominator through zero and
			// flip the step's sign.
			let curvature: T = shapeMinusOne / x - T(1)
			let rawFactor: T = newtonStep * curvature
			let clampedFactor: T = Swift.min(T(1), rawFactor)
			let halved: T = clampedFactor / T(2)
			let denominator: T = T(1) - halved
			step = denominator == T.zero ? newtonStep : newtonStep / denominator
		} else {
			// No usable derivative: fall through to bisection.
			step = T.nan
		}

		let candidate: T = x - step
		let insideBracket = candidate > low && candidate < high
		let tolerance: T = relativeTolerance * x
		let size: T = abs(step)

		// Convergence is tested *before* the bisection fallback, and this order is
		// load-bearing. On the final step the root is exact, so `candidate == x`, and x
		// has just become a bracket endpoint — which fails the strict comparison below.
		// Bisecting first would replace the exact answer with the midpoint of the
		// remaining bracket and then break, returning a converged-looking value that is
		// wrong in the third digit.
		if insideBracket, size < tolerance {
			return GammaRoot(value: candidate, logValue: nil)
		}

		// A step too small to move `x` at all. `x` is where the residual was just taken, so it is an end of the bracket and
		// `candidate == x` fails the strict comparison above: the iteration is at its fixed point, and until 2026-12-25 it fell
		// through to bisection and halved the whole bracket back down to this point, one forward evaluation a bit. At
		// `p` = 0.9, `a` = 25 in `RealDecimal128` that was 69 evaluations for 6, and the bisection's end was 4.7 units in the
		// last place from the root where this point is 0.28 (mpmath, 60 digits). Halley's step is the residual over the
		// density divided by a factor of at least one half, so a step under half a unit in the last place of `x` puts the
		// linearised root within one unit of it.
		if candidate == x, size < tolerance {
			return GammaRoot(value: x, logValue: nil)
		}

		if insideBracket {
			// A small step that has not at least halved is the forward function's noise.
			let noiseFloor: T = noiseCeiling * x
			let halfPrevious: T = previousStep / T(2)
			if size < noiseFloor, size >= halfPrevious {
				return GammaRoot(value: candidate, logValue: nil)
			}
			previousStep = size
			x = candidate
		} else {
			previousStep = T.infinity
			let span: T = high - low
			let half: T = span / T(2)
			x = low + half
			if span < tolerance {
				bracketClosed = true
				break
			}
		}
	}

	guard bracketClosed else {
		throw BusinessMathError.calculationFailed(
			operation: "inverseRegularizedLowerIncompleteGamma",
			reason: "No convergence within \(iterationLimit) iterations for the \(useUpperTail ? "upper" : "lower") tail probability \(target), a = \(a); the last estimate was \(x)",
			suggestions: [
				"Check that p and a are finite and not extreme",
				"The forward function may be too inaccurate here to resolve the root"
			]
		)
	}
	return GammaRoot(value: x, logValue: nil)
}

/// The quantity the iteration drives to zero, computed through whichever tail keeps
/// its significant digits.
///
/// Both branches equal `P(a, x) − p` in exact arithmetic. They differ in floating
/// point precisely where it matters: near `p = 1`, the lower branch cancels and the
/// upper one does not.
private func gammaResidual<T: Real>(
	a: T, x: T, target: T, useUpperTail: Bool, logGammaOfShape: T, preparedShape: GammaStepTermShape<T>?
) -> T {
	if useUpperTail {
		// target is 1 − p, and (1 − p) − Q(a, x) == P(a, x) − p without the cancellation.
		let upper: T = regularizedUpperIncompleteGamma(
			a: a, x: x, iterationLimit: nil, logGammaOfShape: logGammaOfShape, preparedShape: preparedShape)
		return target - upper
	}
	let lower: T = regularizedLowerIncompleteGamma(
		a: a, x: x, iterationLimit: nil, logGammaOfShape: logGammaOfShape, preparedShape: preparedShape)
	return lower - target
}

// MARK: - Iteration bounds, derived from the arithmetic

/// The most doublings that can carry a positive value across `T`'s exponent range.
///
/// A backstop, not a tuning parameter. The bracket search stops the moment the
/// residual changes sign; this bound exists only so the loop is provably finite, and
/// reaching it would mean no finite value of `T` satisfies the equation.
///
/// `exponent` counts powers of `T`'s radix, so the range is converted to bits: each decimal
/// exponent spans more than three doublings, and counting it as one undercounts by 3.3×.
internal func exponentRangeInDoublings<T: Real>(of type: T.Type) -> Int {
	let top = T.greatestFiniteMagnitude.exponent
	let bottom = T.leastNormalMagnitude.exponent
	return Int(top - bottom) * bitsPerDigit(of: type)
}

/// The most bisection steps needed to close a bracket to the last representable bit.
///
/// Bisection resolves one bit per step, so closing a bracket that may span the whole
/// exponent range takes one step per exponent plus one per significand bit. The
/// significand width is read off `ulpOfOne`, which is 2^−(precision−1) by definition.
///
/// Halley converges cubically once it is near the root, so this bound is never
/// approached; like the doubling bound, it is here to make the loop finite rather than
/// to describe its behaviour.
@usableFromInline
internal func bisectionStepsToFullPrecision<T: Real>(of type: T.Type) -> Int {
	let significandBits = -Int(T.ulpOfOne.exponent) * bitsPerDigit(of: type)
	return exponentRangeInDoublings(of: type) + significandBits
}
