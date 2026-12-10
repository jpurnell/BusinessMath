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
/// The error is the incomplete beta's (about 30 digits in `RealDecimal128`), plus cancellation in one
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
	let result: T = try nonCentralTSeries(x: x, y: y, halfNu: nu / T(2), delta: signedDelta, upperTail: reflect)
	return Swift.min(Swift.max(result, T.zero), T(1))
}

/// The two-sequence Poisson mixture of AS 243 for `t >= 0`: `P(T <= t)` or, with `upperTail`, `P(T > t)`.
///
/// - Parameters:
///   - x: `t^2 / (t^2 + nu)`, in (0, 1].
///   - y: `nu / (t^2 + nu)`, in [0, 1): `1 - x`, formed without a subtraction.
///   - halfNu: `nu / 2`.
///   - delta: The non-centrality, nonzero.
///   - upperTail: Whether to return the upper tail `P(T > t)` instead of the CDF.
private func nonCentralTSeries<T: Real>(x: T, y: T, halfNu b: T, delta: T, upperTail: Bool) throws -> T {
	let operation = "nonCentralTCDF"
	let one: T = 1
	let half: T = one / T(2)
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
	let logX: T = T.log(x)
	// `log y` is minus infinity when y is zero (t infinite is answered earlier); y > 0 here.
	let logY: T = T.log(y)
	let logGammaB: T = T.logGamma(b)

	// The weights at the mode: p_m = e^{-d} d^m / m!, q_m = delta e^{-d} d^m / (sqrt 2 Gamma(m + 3/2)).
	let modeValue: T = T(mode)
	let scaledLog: T = modeValue * logD
	let logPoisson: T = scaledLog - d - T.logGamma(modeValue + one)
	let logHalfInteger: T = scaledLog - d - T.logGamma(modeValue + one + half)
	let modeP: T = T.exp(logPoisson)
	let modeQ: T = delta * T.exp(logHalfInteger) / sqrtTwo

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

	// P(T <= t): beta values I_x(a, b) decrease in a, so evaluate at the top and add terms going down.
	let halfShape: T = T(top) + half
	let wholeShape: T = T(top) + one
	var valueHalf: T = try regularizedIncompleteBeta(x: x, a: halfShape, b: b)
	var valueWhole: T = try regularizedIncompleteBeta(x: x, a: wholeShape, b: b)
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
			halfTerm = betaStepTerm(shape: lowerHalf, b: b, logX: logX, logY: logY, logGammaB: logGammaB)
			wholeTerm = betaStepTerm(shape: lowerWhole, b: b, logX: logX, logY: logY, logGammaB: logGammaB)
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
private func betaStepTerm<T: Real>(shape a: T, b: T, logX: T, logY: T, logGammaB: T) -> T {
	let one: T = 1
	let first: T = a * logX
	let second: T = b * logY
	let third: T = T.logGamma(a + b)
	let fourth: T = T.logGamma(a + one)
	let partial: T = first + second + third
	let logTerm: T = partial - fourth - logGammaB
	return T.exp(logTerm)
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

	var valueHalf: T = try regularizedIncompleteBeta(x: y, a: b, b: T(bottom) + half)
	var valueWhole: T = try regularizedIncompleteBeta(x: y, a: b, b: T(bottom) + one)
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
			halfTerm = betaStepTerm(shape: currentHalf, b: b, logX: logX, logY: logY, logGammaB: logGammaB)
			wholeTerm = betaStepTerm(shape: currentWhole, b: b, logX: logX, logY: logY, logGammaB: logGammaB)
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
