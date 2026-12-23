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
/// Every weight is a product of the two at the mode, and every term of the window's recurrence a product of one formed directly,
/// so an error in either is a relative error in the answer. Until 2026-12-22 both were exponents of numbers of size `d ln d`
/// (and the step term's `b ln y` took `y`'s rounding times `b`), worth 2.7e-10 (macOS) and 6.6e-10 (Linux) in `Double` at
/// 10^6 degrees of freedom and up to 7e4 units in the last place elsewhere. The weights are now Loader's forms
/// (`poissonProbability(count:mean:)`, `logPoissonDensity(shape:mean:)`), the step term Loader's beta density or Stirling's
/// difference of log gammas, formed near its own peak and carried to the window's end by exact multiplications, and the logarithm
/// of whichever of `x` and `y` is near one comes from `log1p`. What remains in `Double` is mostly `x` held in one word (a few
/// hundred units at `delta` of 60); in `RealDecimal128`, the window-end incomplete beta at small `nu`. The error is otherwise the
/// incomplete beta's (about 30 digits in `RealDecimal128`), plus cancellation in one
/// region: for `t < 0` and `delta > 0` the terms of the complementary form alternate in sign (`q_j < 0`
/// after the reflection) and a small result loses digits in proportion to the cancellation. The absolute
/// error there stays at the precision of the type; the sweep in `project/plans/DECIMAL_READINESS.md`
/// reports the relative error of that region separately.
///
/// - Parameters:
///   - t: Value at which to evaluate (any real number; infinities answer 0 and 1).
///   - df: Degrees of freedom (> 0).
///   - delta: Non-centrality parameter, finite. When delta = 0, equals central t CDF.
/// - Returns: P(T <= t) in [0, 1].
/// - Throws: ``BusinessMathError/invalidInput(message:value:expectedRange:)`` if df <= 0, `t` is NaN or
///   `delta` is not finite; ``BusinessMathError/calculationFailed(operation:reason:suggestions:)`` if the series needs more
///   terms than its budget (`|delta|` of about 1e6 or more).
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
	let result: T = try nonCentralTSeries(
		x: x, y: y, tSquared: tSquared, nu: nu, halfNu: nu / T(2), delta: signedDelta, upperTail: reflect)
	return Swift.min(Swift.max(result, T.zero), T(1))
}

/// The two-sequence Poisson mixture of AS 243 for `t >= 0`: `P(T <= t)` or, with `upperTail`, `P(T > t)`.
///
/// - Parameters:
///   - x: `t^2 / (t^2 + nu)`, in (0, 1].
///   - y: `nu / (t^2 + nu)`, in [0, 1): `1 - x`, formed without a subtraction.
///   - tSquared: `t^2`, from which the logarithm of the larger of `x` and `y` is formed.
///   - nu: The degrees of freedom.
///   - halfNu: `nu / 2`.
///   - delta: The non-centrality, nonzero.
///   - upperTail: Whether to return the upper tail `P(T > t)` instead of the CDF.
private func nonCentralTSeries<T: Real>(x: T, y: T, tSquared: T, nu: T, halfNu b: T, delta: T, upperTail: Bool) throws -> T {
	let operation = "nonCentralTCDF"
	let one: T = 1
	let cutoff: T = T.ulpOfOne / T(16)
	// A step term below this is within 2^60 of the subnormal range, where it has lost bits that the
	// recurrence would carry into every term above it; it is formed afresh instead.
	let termFloor: T = T.leastNormalMagnitude * powerOfTwo(60) as T
	let d: T = delta * delta / T(2)
	guard let mode = wholeNumberFloor(d) else {
		throw BusinessMathError.calculationFailed(
			operation: operation, reason: "The non-centrality \(delta) is too large for the series",
			suggestions: ["Non-centralities above about 1e6 are not supported"])
	}
	let budget = incompleteFunctionIterationBudget(shape: d)
	let logD: T = T.log(d)
	let sqrtTwo: T = T.sqrt(T(2))
	// The logarithms the step terms raise to the powers `a` and `b`. Each of `x` and `y` is a rounded quotient, so its logarithm
	// is off by up to `ε` absolutely, and `b ln y` by `b ε`: 5,000 units in the last place at 12,695 degrees of freedom. The one
	// that is near one is `-log1p` of the other's ratio, `t^2 / nu` or `nu / t^2`, whose rounding is a relative error in a small
	// logarithm. `log y` is minus infinity when y is zero (t infinite is answered earlier); y > 0 here.
	let half: T = one / T(2)
	let logX: T
	let logY: T
	if x <= half {
		logX = T.log(x)
		let ratio: T = tSquared / nu
		logY = -T.log(onePlus: ratio)
	} else {
		let ratio: T = nu / tSquared
		logX = -T.log(onePlus: ratio)
		logY = T.log(y)
	}
	let logGammaB: T = T.logGamma(b)

	// The weights at the mode: p_m = e^{-d} d^m / m!, q_m = delta e^{-d} d^m / (sqrt 2 Gamma(m + 3/2)). Every other weight is a
	// product of these, so they are Loader's forms, not exponents of three numbers of size d ln d. Since sqrt(2 d) = |delta|,
	// q_m = sign(delta) d^(m + 1/2) e^-d / Gamma(m + 3/2), the Poisson density at the real count m + 1/2.
	let modeValue: T = T(mode)
	let halfCount: T = modeValue + half
	let modeP: T = poissonProbability(count: mode, mean: d)
	let modeQ: T
	if halfCount >= T(3) {
		let logHalfInteger: T = logPoissonDensity(shape: halfCount, mean: d)
		let magnitude: T = T.exp(logHalfInteger)
		modeQ = delta < T.zero ? -magnitude : magnitude
	} else {
		let scaledLog: T = modeValue * logD
		let logHalfInteger: T = scaledLog - d - T.logGamma(modeValue + one + half)
		modeQ = delta * T.exp(logHalfInteger) / sqrtTwo
	}

	/// The size of both weights together, for the stopping rule.
	func size(_ p: T, _ q: T) -> T { abs(p) + abs(q) }

	// Walk the weights up from the mode, to find the top of the window.
	var top = mode
	var topP: T = modeP
	var topQ: T = modeQ
	var steps = 0
	// At most `budget + 1` passes: the budget check below throws on the pass after the last one allowed.
	for _ in 0...budget {
		let next: T = T(top + 1)
		let nextP: T = topP * d / next
		let nextQ: T = topQ * d / (next + half)
		let ratio: T = d / T(top + 2)
		let gap: T = one - ratio
		guard gap > T.zero else {
			throw BusinessMathError.calculationFailed(
				operation: operation, reason: "The weights do not decrease above the mode", suggestions: [])
		}
		let tail: T = size(nextP, nextQ) / gap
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
	if upperTail {
		return try upperTailSeries(
			x: x, y: y, b: b, d: d, mode: mode, modeP: modeP, modeQ: modeQ, budget: budget,
			logX: logX, logY: logY, logGammaB: logGammaB)
	}

	// The most multiplications a directly formed step term may take: the window's length and the incomplete beta's own budget.
	let stepLimit: Int = top + budget
	// P(T <= t): beta values I_x(a, b) decrease in a, so evaluate at the top and add terms going down.
	let halfShape: T = T(top) + half
	let wholeShape: T = T(top) + one
	// `y = nu / (t^2 + nu)` is the complement to full precision; `1 - x` would lose it where `t^2` is large against `nu`.
	var valueHalf: T = try regularizedIncompleteBeta(x: x, complement: y, a: halfShape, b: b, iterationLimit: nil)
	var valueWhole: T = try regularizedIncompleteBeta(x: x, complement: y, a: wholeShape, b: b, iterationLimit: nil)
	var halfTerm: T = T.zero
	var halfTermShape: T = T.zero
	var wholeTerm: T = T.zero
	var wholeTermShape: T = T.zero
	var termsKnown = false
	let base: T = normalCDF(x: -delta)
	var sum: T = T.zero
	var peak: T = T.zero
	var index = top
	var weightP: T = topP
	var weightQ: T = topQ
	var below = 0
	// One pass for each index from `top` down to 0 at most.
	for _ in 0...top {
		let pair: T = weightP * valueHalf + weightQ * valueWhole
		sum += pair
		peak = Swift.max(peak, abs(pair))
		if index == 0 { break }
		if index <= mode {
			let nextP: T = weightP * T(index) / d
			let nextQ: T = weightQ * (T(index) + half) / d
			let ratio: T = T(index - 1) / d
			let gap: T = one - ratio
			// The scale the rest must fall under: the result so far, or, when cancellation has made that
			// smaller than the terms' own rounding (a negative `delta`), the rounding of the largest term.
			let running: T = Swift.max(base + sum / T(2), cutoff * peak)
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
		// I_x(a, b) = I_x(a + 1, b) + t(a), t(a) = x^a y^b Gamma(a + b) / (Gamma(a + 1) Gamma(b)).
		let lowerHalf: T = T(index - 1) + half
		let lowerWhole: T = T(index - 1) + one
		if termsKnown, halfTerm > termFloor, wholeTerm > termFloor {
			// t(a - 1) = t(a) a / (x (a + b - 1)).
			let halfSpan: T = halfTermShape + b - one
			let wholeSpan: T = wholeTermShape + b - one
			let halfDivisor: T = x * halfSpan
			let wholeDivisor: T = x * wholeSpan
			halfTerm = halfTerm * halfTermShape / halfDivisor
			wholeTerm = wholeTerm * wholeTermShape / wholeDivisor
		} else {
			halfTerm = anchoredBetaStepTerm(
				shape: lowerHalf, b: b, x: x, y: y, logX: logX, logY: logY, logGammaB: logGammaB, stepLimit: stepLimit,
				floor: termFloor)
			wholeTerm = anchoredBetaStepTerm(
				shape: lowerWhole, b: b, x: x, y: y, logX: logX, logY: logY, logGammaB: logGammaB, stepLimit: stepLimit,
				floor: termFloor)
			termsKnown = true
		}
		halfTermShape = lowerHalf
		wholeTermShape = lowerWhole
		valueHalf += halfTerm
		valueWhole += wholeTerm
		weightP = weightP * T(index) / d
		weightQ = weightQ * (T(index) + half) / d
		index -= 1
	}
	return base + sum / T(2)
}

/// `t(a) = x^a y^b Gamma(a + b) / (Gamma(a + 1) Gamma(b))`, the difference `I_x(a, b) - I_x(a + 1, b)`.
///
/// Every term of the window below (or above) this one is a product of it, so its error is a relative error in most of the answer.
/// The direct form `a ln x + b ln y + lnΓ(a + b) - lnΓ(a + 1) - lnΓ(b)` holds numbers of size `a ln a` (1.3e4 at `a` = 1,800, from a
/// `delta` of 60) whose rounding, and the last bits of the platform's `lgamma`, `exp` turns into a relative error of that size times
/// `ε`. In order of preference:
///
/// - both shapes large: `x^a y^b / (a B(a, b)) = x y / a` times the beta density, Loader's binomial form
///   (``logBetaDensityLargeShape(a:b:x:complement:belowThreshold:)``), whose terms are of order one;
/// - `a` from 3 and at least `b`: `lnΓ(a + b) - lnΓ(a + 1) = -(lnΓ(a) - lnΓ(a + b)) - ln a`, the difference by Stirling
///   (``logGammaDifferenceFromThree(a:b:)``), of size `b ln a`;
/// - `b` from 3 and above `a` (many degrees of freedom, a small shape): `lnΓ(a + b) - lnΓ(b) = -(lnΓ(b) - lnΓ(b + a))`, of size
///   `a ln b` (taken the other way round, `b ln(a + b)` would be the size of `lnΓ(b)` itself);
/// - otherwise the direct form, whose terms are then small.
private func betaStepTerm<T: Real>(shape a: T, b: T, x: T, y: T, logX: T, logY: T, logGammaB: T) -> T {
	let one: T = 1
	let first: T = a * logX
	let second: T = b * logY
	let logA: T = T.log(a)
	if let density = logBetaDensityLargeShape(a: a, b: b, x: x, complement: y, belowThreshold: true) {
		let withX: T = density + logX
		let withY: T = withX + logY
		let logTerm: T = withY - logA
		return T.exp(logTerm)
	}
	if a >= b, let difference = logGammaDifferenceFromThree(a: a, b: b) {
		let powers: T = first + second
		let lessGamma: T = powers - logGammaB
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
	let logTerm: T = partial - fourth - logGammaB
	return T.exp(logTerm)
}

/// ``betaStepTerm(shape:b:x:y:logX:logY:logGammaB:)`` formed where its logarithm is of order one and carried to `a` by exact
/// multiplications, as the non-central chi-squared's `gammaStepTerm(shape:scaled:logY:stepLimit:floor:)` does.
///
/// The terms `t(a)` of the window are largest near `a* = (b x - 1) / y`, where `t(a + 1) / t(a) = x (a + b) / (a + 1)` crosses one,
/// and the end of the window, where the term is formed directly, may lie far from there: at `t` = 24, 300 degrees of freedom and
/// `delta` = 60 the top of the window is 2,194 in `Double` and `a*` about 285, and the term formed there from its logarithm, however
/// that logarithm is arranged, cost the answer 1.2e3 units in the last place (measured 2026-12-22 by replacing the term alone with
/// mpmath's; 298 after this change, 291 of them the rounding of `x`). The term is
/// therefore formed at the shape `a0` nearest `a*` that is a whole number of steps from `a` (and at least 3), and the recurrence
/// `t(a0 + 1) = t(a0) x (a0 + b) / (a0 + 1)` (or its inverse, downward) carries it to `a`: `k` multiplications whose roundings are
/// independent. The products use the same rounded `x` as the window's own recurrence, so the term is the one that recurrence would
/// have reached from `a0`. Where `a` is within a step of `a*`, more than `stepLimit` steps away, or its term is under `floor` (the
/// walk re-forms such a term at every step), the term is formed directly.
private func anchoredBetaStepTerm<T: Real>(
	shape a: T, b: T, x: T, y: T, logX: T, logY: T, logGammaB: T, stepLimit: Int, floor: T
) -> T {
	let one: T = 1
	let three: T = 3
	let direct: T = betaStepTerm(shape: a, b: b, x: x, y: y, logX: logX, logY: logY, logGammaB: logGammaB)
	guard direct > floor else { return direct }
	let scaledB: T = b * x
	let lifted: T = scaledB - one
	let peak: T = Swift.max(lifted / y, three)
	if a > peak {
		let reach: T = a - peak
		guard reach >= one, let steps = wholeNumberFloor(reach), steps <= stepLimit else { return direct }
		let anchor: T = a - T(steps)
		var term: T = betaStepTerm(shape: anchor, b: b, x: x, y: y, logX: logX, logY: logY, logGammaB: logGammaB)
		for step in 0..<steps {
			let shape: T = anchor + T(step)
			let span: T = shape + b
			let grown: T = term * x
			let scaled: T = grown * span
			let next: T = shape + one
			term = scaled / next
		}
		guard term > floor else { return direct }
		return term
	}
	let reach: T = peak - a
	guard reach >= one, let steps = wholeNumberFloor(reach), steps <= stepLimit else { return direct }
	let anchor: T = a + T(steps)
	var term: T = betaStepTerm(shape: anchor, b: b, x: x, y: y, logX: logX, logY: logY, logGammaB: logGammaB)
	for step in 0..<steps {
		// t(s - 1) = t(s) s / (x (s + b - 1)).
		let shape: T = anchor - T(step)
		let span: T = shape + b - one
		let divisor: T = x * span
		let scaled: T = term * shape
		term = scaled / divisor
	}
	guard term > floor else { return direct }
	return term
}

/// The upper tail `P(T > t)` for `t >= 0` and the non-centrality `delta`: the sum over two of
/// `p_j I_y(b, j + 1/2) + q_j I_y(b, j + 1)`, whose beta values increase with `j`, so the window is
/// anchored at its bottom and the recurrence adds terms going up.
private func upperTailSeries<T: Real>(
	x: T, y: T, b: T, d: T, mode: Int, modeP: T, modeQ: T, budget: Int, logX: T, logY: T, logGammaB: T
) throws -> T {
	let operation = "nonCentralTCDF"
	let one: T = 1
	let half: T = one / T(2)
	let cutoff: T = T.ulpOfOne / T(16)
	let termFloor: T = T.leastNormalMagnitude * powerOfTwo(60) as T

	// Walk the weights down from the mode to the bottom of the window.
	var bottom = mode
	var bottomP: T = modeP
	var bottomQ: T = modeQ
	var steps = 0
	while bottom > 0 {
		let previousP: T = bottomP * T(bottom) / d
		let previousQ: T = bottomQ * (T(bottom) + half) / d
		let ratio: T = T(bottom - 1) / d
		let gap: T = one - ratio
		guard gap > T.zero else {
			throw BusinessMathError.calculationFailed(
				operation: operation, reason: "The weights do not decrease below the mode", suggestions: [])
		}
		let tail: T = (abs(previousP) + abs(previousQ)) / gap
		let reference: T = cutoff * (abs(modeP) + abs(modeQ))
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
	var valueHalf: T = try regularizedIncompleteBeta(x: y, complement: x, a: b, b: T(bottom) + half, iterationLimit: nil)
	var valueWhole: T = try regularizedIncompleteBeta(x: y, complement: x, a: b, b: T(bottom) + one, iterationLimit: nil)
	var halfTerm: T = T.zero
	var wholeTerm: T = T.zero
	var halfShape: T = T.zero
	var wholeShape: T = T.zero
	var termsKnown = false
	var sum: T = T.zero
	var peak: T = T.zero
	var index = bottom
	var weightP: T = bottomP
	var weightQ: T = bottomQ
	var above = 0
	// From `bottom` up past the mode: the weights above it need at most `2 * budget` passes, after which the check throws.
	for _ in 0...(mode + 2 * budget + 2) {
		let pair: T = weightP * valueHalf + weightQ * valueWhole
		sum += pair
		peak = Swift.max(peak, abs(pair))
		if index >= mode {
			// The weights still to come, above `index`, are at most a geometric tail from the next one.
			let nextP: T = weightP * d / T(index + 1)
			let nextQ: T = weightQ * d / (T(index + 1) + half)
			let ratio: T = d / T(index + 2)
			let gap: T = one - ratio
			// The sum so far, or the rounding of the largest term where cancellation has made it smaller.
			let running: T = Swift.max(sum / T(2), cutoff * peak)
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
		// I_y(b, a + 1) = I_y(b, a) + t(a), the same step term as the lower tail's recurrence.
		let currentHalf: T = T(index) + half
		let currentWhole: T = T(index) + one
		if termsKnown, halfTerm > termFloor, wholeTerm > termFloor {
			let stepHalf: T = halfTerm * x * (halfShape + b) / (halfShape + one)
			let stepWhole: T = wholeTerm * x * (wholeShape + b) / (wholeShape + one)
			halfTerm = stepHalf
			wholeTerm = stepWhole
		} else {
			halfTerm = anchoredBetaStepTerm(
				shape: currentHalf, b: b, x: x, y: y, logX: logX, logY: logY, logGammaB: logGammaB, stepLimit: stepLimit,
				floor: termFloor)
			wholeTerm = anchoredBetaStepTerm(
				shape: currentWhole, b: b, x: x, y: y, logX: logX, logY: logY, logGammaB: logGammaB, stepLimit: stepLimit,
				floor: termFloor)
			termsKnown = true
		}
		halfShape = currentHalf
		wholeShape = currentWhole
		valueHalf += halfTerm
		valueWhole += wholeTerm
		weightP = weightP * d / T(index + 1)
		weightQ = weightQ * d / (T(index + 1) + half)
		index += 1
	}
	return sum / T(2)
}
