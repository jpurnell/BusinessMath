import Foundation
import Numerics

/// Cumulative distribution function of the non-central chi-squared distribution.
///
/// Computes P(X <= x | df, lambda) where lambda is the non-centrality parameter, as the
/// Poisson mixture of central chi-squared CDFs (Ding 1992; Johnson, Kotz and Balakrishnan 1995, §29.2):
///
/// P(X <= x | df, lambda) = sum_{j=0}^{inf} e^{-lambda/2} (lambda/2)^j / j! * P(chi^2_{df+2j} <= x)
///
/// ## Method
///
/// The sum is taken over the terms that matter and no others, **starting at the mode of the
/// Poisson weights** (`j = floor(lambda/2)`), as R's `pnchisq` and Boost's
/// `non_central_chi_squared_cdf` do, rather than at `j = 0` where the weight `e^{-lambda/2}` has
/// long since underflowed for a large `lambda`:
///
/// 1. Walk the weights upward from the mode until the rest of them (bounded by a geometric tail)
///    is under `ulpOfOne / 16` of the mode's weight. That fixes the top of the window.
/// 2. Evaluate the central CDF there, `P(df/2 + j, x/2)`, directly.
/// 3. Walk down to the mode and below by the exact recurrence
///    `P(a, y) = P(a + 1, y) + y^a e^{-y} / Gamma(a + 1)`. Every term added is positive, so no
///    cancellation destroys a small result (the upward recurrence would subtract, and loses a
///    left-tail probability entirely). The sum stops when the weights still to come, bounded by
///    their own geometric tail, are under `ulpOfOne / 16` of the sum so far.
///
/// There is no normal approximation. The previous code switched to one for `lambda > 100`, with an
/// error that grows with the skewness of the distribution (about 1e-3 near `lambda = 100`), and
/// summed from `j = 0` with a 500-term cap and a tolerance of `2^-50` for every type. The number of
/// terms is about `13 sqrt(lambda / 2)` at 34 digits; the cap is the incomplete gamma's own budget
/// for a shape of `lambda / 2`, and reaching it throws.
///
/// ## Accuracy
///
/// The error is the central CDF's (about 30 digits in `RealDecimal128`, see
/// ``regularizedLowerIncompleteGamma(a:x:)``) plus the error of the mode's weight, a quantity of
/// size `(lambda/2) ln(lambda/2)` formed from rounded logarithms. The sweep in
/// `project/plans/DECIMAL_READINESS.md` measures both types.
///
/// - Parameters:
///   - x: Value at which to evaluate (x >= 0).
///   - df: Degrees of freedom (> 0).
///   - lambda: Non-centrality parameter (>= 0, finite). When lambda = 0, equals central chi-squared CDF.
/// - Returns: P(X <= x) in [0, 1].
/// - Throws: ``BusinessMathError/invalidInput(message:value:expectedRange:)`` if x < 0, df <= 0, or lambda < 0 or not
///   finite; ``BusinessMathError/calculationFailed(operation:reason:suggestions:)`` if the mixture needs more terms
///   than its budget (a non-centrality of about 1e12 or more).
public func nonCentralChiSquaredCDF<T: Real>(x: T, df: Int, lambda: T) throws -> T {
	guard x >= T.zero else {
		throw BusinessMathError.invalidInput(
			message: "Chi-squared statistic must be non-negative",
			value: "\(x)", expectedRange: "[0, inf)")
	}
	guard df > 0 else {
		throw BusinessMathError.invalidInput(
			message: "Degrees of freedom must be positive",
			value: "\(df)", expectedRange: "(0, inf)")
	}
	guard lambda >= T.zero else {
		throw BusinessMathError.invalidInput(
			message: "Non-centrality parameter must be non-negative",
			value: "\(lambda)", expectedRange: "[0, inf)")
	}
	guard lambda.isFinite else {
		throw BusinessMathError.invalidInput(
			message: "Non-centrality parameter must be finite",
			value: "\(lambda)", expectedRange: "[0, inf)")
	}

	// Central case: delegate to central chi-squared CDF
	if lambda == T.zero {
		return try chiSquaredCDF(x: x, df: df)
	}

	if x == T.zero { return T.zero }
	if !x.isFinite { return T(1) }

	let halfLambda: T = lambda / T(2)
	let halfX: T = x / T(2)
	let shape: T = T(df) / T(2)
	// `x / 2` below the smallest normal number is rounded (to zero for `x` of one unit), and so is every central cdf the mixture
	// takes at it. There the mixture is its first term: the next is smaller by `h y / (a + 1)`, under 1e-296 for `h` below 1e12 and
	// `y` below 2.3e-308 (far under `T.ulpOfOne`), so the value is `e^(-h)` times the central cdf at the unrounded `x`.
	if halfX < T.leastNormalMagnitude {
		let half: T = T(1) / T(2)
		let central: T = regularizedLowerIncompleteGamma(a: shape, x: x, scaled: halfX, inverseScale: half)
		let weight: T = T.exp(-halfLambda)
		return weight * central
	}
	return try poissonMixtureOfChiSquared(halfX: halfX, shape: shape, halfLambda: halfLambda)
}

/// `sum_j Poisson(j; h) P(shape + j, y)`, by the walk described at ``nonCentralChiSquaredCDF(x:df:lambda:)``.
///
/// - Parameters:
///   - halfX: `y = x / 2`, positive and finite.
///   - shape: `df / 2`.
///   - halfLambda: `h = lambda / 2`, positive and finite.
func poissonMixtureOfChiSquared<T: Real>(halfX y: T, shape: T, halfLambda h: T) throws -> T {
	let operation = "nonCentralChiSquaredCDF"
	guard let mode = wholeNumberFloor(h) else {
		throw BusinessMathError.calculationFailed(
			operation: operation, reason: "The non-centrality \(h) * 2 is too large for the Poisson mixture",
			suggestions: ["Non-centralities above about 1e12 are not supported"])
	}
	let cutoff: T = T.ulpOfOne / T(16)
	let budget = incompleteFunctionIterationBudget(shape: h)
	let one: T = 1
	// A term below this is within 2^60 of the subnormal range, where it has lost bits that the
	// recurrence would carry into every term above it; it is formed afresh instead.
	let termFloor: T = T.leastNormalMagnitude * powerOfTwo(60) as T

	// The weight at the mode: exp(-h + mode ln h - ln mode!).
	let modeValue: T = T(mode)
	let logH: T = T.log(h)
	let scaledLog: T = modeValue * logH
	let logFactorial: T = T.logGamma(modeValue + one)
	let exponent: T = scaledLog - h - logFactorial
	let modeWeight: T = T.exp(exponent)

	// Up the weights to the top of the window.
	var top = mode
	var topWeight: T = modeWeight
	var steps = 0
	// At most `budget + 1` passes: the budget check below throws on the pass after the last one allowed.
	for _ in 0...budget {
		let next: T = T(top + 1)
		let nextWeight: T = topWeight * h / next
		let afterNext: T = T(top + 2)
		let ratio: T = h / afterNext
		let gap: T = one - ratio
		guard gap > T.zero else {
			throw BusinessMathError.calculationFailed(
				operation: operation, reason: "The weights do not decrease above the mode", suggestions: [])
		}
		let tail: T = nextWeight / gap
		let floor: T = cutoff * modeWeight
		if tail < floor { break }
		top += 1
		topWeight = nextWeight
		steps += 1
		if steps > budget {
			throw BusinessMathError.calculationFailed(
				operation: operation, reason: "More than \(budget) terms are needed above the mode",
				suggestions: ["The non-centrality is too large for the budget"])
		}
	}

	// The central CDF at the top of the window, directly.
	let topShape: T = shape + T(top)
	var value: T = regularizedLowerIncompleteGamma(a: topShape, x: y)
	guard !value.isNaN else {
		throw BusinessMathError.calculationFailed(
			operation: operation, reason: "The central chi-squared CDF is not a number at shape \(topShape)", suggestions: [])
	}

	let logY: T = T.log(y)
	var sum: T = T.zero
	var index = top
	var weight: T = topWeight
	var term: T = T.zero
	var termShape: T = T.zero
	var termKnown = false
	var below = 0
	// One pass for each index from `top` down to 0 at most.
	for _ in 0...top {
		let contribution: T = weight * value
		sum += contribution
		if index == 0 { break }
		if index <= mode {
			// The weights still to come, below `index`, are at most a geometric tail from the next one.
			let nextWeight: T = weight * T(index) / h
			let ratio: T = T(index - 1) / h
			let gap: T = one - ratio
			if gap > T.zero, sum > T.zero {
				let tail: T = nextWeight / gap
				let floor: T = cutoff * sum
				if tail < floor { break }
			}
			below += 1
			if below > 2 * budget {
				throw BusinessMathError.calculationFailed(
					operation: operation, reason: "More than \(2 * budget) terms are needed below the mode",
					suggestions: ["The non-centrality is too large for the budget"])
			}
		}
		// Step down one term: P(a) = P(a + 1) + y^a e^-y / Gamma(a + 1), with a the lower shape.
		let lowerShape: T = shape + T(index - 1)
		if termKnown, term > termFloor {
			term = term * termShape / y
		} else {
			let scaled: T = lowerShape * logY
			let logGammaTerm: T = T.logGamma(lowerShape + one)
			let logTerm: T = scaled - y - logGammaTerm
			term = T.exp(logTerm)
			termKnown = true
		}
		termShape = lowerShape
		value += term
		weight = weight * T(index) / h
		index -= 1
	}
	return Swift.min(Swift.max(sum, T.zero), one)
}
