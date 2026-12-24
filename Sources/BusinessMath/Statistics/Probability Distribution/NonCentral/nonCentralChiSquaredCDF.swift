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
	let arithmetic = DoubleWordArithmetic<T>()
	let yFactor = arithmetic.recurrenceFactor(halfX)
	let hFactor = arithmetic.recurrenceFactor(halfLambda)
	let cutoff: T = T.ulpOfOne / T(16)
	let budget = incompleteFunctionIterationBudget(shape: h)
	let one: T = 1
	// A term below this is within 2^60 of the subnormal range, where it has lost bits that the
	// recurrence would carry into every term above it; it is formed afresh instead.
	let termFloor: T = T.leastNormalMagnitude * powerOfTwo(60) as T

	// The weight at the mode, h^mode e^-h / mode!, by Loader's form (``poissonWeight(count:mean:)``): every other weight is a product of it, so the rounding of
	// `exp(mode ln h - h - ln mode!)` (three terms of size h ln h) was a relative error in the whole answer. The mode is within one
	// of `h`.
	let modeWeight: T = poissonWeight(count: mode, mean: h)

	// Up the weights to the top of the window.
	var top = mode
	// The weight at the count `m` moves by the relative `(m - h) / h` times a change in `h`: the second word of `h`, to first order.
	// (A non-centrality whose half has underflowed to zero has no second word, and no quotient by it.)
	let modeGap: T = T(mode) - h
	let relative: T = h > T.zero ? modeGap * halfLambda.low / h : T.zero
	var topWeight = DoubleWord<T>(high: modeWeight, low: modeWeight * relative)
	var steps = 0
	// At most `budget + 1` passes: the budget check below throws on the pass after the last one allowed.
	for _ in 0...budget {
		let next: T = T(top + 1)
		let nextWeight = arithmetic.scale(topWeight, by: hFactor, over: next)
		let afterNext: T = T(top + 2)
		let ratio: T = h / afterNext
		let gap: T = one - ratio
		guard gap > T.zero else {
			throw BusinessMathError.calculationFailed(
				operation: operation, reason: "The weights do not decrease above the mode", suggestions: [])
		}
		let tail: T = nextWeight.high / gap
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

	// The most multiplications a directly formed term may take: the walk's length and the central CDF's own budget at the top, so
	// forming it costs no more than the rest of the call.
	let topShape: T = shape + T(top)
	let stepLimit: Int = top + incompleteFunctionIterationBudget(shape: topShape)
	// The step term at the top's own shape, `t(a) = y^a e^-y / Γ(a + 1)`: the term one step down is `t(a) a / y`.
	var term = gammaStepTerm(shape: topShape, scaled: yFactor, stepLimit: stepLimit, floor: termFloor, arithmetic: arithmetic)
	var termShape: T = topShape
	// The central CDF at the top of the window, as a multiple of that term: its own prefactor `y^a e^-y / Γ(a)` is `a t(a)`, and
	// taken from a logarithm below the saddle-point threshold it is an exponent of three numbers of size `a ln a` (1,447 units in the
	// last place of `RealDecimal128` at `(1384.03…, 1157, 54.56…)`, a shape of 693, where the window is narrow and the top's value is
	// most of the answer). The series or continued fraction that multiplies it is summed in two words, at the two-word `y`.
	guard let expansion = incompleteGammaOverStepTerm(a: topShape, x: yFactor, arithmetic: arithmetic) else {
		throw BusinessMathError.calculationFailed(
			operation: operation, reason: "The central chi-squared CDF did not converge at shape \(topShape)", suggestions: [])
	}
	var value: DoubleWord<T>
	switch expansion {
	case .lower(let ratio):
		value = arithmetic.multiply(term, ratio)
	case .upper(let ratio):
		let tail = arithmetic.multiply(term, ratio)
		value = arithmetic.subtract(DoubleWord(high: one, low: 0), tail)
	}

	var sum = DoubleWord<T>(high: 0, low: 0)
	var index = top
	var weight = topWeight
	var below = 0
	// One pass for each index from `top` down to 0 at most.
	for _ in 0...top {
		let contribution = arithmetic.multiply(weight, value)
		sum = arithmetic.add(sum, contribution)
		if index == 0 { break }
		if index <= mode {
			// The weights still to come, below `index`, are at most a geometric tail from the next one.
			let nextWeight: T = weight.high * T(index) / h
			let ratio: T = T(index - 1) / h
			let gap: T = one - ratio
			if gap > T.zero, sum.high > T.zero {
				let tail: T = nextWeight / gap
				let floor: T = cutoff * sum.high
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
		if term.high > termFloor {
			term = arithmetic.scale(term, times: termShape, over: yFactor)
		} else {
			// Every term below is a product of this one, so its error is a relative error in all of them.
			term = gammaStepTerm(shape: lowerShape, scaled: yFactor, stepLimit: stepLimit, floor: termFloor, arithmetic: arithmetic)
		}
		termShape = lowerShape
		value = arithmetic.add(value, term)
		weight = arithmetic.scale(weight, times: T(index), over: hFactor)
		index -= 1
	}
	let total: T = sum.rounded
	return Swift.min(Swift.max(total, T.zero), one)
}

/// `y^a e^(-y) / Γ(a + 1)`, the step `P(a, y) - P(a + 1, y)` of the incomplete gamma, to a few units in the last place, where a
/// logarithm of it could not be.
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
/// above), and carried up to `a` by the exact recurrence `t(a0 + i) = t(a0 + i - 1) · y / (a0 + i)`, `k` multiplications in two
/// words. At `a0` of 3 or more the term is Loader's form (``poissonDensity(shape:mean:)``). Below 3 (`y` under 3) the anchor is
/// the bottom of the shapes' own lattice, `t(0) = e^-y` for a whole shape and `t(1/2) = 2 sqrt(y / π) e^-y` for a half-integer one:
/// an exponential and a square root, where `a0 ln y` for a small `y` is again a large number (`3 ln 1e-6` is 41, which cost the
/// lower tail at a small `x` tens of units in the last place before 2026-12-23).
///
/// Where `a` is more than `stepLimit` above the anchor the term is Loader's form at `a` itself with its deviance summed in two
/// words (`gammaStepTermByDeviance`), which costs no steps, or, where that series does not apply (`y` under a tenth of `a`), the
/// walk all the same, which is then short. Where `a` is below `y` or within one of it, or where the term is under `floor` (the walk
/// re-forms such a term at every step, and its last bits do not reach the answer), the one-word form at `a` is used.
///
/// - Parameters:
///   - a: The shape, positive, a whole number of halves (any other shape takes the logarithm).
///   - y: The argument, positive and finite, as the factor of the recurrence.
///   - stepLimit: The most multiplications to take (the mixture passes the length of its window plus the central CDF's iteration
///     budget at its top, so this costs no more than the rest of the call).
///   - floor: The smallest product that keeps its bits.
///   - arithmetic: The two-word arithmetic of `T`.
func gammaStepTerm<T: Real>(
	shape a: T, scaled yFactor: RecurrenceFactor<T>, stepLimit: Int, floor: T, arithmetic: DoubleWordArithmetic<T>
) -> DoubleWord<T> {
	let one: T = 1
	let three: T = 3
	let y: T = yFactor.word.high
	let direct: T = gammaStepTermByLogarithm(shape: a, scaled: y)
	// A term under the floor is re-formed at every step of the walk until the terms rise above it; the logarithm, accurate to far
	// better than the factor of 2^60 the floor has to spare, says which side it is on, so the product is taken only for a term the
	// recurrence will carry, about once a call.
	let single = DoubleWord<T>(high: direct, low: 0)
	guard direct > floor else { return single }
	let excess: T = a - y
	guard excess >= one, let wanted = wholeNumberFloor(excess), let whole = wholeNumberFloor(a) else { return single }
	// The anchor: `a - wanted` where that is 3 or more, and otherwise the bottom of the lattice, 0 or 1/2.
	let base: T = a - T(whole)
	let half: T = one / 2
	let nearest: T = a - T(wanted)
	let steps: Int
	var term: DoubleWord<T>
	if nearest >= three {
		steps = wanted
		term = DoubleWord(high: poissonDensity(shape: nearest, mean: y), low: 0)
	} else if base == T.zero {
		steps = whole
		term = DoubleWord(high: T.exp(-y), low: 0)
	} else if base == half {
		steps = whole
		let scaledRoot: T = T.sqrt(y / T.pi)
		let decay: T = T.exp(-y)
		term = arithmetic.multiply(arithmetic.exactProduct(scaledRoot, decay), 2)
	} else {
		return single
	}
	guard steps >= 1 else { return single }
	// The anchor was formed at the leading word of `y`: `t(a0; y)` moves by the relative `(a0 - y) / y` times a change in `y`, the
	// second word of `y` to first order (zero in a binary type, whose halves are exact).
	let anchorShape: T = a - T(steps)
	let anchorGap: T = anchorShape - y
	let relative: T = anchorGap * yFactor.word.low / y
	term = arithmetic.add(term, term.high * relative)
	if steps > stepLimit {
		// Too far from the anchor to walk at the mixture's own cost: Loader's form at `a` itself, its deviance summed in two words.
		if let formed = gammaStepTermByDeviance(shape: a, scaled: yFactor.word, arithmetic: arithmetic) {
			return DoubleWord(high: formed, low: 0)
		}
		// The deviance's series does not apply: `y` is under a tenth of `a`, where the deviance is more than `1.4 a`, so a term
		// above the floor has a shape under `-ln(floor) / 1.4` (about 480 in `Double` and 10,000 in `RealDecimal128`) and the walk
		// from the anchor is at most that long. A longer one is refused.
		let depth: T = -T.log(floor)
		guard T(steps) <= depth else { return single }
	}
	let anchor: T = a - T(steps)
	for step in 1...steps {
		let shape: T = anchor + T(step)
		term = arithmetic.scale(term, by: yFactor, over: shape)
	}
	guard term.high > floor else { return single }
	return term
}

/// `y^a e^(-y) / Γ(a + 1)` in one word at the shape itself: Loader's form from a shape of 3 (``poissonDensity(shape:mean:)``), and
/// `exp(a ln y - y - lnΓ(a + 1))` below it. Its error is the deviance's size times `ε`.
private func gammaStepTermByLogarithm<T: Real>(shape a: T, scaled y: T) -> T {
	let one: T = 1
	guard a >= T(3) else {
		let scaled: T = a * T.log(y)
		let logGammaTerm: T = T.logGamma(a + one)
		let logTerm: T = scaled - y - logGammaTerm
		return T.exp(logTerm)
	}
	return poissonDensity(shape: a, mean: y)
}

/// `y^a e^(-y) / Γ(a + 1) = exp(-S(a) - D(a, y)) / sqrt(2π a)` for a shape of 3 or more, with the deviance `D` summed in two words
/// (``binomialDevianceWord(a:mean:arithmetic:)``) so that a large one costs no more than a small one; `nil` where its series does
/// not apply (`y` below about a tenth of `a`).
private func gammaStepTermByDeviance<T: Real>(shape a: T, scaled y: DoubleWord<T>, arithmetic: DoubleWordArithmetic<T>) -> T? {
	guard a >= T(3), let deviance = binomialDevianceWord(a: a, mean: y, arithmetic: arithmetic) else { return nil }
	let stirling: T = stirlingRemainderAnywhere(a)
	let exponent = arithmetic.add(arithmetic.negate(deviance), -stirling)
	let mass: T = T.exp(exponent.high)
	let corrected: T = mass + mass * exponent.low
	let width: T = 2 * T.pi * a
	return corrected / T.sqrt(width)
}
