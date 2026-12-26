//
//  distributionDiscreteCounts.swift
//  BusinessMath
//

import Foundation
import Numerics

// MARK: - Negative binomial

/// `C(k + s - 1, k) p^s (1 - p)^k`, the negative binomial's probability of `k` failures before the `s`-th success, right to a few
/// units in the last place; `nil` where `k` or `s` is 2^52 or more.
///
/// It is the step term of the incomplete beta's recurrence at the shapes `(k, s)` and the argument `1 - p`,
/// `(1 - p)^k p^s Γ(k + s) / (Γ(k + 1) Γ(s))` (``incompleteBetaStepTermScaled(a:b:x:y:arithmetic:)``): two powers of two-word
/// quotients with their exponents carried apart, and `1 - p` in two words. At no failures it is `p^s` by multiplications.
///
/// Until 2026-12-25 this was `exp(ln C + s ln p + k ln(1 - p))`, whose error is that of the largest of three logarithms: 12.9
/// units in the last place of `Double` at `(3, 0.4, 8)`, and a relative error of 2.7e-10 at `(150, 2^-9, 100000)`
/// (`NegativeBinomialPMFTests`).
@usableFromInline
@_specialize(where T == Double)
func negativeBinomialProbability<T: Real>(failures k: Int, successes s: Int, p: T) -> T? {
	let one: T = 1
	guard k >= 0, s > 0, p > T.zero, p < one else { return nil }
	// In `Double`, up to 1,024 trials in all: a binomial term from tabulated constants (``DoubleDiscrete``).
	if let chance = p as? Double, let fast = DoubleDiscrete.negativeBinomial(failures: k, successes: s, p: chance), let value = fast as? T {
		return value
	}
	let arithmetic = DoubleWordArithmetic<T>()
	guard k > 0 else {
		guard wholeNumberFloor(T(s), bits: 52) != nil else { return nil }
		return arithmetic.collapsed(arithmetic.power(arithmetic.scaled(p), s))
	}
	let failure = DoubleWord<T>.exactDifference(one, p)
	let success = DoubleWord<T>(high: p, low: 0)
	guard let term = incompleteBetaStepTermScaled(a: T(k), b: T(s), x: failure, y: success, arithmetic: arithmetic) else { return nil }
	return arithmetic.collapsed(term)
}

/// A negative binomial distribution: the number of **failures** before the `s`-th
/// success, in independent trials each succeeding with probability `p`.
///
/// The geometric distribution generalised from one success to `s` of them. It is also
/// the standard model for over-dispersed counts — data where the variance exceeds the
/// mean, which a Poisson cannot represent — because it arises as a Poisson whose own
/// rate is gamma-distributed.
///
/// Binds Risk Solver's `PsiNegBinomial(s, p)`, which is
/// `scipy.stats.nbinom(n: s, p: p)`.
///
/// ## The support starts at zero
///
/// This counts failures, so `0` is attainable — every one of the first `s` trials may
/// succeed. The convention that counts *trials* instead would start at `s`, and shifts
/// every quantile by that amount. ``DistributionGeometric`` in this package takes the
/// other convention and starts at 1, so the two are not the `s = 1` case of each other;
/// they differ by one.
///
/// ```
/// P(X = k) = C(k + s − 1, k) · p^s · (1 − p)^k
/// F(k)     = I(p; s, k + 1)        the regularized incomplete beta
/// ```
public struct DistributionNegativeBinomial<T: Real & Sendable>: DiscreteDistribution, Sendable {

	/// The number of successes to wait for, Frontline's `s`. Positive.
	public let successes: Int

	/// The probability of success on each trial. In (0, 1].
	public let p: T

	@usableFromInline let successesReal: T

	/// Creates a negative binomial distribution.
	///
	/// - Parameters:
	///   - successes: How many successes to wait for. Must be positive.
	///   - p: The per-trial success probability, in (0, 1]. At `p = 1` every trial
	///     succeeds, so the distribution is degenerate at zero failures — a limiting
	///     case rather than an invalid one.
	/// - Returns: `nil` if `successes` is not positive, or `p` is outside (0, 1].
	@inlinable
	public init?(successes: Int, p: T) {
		guard successes > 0, p > 0, p <= 1, p.isFinite else { return nil }
		self.successes = successes
		self.p = p
		self.successesReal = T(successes)
	}

	/// P(X = k), zero below the support.
	@inlinable
	public func pmf(_ k: Int) -> T {
		guard k >= 0 else { return 0 }
		// A deliberate IEEE comparison: p = 1 is the degenerate case the initialiser
		// admits, and one is exact in binary.
		if p.isEqual(to: 1) { return k == 0 ? 1 : 0 }
		if let exact = negativeBinomialProbability(failures: k, successes: successes, p: p) { return exact }
		// Past a count or a wait of 2^52 only: the logarithm of the probability, right to the size of its largest part.
		let count: T = T(k)
		let logCoefficient: T = logBinomialCoefficient(k + successes - 1, k)
		let logSuccess: T = successesReal * T.log(p)
		let logFailure: T = count * T.log(onePlus: -p)
		let partial: T = logCoefficient + logSuccess
		let total: T = partial + logFailure
		return T.exp(total)
	}

	/// P(X ≤ k), zero below the support.
	@inlinable
	public func cdf(_ k: Int) -> T {
		guard k >= 0 else { return 0 }
		if p.isEqual(to: 1) { return 1 }
		// The identity that avoids summing the pmf: the cumulative negative binomial is
		// a regularized incomplete beta.
		let trials: T = T(k) + 1
		// `DiscreteDistribution` declares `cdf` non-throwing, so the error becomes NaN —
		// see ``DistributionErlang/quantile(_:)`` on why that rather than a substitute.
		do {
			let value = try regularizedIncompleteBeta(x: p, a: successesReal, b: trials)
			return Swift.min(value, 1)
		} catch { // logging: unreachable — p lies in (0,1] and both shapes are positive
			return .nan
		}
	}

	/// `P(X > k)`, the mass above `k`: the incomplete beta `I(1 - p; k + 1, s)`, with the success probability handed over
	/// as the exact distance of its argument from one so that a small `p` is not rounded away.
	///
	/// - Returns: The tail, or `nan` if the continued fraction did not converge.
	@usableFromInline
	func upperTail(after k: Int) -> T {
		if let summed = binomialTail(after: k) { return summed }
		let failure: T = 1 - p
		let trials: T = T(k) + 1
		do {
			return try regularizedIncompleteBeta(x: failure, complement: p, a: trials, b: successesReal, iterationLimit: nil)
		} catch { // logging: a shape too large for the continued fraction; the caller reads nan as "not reached"
			return .nan
		}
	}

	/// `P(X > k)` as the finite sum `P(Binomial(k + s, p) < s)`, for a count in the thousands and a few successes.
	///
	/// The incomplete beta at a shape of `1e10` or more loses the digits that separate one count from the next (a relative error near `1e-7`
	/// at one success and `p = 1e-9`, where consecutive counts differ by `1e-9`), and for one success the tail is exactly `(1 - p)^(k+1)`. The
	/// sum has `s` terms, each `C(k+s, j) p^j (1-p)^(k+s-j)` assembled in logarithms so that none of it overflows, with the relative error of a few
	/// operations on numbers of size `k·p`. Used for `s <= 64` and `k >= 1000`; otherwise, and for a term that is not finite, `nil`.
	@usableFromInline
	func binomialTail(after k: Int) -> T? {
		guard successes <= 64, k >= 1000 else { return nil }
		let trials: T = T(k) + successesReal
		let logSuccess: T = T.log(p)
		let logFailure: T = T.log(onePlus: -p)
		var logChoose: T = 0
		var total: T = 0
		var j = 0
		while j < successes {
			if j > 0 {
				let step: T = (trials - T(j) + 1) / T(j)
				logChoose = logChoose + T.log(step)
			}
			let power: T = T(j) * logSuccess
			let rest: T = (trials - T(j)) * logFailure
			let exponent: T = logChoose + power + rest
			let term: T = T.exp(exponent)
			guard term.isFinite else { return nil }
			total = total + term
			j += 1
		}
		return total
	}

	/// The smallest `k` for which `cdf(k) >= p`.
	///
	/// Monotone in the argument, as the protocol requires for quasi-random sampling.
	///
	/// Found by bracketing and bisection on ``cdf(_:)``, the regularized incomplete beta, so the cost is logarithmic in the
	/// answer and no ceiling can be returned in its place. (It was a linear scan that stopped at the mean plus twenty
	/// standard deviations and returned that stop: one success at `p = 0.002955` and probability `1 - 2e-25` gave 7195 where
	/// the answer is 18748, because a geometric tail is longer than twenty deviations.)
	///
	/// - Parameter p: A probability. At or below zero, or `nan`, the answer is zero. At or above one the answer is
	///   `Int.max`: no count reaches certainty, which is how ``DistributionGeometric/quantile(_:)`` answers it.
	/// - Returns: The count, or `Int.max` when the true answer does not fit in an `Int` (a success probability of
	///   `1e-300` puts the median near `7e299` failures). `Int.max` there is the **saturation** of the generalised inverse: no
	///   representable count reaches `p`. It is not a count, and a true count of exactly `Int.max` looks the same; call
	///   ``quantileResult(_:)``, which answers ``DiscreteQuantileResult/overflow``, for the honest answer.
	@inlinable
	public func quantile(_ p: T) -> Int {
		return quantileResult(p).saturated
	}

	/// The quantile as ``DiscreteQuantileResult``: ``DiscreteQuantileResult/overflow`` where the true count is beyond `Int`
	/// (or, for a probability of one, does not exist). ``quantile(_:)`` is this, saturated. See ``DiscreteDistribution/quantileResult(_:)``.
	@inlinable
	public func quantileResult(_ p: T) -> DiscreteQuantileResult {
		guard p > 0 else { return .value(0) }
		if self.p.isEqual(to: 1) { return .value(0) }
		guard p < 1 else { return .overflow }
		// In the upper half the question is asked of the tail, `P(X > k) <= 1 - p`: `1 - p` is exact there, and the tail has
		// its own relative precision, where `cdf(k) >= p` compares two numbers that share their leading digits and cannot
		// tell a count that falls short by one part in 1e15 from one that does not. Both comparisons are false for a `nan`,
		// so a failed evaluation never reads as "reached".
		let half: T = T(1) / T(2)
		let useTail: Bool = p >= half
		let allowed: T = 1 - p
		func reaches(_ k: Int) -> Bool {
			// A count the type cannot tell from its neighbour (`T(k) + 1 == T(k)`, above 2^53 in `Double`) gives an
			// incomplete beta of the wrong shape and a value that looks like an answer. It reads as "not reached", so a
			// quantile beyond what the type can count is `Int.max`: at least this many.
			let counted: T = T(k)
			let next: T = counted + 1
			guard next > counted else { return false }
			guard useTail else { return cdf(k) >= p }
			return upperTail(after: k) <= allowed
		}
		if reaches(0) { return .value(0) }

		// `low` has not reached `p`; double `high` until it has. The step is capped at `Int.max`, which is tested before it
		// is declared the answer.
		var low = 0
		var high = 1
		while !reaches(high) {
			low = high
			if high > Int.max / 2 {
				guard reaches(Int.max) else { return .overflow }
				high = Int.max
				break
			}
			high *= 2
		}
		while high - low > 1 {
			let middle: Int = low + (high - low) / 2
			if reaches(middle) { high = middle } else { low = middle }
		}
		return .value(high)
	}
}

// MARK: - Logarithmic

/// A logarithmic (log-series) distribution: a count on `1, 2, 3, …` with a long tail.
///
/// Fisher's model for species abundance, and the distribution that turns a Poisson into
/// a negative binomial when compounded. In business terms it fits counts that are
/// usually one and occasionally very large — claims per policy, purchases per customer.
///
/// Binds Risk Solver's `PsiLogarithmic(p)`, which is `scipy.stats.logser(p)`.
///
/// ## The support starts at one
///
/// There is no zero outcome — the pmf has `k` in a denominator. A binding that assumed
/// a zero-based support would be shifted by one everywhere.
///
/// ```
/// P(X = k) = −p^k / (k · ln(1 − p))      for k ≥ 1
/// ```
///
/// The name comes from the normalising constant: the series `Σ p^k/k` sums to
/// `−ln(1 − p)`, which is what makes the masses add to one.
public struct DistributionLogarithmic<T: Real & Sendable>: DiscreteDistribution, Sendable {

	/// The shape parameter, in (0, 1). Larger values give a heavier tail.
	public let p: T

	/// `−1/ln(1 − p)`, the normalising constant, formed once.
	@usableFromInline let normaliser: T

	/// Creates a logarithmic distribution.
	///
	/// - Parameter p: The shape, strictly between zero and one. At `p = 0` all the mass
	///   would sit on one and the normaliser diverges; at `p = 1` the series does not
	///   converge. Both are refused rather than approximated.
	/// - Returns: `nil` unless `0 < p < 1`.
	@inlinable
	public init?(p: T) {
		guard p > 0, p < 1, p.isFinite else { return nil }
		self.p = p
		// `log1p` rather than `log(1 - p)`: for p close to one the subtraction discards
		// the digits that set the scale of the whole distribution.
		let logComplement: T = T.log(onePlus: -p)
		// `ln(1 − p)` is strictly negative for any p in (0, 1), which the guard above
		// establishes. Taking the sign out first leaves a divisor whose positivity is
		// stated on the line before the division: −1/ln(1−p) is 1/|ln(1−p)|.
		let magnitude: T = -logComplement
		guard magnitude > 0, magnitude.isFinite else { return nil }
		self.normaliser = 1 / magnitude
	}

	/// P(X = k), zero below the support.
	@inlinable
	public func pmf(_ k: Int) -> T {
		guard k >= 1 else { return 0 }
		// `k >= 1` was established above, so the divisor is at least one.
		let index: T = T(k)
		guard index > 0 else { return 0 }
		let power: T = T.pow(p, index)
		let weighted: T = normaliser * power
		return weighted / index
	}

	/// P(X ≤ k), zero below the support.
	///
	/// Summed, because the cumulative log-series has no elementary closed form — it is
	/// an incomplete beta in disguise, and summing the handful of terms that carry any
	/// mass is both simpler and more accurate here.
	@inlinable
	public func cdf(_ k: Int) -> T {
		guard k >= 1 else { return 0 }
		// Summed in two words: a one-word sum of 300 terms was 3.0 units in the last place from exact in `Double` at
		// `p` = 0.9375 (`DiscreteProbabilityFixtureTests`), each addition rounding what the terms had right.
		let arithmetic = DoubleWordArithmetic<T>()
		var total = DoubleWord<T>(high: 0, low: 0)
		for i in 1...k {
			total = arithmetic.add(total, pmf(i))
			if total.high >= 1 { return 1 }
		}
		return Swift.min(total.high, 1)
	}

	/// The mass above `k`, `P(X > k) = normaliser * sum_{i > k} p^i / i`.
	///
	/// The sum is the incomplete beta `B(p; k + 1, 0)`, whose continued fraction needs no `b`: `p^(k+1)/(k+1)` times the
	/// fraction `continuedFractionBeta(x:a:b:maxIterations:)` evaluates at `b = 0`. It is a small number with its own
	/// relative precision, which `1 - cdf(k)` is not.
	///
	/// - Returns: The tail, or `nil` when the fraction has not converged within its derived cap.
	@usableFromInline
	func upperTail(after k: Int) -> T? {
		let shape: T = T(k) + 1
		let limit: Int = incompleteFunctionIterationBudget(shape: shape)
		guard let fraction = continuedFractionBeta(x: p, a: shape, b: 0, maxIterations: limit) else { return nil }
		let power: T = T.pow(p, shape)
		let mass: T = power * fraction / shape
		return normaliser * mass
	}

	/// Whether `cdf(count) >= q`, asked of whichever quantity is accurate where `count` is.
	///
	/// The tail's continued fraction converges only below `(count + 2)/(count + 3)`, which a shape `p` near one exceeds for
	/// every count short of about `1/(1 - p)`. There the distribution function is summed (those counts are few enough
	/// to add) and compared with `q`. Above it the tail is compared with `allowed = 1 - q`, which is exact and has its own
	/// relative precision. Either comparison is false for a `nan`.
	@usableFromInline
	func reachesProbability(_ q: T, allowed: T, atCount count: Int) -> Bool {
		// A count the type cannot tell from its neighbour reads as "not reached" (see ``DistributionNegativeBinomial/quantile(_:)``).
		let counted: T = T(count)
		let following: T = counted + 1
		guard following > counted else { return false }
		// A shape near one and a count in the thousands: the tail from its Bernoulli expansion. The continued fraction below loses digits at a
		// shape of 1e9 and more (a relative 6e-8 at p = 0.999999999, which is 36 counts of 1e9), and the sum costs `count` additions.
		if let tail = largeCountTail(after: count) { return tail <= allowed }
		let above: T = T(count) + 2
		let threshold: T = above / (above + 1)
		if p < threshold, let tail = upperTail(after: count) { return tail <= allowed }
		var power: T = 1
		var total: T = 0
		for index in 1...count {
			power *= p
			total += power / T(index)
		}
		return normaliser * total >= q
	}

	/// The smallest `k` for which `cdf(k) >= p`.
	///
	/// Monotone in the argument, as the protocol requires.
	///
	/// Below the median the first sixty-four counts are accumulated as the pmf is summed, which is what the distribution
	/// function does and is exact there. Otherwise, and beyond that, the search brackets by doubling and bisects on the tail mass (`upperTail(after:)`),
	/// asking whether `P(X > k) <= 1 - p`, so the cost is logarithmic in the answer and no ceiling can be returned in its
	/// place. (It was a scan that stopped at 100,000 and returned that.)
	///
	/// - Parameter p: A probability. At or below zero, or `nan`, the answer is one, the lower bound of the support. At or
	///   above one the answer is `Int.max`: no count reaches certainty.
	/// - Returns: The count, or `Int.max` when the true answer does not fit in an `Int`, or when the tail's continued
	///   fraction does not converge. `Int.max` there is the **saturation** of the generalised inverse, not a count; call
	///   ``quantileResult(_:)``, which answers ``DiscreteQuantileResult/overflow``, for the honest answer.
	@inlinable
	public func quantile(_ p: T) -> Int {
		return quantileResult(p).saturated
	}

	/// The quantile as ``DiscreteQuantileResult``: ``DiscreteQuantileResult/overflow`` where the true count is beyond `Int`
	/// (or, for a probability of one, does not exist). ``quantile(_:)`` is this, saturated. See ``DiscreteDistribution/quantileResult(_:)``.
	@inlinable
	public func quantileResult(_ p: T) -> DiscreteQuantileResult {
		guard p > 0 else { return .value(1) }
		guard p < 1 else { return .overflow }
		// Below the median the answer is a handful of counts, found as the distribution function is summed. In the upper
		// half a running total near one carries the rounding of every term (in a 53-bit type a probability of
		// `1 - 1e-16` is out of its reach, and the scan stopped at 100,000 and returned that), so the question there is
		// put to the tail from the first count.
		let half: T = T(1) / T(2)
		let accumulated = 64
		var low = 0
		if p < half {
			var cumulative: T = 0
			var k = 1
			while k <= accumulated {
				cumulative += pmf(k)
				if cumulative >= p { return .value(k) }
				k += 1
			}
			low = accumulated
		}
		let allowed: T = 1 - p
		func reaches(_ count: Int) -> Bool { reachesProbability(p, allowed: allowed, atCount: count) }
		var high = low == 0 ? 1 : low * 2
		while !reaches(high) {
			low = high
			if high > Int.max / 2 {
				guard reaches(Int.max - 1) else { return .overflow }
				high = Int.max
				break
			}
			high *= 2
		}
		while high - low > 1 {
			let middle: Int = low + (high - low) / 2
			if reaches(middle) { high = middle } else { low = middle }
		}
		return .value(high)
	}
}
