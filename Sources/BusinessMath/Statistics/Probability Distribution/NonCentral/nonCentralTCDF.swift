import Foundation
import Numerics
#if canImport(os)
import os

private let logger = Logger(subsystem: "com.businessmath", category: "nonCentralTCDF")
#endif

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
/// The series is less accurate than that at a small non-centrality and 100 or more degrees of freedom, which those two fixtures
/// do not reach: 3.0 units in the last place in `Double` (at `(-1.5, 100, -0.25)`) and 8.7 in `RealDecimal128` (at
/// `(-1.5, 1000, -0.03125)`) over the 600 cases of `nonCentralTSeriesOrdinary.json` (measured 2026-12-24; not yet traced).
///
/// **`t < 0 < delta` is not the series.** There the terms of the complementary form alternate in sign (`q_j < 0` after the
/// reflection) and a small result loses digits in proportion to the cancellation: 16 units in the last place in `Double` at a
/// non-centrality of 1 and twenty degrees of freedom, 2,440 at 2 and 111,902 at 3. The region is answered by an integral of
/// positive numbers (`nonCentralTLeftTailIntegral(absoluteT:nu:delta:)`), to 2.6 units in `Double` and 3.0 in `RealDecimal128`
/// at worst over 968 cases, and in `Double` by the series where it measures its own cancellation at 1.5 or less
/// (`nonCentralTLeftTailCancellationLimit(_:)`). The integral costs about three times the series in `Double` and four times
/// in `RealDecimal128` at ordinary arguments (release, macOS arm64, 2026-12-24).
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
	let words = nonCentralTBetaArgument(absoluteT: positiveT, nu: nu, x: x, y: y)
	// `t < 0 < delta`: the reflected series alternates, and its result is a difference of two sums.
	if reflect, delta > T.zero {
		let tail: T = try nonCentralTLeftTail(absoluteT: positiveT, nu: nu, delta: delta, x: words.x, y: words.y)
		return Swift.min(Swift.max(tail, T.zero), T(1))
	}
	let result = try nonCentralTSeries(x: words.x, y: words.y, halfNu: nu / T(2), delta: signedDelta, upperTail: reflect)
	return Swift.min(Swift.max(result.value, T.zero), T(1))
}

/// `x = t² / (t² + nu)` and `y = nu / (t² + nu)` as two words from the exact square of `t`, or the rounded quotients given where the
/// square cannot be split.
func nonCentralTBetaArgument<T: Real>(absoluteT: T, nu: T, x: T, y: T) -> (x: DoubleWord<T>, y: DoubleWord<T>) {
	if let words = studentTArgumentWords(t: absoluteT, degreesOfFreedom: nu, minimumShape: 0) {
		return (words.lower, words.upper)
	}
	return (DoubleWord(high: x, low: 0), DoubleWord(high: y, low: 0))
}

/// A sum of the series and how far its terms cancelled.
struct NonCentralTSeriesSum<T: Real> {
	/// The sum.
	let value: T
	/// The sum of the sizes of the two sequences' parts over the size of their sum: 1 where every term is positive.
	let cancellation: T
}

/// The most cancellation at which the alternating series answers `P(T <= t)` for `t < 0 < delta`: 3/2 in `Double`, and zero (the
/// series is never used) in every other type.
///
/// The cancellation is the sum of the two sequences' parts over their difference, measured as the series is summed. Measured on
/// 2026-12-24 over the 968 cases with `t < 0 < delta` of `nonCentralTLeftTailOrdinary.json`, `nonCentralTLeftTail.json`,
/// `nonCentralChi2TResiduals.json`, `nonCentralChi2TLarge.json` and `nonCentralNearUnderflow.json`, the series' worst error in units
/// in the last place, by its cancellation:
///
/// | cancellation | `Double` | `RealDecimal128` |
/// |---|---|---|
/// | 1.5 or less | 2.7 | 9.0 |
/// | 1.5 to 2 | 4.9 | 9.5 |
/// | 2 to 3 | 4.9 | 11.2 |
/// | 16 to 24 | 18.7 | 30.1 |
/// | 128 to 1,000 | 169 | 356 |
/// | 1,000 to 10^6 | 96,375 | 187,944 |
///
/// At 1.5 or less the series is no worse than the same series is where nothing cancels (`t < 0`, `delta < 0`: 3.0 and 8.7 on
/// `nonCentralTSeriesOrdinary.json`, the same grid with the non-centrality negated), and above it the error grows with the
/// cancellation. Over the 114 cases of the ordinary grid within 1.5 (non-centralities of about a quarter or less) the integral
/// measures 2.6 in `Double` and 1.1 in `RealDecimal128`. So in `Double` the series costs no accuracy there and is the faster of
/// the two; in `RealDecimal128` it would cost eight units in the last place, and the integral answers instead. A type that has
/// not been measured gets the integral.
func nonCentralTLeftTailCancellationLimit<T: Real>(_ type: T.Type) -> T {
	guard T.self == Double.self else { return T.zero }
	return T(3) / T(2)
}

/// The alternating series for `t < 0 < delta`, `P(T <= t; delta) = P(T > |t|; -delta)`, with the cancellation of its two sequences.
@_specialize(where T == Double)
func nonCentralTLeftTailSeries<T: Real>(
	nu: T, delta: T, x: DoubleWord<T>, y: DoubleWord<T>
) throws -> NonCentralTSeriesSum<T> {
	try nonCentralTSeries(x: x, y: y, halfNu: nu / T(2), delta: -delta, upperTail: true)
}

/// `P(T <= t)` for `t < 0 < delta`: the alternating series where the type has a limit and its terms cancel by no more than
/// ``nonCentralTLeftTailCancellationLimit(_:)``, and the integral of positive numbers
/// (``nonCentralTLeftTailIntegral(absoluteT:nu:delta:)``) everywhere else, including where the series cannot be summed.
@_specialize(where T == Double)
private func nonCentralTLeftTail<T: Real>(absoluteT: T, nu: T, delta: T, x: DoubleWord<T>, y: DoubleWord<T>) throws -> T {
	let limit: T = nonCentralTLeftTailCancellationLimit(T.self)
	// As `t` rises to zero the series cancels by `Φ(delta) / Φ(-delta)`, the least it does at this `delta`: where that is past the
	// limit the series is not summed. The screen saves time only; what it lets through is still measured.
	if limit > T.zero {
		let lowerHalf: T = normalCDF(x: -delta)
		let upperHalf: T = normalCDF(x: delta)
		if upperHalf <= limit * lowerHalf {
			do {
				let series = try nonCentralTLeftTailSeries(nu: nu, delta: delta, x: x, y: y)
				if series.cancellation <= limit { return series.value }
			} catch {
				// The integral is the answer wherever the series has none; why it had none is kept.
				#if canImport(os)
				logger.warning("nonCentralTCDF: the series for t < 0 < delta had no answer and the integral is used: \(error, privacy: .public)")
				#endif
			}
		}
	}
	return try nonCentralTLeftTailIntegral(absoluteT: absoluteT, nu: nu, delta: delta).value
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
	/// `x` with its exponent carried apart, the factor of the step terms' recurrence.
	let scaledX: ScaledWord<T>
	/// `nu / 2`.
	let b: T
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
private func nonCentralTSeries<T: Real>(
	x: DoubleWord<T>, y: DoubleWord<T>, halfNu b: T, delta: T, upperTail: Bool
) throws -> NonCentralTSeriesSum<T> {
	let operation = "nonCentralTCDF"
	let one: T = 1
	let half: T = one / T(2)
	let cutoff: T = T.ulpOfOne / T(16)
	let arithmetic = DoubleWordArithmetic<T>()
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
	let scaledD = arithmetic.scaled(dWord)
	let dHigh: T = dWord.high
	let budget = incompleteFunctionIterationBudget(shape: d)

	// The weights at the mode: p_m = e^{-d} d^m / m!, q_m = delta e^{-d} d^m / (sqrt 2 Gamma(m + 3/2)). Every other weight is a
	// product of these, so both are taken to two words. Since sqrt(2 d) = |delta|, q_m = sign(delta) d^(m + 1/2) e^-d / Gamma(m + 3/2),
	// the Poisson density at the real count m + 1/2: the incomplete gamma's step term at that shape.
	let modeValue: T = T(mode)
	let halfCount: T = modeValue + half
	let modePWord = poissonWeightScaled(count: mode, mean: dWord, arithmetic: arithmetic)
	let magnitudeQ = walkGammaStepTerm(shape: halfCount, argument: dWord, arithmetic: arithmetic)
	let modeQWord = delta < T.zero ? arithmetic.multiply(magnitudeQ, -one) : magnitudeQ
	let modeP: T = arithmetic.collapsed(modePWord)
	let modeQ: T = arithmetic.collapsed(modeQWord)
	let modeSize: T = abs(modeP) + abs(modeQ)

	let walk = BetaWalk(arithmetic: arithmetic, x: x, y: y, scaledX: arithmetic.scaled(x), b: b)

	if upperTail {
		return try upperTailSeries(
			walk: walk, d: scaledD, mode: mode, modeP: modePWord, sizeQ: magnitudeQ, alternating: delta < T.zero, budget: budget)
	}

	// Walk the weights up from the mode, to find the top of the window.
	var top = mode
	var topP = modePWord
	var topQ = modeQWord
	var steps = 0
	// At most `budget + 1` passes: the budget check below throws on the pass after the last one allowed.
	for _ in 0...budget {
		let next: T = T(top + 1)
		let nextP = arithmetic.divide(arithmetic.multiply(topP, scaledD), next)
		let nextQ = arithmetic.divide(arithmetic.multiply(topQ, scaledD), next + half)
		let ratio: T = dHigh / T(top + 2)
		let gap: T = one - ratio
		guard gap > T.zero else {
			throw BusinessMathError.calculationFailed(
				operation: operation, reason: "The weights do not decrease above the mode", suggestions: [])
		}
		let nextSize: T = abs(arithmetic.collapsed(nextP)) + abs(arithmetic.collapsed(nextQ))
		if nextSize / gap < cutoff * modeSize { break }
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

	// P(T <= t): beta values I_x(a, b) decrease in a, so evaluate at the top and add terms going down. Each value at the top is its
	// own step term times a continued fraction (``betaWindowEnd(shape:term:walk:)``).
	var halfTermShape: T = T(top) + half
	var wholeTermShape: T = T(top) + one
	var halfTerm = try walkBetaStepTerm(a: halfTermShape, b: b, x: x, y: y, arithmetic: arithmetic)
	var wholeTerm = try walkBetaStepTerm(a: wholeTermShape, b: b, x: x, y: y, arithmetic: arithmetic)
	var valueHalf = try betaWindowEnd(shape: halfTermShape, term: halfTerm, walk: walk).lower
	var valueWhole = try betaWindowEnd(shape: wholeTermShape, term: wholeTerm, walk: walk).lower
	// Phi(-delta): for a positive `delta` a tail, taken with `delta / sqrt 2` in two words and its exponent carried apart
	// (``normalLowerTailScaled(minus:arithmetic:)``).
	let base = delta > T.zero
		? normalLowerTailScaled(minus: DoubleWord(high: delta, low: 0), arithmetic: arithmetic)
		: arithmetic.scaled(normalCDF(x: -delta))
	var sum = arithmetic.scaled(T.zero)
	// The largest pair so far, in size: where a negative `delta` makes the pairs cancel, the rest is measured against its rounding.
	var peak = arithmetic.scaled(T.zero)
	var index = top
	var weightP = topP
	var weightQ = topQ
	var below = 0
	// The walk below the mode ends at `j = 0` at the latest.
	let belowLimit: Int = Swift.max(2 * budget, Swift.min(top + 1, 10_000_000))
	// One pass for each index from `top` down to 0 at most.
	for _ in 0...top {
		let pair = arithmetic.add(arithmetic.multiply(weightP, valueHalf), arithmetic.multiply(weightQ, valueWhole))
		sum = arithmetic.add(sum, pair)
		if peak.word.high == T.zero || abs(arithmetic.ratio(pair, to: peak)) > one { peak = pair }
		if index == 0 { break }
		if index <= mode {
			let ratio: T = T(index - 1) / dHigh
			let gap: T = one - ratio
			// The scale the rest must fall under: the result so far, or, when cancellation has made that smaller than the terms' own
			// rounding (a negative `delta`), the rounding of the largest pair.
			let soFar = arithmetic.add(base, arithmetic.multiply(sum, half))
			let rounding = arithmetic.multiply(peak, cutoff)
			let useRounding = soFar.word.high <= T.zero || abs(arithmetic.ratio(rounding, to: soFar)) > one
			let running = useRounding ? rounding : soFar
			if gap > T.zero, running.word.high != T.zero {
				// The next weights, `weight · index / d`, together, over the gap.
				let shareP: T = abs(arithmetic.ratio(weightP, to: running)) * T(index)
				let shareQ: T = abs(arithmetic.ratio(weightQ, to: running)) * (T(index) + half)
				let tail: T = (shareP + shareQ) / dHigh
				if tail < cutoff * gap { break }
			}
			below += 1
			if below > belowLimit {
				throw BusinessMathError.calculationFailed(
					operation: operation, reason: "More than \(belowLimit) terms are needed below the mode",
					suggestions: ["The non-centrality is too large for the budget"])
			}
		}
		// I_x(a, b) = I_x(a + 1, b) + t(a), t(a) = x^a y^b Gamma(a + b) / (Gamma(a + 1) Gamma(b)), and t(a - 1) = t(a) a / (x (a + b - 1)).
		let halfSpan: T = halfTermShape + b - one
		let wholeSpan: T = wholeTermShape + b - one
		let halfLifted = arithmetic.divide(arithmetic.multiply(halfTerm, halfTermShape), halfSpan)
		let wholeLifted = arithmetic.divide(arithmetic.multiply(wholeTerm, wholeTermShape), wholeSpan)
		halfTerm = arithmetic.divide(halfLifted, walk.scaledX)
		wholeTerm = arithmetic.divide(wholeLifted, walk.scaledX)
		halfTermShape -= one
		wholeTermShape -= one
		valueHalf = arithmetic.add(valueHalf, halfTerm)
		valueWhole = arithmetic.add(valueWhole, wholeTerm)
		weightP = arithmetic.divide(arithmetic.multiply(weightP, T(index)), scaledD)
		weightQ = arithmetic.divide(arithmetic.multiply(weightQ, T(index) + half), scaledD)
		index -= 1
	}
	return NonCentralTSeriesSum(value: arithmetic.collapsed(arithmetic.add(base, arithmetic.multiply(sum, half))), cancellation: one)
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
	shape a: T, term: ScaledWord<T>, walk: BetaWalk<T>
) throws -> (lower: ScaledWord<T>, upper: ScaledWord<T>) {
	let arithmetic = walk.arithmetic
	let b: T = walk.b
	if walk.y.high <= T.zero { return (arithmetic.scaled(T(1)), arithmetic.scaled(T.zero)) }
	let limit: Int = incompleteFunctionIterationBudget(shape: Swift.max(a, b))
	let shapes: T = a + b
	let threshold: T = (a + 1) / (shapes + 2)
	if walk.x.high > threshold {
		guard let fraction = continuedFractionBetaTwoWord(x: walk.y, a: b, b: a, maxIterations: limit) else {
			throw BusinessMathError.calculationFailed(
				operation: "nonCentralTCDF",
				reason: "The incomplete beta's continued fraction did not converge at shapes \(b), \(a)", suggestions: [])
		}
		let lifted = arithmetic.divide(arithmetic.multiply(term, a), b)
		let upper = arithmetic.multiply(lifted, fraction)
		return (arithmetic.complement(upper), upper)
	}
	guard let fraction = continuedFractionBetaTwoWord(x: walk.x, a: a, b: b, maxIterations: limit) else {
		throw BusinessMathError.calculationFailed(
			operation: "nonCentralTCDF",
			reason: "The incomplete beta's continued fraction did not converge at shapes \(a), \(b)", suggestions: [])
	}
	let lower = arithmetic.multiply(term, fraction)
	return (lower, arithmetic.complement(lower))
}

/// The upper tail `P(T > t)` for `t >= 0` and a positive non-centrality `delta`: the sum over two of
/// `p_j I_y(b, j + 1/2) + q_j I_y(b, j + 1)`, whose beta values increase with `j`, so the window is
/// anchored at its bottom and the recurrence adds terms going up.
///
/// With `alternating` (a negative non-centrality, the region `t < 0 < delta` after the reflection) the `q` sequence is subtracted.
/// The two sequences are then summed apart, each a sum of positive numbers, and the result is their difference: its relative error
/// is the sequences' own times `cancellation`, their sum over their difference. Every stopping rule measures the weights by size,
/// and the terms still to come against the difference, or against the rounding of the sum where the difference is under that.
private func upperTailSeries<T: Real>(
	walk: BetaWalk<T>, d scaledD: ScaledWord<T>, mode: Int, modeP: ScaledWord<T>, sizeQ modeQ: ScaledWord<T>, alternating: Bool,
	budget: Int
) throws -> NonCentralTSeriesSum<T> {
	let operation = "nonCentralTCDF"
	let one: T = 1
	let half: T = one / T(2)
	let cutoff: T = T.ulpOfOne / T(16)
	let arithmetic = walk.arithmetic
	let b: T = walk.b
	let d: T = arithmetic.collapsed(scaledD)
	let modeSize = arithmetic.add(modeP, modeQ)

	// Walk the weights down from the mode to the bottom of the window.
	var bottom = mode
	var bottomP = modeP
	var bottomQ = modeQ
	var steps = 0
	while bottom > 0 {
		let previousP = arithmetic.divide(arithmetic.multiply(bottomP, T(bottom)), scaledD)
		let previousQ = arithmetic.divide(arithmetic.multiply(bottomQ, T(bottom) + half), scaledD)
		let ratio: T = T(bottom - 1) / d
		let gap: T = one - ratio
		guard gap > T.zero else {
			throw BusinessMathError.calculationFailed(
				operation: operation, reason: "The weights do not decrease below the mode", suggestions: [])
		}
		let share: T = arithmetic.ratio(arithmetic.add(previousP, previousQ), to: modeSize)
		if share < cutoff * gap { break }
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

	// The terms at the bottom's own shapes, and the values there from them: I_y(b, a) = 1 - I_x(a, b).
	var halfShape: T = T(bottom) + half
	var wholeShape: T = T(bottom) + one
	var halfTerm = try walkBetaStepTerm(a: halfShape, b: b, x: walk.x, y: walk.y, arithmetic: arithmetic)
	var wholeTerm = try walkBetaStepTerm(a: wholeShape, b: b, x: walk.x, y: walk.y, arithmetic: arithmetic)
	var valueHalf = try betaWindowEnd(shape: halfShape, term: halfTerm, walk: walk).upper
	var valueWhole = try betaWindowEnd(shape: wholeShape, term: wholeTerm, walk: walk).upper
	// Every pair, or with `alternating` the `p` parts alone, with the `q` parts in `sumQ`.
	var sum = arithmetic.scaled(T.zero)
	var sumQ = arithmetic.scaled(T.zero)
	var index = bottom
	var weightP = bottomP
	var weightQ = bottomQ
	var above = 0
	// From `bottom` up past the mode: the weights above it need at most `2 * budget` passes, after which the check throws.
	for _ in 0...(mode + 2 * budget + 2) {
		let partP = arithmetic.multiply(weightP, valueHalf)
		let partQ = arithmetic.multiply(weightQ, valueWhole)
		if alternating {
			sum = arithmetic.add(sum, partP)
			sumQ = arithmetic.add(sumQ, partQ)
		} else {
			sum = arithmetic.add(sum, arithmetic.add(partP, partQ))
		}
		if index >= mode {
			// The weights still to come, above `index`, are at most a geometric tail from the next one, and no value is above one.
			let ratio: T = d / T(index + 2)
			let gap: T = one - ratio
			let reference = alternating ? alternatingReference(sum, sumQ, arithmetic: arithmetic) : sum
			if gap > T.zero, reference.word.high > T.zero {
				let shareP: T = arithmetic.ratio(weightP, to: reference) / T(index + 1)
				let shareQ: T = arithmetic.ratio(weightQ, to: reference) / (T(index + 1) + half)
				let tail: T = (shareP + shareQ) * d
				if tail < cutoff * gap { break }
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
		let halfGrown = arithmetic.multiply(arithmetic.multiply(halfTerm, walk.scaledX), halfShape + b)
		let wholeGrown = arithmetic.multiply(arithmetic.multiply(wholeTerm, walk.scaledX), wholeShape + b)
		halfShape += one
		wholeShape += one
		halfTerm = arithmetic.divide(halfGrown, halfShape)
		wholeTerm = arithmetic.divide(wholeGrown, wholeShape)
		weightP = arithmetic.divide(arithmetic.multiply(weightP, scaledD), T(index + 1))
		weightQ = arithmetic.divide(arithmetic.multiply(weightQ, scaledD), T(index + 1) + half)
		index += 1
	}
	guard alternating else {
		return NonCentralTSeriesSum(value: arithmetic.collapsed(arithmetic.multiply(sum, half)), cancellation: one)
	}
	let difference = arithmetic.add(sum, arithmetic.multiply(sumQ, -one))
	guard difference.word.high > T.zero else { return NonCentralTSeriesSum(value: T.zero, cancellation: T.infinity) }
	let cancellation: T = arithmetic.ratio(arithmetic.add(sum, sumQ), to: difference)
	return NonCentralTSeriesSum(value: arithmetic.collapsed(arithmetic.multiply(difference, half)), cancellation: cancellation)
}

/// What the terms still to come are measured against in the alternating series: the difference of the two sums, or the rounding
/// of their sum where the difference is under it (or not positive).
private func alternatingReference<T: Real>(
	_ sumP: ScaledWord<T>, _ sumQ: ScaledWord<T>, arithmetic: DoubleWordArithmetic<T>
) -> ScaledWord<T> {
	let minusOne: T = -1
	let rounding = arithmetic.multiply(arithmetic.add(sumP, sumQ), T.ulpOfOne)
	let difference = arithmetic.add(sumP, arithmetic.multiply(sumQ, minusOne))
	guard difference.word.high > T.zero, rounding.word.high > T.zero else { return rounding }
	return arithmetic.ratio(difference, to: rounding) > T(1) ? difference : rounding
}
