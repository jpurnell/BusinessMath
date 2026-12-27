//
//  inverseRegularizedIncompleteBeta.swift
//  BusinessMath
//
//  Created 2026-09-04 as part of the distribution-contract phase.
//

import Foundation
import Numerics

/// The inverse of the regularized incomplete beta function: solves `I_x(a, b) = p` for `x`.
///
/// This is the quantile function of the Beta(a, b) distribution, and every
/// distribution that expresses its CDF through I inherits its quantile from here —
///
/// | Distribution | Quantile in terms of this |
/// |---|---|
/// | Beta(*a*, *b*) | `I⁻¹(p, a, b)` directly |
/// | F(*d₁*, *d₂*) | a rational map of `I⁻¹(p, d₁/2, d₂/2)` |
/// | Student's *t*(*ν*) | via the symmetric `I⁻¹(2p, ν/2, ½)` |
/// | Pearson VI, Johnson SB | change of variable on the beta prime |
///
/// ## Method
///
/// Newton's method inside a bracket, with bisection whenever a Newton step would leave
/// it. The iteration runs on the root or on its complement `1 - x`, whichever is at most a half, and
/// carries both, so a root near zero or near one keeps its digits (see `inverseIncompleteBetaRoot`).
///
/// **Every quantity here is derived.** The textbook opening — Abramowitz & Stegun
/// 26.5.22, a normal approximation in a transformed variable — needs a rational fit to
/// the normal quantile and a handful of fitted constants besides. None of them can be
/// derived; they are curve-fit output.
///
/// None of them is needed either. The support of a Beta variate is `[0, 1]` by
/// definition, so the bracket requires no search whatsoever, and the iteration starts
/// at the distribution's own **mean, `a/(a+b)`** — which follows from the definition in
/// one line. What the fitted estimate buys is a few iterations, and what it costs is
/// several numbers a reader has to take on trust.
///
/// ## Stopping rule
///
/// The step is accepted as converged when it is under four units in the last place of `x`
/// (`4 × T.ulpOfOne`). That is reachable only if the residual `I_x(a, b) - p` is computed to
/// better than the step it implies, and a forward function good to a few units in the last
/// place of a probability gives a step of a few hundred, so at 34 digits the strict test alone
/// is never met and the old code ran to its cap. The rule that replaces it: once a step is small
/// (under `1024 × T.ulpOfOne` of `x`) and has stopped shrinking by half, the iteration is at
/// the noise floor of the forward function and the candidate is returned. A quadratically
/// converging step shrinks far faster than by half, so a step that has not is noise. This test
/// is this code's own, not a library's; Boost's `ibeta_inv` stops by a digit count, and raises
/// an evaluation error when it exceeds its iteration limit, which is the policy followed here.
/// The sweep in `project/plans/DECIMAL_READINESS.md` measures what it returns. If neither test is
/// met within the iteration cap (the bisection bound, which is generous) the function throws
/// `BusinessMathError.calculationFailed` instead of returning the last iterate.
///
/// ## Accuracy
///
/// Agrees with `scipy.special.betaincinv` to better than 1e-9 relative across the shape
/// pairs and probabilities in `SpecialFunctionsTests`, tails included. Held to a
/// relative tolerance as a root-found quantity, per §15.1 of the distribution-contract
/// proposal. In `RealDecimal128` it is as accurate as the forward function (see
/// ``regularizedIncompleteBeta(x:a:b:)``), about 30 digits; the table is in
/// `project/plans/DECIMAL_READINESS.md`.
///
/// - Parameters:
///   - p: The probability, in the open interval (0, 1).
///   - a: First shape parameter. Must be positive.
///   - b: Second shape parameter. Must be positive.
/// - Returns: The `x` in [0, 1] for which `I_x(a, b) == p`.
/// - Throws: `BusinessMathError.invalidInput` if `p` is outside (0, 1) or either shape
///   is not positive; `BusinessMathError.calculationFailed` if the iteration does not
///   converge within its cap.
///
/// ## See Also
/// - ``regularizedIncompleteBeta(x:a:b:)``
@_specialize(where T == Double)
public func inverseRegularizedIncompleteBeta<T: Real>(p: T, a: T, b: T) throws -> T {
	guard !p.isNaN, p > T.zero, p < T(1) else {
		throw BusinessMathError.invalidInput(
			message: "Probability must lie in the open interval (0, 1)",
			value: "\(p)", expectedRange: "(0, 1)")
	}
	guard !a.isNaN, a.isFinite, a > T.zero else {
		throw BusinessMathError.invalidInput(
			message: "Shape parameter a must be positive",
			value: "\(a)", expectedRange: "(0, ∞)")
	}
	guard !b.isNaN, b.isFinite, b > T.zero else {
		throw BusinessMathError.invalidInput(
			message: "Shape parameter b must be positive",
			value: "\(b)", expectedRange: "(0, ∞)")
	}
	return try inverseIncompleteBetaRoot(p: p, a: a, b: b).value
}

/// The root of `I_x(a, b) = p` held both ways: as `x` and as `1 - x`, each to full relative precision.
///
/// A root within rounding of one cannot say how far from one it is, and a root below the smallest normal number cannot
/// be held at all. This carries what each needs: `complement` is `1 - x` formed from whichever side was iterated (so a
/// root of `1 - 1e-30` has a complement of `1e-30`, not `0`), and `logOdds` is `log(x / (1 - x))` where either `x` or
/// `1 - x` is below `T.leastNormalMagnitude`. The odds are what a Student t, an F or a beta prime is made of
/// (`t² = ν · x / (1 - x)`), and they are exact where `x` and `1 - x` are not.
internal struct BetaRoot<T: Real> {
	/// `x`, rounded to `T`: zero where the true root is below the smallest normal number.
	let value: T
	/// `1 - x`, held to full relative precision whenever `x` is within one half of one.
	let complement: T
	/// `log(x / (1 - x))`, present only where `x` or `1 - x` is below `T.leastNormalMagnitude`.
	let logOdds: T?
}

/// Which variable the iteration runs on: the root `x` itself, or its complement `w = 1 - x`.
///
/// The iteration always runs on the one that is at most a half, so it is held to relative precision.
private enum BetaSide { case x, complement }

/// The root of `I_x(a, b) = p`, with the arguments already validated.
///
/// ## Method
///
/// `I_{1/2}(a, b)` against `p` says which half of `(0, 1)` holds the root. The iteration then runs on the variable that is
/// at most a half, `v`: the root `x` if it lies below one half, and its complement `w = 1 - x` if above. Both `x` and `w`
/// are carried at every step (`regularizedIncompleteBeta(x:complement:a:b:iterationLimit:)` takes the pair), so
/// neither is ever formed as `1 - the other` where the other is within rounding of one. This replaces the mirrored
/// inversion that returned `1 - mirrored` for `p` above one half, which could not return a root near zero to relative
/// accuracy and, for `p` below one half with a root near one, formed `1 - w` and lost the whole complement.
///
/// The residual is `I_x(a, b) - p` for `p` up to one half and `(1 - p) - I_w(b, a)` above it, which is the same
/// quantity without the cancellation of two numbers near one.
internal func inverseIncompleteBetaRoot<T: Real>(p: T, a: T, b: T) throws -> BetaRoot<T> {
	let half: T = T(1) / T(2)
	let upperForm: Bool = p > half
	let target: T = upperForm ? T(1) - p : p

	// What the forward function would compute for itself at every evaluation: `logBeta(a, b)` (which differs from the direct sum
	// of `betaLogNormalization` for a large shape against a small one), constant over the solve.
	let forwardLogBeta: T = logBeta(a, b)

	// Which half holds the root: the residual at x = 1/2, where x and w are both exactly one half.
	let atHalf: T = try betaResidual(x: half, complement: half, a: a, b: b, target: target, upperForm: upperForm, logBetaOfShapes: forwardLogBeta)
	let side: BetaSide = atHalf >= T.zero ? .x : .complement

	let logNormalizer: T = betaLogNormalization(a: a, b: b)

	// A root below the smallest normal number cannot be iterated to (the tolerance is relative to a number with no
	// digits left). Read it off the leading term, `I_x(a, b) = x^a / (a B(a, b)) · (1 + O(x))`: the correction is under
	// `T.leastNormalMagnitude` in relative terms, so the logarithm is exact to rounding. On the complement side the same
	// term is `1 - I = I_w(b, a) = w^b / (b B)`.
	let logSmallestNormal: T = T.log(T.leastNormalMagnitude)
	let logTail: T
	let shape: T
	switch side {
	case .x:
		// P(x) = p, as `log p` (through `log1p` of the target when p is above one half).
		logTail = upperForm ? T.log(onePlus: -target) : T.log(target)
		shape = a
	case .complement:
		// 1 - p, from the target above one half and `log1p(-p)` below.
		logTail = upperForm ? T.log(target) : T.log(onePlus: -target)
		shape = b
	}
	let logShape: T = T.log(shape)
	let numerator: T = logTail + logShape + logNormalizer
	let logEstimate: T = numerator / shape
	if logEstimate < logSmallestNormal {
		let tiny: T = T.exp(logEstimate)
		switch side {
		case .x:
			return BetaRoot(value: tiny, complement: T(1) - tiny, logOdds: logEstimate)
		case .complement:
			return BetaRoot(value: T(1) - tiny, complement: tiny, logOdds: -logEstimate)
		}
	}

	// The iteration runs on `v` in (0, 1/2]: the bracket is the half of the support that holds the root, and needs no
	// search. It starts at that variable's mean when that is inside the bracket, and at its middle otherwise.
	var low: T = T.zero
	var high: T = half
	let mean: T = side == .x ? a / (a + b) : b / (a + b)
	let quarter: T = half / T(2)
	var v: T = mean < half ? mean : quarter

	// Where the leading-term estimate is below `T.ulpOfOne` it is already the root to the type's precision (the neglected
	// factor is within `x` of one), and bisection from the mean would take one step per bit of the distance to it: about
	// 20,000 forward evaluations for a root of 1e-3000 in `RealDecimal128`. The root is bracketed within a factor of two of
	// the estimate and the iteration starts there; if the two residuals do not confirm the bracket the search starts from
	// the mean as before.
	if logEstimate < T.log(T.ulpOfOne) {
		let estimate: T = T.exp(logEstimate)
		// A target below the smallest normal number has fewer digits than the type (one, at the least subnormal), so
		// the residual cannot resolve a root finer than the target's own rounding. The estimate carries no such
		// rounding and is the answer.
		if target < T.leastNormalMagnitude {
			return betaRoot(side: side, small: estimate)
		}
		let below: T = estimate / T(2)
		let above: T = estimate * T(2)
		let errorBelow: T = try betaIterationError(v: below, side: side, a: a, b: b, target: target, upperForm: upperForm, logBetaOfShapes: forwardLogBeta)
		let errorAbove: T = try betaIterationError(v: above, side: side, a: a, b: b, target: target, upperForm: upperForm, logBetaOfShapes: forwardLogBeta)
		if errorBelow < T.zero, errorAbove >= T.zero {
			low = below
			high = above
			v = estimate
		}
	}

	// Convergence is measured in ulps of the running estimate, so the same code is right for Float and for Double. The
	// factor of four is the slack a safeguarded iteration needs: the residual, the density and the division each cost up
	// to half an ulp, so demanding a step below one ulp would loop until the cap without ever improving the answer.
	let relativeTolerance: T = T.ulpOfOne * T(4)
	let aMinusOne: T = a - T(1)
	let bMinusOne: T = b - T(1)
	// The step size under which, once a step has stopped shrinking by half, the iteration is at the noise floor of the
	// forward function. See "Stopping rule" above.
	let noiseCeiling: T = T.ulpOfOne * T(1024)
	let iterationLimit = bisectionStepsToFullPrecision(of: T.self)
	var previousStep: T = T.infinity
	var bracketClosed = false

	for _ in 0..<iterationLimit {
		let error: T = try betaIterationError(v: v, side: side, a: a, b: b, target: target, upperForm: upperForm, logBetaOfShapes: forwardLogBeta)
		if error > T.zero { high = v } else { low = v }

		// The Beta density: x^(a−1)(1−x)^(b−1) / B(a, b), in log space so that a shape of 50 against an x of 1e-8 does
		// not underflow before the division. Each logarithm is taken of the variable that is accurate: `log1p` of the
		// small one for the large one.
		let logSmall: T = T.log(v)
		let logLarge: T = T.log(onePlus: -v)
		let logX: T = side == .x ? logSmall : logLarge
		let logW: T = side == .x ? logLarge : logSmall
		let logLeft: T = aMinusOne * logX
		let logRight: T = bMinusOne * logW
		let logDensity: T = logLeft + logRight - logNormalizer
		let density: T = T.exp(logDensity)

		var step: T = T.nan
		if density > T.zero, density.isFinite {
			step = error / density
		}

		let candidate: T = v - step
		let insideBracket = candidate > low && candidate < high
		// Relative to the estimate, with the smallest normal number as the floor that keeps the scale positive. The floor
		// used to be `ulpOfOne`, an absolute 2.2e-16 in `Double`: for a root below that (a lower-tail probability of 1e-20
		// with a shape under one has a root near 1e-29) the tolerance was 9e-16 *absolute*, a step of that size was
		// accepted as converged, and the answer was right to 2e-10 relative instead of 1e-15.
		let scale: T = Swift.max(v, T.leastNormalMagnitude)
		let tolerance: T = relativeTolerance * scale
		let size: T = abs(step)

		// Convergence before bisection — see the note in ``inverseRegularizedLowerIncompleteGamma(p:a:)``. An exact hit
		// makes `candidate == v == low`, which the strict comparison rejects; bisecting first would throw the answer away
		// on the one iteration that found it.
		if insideBracket, size < tolerance {
			return betaRoot(side: side, small: candidate)
		}

		// A step too small to move `v` at all: the fixed point of the iteration, which the strict comparison rejects because
		// `v` has just become an end of the bracket. See the same test in ``inverseRegularizedLowerIncompleteGamma(p:a:)``:
		// without it the bracket is bisected back down to this point, one forward evaluation a bit.
		if candidate == v, size < tolerance {
			return betaRoot(side: side, small: v)
		}

		if insideBracket {
			// A small step that has not at least halved is the forward function's noise.
			let noiseFloor: T = noiseCeiling * scale
			let halfPrevious: T = previousStep / T(2)
			if size < noiseFloor, size >= halfPrevious {
				return betaRoot(side: side, small: candidate)
			}
			previousStep = size
			v = candidate
		} else {
			previousStep = T.infinity
			let span: T = high - low
			let middle: T = span / T(2)
			v = low + middle
			if span < tolerance {
				bracketClosed = true
				break
			}
		}
	}

	guard bracketClosed else {
		throw BusinessMathError.calculationFailed(
			operation: "inverseRegularizedIncompleteBeta",
			reason: "No convergence within \(iterationLimit) iterations for p = \(p), a = \(a), b = \(b); the last estimate was \(v)",
			suggestions: [
				"Check that p, a and b are finite and not extreme",
				"The forward function may be too inaccurate here to resolve the root"
			]
		)
	}
	return betaRoot(side: side, small: v)
}

/// The residual as a function of the iterated variable `v` (the root, or its complement), increasing in `v`.
///
/// On the complement side the residual falls as `w` rises, so it is negated there.
private func betaIterationError<T: Real>(v: T, side: BetaSide, a: T, b: T, target: T, upperForm: Bool, logBetaOfShapes: T) throws -> T {
	let other: T = T(1) - v
	let x: T = side == .x ? v : other
	let w: T = side == .x ? other : v
	let residual: T = try betaResidual(x: x, complement: w, a: a, b: b, target: target, upperForm: upperForm, logBetaOfShapes: logBetaOfShapes)
	return side == .x ? residual : -residual
}

/// The root as a pair, from the iterated variable (the one at most a half).
private func betaRoot<T: Real>(side: BetaSide, small: T) -> BetaRoot<T> {
	let large: T = T(1) - small
	switch side {
	case .x: return BetaRoot(value: small, complement: large, logOdds: nil)
	case .complement: return BetaRoot(value: large, complement: small, logOdds: nil)
	}
}

/// The residual the iteration drives to zero, increasing in `x`, through whichever tail keeps its digits.
///
/// `I_x(a, b) - p` up to a target of one half, and `target - I_w(b, a)` (with `target = 1 - p`) above it. Both equal
/// `I_x(a, b) - p` in exact arithmetic; the second does not subtract two numbers within 1e-10 of one.
private func betaResidual<T: Real>(x: T, complement: T, a: T, b: T, target: T, upperForm: Bool, logBetaOfShapes: T) throws -> T {
	if upperForm {
		let upper: T = try regularizedIncompleteBeta(x: complement, complement: x, a: b, b: a, iterationLimit: nil, logBetaOfShapes: logBetaOfShapes)
		return target - upper
	}
	let lower: T = try regularizedIncompleteBeta(x: x, complement: complement, a: a, b: b, iterationLimit: nil, logBetaOfShapes: logBetaOfShapes)
	return lower - target
}

/// `log B(a, b)` — the log of the complete beta function, the density's normalizer.
private func betaLogNormalization<T: Real>(a: T, b: T) -> T {
	let logA: T = T.logGamma(a)
	let logB: T = T.logGamma(b)
	let logSum: T = T.logGamma(a + b)
	return logA + logB - logSum
}
