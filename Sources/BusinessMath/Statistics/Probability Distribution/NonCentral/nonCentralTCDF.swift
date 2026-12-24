import Foundation
import Numerics

/// Cumulative distribution function of the non-central t-distribution.
///
/// Computes P(T <= t | nu, delta) where delta is the non-centrality parameter, for `T = (Z + delta) /
/// sqrt(V / nu)` with `Z` standard normal and `V` chi-squared with `nu` degrees of freedom.
///
/// ## Method
///
/// The series of Lenth (1989), "Algorithm AS 243: Cumulative distribution function of the
/// non-central t distribution", *Applied Statistics* 38, 185-189, which is also the series in
/// Boost's `non_central_t_distribution` and R's `pnt`. For `t >= 0`, with `x = t^2 / (t^2 + nu)`,
/// `d = delta^2 / 2` and `I` the regularized incomplete beta function,
///
/// P(T <= t) = Phi(-delta) + 1/2 sum_{j>=0} [ p_j I_x(j + 1/2, nu/2) + q_j I_x(j + 1, nu/2) ],
///
/// with `p_j = e^{-d} d^j / j!` and `q_j = delta e^{-d} d^j / (sqrt(2) Gamma(j + 3/2))`. For `t < 0` the
/// reflection `P(T <= t; delta) = 1 - P(T <= -t; -delta)` is taken in its complementary form:
/// since `sum_j (p_j + q_j) / 2 = Phi(delta)`, the upper tail is the sum of
/// `p_j I_{1-x}(nu/2, j + 1/2) + q_j I_{1-x}(nu/2, j + 1)` over two, with no subtraction from one, so
/// a small left-tail probability keeps its relative accuracy when `delta` is not positive.
///
/// AS 243 starts at `j = 0` with a 100-term cap and a tolerance of 1e-12. This function starts at the
/// mode of the Poisson weights (`j = floor(d)`), as Boost does, and takes the terms that matter
/// at the precision of the type: the window ends where the geometric tail of the weights is under
/// `ulpOfOne / 16` of the mode's weight (upward) or of the running sum (downward). The incomplete
/// beta is evaluated directly at the end of the window where it is smallest in relative terms, and
/// the rest of the window follows from the exact recurrence
/// `I_x(a, b) = I_x(a + 1, b) + x^a (1-x)^b Gamma(a + b) / (Gamma(a + 1) Gamma(b))`, in the direction in
/// which every term added is positive. The budget on the number of terms is the incomplete beta's own,
/// for a shape of `delta^2 / 2`; reaching it throws.
///
/// **There is no approximation for large `nu`.** The previous code switched to a corrected normal
/// approximation above 200 degrees of freedom (an error of order `1/nu`, about 1e-3 at `nu = 200`),
/// and below that integrated with a 2,000-point rectangle rule over an interval of fixed width,
/// whose error is independent of the type.
///
/// ## Accuracy
///
/// Every weight is a product of the two at the mode, and every incomplete beta of the window is a multiple of one step term
/// `x^a y^b Γ(a + b) / (Γ(a + 1) Γ(b))` or a sum of products of it, so an error in a weight or the term is a relative error in the
/// answer.
///
/// - Until 2026-12-22 both were exponents of numbers of size `d ln d` (and the step term's `b ln y` took `y`'s rounding times `b`),
///   worth 2.7e-10 (macOS) and 6.6e-10 (Linux) in `Double` at 10^6 degrees of freedom and up to 7e4 units in the last place
///   elsewhere. The weights became Loader's forms and the step term was formed near its own peak.
/// - Until 2026-12-23 the walk was in the working type's one word, with `x = t² / (t² + nu)` and `y` two separate roundings. On
///   `nonCentralChi2TLarge.json` that left 456 units in the last place in `Double` and 4,169 in `RealDecimal128`: `x` raised to the
///   length of the window (440 of the 456 at `(24, 10, 60)`); the step term's exponent where the second shape is too small for
///   Loader's form in the type (numbers of size `b ln(a + b)`: 167 units of the term at `(42, 50, 60)`); `x` and `y` not summing to
///   one inside Loader's form, a factor `exp(-n (x + y - 1))` (`(-67.5, 300, -45)`); and the window-end incomplete beta's prefactor
///   at a small `nu` (the 4,169, at `(23, 3, 20)`). The walk is now carried in two words (`DoubleWord`) with `x`, `y` and
///   `d = delta² / 2` two words made from exact products; the step term is formed without the exponential of a large number at
///   any shape (powers and exact gamma functions where a shape is 4 or less, Loader's form with two-word deviances otherwise); and
///   the window-end incomplete beta is that term times the two-word continued fraction.
///
/// What remains outside the region below is the rounding of the numbers formed in one word, the two weights at the mode and the
/// step term: at most 4 units in the last place in `Double` and 11 in `RealDecimal128` over the 588 t cases of
/// `nonCentralChi2TLarge.json` and `nonCentralChi2TResiduals.json` (non-centralities from 1e-200 to 60, 1 to 10^6 degrees of freedom,
/// `|t|` from 1e-160 to 1e150, results down to 1e-523). The two-word walk does about ten times the arithmetic of the one-word walk
/// it replaces. This function is specialized for `Double` (`@_specialize`), where it is faster than before the change; a decimal
/// type pays the difference (3.4 times at ordinary arguments, measured in a release build).
///
/// **One region keeps only its absolute accuracy:** for `t < 0` and `delta > 0` the terms of the complementary form alternate in
/// sign (`q_j < 0` after the reflection) and a small result loses digits in proportion to the cancellation, because the two
/// weights at the mode are each rounded on their own: 23 units in the last place of `RealDecimal128` at `(-0.00001, 3, 2)`, where
/// the terms cancel by a factor of 22. The absolute error there stays at the precision of the type; the sweep in
/// `project/plans/DECIMAL_READINESS.md` reports the relative error of that region separately.
///
/// - Parameters:
///   - t: Value at which to evaluate (any real number; infinities answer 0 and 1).
///   - df: Degrees of freedom (> 0).
///   - delta: Non-centrality parameter, finite. When delta = 0, equals central t CDF.
/// - Returns: P(T <= t) in [0, 1].
/// - Throws: ``BusinessMathError/invalidInput(message:value:expectedRange:)`` if df <= 0, `t` is NaN or
///   `delta` is not finite; ``BusinessMathError/calculationFailed(operation:reason:suggestions:)`` if the series needs more
///   terms than its budget (`|delta|` of about 1e6 or more).
@_specialize(exported: true, where T == Double)
public func nonCentralTCDF<T: Real>(t: T, df: Int, delta: T) throws -> T {
	guard df > 0 else {
		throw BusinessMathError.invalidInput(
			message: "Degrees of freedom must be positive",
			value: "\(df)", expectedRange: "(0, inf)")
	}
	guard !t.isNaN else {
		throw BusinessMathError.invalidInput(
			message: "The t statistic must not be NaN", value: "\(t)", expectedRange: "[-inf, inf]")
	}
	guard delta.isFinite else {
		throw BusinessMathError.invalidInput(
			message: "Non-centrality parameter must be finite", value: "\(delta)", expectedRange: "(-inf, inf)")
	}

	// Central case
	if delta == T.zero {
		return try tCDF(t: t, df: df)
	}
	if t.isInfinite { return t > T.zero ? T(1) : T.zero }

	let nu: T = T(df)
	if t == T.zero { return normalCDF(x: -delta) }
	let reflect = t < T.zero
	let positiveT: T = reflect ? -t : t
	let signedDelta: T = reflect ? -delta : delta
	let tSquared: T = positiveT * positiveT
	// A statistic whose square overflows is beyond every finite quantile: the limit answers.
	guard tSquared.isFinite else { return reflect ? T.zero : T(1) }
	let denominator: T = tSquared + nu
	let x: T = tSquared / denominator
	let y: T = nu / denominator
	// A statistic whose square has underflowed to nothing against `nu`: every incomplete beta of the series is zero (or one, in the
	// upper tail's complementary form), and either way the answer is the normal term.
	guard x > T.zero else { return normalCDF(x: -delta) }
	// `x` and `y` as two words from the exact square of `t`: the recurrences raise them to powers in the thousands. Where the
	// square cannot be split (`|t|` above about 1e145 or below about 1e-138 in `Double`) the rounded quotients stand.
	let xWord: DoubleWord<T>
	let yWord: DoubleWord<T>
	if let words = studentTArgumentWords(t: positiveT, degreesOfFreedom: nu, minimumShape: 0) {
		xWord = words.lower
		yWord = words.upper
	} else {
		xWord = DoubleWord(high: x, low: 0)
		yWord = DoubleWord(high: y, low: 0)
	}
	let result: T = try nonCentralTSeries(x: xWord, y: yWord, halfNu: nu / T(2), delta: signedDelta, upperTail: reflect)
	return Swift.min(Swift.max(result, T.zero), T(1))
}

/// What the step terms and the window-end values of the non-central t's series share: the beta argument as two words, the second
/// shape, and the limits of the anchored term.
private struct BetaWalk<T: Real> {
	/// The two-word arithmetic of `T`.
	let arithmetic: DoubleWordArithmetic<T>
	/// `x = t^2 / (t^2 + nu)`.
	let x: DoubleWord<T>
	/// `y = nu / (t^2 + nu)`, `1 - x`.
	let y: DoubleWord<T>
	/// `x` as the factor of the step terms' recurrence.
	let xFactor: RecurrenceFactor<T>
	/// `y` as the factor of the recurrence in the second shape.
	let yFactor: RecurrenceFactor<T>
	/// `nu / 2`.
	let b: T
	/// `ln x` and `ln y`, from the words.
	let logX: T
	let logY: T
	/// `lnΓ(b)`, for the direct form of a term.
	let logGammaB: T
	/// The smallest term that keeps its bits.
	let floor: T
}

/// The two-sequence Poisson mixture of AS 243 for `t >= 0`: `P(T <= t)` or, with `upperTail`, `P(T > t)`.
///
/// Every recurrence of the walk (both sequences of weights, both sequences of step terms, the incomplete betas they build and the
/// sum) is carried in two words of the working type, with `x`, `y` and `d = delta^2 / 2` themselves two words. A recurrence of `k`
/// steps in one word raises a rounded `x` to the `k`th power and accumulates `k` roundings: 456 units in the last place in `Double`
/// at `(24, 10, 60)`, 440 of them the rounding of `x` alone (measured 2026-12-23 by evaluating mpmath's mixture at the rounded `x`).
///
/// - Parameters:
///   - x: `t^2 / (t^2 + nu)`, in (0, 1].
///   - y: `nu / (t^2 + nu)`, in [0, 1): `1 - x`.
///   - halfNu: `nu / 2`.
///   - delta: The non-centrality, nonzero.
///   - upperTail: Whether to return the upper tail `P(T > t)` instead of the CDF.
private func nonCentralTSeries<T: Real>(x: DoubleWord<T>, y: DoubleWord<T>, halfNu b: T, delta: T, upperTail: Bool) throws -> T {
	let operation = "nonCentralTCDF"
	let one: T = 1
	let half: T = one / T(2)
	let cutoff: T = T.ulpOfOne / T(16)
	let arithmetic = DoubleWordArithmetic<T>()
	// A step term below this is within 2^60 of the subnormal range, where it has lost bits that the
	// recurrence would carry into every term above it; it is formed afresh instead.
	let termFloor: T = T.leastNormalMagnitude * powerOfTwo(60) as T
	let d: T = delta * delta / T(2)
	guard let mode = wholeNumberFloor(d) else {
		throw BusinessMathError.calculationFailed(
			operation: operation, reason: "The non-centrality \(delta) is too large for the series",
			suggestions: ["Non-centralities above about 1e6 are not supported"])
	}
	// `d` as two words, from the exact square: the weights' recurrences raise it to the length of the window.
	var dWord = DoubleWord<T>(high: d, low: 0)
	if arithmetic.canSplitWithReciprocal(abs(delta)), arithmetic.canSplitWithReciprocal(d) {
		let square = arithmetic.exactProduct(delta, delta)
		dWord = arithmetic.multiply(square, half)
	}
	let dFactor = arithmetic.recurrenceFactor(dWord)
	let dHigh: T = dWord.high
	let budget = incompleteFunctionIterationBudget(shape: d)

	// The weights at the mode: p_m = e^{-d} d^m / m!, q_m = delta e^{-d} d^m / (sqrt 2 Gamma(m + 3/2)). Every other weight is a
	// product of these, so they are Loader's forms, not exponents of three numbers of size d ln d. Since sqrt(2 d) = |delta|,
	// q_m = sign(delta) d^(m + 1/2) e^-d / Gamma(m + 3/2), the Poisson density at the real count m + 1/2.
	let modeValue: T = T(mode)
	let halfCount: T = modeValue + half
	let modeP: T = poissonWeight(count: mode, mean: dHigh)
	let modeQ: T
	if halfCount >= T(3) {
		let magnitude: T = poissonDensity(shape: halfCount, mean: dHigh)
		modeQ = delta < T.zero ? -magnitude : magnitude
	} else {
		// q_0 = delta e^-d sqrt(2 / pi), and q_m = q_(m-1) d / (m + 1/2): a mode below 3 is at most two exact factors away.
		let twoOverPi: T = T(2) / T.pi
		let decay: T = T.exp(-dHigh)
		var weight: T = delta * decay * T.sqrt(twoOverPi)
		var count: T = half
		for _ in 0..<mode {
			count += one
			weight = weight * dHigh / count
		}
		modeQ = weight
	}
	// A weight at the count `c` moves by the relative `(c - d) / d` times a change in `d`: the second word of `d`, to first order.
	var relativeP: T = T.zero
	var relativeQ: T = T.zero
	if dHigh > T.zero {
		let unit: T = dWord.low / dHigh
		relativeP = (modeValue - dHigh) * unit
		relativeQ = (halfCount - dHigh) * unit
	}
	let modePWord = DoubleWord<T>(high: modeP, low: modeP * relativeP)
	let modeQWord = DoubleWord<T>(high: modeQ, low: modeQ * relativeQ)

	let walk = BetaWalk(
		arithmetic: arithmetic, x: x, y: y, xFactor: arithmetic.recurrenceFactor(x), yFactor: arithmetic.recurrenceFactor(y), b: b,
		logX: wordLogarithm(x), logY: wordLogarithm(y), logGammaB: T.logGamma(b), floor: termFloor)

	if upperTail {
		return try upperTailSeries(walk: walk, d: dFactor, mode: mode, modeP: modePWord, modeQ: modeQWord, budget: budget)
	}

	/// The size of both weights together, for the stopping rule.
	func size(_ p: T, _ q: T) -> T { abs(p) + abs(q) }

	// Walk the weights up from the mode, to find the top of the window.
	var top = mode
	var topP = modePWord
	var topQ = modeQWord
	var steps = 0
	// At most `budget + 1` passes: the budget check below throws on the pass after the last one allowed.
	for _ in 0...budget {
		let next: T = T(top + 1)
		let nextP = arithmetic.scale(topP, by: dFactor, over: next)
		let nextQ = arithmetic.scale(topQ, by: dFactor, over: next + half)
		let ratio: T = dHigh / T(top + 2)
		let gap: T = one - ratio
		guard gap > T.zero else {
			throw BusinessMathError.calculationFailed(
				operation: operation, reason: "The weights do not decrease above the mode", suggestions: [])
		}
		let tail: T = size(nextP.high, nextQ.high) / gap
		let reference: T = cutoff * size(modeP, modeQ)
		if tail < reference { break }
		top += 1
		topP = nextP
		topQ = nextQ
		steps += 1
		if steps > budget {
			throw BusinessMathError.calculationFailed(
				operation: operation, reason: "More than \(budget) terms are needed above the mode",
				suggestions: ["The non-centrality is too large for the budget"])
		}
	}

	// The most multiplications a directly formed step term may take: the window's length and the incomplete beta's own budget.
	let stepLimit: Int = top + budget
	// P(T <= t): beta values I_x(a, b) decrease in a, so evaluate at the top and add terms going down. Each value at the top is its
	// own step term times a continued fraction (``betaWindowEnd(shape:term:walk:)``).
	var halfTermShape: T = T(top) + half
	var wholeTermShape: T = T(top) + one
	var halfTerm = anchoredBetaStepTerm(shape: halfTermShape, walk: walk, stepLimit: stepLimit)
	var wholeTerm = anchoredBetaStepTerm(shape: wholeTermShape, walk: walk, stepLimit: stepLimit)
	var valueHalf = try betaWindowEnd(shape: halfTermShape, term: halfTerm, walk: walk).lower
	var valueWhole = try betaWindowEnd(shape: wholeTermShape, term: wholeTerm, walk: walk).lower
	let base: T = normalCDF(x: -delta)
	var sum = DoubleWord<T>(high: 0, low: 0)
	var peak: T = T.zero
	var index = top
	var weightP = topP
	var weightQ = topQ
	var below = 0
	// One pass for each index from `top` down to 0 at most.
	for _ in 0...top {
		let pair = arithmetic.add(arithmetic.multiply(weightP, valueHalf), arithmetic.multiply(weightQ, valueWhole))
		sum = arithmetic.add(sum, pair)
		peak = Swift.max(peak, abs(pair.high))
		if index == 0 { break }
		if index <= mode {
			let nextP: T = weightP.high * T(index) / dHigh
			let nextQ: T = weightQ.high * (T(index) + half) / dHigh
			let ratio: T = T(index - 1) / dHigh
			let gap: T = one - ratio
			// The scale the rest must fall under: the result so far, or, when cancellation has made that
			// smaller than the terms' own rounding (a negative `delta`), the rounding of the largest term.
			let running: T = Swift.max(base + sum.high / T(2), cutoff * peak)
			if gap > T.zero, running > T.zero {
				let tail: T = size(nextP, nextQ) / gap
				let reference: T = cutoff * running
				if tail < reference { break }
			}
			below += 1
			if below > 2 * budget {
				throw BusinessMathError.calculationFailed(
					operation: operation, reason: "More than \(2 * budget) terms are needed below the mode",
					suggestions: ["The non-centrality is too large for the budget"])
			}
		}
		// I_x(a, b) = I_x(a + 1, b) + t(a), t(a) = x^a y^b Gamma(a + b) / (Gamma(a + 1) Gamma(b)), and t(a - 1) = t(a) a / (x (a + b - 1)).
		let lowerHalf: T = T(index - 1) + half
		let lowerWhole: T = T(index - 1) + one
		if halfTerm.high > termFloor, wholeTerm.high > termFloor {
			let halfSpan: T = halfTermShape + b - one
			let wholeSpan: T = wholeTermShape + b - one
			let halfScaled = arithmetic.scale(halfTerm, times: halfTermShape, over: walk.xFactor)
			let wholeScaled = arithmetic.scale(wholeTerm, times: wholeTermShape, over: walk.xFactor)
			halfTerm = arithmetic.divide(halfScaled, halfSpan)
			wholeTerm = arithmetic.divide(wholeScaled, wholeSpan)
		} else {
			halfTerm = anchoredBetaStepTerm(shape: lowerHalf, walk: walk, stepLimit: stepLimit)
			wholeTerm = anchoredBetaStepTerm(shape: lowerWhole, walk: walk, stepLimit: stepLimit)
		}
		halfTermShape = lowerHalf
		wholeTermShape = lowerWhole
		valueHalf = arithmetic.add(valueHalf, halfTerm)
		valueWhole = arithmetic.add(valueWhole, wholeTerm)
		weightP = arithmetic.scale(weightP, times: T(index), over: dFactor)
		weightQ = arithmetic.scale(weightQ, times: T(index) + half, over: dFactor)
		index -= 1
	}
	let halved = arithmetic.multiply(sum, half)
	return arithmetic.add(halved, base).rounded
}

/// `I_x(a, b)` and `1 - I_x(a, b)` at one end of the window, from the step term `t(a)` at the same shape.
///
/// The incomplete beta is a continued fraction times the prefactor `x^a y^b / (a B(a, b))`, and that prefactor is `t(a)` itself
/// (`a Γ(a) = Γ(a + 1)`); in the swapped form, `1 - I_y(b, a)`, the prefactor `y^b x^a / (b B(a, b))` is `t(a) a / b`. So the value is
/// taken from the anchored term, right to a few units in the last place, and the two-word continued fraction, and not from the
/// logarithm of a prefactor: at a second shape too small for Loader's form that logarithm holds `lnB(a, b)`, numbers of size
/// `a ln a` below the saddle-point threshold, which cost the answer 4,169 units in the last place of `RealDecimal128` at
/// `(23, 3, 20)` (measured 2026-12-22 by replacing the window-end value alone with mpmath's, and gone on 2026-12-23).
///
/// - Returns: `lower`, `I_x(a, b)`, and `upper`, its complement, each formed without a subtraction where it is the small one.
private func betaWindowEnd<T: Real>(
	shape a: T, term: DoubleWord<T>, walk: BetaWalk<T>
) throws -> (lower: DoubleWord<T>, upper: DoubleWord<T>) {
	let arithmetic = walk.arithmetic
	let one = DoubleWord<T>(high: 1, low: 0)
	let zero = DoubleWord<T>(high: 0, low: 0)
	let b: T = walk.b
	if walk.y.high <= T.zero { return (one, zero) }
	let limit: Int = incompleteFunctionIterationBudget(shape: Swift.max(a, b))
	let shapes: T = a + b
	let threshold: T = (a + 1) / (shapes + 2)
	if walk.x.high > threshold {
		guard let fraction = continuedFractionBetaTwoWord(x: walk.y, a: b, b: a, maxIterations: limit) else {
			throw BusinessMathError.calculationFailed(
				operation: "nonCentralTCDF",
				reason: "The incomplete beta's continued fraction did not converge at shapes \(b), \(a)", suggestions: [])
		}
		let scaled = arithmetic.divide(arithmetic.multiply(term, a), b)
		let upper = arithmetic.multiply(scaled, fraction)
		return (arithmetic.subtract(one, upper), upper)
	}
	guard let fraction = continuedFractionBetaTwoWord(x: walk.x, a: a, b: b, maxIterations: limit) else {
		throw BusinessMathError.calculationFailed(
			operation: "nonCentralTCDF",
			reason: "The incomplete beta's continued fraction did not converge at shapes \(a), \(b)", suggestions: [])
	}
	let lower = arithmetic.multiply(term, fraction)
	return (lower, arithmetic.subtract(one, lower))
}

/// `t(a) = x^a y^b Gamma(a + b) / (Gamma(a + 1) Gamma(b))`, the difference `I_x(a, b) - I_x(a + 1, b)`, from its logarithm.
///
/// The form of last resort: its error is the size of the largest number in the logarithm times `ε`. In order of preference:
///
/// - both shapes above 4: `x y / a` times the beta density by Loader's binomial form with the argument's two words
///   (``logBetaDensityLargeShapeWords(a:b:upper:lower:minimumShape:)``);
/// - `a` from 3 and at least `b`: `lnΓ(a + b) - lnΓ(a + 1) = -(lnΓ(a) - lnΓ(a + b)) - ln a`, the difference by Stirling
///   (``logGammaDifferenceFromThree(a:b:)``), of size `b ln a`;
/// - `b` from 3 and above `a`: `lnΓ(a + b) - lnΓ(b) = -(lnΓ(b) - lnΓ(b + a))`, of size `a ln b`;
/// - otherwise the direct form, whose terms are then small.
private func betaStepTermByLogarithm<T: Real>(shape a: T, walk: BetaWalk<T>) -> T {
	let one: T = 1
	let b: T = walk.b
	let first: T = a * walk.logX
	let second: T = b * walk.logY
	let logA: T = T.log(a)
	if let density = logBetaDensityLargeShapeWords(a: a, b: b, upper: walk.x, lower: walk.y) {
		let withX: T = density + walk.logX
		let withY: T = withX + walk.logY
		let logTerm: T = withY - logA
		return T.exp(logTerm)
	}
	if a >= b, let difference = logGammaDifferenceFromThree(a: a, b: b) {
		let powers: T = first + second
		let lessGamma: T = powers - walk.logGammaB
		let lessShape: T = lessGamma - logA
		let logTerm: T = lessShape - difference
		return T.exp(logTerm)
	}
	if b > a, let difference = logGammaDifferenceFromThree(a: b, b: a) {
		let powers: T = first + second
		let lessDifference: T = powers - difference
		let logTerm: T = lessDifference - T.logGamma(a + one)
		return T.exp(logTerm)
	}
	let third: T = T.logGamma(a + b)
	let fourth: T = T.logGamma(a + one)
	let partial: T = first + second + third
	let logTerm: T = partial - fourth - walk.logGammaB
	return T.exp(logTerm)
}

/// `t(a)` without the exponential of a large number, at any shape, where one of the shapes is 4 or less; `nil` where both are
/// larger, or a shape is not a whole number of halves.
///
/// - `b` of 4 or less (`nu` up to 8): `x^a · y^b · (Γ(a + b) / Γ(a + 1)) / Γ(b)`, the powers by multiplications in two words
///   (``powerOfWord(_:exponent:arithmetic:)``), the ratio of gamma functions a product of at most three factors and a half-step
///   ratio (``gammaRatioAtSmallStep(_:step:)``), and `Γ(b)` exact.
/// - `a` of 4 or less with a larger `b`: the mirror image, `Γ(a + b) / Γ(b)` the product and `Γ(a + 1)` exact.
private func betaStepTermAtSmallShape<T: Real>(shape a: T, walk: BetaWalk<T>) -> T? {
	let one: T = 1
	let four: T = 4
	let b: T = walk.b
	let arithmetic = walk.arithmetic
	guard a <= four || b <= four else { return nil }
	guard let powerX = powerOfWord(walk.x, exponent: a, arithmetic: arithmetic),
		let powerY = powerOfWord(walk.y, exponent: b, arithmetic: arithmetic)
	else { return nil }
	let powers: T = arithmetic.multiply(powerX, powerY).rounded
	if b <= four {
		guard let ratio = gammaRatioAtSmallStep(a + one, step: b - one), let gammaB = gammaOfHalfInteger(b) else { return nil }
		return powers * ratio / gammaB
	}
	guard let ratio = gammaRatioAtSmallStep(b, step: a), let gammaA = gammaOfHalfInteger(a + one) else { return nil }
	return powers * ratio / gammaA
}

/// `t(a)` for both shapes above 4, as `x y / a` times the beta density by Loader's binomial form with its two deviances summed in
/// two words (``binomialDevianceWord(a:mean:arithmetic:)``); `nil` where a deviance's series does not apply.
///
/// `B(a, b)⁻¹ x^(a-1) y^(b-1) = (n + 1) exp(S(n) - S(k) - S(n - k) - D(k, n x) - D(n - k, n y)) / sqrt(2π k (n - k) / n)` for
/// `k = a - 1` and `n = a + b - 2`, with `S` Stirling's remainder and `D` the deviance. Far from the peak of the terms the deviances
/// are large (190 where the upper tail at `(-112.5, 300, -45)` needs its first term), and in one word their rounding was the
/// relative error of the term: 165 units in the last place in `Double` and 285 in `RealDecimal128` there on 2026-12-23, before
/// this form. The factor outside the exponential is a quotient and a square root, not the exponential of its logarithm.
private func betaStepTermByDeviance<T: Real>(shape a: T, walk: BetaWalk<T>) -> T? {
	let one: T = 1
	let four: T = 4
	let b: T = walk.b
	let arithmetic = walk.arithmetic
	guard a > four, b > four else { return nil }
	let successes: T = a - one
	let failures: T = b - one
	let trials: T = successes + failures
	let meanSuccesses = arithmetic.multiply(walk.x, trials)
	let meanFailures = arithmetic.multiply(walk.y, trials)
	guard let first = binomialDevianceWord(a: successes, mean: meanSuccesses, arithmetic: arithmetic),
		let second = binomialDevianceWord(a: failures, mean: meanFailures, arithmetic: arithmetic)
	else { return nil }
	let remainderOfParts: T = stirlingRemainderAnywhere(successes) + stirlingRemainderAnywhere(failures)
	let remainders: T = stirlingRemainderAnywhere(trials) - remainderOfParts
	let deviance = arithmetic.add(first, second)
	let exponent = arithmetic.add(arithmetic.negate(deviance), remainders)
	let mass: T = T.exp(exponent.high)
	let corrected: T = mass + mass * exponent.low
	let spread: T = successes * (failures / trials)
	let width: T = 2 * T.pi * spread
	let scale: T = (trials + one) / T.sqrt(width)
	let product: T = walk.x.high * walk.y.high
	let scaled: T = corrected * scale
	return scaled * product / a
}

/// `t(a)` by the recurrence in the second shape, `t(a; b + 1) = t(a; b) · y (a + b) / b`, from the bottom of `b`'s lattice, where
/// `t(a; 1) = x^a y` and `t(a; 1/2) = x^a sqrt(y) Γ(a + 1/2) / (Γ(a + 1) sqrt(π))`; `nil` where that is more than `stepLimit`
/// steps or a shape is not a whole number of halves.
///
/// For a `y` so small against `b / (a + b)` that the deviance's series does not apply and a peak of the terms too far to reach
/// (`a* ≈ t² / 2`): the upper tail at a `t` in the hundreds or more with a `nu` above 8.
private func betaStepTermBySecondShape<T: Real>(shape a: T, walk: BetaWalk<T>, stepLimit: Int) -> DoubleWord<T>? {
	let one: T = 1
	let half: T = one / 2
	let b: T = walk.b
	let arithmetic = walk.arithmetic
	guard let whole = wholeNumberFloor(b), let powerX = powerOfWord(walk.x, exponent: a, arithmetic: arithmetic) else { return nil }
	let fraction: T = b - T(whole)
	var term: DoubleWord<T>
	let bottom: T
	if fraction == T.zero {
		bottom = one
		term = arithmetic.multiply(powerX, walk.y)
	} else if fraction == half {
		bottom = half
		guard let ratio = gammaHalfStepRatio(a + half), let rootY = powerOfWord(walk.y, exponent: half, arithmetic: arithmetic) else {
			return nil
		}
		let scale: T = ratio * T.sqrt(T.pi)
		term = arithmetic.divide(arithmetic.multiply(powerX, rootY), scale)
	} else {
		return nil
	}
	let reach: T = b - bottom
	guard let steps = wholeNumberFloor(reach), steps <= stepLimit else { return nil }
	for step in 0..<steps {
		let second: T = bottom + T(step)
		let grown = arithmetic.scale(term, by: walk.yFactor, times: a + second)
		term = arithmetic.divide(grown, second)
	}
	return term
}

/// `t(a)` to a few units in the last place, as two words for the recurrence that will carry it.
///
/// A term the walk forms is the first of a recurrence, and at the end of the window the incomplete beta there is a multiple of it
/// (``betaWindowEnd(shape:term:walk:)``), so its relative error is the answer's. Formed from a logarithm it has the error of the
/// logarithm's largest number times `ε`: 1.2e3 units in the last place at `(24, 300, 60)` (measured 2026-12-22 by replacing the
/// term alone with mpmath's). In order:
///
/// - under the walk's floor (the walk re-forms such a term at every step, and its last bits do not reach the answer), the logarithm;
/// - a shape of 4 or less, either one: powers and exact gamma functions (``betaStepTermAtSmallShape(shape:walk:)``);
/// - Loader's form with two-word deviances (``betaStepTermByDeviance(shape:walk:)``), at any distance from the peak of the terms;
/// - where that does not apply, either form at the shape `a0` nearest the peak `a* = (b x - 1) / y` that is a whole number of
///   steps from `a` and not below the bottom of the shapes' lattice, carried to `a` by the exact recurrence `t(a0 + 1) = t(a0) x (a0 + b) / (a0 + 1)` or its inverse, in two words,
///   if that is at most `stepLimit` steps;
/// - the recurrence in the second shape (``betaStepTermBySecondShape(shape:walk:stepLimit:)``);
/// - the logarithm.
private func anchoredBetaStepTerm<T: Real>(shape a: T, walk: BetaWalk<T>, stepLimit: Int) -> DoubleWord<T> {
	let direct: T = betaStepTermByLogarithm(shape: a, walk: walk)
	let single = DoubleWord<T>(high: direct, low: 0)
	guard direct > walk.floor else { return single }
	if let formed = betaStepTermAtSmallShape(shape: a, walk: walk) ?? betaStepTermByDeviance(shape: a, walk: walk) {
		return DoubleWord(high: formed, low: 0)
	}
	// Loader's form did not apply: a count and its mean are more than a factor of 11 apart, where a deviance is more than 1.4 times
	// the larger of the two, so a term above the floor has `(a + b) x`, or `b`, under `-ln(floor) / 1.4` (about 480 in `Double` and
	// 10,000 in `RealDecimal128`). The peak of the terms, or the bottom of `b`'s lattice, is then within twice `-ln(floor)` steps,
	// which the two walks below may take whatever the window's own length.
	let depth: T = -T.log(walk.floor)
	let reach: Int = Swift.max(stepLimit, 2 * (wholeNumberFloor(depth) ?? 0))
	if let carried = betaStepTermFromPeak(shape: a, walk: walk, stepLimit: reach), carried.high > walk.floor {
		return carried
	}
	if let carried = betaStepTermBySecondShape(shape: a, walk: walk, stepLimit: reach), carried.high > walk.floor {
		return carried
	}
	return single
}

/// `t(a)` from the term at the shape nearest the peak of the terms, by the recurrence in `a`; `nil` where the peak is more than
/// `stepLimit` steps away or the term there has no accurate form.
private func betaStepTermFromPeak<T: Real>(shape a: T, walk: BetaWalk<T>, stepLimit: Int) -> DoubleWord<T>? {
	let one: T = 1
	let b: T = walk.b
	let arithmetic = walk.arithmetic
	guard let whole = wholeNumberFloor(a) else { return nil }
	// The bottom of the lattice of `a`: its fractional part, or one for a whole shape.
	let fraction: T = a - T(whole)
	let bottom: T = fraction > T.zero ? fraction : one
	let scaledB: T = b * walk.x.high
	let lifted: T = scaledB - one
	let peak: T = Swift.max(lifted / walk.y.high, bottom)
	if a >= peak {
		let reach: T = a - peak
		guard let steps = wholeNumberFloor(reach), steps <= stepLimit else { return nil }
		let anchor: T = a - T(steps)
		guard let formed = betaStepTermAtSmallShape(shape: anchor, walk: walk) ?? betaStepTermByDeviance(shape: anchor, walk: walk) else { return nil }
		var term = DoubleWord<T>(high: formed, low: 0)
		for step in 0..<steps {
			// t(s + 1) = t(s) x (s + b) / (s + 1).
			let shape: T = anchor + T(step)
			let grown = arithmetic.scale(term, by: walk.xFactor, times: shape + b)
			term = arithmetic.divide(grown, shape + one)
		}
		return term
	}
	let reach: T = peak - a
	guard let steps = wholeNumberFloor(reach), steps <= stepLimit else { return nil }
	let anchor: T = a + T(steps)
	guard let formed = betaStepTermAtSmallShape(shape: anchor, walk: walk) ?? betaStepTermByDeviance(shape: anchor, walk: walk) else { return nil }
	var term = DoubleWord<T>(high: formed, low: 0)
	for step in 0..<steps {
		// t(s - 1) = t(s) s / (x (s + b - 1)).
		let shape: T = anchor - T(step)
		let span: T = shape + b - one
		let shrunk = arithmetic.scale(term, times: shape, over: walk.xFactor)
		term = arithmetic.divide(shrunk, span)
	}
	return term
}

/// The upper tail `P(T > t)` for `t >= 0` and the non-centrality `delta`: the sum over two of
/// `p_j I_y(b, j + 1/2) + q_j I_y(b, j + 1)`, whose beta values increase with `j`, so the window is
/// anchored at its bottom and the recurrence adds terms going up.
private func upperTailSeries<T: Real>(
	walk: BetaWalk<T>, d dFactor: RecurrenceFactor<T>, mode: Int, modeP: DoubleWord<T>, modeQ: DoubleWord<T>, budget: Int
) throws -> T {
	let operation = "nonCentralTCDF"
	let one: T = 1
	let half: T = one / T(2)
	let cutoff: T = T.ulpOfOne / T(16)
	let termFloor: T = walk.floor
	let arithmetic = walk.arithmetic
	let b: T = walk.b
	let d: T = dFactor.word.high

	// Walk the weights down from the mode to the bottom of the window.
	var bottom = mode
	var bottomP = modeP
	var bottomQ = modeQ
	var steps = 0
	while bottom > 0 {
		let previousP = arithmetic.scale(bottomP, times: T(bottom), over: dFactor)
		let previousQ = arithmetic.scale(bottomQ, times: T(bottom) + half, over: dFactor)
		let ratio: T = T(bottom - 1) / d
		let gap: T = one - ratio
		guard gap > T.zero else {
			throw BusinessMathError.calculationFailed(
				operation: operation, reason: "The weights do not decrease below the mode", suggestions: [])
		}
		let tail: T = (abs(previousP.high) + abs(previousQ.high)) / gap
		let reference: T = cutoff * (abs(modeP.high) + abs(modeQ.high))
		if tail < reference { break }
		bottom -= 1
		bottomP = previousP
		bottomQ = previousQ
		steps += 1
		if steps > budget {
			throw BusinessMathError.calculationFailed(
				operation: operation, reason: "More than \(budget) terms are needed below the mode",
				suggestions: ["The non-centrality is too large for the budget"])
		}
	}

	let stepLimit: Int = mode + 2 * budget + 2
	// The terms at the bottom's own shapes, and the values there from them: I_y(b, a) = 1 - I_x(a, b).
	var halfShape: T = T(bottom) + half
	var wholeShape: T = T(bottom) + one
	var halfTerm = anchoredBetaStepTerm(shape: halfShape, walk: walk, stepLimit: stepLimit)
	var wholeTerm = anchoredBetaStepTerm(shape: wholeShape, walk: walk, stepLimit: stepLimit)
	var valueHalf = try betaWindowEnd(shape: halfShape, term: halfTerm, walk: walk).upper
	var valueWhole = try betaWindowEnd(shape: wholeShape, term: wholeTerm, walk: walk).upper
	var sum = DoubleWord<T>(high: 0, low: 0)
	var peak: T = T.zero
	var index = bottom
	var weightP = bottomP
	var weightQ = bottomQ
	var above = 0
	// From `bottom` up past the mode: the weights above it need at most `2 * budget` passes, after which the check throws.
	for _ in 0...(mode + 2 * budget + 2) {
		let pair = arithmetic.add(arithmetic.multiply(weightP, valueHalf), arithmetic.multiply(weightQ, valueWhole))
		sum = arithmetic.add(sum, pair)
		peak = Swift.max(peak, abs(pair.high))
		if index >= mode {
			// The weights still to come, above `index`, are at most a geometric tail from the next one.
			let following: T = T(index + 1)
			let nextP: T = weightP.high * d / following
			let nextQ: T = weightQ.high * d / (following + half)
			let ratio: T = d / T(index + 2)
			let gap: T = one - ratio
			// The sum so far, or the rounding of the largest term where cancellation has made it smaller.
			let running: T = Swift.max(sum.high / T(2), cutoff * peak)
			if gap > T.zero, running > T.zero {
				let tail: T = (abs(nextP) + abs(nextQ)) / gap
				let reference: T = cutoff * running
				if tail < reference { break }
			}
			above += 1
			if above > 2 * budget {
				throw BusinessMathError.calculationFailed(
					operation: operation, reason: "More than \(2 * budget) terms are needed above the mode",
					suggestions: ["The non-centrality is too large for the budget"])
			}
		}
		// I_y(b, a + 1) = I_y(b, a) + t(a), the same step term as the lower tail's recurrence, and t(a + 1) = t(a) x (a + b) / (a + 1).
		valueHalf = arithmetic.add(valueHalf, halfTerm)
		valueWhole = arithmetic.add(valueWhole, wholeTerm)
		let nextHalf: T = halfShape + one
		let nextWhole: T = wholeShape + one
		if halfTerm.high > termFloor, wholeTerm.high > termFloor {
			let halfGrown = arithmetic.scale(halfTerm, by: walk.xFactor, times: halfShape + b)
			let wholeGrown = arithmetic.scale(wholeTerm, by: walk.xFactor, times: wholeShape + b)
			halfTerm = arithmetic.divide(halfGrown, nextHalf)
			wholeTerm = arithmetic.divide(wholeGrown, nextWhole)
		} else {
			halfTerm = anchoredBetaStepTerm(shape: nextHalf, walk: walk, stepLimit: stepLimit)
			wholeTerm = anchoredBetaStepTerm(shape: nextWhole, walk: walk, stepLimit: stepLimit)
		}
		halfShape = nextHalf
		wholeShape = nextWhole
		weightP = arithmetic.scale(weightP, by: dFactor, over: T(index + 1))
		weightQ = arithmetic.scale(weightQ, by: dFactor, over: T(index + 1) + half)
		index += 1
	}
	return arithmetic.multiply(sum, half).rounded
}
