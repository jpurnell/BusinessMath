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
/// Every weight is a product of the weight at the mode, and every central CDF below the top of the window
/// differs from the top's by a sum of products of one directly formed term, so an error in either is a
/// relative error in the answer. Until 2026-12-22 both were exponents of numbers of size `h ln h`
/// (`exp(m ln h - h - ln m!)` and `exp(a ln y - y - lnGamma(a + 1))`), worth up to 6.6e4 units in the
/// last place in `Double` and 9e4 in `RealDecimal128` at a non-centrality of a few thousand. The weight is
/// now Loader's form (`poissonProbability(count:mean:)`) and the term is formed where its logarithm
/// is of order one and carried to the top of the window by exact multiplications
/// (`gammaStepTerm(shape:scaled:logY:stepLimit:floor:)`). What remains is the recurrences' rounding,
/// tens of units, and, in `RealDecimal128`, the central CDF's own error at shapes below about 1,500 and
/// the rounding of `x / 2` and `lambda / 2` when the arguments use all 34 digits.
/// `NonCentralChi2TLargeTests` and `project/plans/DECIMAL_READINESS.md` hold the measurements.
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

	// The weight at the mode, h^mode e^-h / mode!, by Loader's form: every other weight is a product of it, so the rounding of
	// `exp(mode ln h - h - ln mode!)` (three terms of size h ln h) was a relative error in the whole answer.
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

	// The central CDF at the top of the window, directly.
	let topShape: T = shape + T(top)
	var value: T = regularizedLowerIncompleteGamma(a: topShape, x: y)
	guard !value.isNaN else {
		throw BusinessMathError.calculationFailed(
			operation: operation, reason: "The central chi-squared CDF is not a number at shape \(topShape)", suggestions: [])
	}

	let logY: T = T.log(y)
	// The most multiplications a directly formed term may take: the walk's length and the central CDF's own budget at the top, so
	// forming it costs no more than the rest of the call.
	let stepLimit: Int = top + incompleteFunctionIterationBudget(shape: topShape)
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
			// Every term below is a product of this one, so its error is a relative error in all of them.
			term = gammaStepTerm(shape: lowerShape, scaled: y, logY: logY, stepLimit: stepLimit, floor: termFloor)
			termKnown = true
		}
		termShape = lowerShape
		value += term
		weight = weight * T(index) / h
		index -= 1
	}
	return Swift.min(Swift.max(sum, T.zero), one)
}

/// `y^a e^(-y) / Γ(a + 1)`, the step `P(a, y) - P(a + 1, y)` of the incomplete gamma, to a relative error of a few `ε` times the
/// square root of the number of steps it takes, where a logarithm of it could not be.
///
/// The mixture forms this term once, at the top of its window, and derives every term below it by multiplication, so the term's
/// relative error is the relative error of most of the answer. Its logarithm is not of order one there: the top of the window is
/// the mode of the Poisson weights plus about `13 sqrt(lambda / 2)`, and `x / 2` may be thousands below it, where
/// `ln(y^a e^(-y) / Γ(a + 1))` is of size `(a - y)² / (2a)` (300 at `lambda` = 3,000 and `x` ten standard deviations under the
/// mean), so `exp` of any one-word logarithm, whose absolute error is at least that size times `ε`, is hundreds of units in the last
/// place wrong. The direct form `a ln y - y - lnΓ(a + 1)`, three numbers of size `a ln a`, was worse still: 1.2e4 units in
/// `Double` and 2.5e4 in `RealDecimal128` at `lambda` = 3,000 (measured 2026-12-22 against mpmath by replacing the term alone).
///
/// So the term is formed where its logarithm is of order one, at `a0 = a - k` with `k = floor(a - y)` (the shape nearest `y` from
/// above, and not below 3), by Loader's form (``logPoissonDensity(shape:mean:)``), and carried up to `a` by the exact recurrence
/// `t(a0 + i) = t(a0 + i - 1) · y / (a0 + i)`, `k` multiplications whose roundings are independent. Where `a` is within one of `y`,
/// below 3, or more than `stepLimit` above `y`, or where the term is under `floor` (the walk re-forms such a term at every step, and
/// its last bits do not reach the answer), the logarithm is used: Loader's from a shape of 3, the direct form below it, where its
/// terms are small.
///
/// - Parameters:
///   - a: The shape, positive.
///   - y: The argument, positive and finite.
///   - logY: `ln y`, for the direct form below a shape of 3.
///   - stepLimit: The most multiplications to take (the mixture passes the length of its window plus the central CDF's iteration
///     budget at its top, so this costs no more than the rest of the call).
///   - floor: The smallest product that keeps its bits.
func gammaStepTerm<T: Real>(shape a: T, scaled y: T, logY: T, stepLimit: Int, floor: T) -> T {
	let one: T = 1
	let three: T = 3
	guard a >= three else {
		let scaled: T = a * logY
		let logGammaTerm: T = T.logGamma(a + one)
		let logTerm: T = scaled - y - logGammaTerm
		return T.exp(logTerm)
	}
	let logDirect: T = logPoissonDensity(shape: a, mean: y)
	let direct: T = T.exp(logDirect)
	// A term under the floor is re-formed at every step of the walk until the terms rise above it; the logarithm, accurate to far
	// better than the factor of 2^60 the floor has to spare, says which side it is on, so the product is taken only for a term the
	// recurrence will carry, about once a call.
	guard direct > floor else { return direct }
	let excess: T = a - y
	let room: T = a - three
	let reach: T = Swift.min(excess, room)
	guard reach >= one, let steps = wholeNumberFloor(reach), steps <= stepLimit else { return direct }
	let anchor: T = a - T(steps)
	let logAnchor: T = logPoissonDensity(shape: anchor, mean: y)
	var term: T = T.exp(logAnchor)
	for step in 1...steps {
		let shape: T = anchor + T(step)
		let scaled: T = term * y
		term = scaled / shape
	}
	guard term > floor else { return direct }
	return term
}
