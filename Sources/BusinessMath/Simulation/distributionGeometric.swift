//
//  distributionGeometric.swift
//  
//
//  Created by Justin Purnell on 5/18/24.
//

import Foundation
import Numerics


// From https://personal.utdallas.edu/~pankaj/3341/SP07/NOTES/lecture_week_8.pdf

/// Generates a random number from a geometric distribution with success probability `p`.
///
/// The geometric distribution models the number of trials needed to get the first success in a sequence of independent Bernoulli trials.
/// It is a discrete probability distribution with parameter `p`, where `p` is the probability of success on each trial.
///
/// - Parameters:
///   - p: The probability of success on each trial. It should be a value between 0 and 1.
///   - seed: Seed for a private ``DeterministicRNG``. The same seed with the same `p`
///     reproduces the same value exactly. `nil` (the default) draws from system entropy
///     and is non-reproducible by contract — use `seed:` or
///     ``distributionGeometric(_:using:)`` when reproducibility matters.
/// - Returns: A random number generated from the geometric distribution with success probability `p`.
///
/// - Note: The function uses the inverse transform method: `X = ceil(ln(U) / ln(1-p))` for
///         `U ~ Uniform(0, 1)`, so it consumes exactly one uniform per draw.
///
/// - Example:
///   ```swift
///   let probabilityOfSuccess: Double = 0.5
///   let randomValue: Double = distributionGeometric(probabilityOfSuccess, seed: 42)
///   // The same value on every run.
///   ```
public func distributionGeometric<T: Real>(_ p: T, seed: UInt64? = nil) -> T {
	if let seed {
		var generator = DeterministicRNG(seed: seed)
		return distributionGeometric(p, using: &generator)
	}
	var generator = SystemRandomNumberGenerator() // stochastic:exempt — the documented unseeded path; pass `seed:` for reproducibility
	return distributionGeometric(p, using: &generator)
}

/// Generates a geometric variate, drawing its uniform from `generator`.
///
/// The generator-parameterized form of ``distributionGeometric(_:seed:)``, following the
/// same convention as ``SeedableDistribution/next(using:)``: all randomness comes from the
/// caller's generator, so the caller owns reproducibility and can interleave this draw
/// with others on a single stream.
///
/// - Parameters:
///   - p: The probability of success on each trial (0 < p ≤ 1).
///   - generator: The random source. Advanced by exactly one draw.
/// - Returns: The number of trials until the first success, or `NaN` if `p` is out of range.
public func distributionGeometric<T: Real, G: RandomNumberGenerator>(_ p: T, using generator: inout G) -> T {
	// Validate parameters - return NaN for invalid inputs
	guard p > T(0), p <= T(1), !p.isNaN, p.isFinite else { return T.nan }

	// Special case: p = 1 means always succeed on first trial
	if p == T(1) { return T(1) }

	// Use inverse transform method (O(1), no iteration needed)
	// X = ceil(ln(U) / ln(1-p)) where U ~ Uniform(0,1)
	let u: T = distributionUniform(min: T(0), max: T(1), openUnitUniform(Double.self, using: &generator))

	// `log(u)` below is finite because the draw is strictly positive: `openUnitUniform`
	// is open at zero, so the smallest `u` it can return is 2^-53 and `log(u)` bottoms out
	// near -36.7. That is load-bearing — `Int(_:)` at the end traps on an infinity, so a
	// `u` of exactly zero would take the process down rather than return a bad count. It
	// was reachable until `distributionUniform` stopped rounding the draw down onto a
	// lattice, which sent one draw in ten million to zero. The comment here used to claim
	// the code passed `1-U` to avoid `log(0)`; it never did.
	// `log(onePlus:)`, not `log(1 - p)`: below about half the type's epsilon `1 - p` is 1,
	// its log is 0, and every draw came out as 1.
	let logOneMinusP = T.log(onePlus: -p)

	// Prevent division by zero for p very close to 1
	guard logOneMinusP < T(0) else { return T(1) }

	// ceil(ln(1-U) / ln(1-p)), with ln(U) in place of ln(1-U): U and 1-U have the same
	// distribution, so the substitution is a free one.
	let result = T.log(u) / logOneMinusP
	let trials: T = result.rounded(.up)
	return trials > T(1) ? trials : T(1)
}

/// `(1 - p)^(k - 1) p`, the probability that the first success is the `k`-th trial, for `0 < p < 1` and `k >= 1`: a whole power of
/// the two-word `1 - p` with its exponent carried apart.
///
/// Until 2026-12-25 it was `exp((k - 1) log1p(-p)) p`, whose error is the logarithm's times `k`: 166 units in the last place of
/// `Double` at `p` = 0.0625 and `k` = 5,000 (`DiscreteProbabilityFixtureTests`).
@usableFromInline
@_specialize(where T == Double)
func geometricProbability<T: Real>(trials k: Int, p: T) -> T {
	// In `Double`, where the power stays in range: the same product without its exponent carried apart (``DoubleDiscrete``).
	if let chance = p as? Double, let fast = DoubleDiscrete.geometric(trials: k, p: chance), let value = fast as? T { return value }
	let arithmetic = DoubleWordArithmetic<T>()
	let failure = DoubleWord<T>.exactDifference(T(1), p)
	let survival = arithmetic.power(arithmetic.scaled(failure), k - 1)
	return arithmetic.collapsed(arithmetic.multiply(survival, p))
}

/// A geometric distribution generator for modeling number of trials until first success.
///
/// The geometric distribution models scenarios like: number of coin flips until heads,
/// number of attempts until success, or waiting time in discrete trials.
public struct DistributionGeometric<T: Real & Sendable>: DistributionRandom, Sendable {
	@usableFromInline let p: T

	/// Creates a geometric distribution generator.
	///
	/// Failable since `v3.0.0-alpha.8`. It previously stored whatever it was handed, alone
	/// among its family: ``DistributionNegativeBinomial/init(successes:p:)``,
	/// `DistributionLogarithmic.init(_:)` and ``DistributionPoisson/init(lambda:)`` all
	/// screen their parameter and return `nil`. The cost of the difference was not
	/// theoretical — it was three separate invented answers further down this file, one per
	/// method, because each had to decide for itself what an unusable `p` meant, and they
	/// could not agree: `nan` from ``pmf(_:)`` and ``cdf(_:)``, `Int.max` from
	/// ``quantile(_:)`` because `Int` has no `nan`, and a `0` before that which was outside
	/// the distribution's own support. Screening once at the door is the only place where
	/// one answer covers all of them.
	///
	/// This is source-breaking, and deliberately taken inside the `3.0.0` pre-release
	/// window: SPM excludes pre-releases from `from:` ranges, so it reaches only a caller
	/// naming an alpha exactly. After `3.0.0` it would have to wait for `4.0.0`.
	///
	/// - Parameter probabilityOfSuccess: Success probability per trial, in (0, 1]. A `p` of
	///   exactly one is the degenerate distribution whose every draw is the first trial.
	/// - Returns: `nil` if `p` is zero, negative, above one, infinite or `nan` — none of
	///   which names a Bernoulli trial to count.
	@inlinable
	public init?(_ probabilityOfSuccess: T) {
		guard probabilityOfSuccess > 0, probabilityOfSuccess <= 1 else { return nil }
		self.p = probabilityOfSuccess
	}

	/// Generates a random value from the geometric distribution.
	/// - Returns: A random positive integer (as Double) representing number of trials
	@inlinable
	public func random() -> T {
		distributionGeometric(p)
	}

	/// Generates the next random value from the geometric distribution.
	/// - Returns: A random positive integer (as Double) representing number of trials
	@inlinable
	public func next() -> T {
		return random()
	}
}

extension DistributionGeometric: SeedableDistribution {
	/// Generates the next random value, drawing the inverse-transform uniform from `generator`.
	///
	/// Follows the same probability law as ``next()``; a seeded generator makes the
	/// stream fully reproducible.
	///
	/// - Parameter generator: The random source for the single uniform draw.
	/// - Returns: A random positive integer (as Double) representing number of trials until first success
	@inlinable
	public func next<G: RandomNumberGenerator>(using generator: inout G) -> T {
		return distributionGeometric(p, using: &generator)
	}
}


extension DistributionGeometric: DiscreteDistribution {
	/// P(X = k) = (1 − p)^(k−1) · p, for k ≥ 1.
	///
	/// This is the *trial-count* form: the support starts at 1 and counts the trial
	/// on which the first success occurs, matching the sampler at the top of this
	/// file. The failure-count form used by `scipy.stats.geom` shifted by one, and by
	/// Frontline's `PsiGeometric`, is this minus one — a binding must not assume.
	///
	/// - Note: One guard per question, matching ``cdf(_:)`` below. An unusable `p` is
	///   `nan`, not a density; a `k` below the support is a genuine zero. Both conditions
	///   used to share a guard, so an invalid distribution reported every outcome as
	///   *impossible* rather than as unanswerable, and a caller summing the mass got `0`
	///   where `cdf(_:)` four lines down was already saying `nan`. Since `init(_:)` became
	///   failable the first guard is unreachable, and is kept so this stays total on its own
	///   terms rather than by relying on a screen in another declaration.
	@inlinable
	public func pmf(_ k: Int) -> T {
		guard p > 0, p <= 1 else { return T.nan } // unreachable: `init(_:)` refuses every `p` outside (0, 1]
		guard k >= 1 else { return 0 }
		if p == 1 { return k == 1 ? 1 : 0 }
		return geometricProbability(trials: k, p: p)
	}

	/// P(X ≤ k) = 1 − (1 − p)^k.
	@inlinable
	public func cdf(_ k: Int) -> T {
		guard p > 0, p <= 1 else { return T.nan } // unreachable: `init(_:)` refuses every `p` outside (0, 1]
		guard k >= 1 else { return 0 }
		if p == 1 { return 1 }
		let logSurvival: T = T(k) * T.log(onePlus: -p)
		return -T.expMinusOne(logSurvival)
	}

	/// The smallest `k` with `cdf(k) >= q`: ⌈ln(1 − q) / ln(1 − p)⌉.
	///
	/// - Parameter q: A probability. At or below zero — and for a `q` that is not a
	///   number — the answer is `1`, the smallest value in the support, matching
	///   ``DistributionNegativeBinomial/quantile(_:)`` and
	///   ``DistributionLogarithmic/quantile(_:)``. At or above one it is `Int.max`: no
	///   finite count reaches certainty. `Int.max` is also the answer when the true count is beyond `Int` (a success
	///   probability of `1e-20` has a median near `7e19` trials). It is the saturation of the generalised inverse, not a
	///   count; ``quantileResult(_:)`` answers ``DiscreteQuantileResult/overflow`` for both.
	/// - Note: The `nan` case is a **limitation, not a preference**, and it is the one place
	///   this type cannot follow ``ContinuousDistribution/quantile(_:)``, which answers an
	///   unreadable probability with `nan` precisely so that it cannot be mistaken for a
	///   count. `Int` has no `nan`. Every available answer is therefore a real trial count
	///   that a caller can thresholds against, sum, or index with, and none of them carries
	///   the information that the question was unanswerable. `1` is chosen because it is the
	///   support minimum and because the two siblings already chose it — consistency inside
	///   the family is worth more than a sentinel that is equally indistinguishable — but a
	///   caller that needs to *know* must screen `q` before the call. ``cdf(_:)`` returning
	///   `Double` has no such excuse and does return `nan`.
	@inlinable
	public func quantile(_ q: T) -> Int {
		return quantileResult(q).saturated
	}

	/// The quantile as ``DiscreteQuantileResult``: ``DiscreteQuantileResult/overflow`` where the true count is beyond `Int`
	/// (or, for a probability of one, does not exist). ``quantile(_:)`` is this, saturated. See ``DiscreteDistribution/quantileResult(_:)``.
	@inlinable
	public func quantileResult(_ q: T) -> DiscreteQuantileResult {
		// This guard is on the stored parameter, not on `q`. It has been unreachable since
		// `init(_:)` became failable and screened `p` the way all three siblings do; it is
		// kept so the arithmetic below is total on its own terms.
		//
		// `Int.max` rather than the `0` it used to return, which was **outside this
		// distribution's support**: the trial-count form starts at 1, so a caller
		// thresholding or summing trial counts was told "the first success came before the
		// first trial" — the favourable end of the scale — for a distribution in which
		// success cannot occur at all. `Int.max` is the meaning the `complement > 0` guard
		// below already uses: no finite count reaches this probability.
		guard p > 0, p <= 1 else { return .overflow } // unreachable: `init(_:)` refuses every `p` outside (0, 1]
		if p == 1 { return .value(1) }
		// The guard both siblings open with and this one did not have. Without it a `q` of
		// `-.infinity` makes `1 - q` infinite, which sails through the `complement > 0`
		// guard below, and `ln(∞) / ln(1 − p)` is `-.infinity` — where `Int(_:)` **traps**
		// and the caller is told nothing at all, because the process ends. One is the
		// answer the un-trapped arithmetic would have reached anyway: `Swift.max(1, …)` of
		// any non-positive count is the first trial. A `nan` `q` fails this comparison too
		// and gets the same support minimum its two siblings hand it.
		guard q > 0 else { return .value(1) }
		let complement = 1 - q
		guard complement > 0 else { return .overflow }

		let numerator = T.log(complement)
		let denominator = T.log(onePlus: -p)
		guard denominator < 0 else { return .value(1) }
		let raw = numerator / denominator
		// `Double(Int.max)` is 2^63, one past the largest Int, so this must be strict.
		let rawDouble: Double = approximateDouble(of: raw)
		guard rawDouble < Double(Int.max) else { return .overflow }
		// Not through a `Double`: a decimal count above 2^53 (7e16 at a success probability of 1e-17) is exact in `T` and was rounded to 53 bits.
		// `nil` is a count no `Int` can hold, so nothing here can trap, and the guard above keeps that true if it is ever edited.
		guard let count = wideTruncatedInteger(of: raw.rounded(.up)) else { return .overflow }
		return .value(Swift.max(1, count))
	}

	// Keeps its own `next(using:)`, which is already a one-uniform inverse transform.
}
