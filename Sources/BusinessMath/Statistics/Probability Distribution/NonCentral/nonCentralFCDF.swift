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
/// `a ln a` (2026-12-22): the mode weight by Loader's form (then `poissonProbability(count:mean:)`, removed on
/// 2026-12-25 when the two-word walks had left it without a caller), and a term's `lnB(a, d2/2)` at a
/// large first shape by a Stirling difference where the second shape was too small for Loader's beta density (that function,
/// `logGammaDifferenceAtLargeShape(a:b:)`, was removed on 2026-12-25, when nothing called it any longer).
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
@_specialize(exported: true, where T == Double)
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
	let arithmetic = DoubleWordArithmetic<T>()
	let halfLambdaWord = exactHalf(of: lambda, rounded: halfLambda, arithmetic: arithmetic)
	// `d1 * f` overflows for `f` near the largest finite number and `inf / inf` is `nan`, which the beta then refused (it threw
	// for `f` = 1.7e308 with `df1` of 3). The same argument and its complement are `f / (f + d2/d1)` and `(d2/d1) / (f + d2/d1)`.
	guard numerator.isFinite else {
		let ratio: T = d2 / d1
		let shifted: T = f + ratio
		let upper: T = f / shifted
		let gap: T = ratio / shifted
		return try poissonMixtureOfBeta(
			x: DoubleWord(high: upper, low: 0), complement: DoubleWord(high: gap, low: 0), shape: d1 / T(2), other: d2 / T(2),
			halfLambda: halfLambdaWord)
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
	// The argument as two words from the exact product `d1 f`: `x` and `1 - x` are then not two roundings of a quotient, each raised
	// to the length of the window by the walk's recurrence. Where the product cannot be split the rounded quotients stand.
	let xWord: DoubleWord<T>
	let yWord: DoubleWord<T>
	if let words = fisherArgumentWords(scaledArgument: f, firstDegrees: d1, secondDegrees: d2, minimumShape: 0) {
		xWord = words.upper
		yWord = words.lower
	} else {
		xWord = DoubleWord(high: x, low: 0)
		yWord = DoubleWord(high: complement, low: 0)
	}
	return try poissonMixtureOfBeta(x: xWord, complement: yWord, shape: d1 / T(2), other: d2 / T(2), halfLambda: halfLambdaWord)
}

/// `sum_j Poisson(j; h) I_x(shape + j, other)`, by the walk described at ``nonCentralFCDF(f:df1:df2:lambda:)``.
///
/// As in the non-central chi-squared and t since 2026-12-23, every recurrence of the walk (the weights, the step terms, the
/// incomplete betas they build and the sum) is carried in two words of the working type from two-word `x`, `1 - x` and `h`; the
/// step term is ``incompleteBetaStepTermScaled(a:b:x:y:arithmetic:)``, formed without the exponential of a large number; the
/// incomplete beta at the top of the window is that term times the two-word continued fraction; and weights, terms, values and the
/// sum carry their exponents apart (`ScaledWord`), so a result under the smallest normal number is rounded once. Until 2026-12-24 the walk was in
/// one word with `x` in one word in its recurrence, and measured up to 3.6e-14 in `Double` and 5.8e-31 in `RealDecimal128` on
/// `nonCentralLargeLambda.json`.
///
/// - Parameters:
///   - x: The beta argument, in (0, 1].
///   - complement: `1 - x`.
///   - shape: `df1 / 2`.
///   - other: `df2 / 2`.
///   - halfLambda: `h = lambda / 2`, positive and finite.
func poissonMixtureOfBeta<T: Real>(
	x: DoubleWord<T>, complement y: DoubleWord<T>, shape: T, other: T, halfLambda: DoubleWord<T>
) throws -> T {
	let operation = "nonCentralFCDF"
	let h: T = halfLambda.high
	guard let mode = wholeNumberFloor(h) else {
		throw BusinessMathError.calculationFailed(
			operation: operation, reason: "The non-centrality \(h) * 2 is too large for the Poisson mixture",
			suggestions: ["Non-centralities above about 1e12 are not supported"])
	}
	let one: T = 1
	let arithmetic = DoubleWordArithmetic<T>()
	// `x` and `h` with their exponents carried apart, as in ``poissonMixtureOfChiSquared(halfX:shape:halfLambda:)``.
	let scaledX = arithmetic.scaled(x)
	let scaledH = arithmetic.scaled(halfLambda)
	let cutoff: T = T.ulpOfOne / T(16)
	let budget = incompleteFunctionIterationBudget(shape: h)

	// The weight at the mode, h^mode e^-h / mode!, to two words (``poissonWeightScaled(count:mean:arithmetic:)``): every other
	// weight is a product of it, so its rounding is a relative error in the whole answer, and where the answer is next to one
	// that is all of its error.
	var topWeight = poissonWeightScaled(count: mode, mean: halfLambda, arithmetic: arithmetic)
	let modeWeight: T = arithmetic.collapsed(topWeight)

	// Up the weights to the top of the window.
	var top = mode
	var steps = 0
	// At most `budget + 1` passes: the budget check below throws on the pass after the last one allowed.
	for _ in 0...budget {
		let next: T = T(top + 1)
		let nextWeight = arithmetic.divide(arithmetic.multiply(topWeight, scaledH), next)
		let afterNext: T = T(top + 2)
		let ratio: T = h / afterNext
		let gap: T = one - ratio
		guard gap > T.zero else {
			throw BusinessMathError.calculationFailed(
				operation: operation, reason: "The weights do not decrease above the mode", suggestions: [])
		}
		let tail: T = arithmetic.collapsed(nextWeight) / gap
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

	// The step term at the top's own shape, and the central beta CDF there as a multiple of it: the continued fraction's prefactor
	// `x^a y^b / (a B(a, b))` is the term itself, and in the swapped form `1 - I_y(b, a)` it is the term times `a / b`.
	let topShape: T = shape + T(top)
	var term = try walkBetaStepTerm(a: topShape, b: other, x: x, y: y, arithmetic: arithmetic)
	var termShape: T = topShape
	var value: ScaledWord<T>
	if y.high <= T.zero {
		value = arithmetic.scaled(one)
	} else {
		let limit: Int = incompleteFunctionIterationBudget(shape: Swift.max(topShape, other))
		let shapes: T = topShape + other
		let flipThreshold: T = (topShape + one) / (shapes + T(2))
		if x.high > flipThreshold {
			guard let fraction = continuedFractionBetaTwoWord(x: y, a: other, b: topShape, maxIterations: limit) else {
				throw BusinessMathError.calculationFailed(
					operation: operation, reason: "The central beta CDF did not converge at shape \(topShape)", suggestions: [])
			}
			let scaledTerm = arithmetic.divide(arithmetic.multiply(term, topShape), other)
			value = arithmetic.complement(arithmetic.multiply(scaledTerm, fraction))
		} else {
			guard let fraction = continuedFractionBetaTwoWord(x: x, a: topShape, b: other, maxIterations: limit) else {
				throw BusinessMathError.calculationFailed(
					operation: operation, reason: "The central beta CDF did not converge at shape \(topShape)", suggestions: [])
			}
			value = arithmetic.multiply(term, fraction)
		}
	}

	var sum = arithmetic.scaled(T.zero)
	var index = top
	var weight = topWeight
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
		sum = arithmetic.add(sum, arithmetic.multiply(weight, value))
		if index == 0 { break }
		if index <= mode {
			// The weights still to come, below `index`, are at most a geometric tail from the next one.
			let ratio: T = T(index - 1) / h
			let gap: T = one - ratio
			if gap > T.zero, sum.word.high > T.zero {
				let share: T = arithmetic.ratio(weight, to: sum)
				let tail: T = share * T(index) / h
				if tail < cutoff * gap { break }
			}
			below += 1
			if below > belowLimit {
				throw BusinessMathError.calculationFailed(
					operation: operation, reason: "More than \(belowLimit) terms are needed below the mode",
					suggestions: ["The non-centrality is too large for the budget"])
			}
		}
		// Step down one term: I(a) = I(a + 1) + t(a), and t(s - 1) = t(s) s / (x (s + b - 1)), with `s` the shape the term is at.
		let span: T = termShape + other - one
		let lifted = arithmetic.divide(arithmetic.multiply(term, termShape), span)
		term = arithmetic.divide(lifted, scaledX)
		termShape -= one
		value = arithmetic.add(value, term)
		weight = arithmetic.divide(arithmetic.multiply(weight, T(index)), scaledH)
		index -= 1
	}
	let total: T = arithmetic.collapsed(sum)
	return Swift.min(Swift.max(total, T.zero), one)
}
