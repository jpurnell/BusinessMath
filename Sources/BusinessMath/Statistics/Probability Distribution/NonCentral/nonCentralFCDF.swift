import Foundation
import Numerics

/// Cumulative distribution function of the non-central F-distribution.
///
/// Computes P(F <= f | d1, d2, lambda) as the Poisson mixture of central beta CDFs:
///
/// P(F <= f | d1, d2, lambda) = sum_{j=0}^{inf} e^{-lambda/2} (lambda/2)^j / j! * I_x(d1/2 + j, d2/2)
///
/// where x = d1 * f / (d1 * f + d2) and I_x is the regularized incomplete beta function.
///
/// When lambda = 0, this reduces to the central F CDF.
///
/// ## Method
///
/// The same walk as ``nonCentralChiSquaredCDF(x:df:lambda:)``: the sum starts at the **mode** of the Poisson
/// weights (`j = floor(lambda/2)`), not at `j = 0` where `e^{-lambda/2}` has underflowed for a large `lambda`, and is
/// taken over the terms that matter and no others.
///
/// 1. Walk the weights upward from the mode until the rest of them (bounded by a geometric tail) is under
///    `ulpOfOne / 16` of the mode's weight. That fixes the top of the window.
/// 2. Evaluate `I_x(d1/2 + j, d2/2)` there directly.
/// 3. Walk down to the mode and below by the exact recurrence
///    `I_x(a, b) = I_x(a + 1, b) + x^a (1 - x)^b / (a B(a, b))`, in which every term added is positive, so no
///    cancellation destroys a small result. The sum stops when the weights still to come, bounded by their own
///    geometric tail, are under `ulpOfOne / 16` of the sum so far.
///
/// Every weight is a product of the weight at the mode, and every term below the top of the window a product of a term formed
/// directly, so an error in either is a relative error in the answer. Both are formed without numbers of size `h ln h` or
/// `a ln a` (2026-12-22): the mode weight by Loader's form (``poissonProbability(count:mean:)``), and a term's `lnB(a, d2/2)` at a
/// large first shape by `logGammaDifferenceAtLargeShape(a:b:)` where the second shape is too small for Loader's beta density.
/// The direct forms had been worth 1e-12 at a non-centrality of a few thousand, and their last bits followed the platform's
/// `lgamma`: 7.0e-13 on macOS and 2.5e-12 on Linux at `(6, 3, 9, 3000)`, 4e-14 and below on both after.
///
/// The tolerance comes from the type and the number of terms is bounded by the incomplete beta's own budget for a
/// shape of `lambda / 2` (see `incompleteFunctionIterationBudget(shape:)`); reaching it throws, where the previous
/// code stopped silently at 500 terms (and, for a `lambda` above about 1,400, summed from a weight that had already
/// underflowed to zero and returned 0). The previous tolerance was `2^-50` for every type.
///
/// - Parameters:
///   - f: Value at which to evaluate (f >= 0).
///   - df1: Numerator degrees of freedom (> 0).
///   - df2: Denominator degrees of freedom (> 0).
///   - lambda: Non-centrality parameter (>= 0, finite).
/// - Returns: P(F <= f) in [0, 1].
/// - Throws: ``BusinessMathError/invalidInput(message:value:expectedRange:)`` if f < 0, df1/df2 <= 0, or lambda < 0 or not
///   finite; ``BusinessMathError/calculationFailed(operation:reason:suggestions:)`` if the mixture needs more terms
///   than its budget (a non-centrality of about 1e12 or more).
public func nonCentralFCDF<T: Real>(f: T, df1: Int, df2: Int, lambda: T) throws -> T {
	guard f >= T.zero else {
		throw BusinessMathError.invalidInput(
			message: "F-statistic must be non-negative",
			value: "\(f)", expectedRange: "[0, inf)")
	}
	guard df1 > 0 else {
		throw BusinessMathError.invalidInput(
			message: "Numerator degrees of freedom must be positive",
			value: "\(df1)", expectedRange: "(0, inf)")
	}
	guard df2 > 0 else {
		throw BusinessMathError.invalidInput(
			message: "Denominator degrees of freedom must be positive",
			value: "\(df2)", expectedRange: "(0, inf)")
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

	// Central case: delegate to central F CDF
	if lambda == T.zero {
		return try fCDF(f: f, df1: df1, df2: df2)
	}

	if f == T.zero { return T.zero }
	if !f.isFinite { return T(1) }

	let d1: T = T(df1)
	let d2: T = T(df2)
	let numerator: T = d1 * f
	let halfLambda: T = lambda / T(2)
	// `d1 * f` overflows for `f` near the largest finite number and `inf / inf` is `nan`, which the beta then refused (it threw
	// for `f` = 1.7e308 with `df1` of 3). The same argument and its complement are `f / (f + d2/d1)` and `(d2/d1) / (f + d2/d1)`.
	guard numerator.isFinite else {
		let ratio: T = d2 / d1
		let shifted: T = f + ratio
		let upper: T = f / shifted
		let gap: T = ratio / shifted
		return try poissonMixtureOfBeta(x: upper, complement: gap, shape: d1 / T(2), other: d2 / T(2), halfLambda: halfLambda)
	}
	let denominator: T = numerator + d2
	let x: T = numerator / denominator
	// 1 - x, formed directly: for a large f the subtraction would lose it.
	let complement: T = d2 / denominator
	// A beta argument below the smallest normal number is a rounded quotient (zero for `f` of one unit, and `d1 * f` is itself
	// rounded for a subnormal `f`). There the mixture is its first term, as in ``nonCentralChiSquaredCDF(x:df:lambda:)``: `e^(-h)`
	// times the central cdf from the logarithms of `d1`, `f` and the denominator.
	if x < T.leastNormalMagnitude {
		let logNumerator: T = logOfScaledProduct(d1, f, product: numerator)
		let logDenominator: T = T.log(denominator)
		let logX: T = logNumerator - logDenominator
		let central: T = regularizedIncompleteBetaBelowNormal(a: d1 / T(2), b: d2 / T(2), logArgument: logX)
		let weight: T = T.exp(-halfLambda)
		return weight * central
	}
	// The argument as two words where a shape of the mixture can reach the two-word floor (`d1/2 + j` grows with the walk): `x` and
	// `1 - x` are then not two roundings of a quotient, each off by `a ε` in the answer, and the mixture's terms use the pair.
	let words = fisherArgumentWords(scaledArgument: f, firstDegrees: d1, secondDegrees: d2, minimumShape: 0)
	return try poissonMixtureOfBeta(
		x: x, complement: complement, shape: d1 / T(2), other: d2 / T(2), halfLambda: halfLambda, words: words)
}

/// `sum_j Poisson(j; h) I_x(shape + j, other)`, by the walk described at ``nonCentralFCDF(f:df1:df2:lambda:)``.
///
/// - Parameters:
///   - x: The beta argument, in (0, 1].
///   - complement: `1 - x`, formed by the caller without cancellation.
///   - shape: `df1 / 2`.
///   - other: `df2 / 2`.
///   - halfLambda: `h = lambda / 2`, positive and finite.
///   - words: `x` and `1 - x` as two words, where the caller has them (see ``fisherArgumentWords(scaledArgument:firstDegrees:secondDegrees:minimumShape:)``).
func poissonMixtureOfBeta<T: Real>(x: T, complement: T, shape: T, other: T, halfLambda h: T,
									words: (upper: DoubleWord<T>, lower: DoubleWord<T>)? = nil) throws -> T {
	let operation = "nonCentralFCDF"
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

	// The weight at the mode, h^mode e^-h / mode!, by Loader's form: every other weight is a product of it, so the exponent's
	// rounding in `exp(mode ln h - h - ln mode!)` (terms of size h ln h) was a relative error in the whole answer.
	let modeWeight: T = poissonProbability(count: mode, mean: h)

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

	// The central beta CDF at the top of the window, directly.
	let topShape: T = shape + T(top)
	// Above the mean of the beta the value is near one, and `x` itself is the wrong thing to hand over: for a large `f`,
	// `x` is within `1e-22` of one and rounds to the digits of the type, which moves the answer by the beta density
	// there (`~1e11` at a second shape of one half) times that rounding: 4.2e-24, where the distribution function is
	// good to one unit in the last place of one. `complement` was formed without cancellation by the caller, so the
	// symmetry `I_x(a, b) = 1 - I_{1-x}(b, a)` is taken on it. The threshold is the usual one for choosing the side.
	let flipThreshold: T = (topShape + one) / (topShape + other + T(2))
	var value: T
	if let pair = words, Swift.max(topShape, other) > twoWordShapeFloor() {
		value = try regularizedIncompleteBeta(upper: pair.upper, lower: pair.lower, a: topShape, b: other)
	} else if x > flipThreshold {
		let flipped: T = try regularizedIncompleteBeta(x: complement, a: other, b: topShape)
		value = one - flipped
	} else {
		value = try regularizedIncompleteBeta(x: x, a: topShape, b: other)
	}
	guard !value.isNaN else {
		throw BusinessMathError.calculationFailed(
			operation: operation, reason: "The central beta CDF is not a number at shape \(topShape)", suggestions: [])
	}

	let logX: T = words.map { wordLogarithm($0.upper) } ?? T.log(x)
	let logComplement: T = words.map { wordLogarithm($0.lower) } ?? T.log(complement)
	let logBetaOther: T = T.logGamma(other)
	let weightedOther: T = other * logComplement
	var sum: T = T.zero
	var index = top
	var weight: T = topWeight
	var term: T = T.zero
	var termKnown = false
	var below = 0
	// How many terms below the mode the walk may take. The cap was `2 * budget`, sized for the central beta function's
	// iteration, but a term of this walk costs one multiplication, and a distribution function in its far lower tail
	// (`p` of 1e-13 and below) is dominated by terms near `j = 0`, `mode` of them away: at a non-centrality of 6,500
	// `Double`'s cap of 2,244 stopped the walk a thousand terms short and threw (ten of the sweep's cases). The walk can
	// never take more than `top` steps (it ends at `j = 0`), so the cap is that, bounded by the same ten million the
	// budget is clamped to.
	let belowLimit: Int = Swift.max(2 * budget, Swift.min(top + 1, 10_000_000))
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
			if below > belowLimit {
				throw BusinessMathError.calculationFailed(
					operation: operation, reason: "More than \(belowLimit) terms are needed below the mode",
					suggestions: ["The non-centrality is too large for the budget"])
			}
		}
		// Step down one term: I(a) = I(a + 1) + x^a (1 - x)^b / (a B(a, b)), with a the lower shape.
		let lowerShape: T = shape + T(index - 1)
		if termKnown, term > termFloor {
			// term(a) = term(a + 1) (a + 1) / (x (a + b)).
			let upperShape: T = lowerShape + one
			let scale: T = x * (lowerShape + other)
			term = term * upperShape / scale
		} else {
			// `x^a (1 - x)^b / (a B(a, b))`: at a large shape the three log gammas of the direct form are of size `a ln a`, and
			// the prefactor's own density form (as in the incomplete beta) is of order one.
			let logShape: T = T.log(lowerShape)
			let logTerm: T
			let threshold: T = saddlePointShapeThreshold()
			if let pair = words,
				let density = logBetaDensityLargeShapeWords(a: lowerShape, b: other, upper: pair.upper, lower: pair.lower, minimumShape: threshold) {
				let prefix: T = density + logX + logComplement
				logTerm = prefix - logShape
			} else {
				let scaledLog: T = lowerShape * logX
				let logBeta: T
				if let difference = logGammaDifferenceAtLargeShape(a: lowerShape, b: other) {
					// A large first shape with a second one too small for Loader's form (`df2` of 66 and below in `Double`): the
					// difference `lnΓ(a) - lnΓ(a + b)` by Stirling, of size `b ln a`, not two log gammas of size `a ln a`.
					logBeta = logBetaOther + difference
				} else {
					let logBetaLower: T = T.logGamma(lowerShape)
					let logBetaSum: T = T.logGamma(lowerShape + other)
					logBeta = logBetaLower + logBetaOther - logBetaSum
				}
				let partial: T = scaledLog + weightedOther
				logTerm = partial - logShape - logBeta
			}
			term = T.exp(logTerm)
			termKnown = true
		}
		value += term
		weight = weight * T(index) / h
		index -= 1
	}
	return Swift.min(Swift.max(sum, T.zero), one)
}
