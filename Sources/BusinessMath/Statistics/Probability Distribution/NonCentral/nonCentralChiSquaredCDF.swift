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
/// Every weight is a product of the weight at the mode, and every central CDF of the window is a multiple of one step term
/// `y^a e^(-y) / Γ(a + 1)` or a sum of products of it, so an error in the weight or the term is a relative error in the answer.
///
/// - Until 2026-12-22 both were exponents of numbers of size `h ln h` (`exp(m ln h - h - ln m!)` and
///   `exp(a ln y - y - lnGamma(a + 1))`), worth up to 6.6e4 units in the last place in `Double` and 9e4 in `RealDecimal128` at a
///   non-centrality of a few thousand. The weight became Loader's form and the term is formed where its logarithm is of order one
///   and carried to the top of the window by exact multiplications.
/// - Until 2026-12-23 the walk was in the working type's one word. That left the recurrences' own rounding (36 units in the last
///   place in `Double` and 117 in `RealDecimal128` on `nonCentralChi2TLarge.json`), the rounding of `x / 2` and `lambda / 2` for
///   34-digit decimal arguments, raised to the length of the window (441 of the 515 units at `(2370.16…, 53, 2708.12…)`), and the
///   central CDF's prefactor at the top of the window, an exponent of numbers of size `a ln a` below the saddle-point threshold
///   (1,447 units at `(1384.03…, 1157, 54.56…)`). The walk is now carried in two words (`DoubleWord`) from two-word halves
///   (`exactHalf(of:rounded:arithmetic:)`), the central CDF at the top is the step term times a series or continued fraction summed
///   in two words (`incompleteGammaOverStepTerm(a:x:arithmetic:)`), and the weight and the term keep their square root outside
///   the exponential (`poissonDensity(shape:mean:)`).
///
/// What remains is the rounding of the two numbers formed in one word, the weight at the mode and the step term at its anchor:
/// at most 3 units in the last place in `Double` and 10 in `RealDecimal128` over the 269 chi-squared cases of
/// `nonCentralChi2TLarge.json` and `nonCentralChi2TResiduals.json` (non-centralities from 5e-324 to 10,000, 1 to 20,000 degrees of
/// freedom, results down to 1e-4918). `NonCentralChi2TLargeTests`, `NonCentralChi2TResidualsTests` and
/// `project/plans/DECIMAL_READINESS.md` hold the measurements.
///
/// The two-word walk does about ten times the arithmetic of the one-word walk it replaces. This function is specialized for
/// `Double` (`@_specialize`), where it is faster than before the change; a decimal type pays the difference (4.8 times at
/// ordinary arguments, measured in a release build). The series or continued fraction at the top of the window takes a number of
/// terms that grows with the square root of the degrees of freedom.
///
/// - Parameters:
///   - x: Value at which to evaluate (x >= 0).
///   - df: Degrees of freedom (> 0).
///   - lambda: Non-centrality parameter (>= 0, finite). When lambda = 0, equals central chi-squared CDF.
/// - Returns: P(X <= x) in [0, 1].
/// - Throws: ``BusinessMathError/invalidInput(message:value:expectedRange:)`` if x < 0, df <= 0, or lambda < 0 or not
///   finite; ``BusinessMathError/calculationFailed(operation:reason:suggestions:)`` if the mixture needs more terms
///   than its budget (a non-centrality of about 1e12 or more).
@_specialize(exported: true, where T == Double)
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
	let arithmetic = DoubleWordArithmetic<T>()
	let halfXWord = exactHalf(of: x, rounded: halfX, arithmetic: arithmetic)
	let halfLambdaWord = exactHalf(of: lambda, rounded: halfLambda, arithmetic: arithmetic)
	return try poissonMixtureOfChiSquared(halfX: halfXWord, shape: shape, halfLambda: halfLambdaWord)
}

/// `value / 2` as two words, given its rounding `half` to one.
///
/// In a binary type halving is exact and the second word is zero. In a decimal one a 34-digit `value` whose last digit is odd has a
/// half of 35 digits, and the rounded half is off by half a unit in its last place: the non-central chi-squared at
/// `(2370.16…, 53, 2708.12…)` took 441 units in the last place from that alone (measured 2026-12-22 by evaluating mpmath's mixture
/// at the rounded halves, and again on 2026-12-23). The second word is `(value - 2 half) / 2`, the subtraction exact.
func exactHalf<T: Real>(of value: T, rounded half: T, arithmetic: DoubleWordArithmetic<T>) -> DoubleWord<T> {
	guard arithmetic.canSplitWithReciprocal(half) else { return DoubleWord(high: half, low: 0) }
	let doubled = arithmetic.exactProduct(half, 2)
	let headGap: T = value - doubled.high
	let gap: T = headGap - doubled.low
	return DoubleWord(high: half, low: gap / 2)
}

/// `sum_j Poisson(j; h) P(shape + j, y)`, by the walk described at ``nonCentralChiSquaredCDF(x:df:lambda:)``.
///
/// Every recurrence of the walk (the weights, the step terms, the central cdfs they build and the sum) is carried in two words of
/// the working type. A recurrence of `k` steps in one word accumulates `k` roundings, and raises a rounded `y` or `h` to the `k`th
/// power: 36 units in the last place in `Double` and 117 in `RealDecimal128` on `nonCentralChi2TLarge.json` before 2026-12-23,
/// and 515 where the halves of 34-digit arguments were rounded. What is left is the two numbers formed in one word, the weight at
/// the mode and the step term at its anchor; the central cdf at the top of the window is a multiple of that term.
///
/// - Parameters:
///   - halfX: `y = x / 2`, positive and finite, as two words (``exactHalf(of:rounded:arithmetic:)``).
///   - shape: `df / 2`, a whole number of halves.
///   - halfLambda: `h = lambda / 2`, positive and finite, as two words.
func poissonMixtureOfChiSquared<T: Real>(halfX: DoubleWord<T>, shape: T, halfLambda: DoubleWord<T>) throws -> T {
	let operation = "nonCentralChiSquaredCDF"
	let h: T = halfLambda.high
	guard let mode = wholeNumberFloor(h) else {
		throw BusinessMathError.calculationFailed(
			operation: operation, reason: "The non-centrality \(h) * 2 is too large for the Poisson mixture",
			suggestions: ["Non-centralities above about 1e12 are not supported"])
	}
	let one: T = 1
	let arithmetic = DoubleWordArithmetic<T>()
	let yFactor = arithmetic.recurrenceFactor(halfX)
	// `y` and `h` with their exponents carried apart: the recurrences multiply and divide by them at every
	// step, and neither a weight far below the mode nor a step term far above `y` can underflow on the way.
	let scaledY = arithmetic.scaled(halfX)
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

	let topShape: T = shape + T(top)
	// The step term at the top's own shape, `t(a) = y^a e^-y / Γ(a + 1)`: the term one step down is `t(a) a / y`.
	var term = walkGammaStepTerm(shape: topShape, argument: halfX, arithmetic: arithmetic)
	var termShape: T = topShape
	// The central CDF at the top of the window, as a multiple of that term: its own prefactor `y^a e^-y / Γ(a)` is `a t(a)`, and
	// taken from a logarithm below the saddle-point threshold it is an exponent of three numbers of size `a ln a` (1,447 units in the
	// last place of `RealDecimal128` at `(1384.03…, 1157, 54.56…)`, a shape of 693, where the window is narrow and the top's value is
	// most of the answer). The series or continued fraction that multiplies it is summed in two words, at the two-word `y`.
	guard let expansion = incompleteGammaOverStepTerm(a: topShape, x: yFactor, arithmetic: arithmetic) else {
		throw BusinessMathError.calculationFailed(
			operation: operation, reason: "The central chi-squared CDF did not converge at shape \(topShape)", suggestions: [])
	}
	var value: ScaledWord<T>
	switch expansion {
	case .lower(let ratio):
		value = arithmetic.multiply(term, ratio)
	case .upper(let ratio):
		value = arithmetic.complement(arithmetic.multiply(term, ratio))
	}

	var sum = arithmetic.scaled(T.zero)
	var index = top
	var weight = topWeight
	var below = 0
	// The walk below the mode ends at `j = 0` at the latest, so it can take `top` steps; a far lower tail is dominated by the terms
	// near `j = 0`, `mode` of them away (see ``poissonMixtureOfBeta(x:complement:shape:other:halfLambda:)``).
	let belowLimit: Int = Swift.max(2 * budget, Swift.min(top + 1, 10_000_000))
	// One pass for each index from `top` down to 0 at most.
	for _ in 0...top {
		sum = arithmetic.add(sum, arithmetic.multiply(weight, value))
		if index == 0 { break }
		if index <= mode {
			// The weights still to come, below `index`, are at most a geometric tail from the next one: `weight · index / h` over
			// the gap, against the sum so far.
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
		// Step down one term: P(a) = P(a + 1) + t(a), and t(a - 1) = t(a) a / y. No term is formed again: carried with its exponent
		// apart, a term cannot lose bits to a subnormal on the way.
		term = arithmetic.divide(arithmetic.multiply(term, termShape), scaledY)
		termShape -= one
		value = arithmetic.add(value, term)
		weight = arithmetic.divide(arithmetic.multiply(weight, T(index)), scaledH)
		index -= 1
	}
	let total: T = arithmetic.collapsed(sum)
	return Swift.min(Swift.max(total, T.zero), one)
}
