//
//  DistributionPoisson.swift
//  BusinessMath
//
//  Created by Justin Purnell on 2/24/25.
//

import Foundation
import Numerics

/// A Poisson distribution: the count of events in a fixed interval, when events occur
/// at a constant average rate and independently of the time since the last one.
///
/// Binds Risk Solver's `PsiPoisson(lambda)`.
///
/// ```swift
/// if let arrivals = DistributionPoisson(lambda: 3.5) {
///     var rng = DeterministicRNG(seed: 42)
///     let count = arrivals.next(using: &rng)   // a draw, reproducible from the seed
///     let p = arrivals.pmf(2)                  // P(X = 2)
///     print(count, p)
/// }
/// ```
///
/// ## What this replaces
///
/// A type of this name existed and did none of this. It conformed to
/// `RandomNumberGenerator` — backwards, since a generator *supplies* uniform bits and a
/// distribution *consumes* them — and its two methods were both wrong. `random()`
/// returned `poisson(x, µ: Double(x))`, the probability mass at `x` for a rate of `x`,
/// which ignored the stored rate entirely and returned a probability where a draw was
/// wanted. `next()` then converted that probability to `UInt64`, and since a
/// probability lies in [0, 1] the result was **zero almost every time**. It was
/// internal and unreferenced, so nothing depended on the behaviour.
///
/// - SeeAlso: ``poisson(_:µ:)``, ``poissonCDF(_:µ:)``
public struct DistributionPoisson<T: Real & Sendable>: DiscreteDistribution, Sendable {

	/// The rate parameter λ, which is both the mean and the variance.
	public let lambda: T

	/// Creates a Poisson distribution with rate `lambda`.
	///
	/// - Parameter lambda: The mean number of events per interval. Must be finite,
	///   non-negative, and no larger than 2^53; `0` is the degenerate distribution with
	///   all mass at zero.
	/// - Returns: `nil` if `lambda` is negative, infinite, NaN, or too large to name a
	///   distinct count. Rejecting these at construction means every other method on the
	///   type can assume a usable rate, rather than each having to describe its own failure.
	@inlinable
	public init?(lambda: T) {
		// The magnitude bound is not decoration, and it is why this guard screens more than
		// finiteness. `quantile(_:)` forms `Int(lambda + 10 * sqrt(lambda)) + 40`, and
		// `Int(_:)` *traps* above `Int.max` — so `lambda: 1e19` did not give a bad count, it
		// took the process down, with no value to inspect and nothing to catch. The bound is
		// 2^53 rather than `Int.max` because 2^53 is where a `Double` stops being able to
		// tell this rate from the next integer count: beyond it λ can no longer name a point
		// in the distribution's own support, so there is nothing to sample or invert.
		let largestDistinctCount: T = T(9_007_199_254_740_992) // 2^53, exact in a binary or a decimal type
		guard lambda.isFinite, lambda >= 0, lambda <= largestDistinctCount else { return nil }
		self.lambda = lambda
	}

	/// P(X = k) = e^(−λ)·λ^k / k!, zero below the support.
	@inlinable
	public func pmf(_ k: Int) -> T {
		poisson(k, µ: lambda)
	}

	/// P(X ≤ k), zero below the support and approaching one above it.
	@inlinable
	public func cdf(_ k: Int) -> T {
		guard k >= 0 else { return 0 }
		return poissonCDF(T(k), µ: lambda)
	}

	/// The smallest `k` for which `cdf(k) >= p`.
	///
	/// Accumulates the mass term by term rather than calling ``cdf(_:)`` per candidate,
	/// which would make the search quadratic. Monotone in `p` by construction, which
	/// the protocol requires because quasi-random sampling inverts through here.
	///
	/// ## Why the sum does not start at zero
	///
	/// It used to, and that made the search **O(λ)** — for `lambda: 1e12` the loop ran a
	/// million million times before reaching any count with mass on it. `init(lambda:)`
	/// closed the trap that the same rate used to spring (`Int(_:)` above `Int.max`), so
	/// what was left was not a crash but a hang, which is worse to diagnose: there is no
	/// value to inspect and no error to catch.
	///
	/// Nothing was being *computed* in those iterations. `pmf(k)` for a `k` far below the
	/// mean is `exp(k·ln λ − λ − ln Γ(k+1))`, which underflows to exactly zero long before
	/// the mass becomes interesting — at λ = 1e12 every term below about `λ − 9√λ` is a
	/// literal `0.0` being added to a running total. The loop now starts at
	/// `firstCountWithRepresentableMass(_:)`, twelve standard deviations below the mean,
	/// which is where those terms stop being zero. The cost becomes O(√λ) and the answers
	/// below λ ≈ 144 are **unchanged**, because the start is clamped at zero there and the
	/// loop is the one that was already running.
	///
	/// This is a bound on the neglected mass, not a performance cutoff: the head that is
	/// skipped is smaller than the last bit of the answer, so no `p` a `Double` can hold
	/// distinguishes the two sums. A cutoff would stop the search early and return a count
	/// it had not justified; this starts it late and finishes it.
	///
	/// - Parameter p: A probability. Values at or below zero give `0`. At or above one the answer is `Int.max`, the saturation
	///   of the generalised inverse: no count reaches certainty (it used to be the search ceiling, mean + 10 deviations + 40,
	///   which looks like an answer and is not one). ``quantileResult(_:)`` says which case it was.
	/// - Note: A `p` that is `nan` also gives `0`, because `nan > 0` is false. That is the
	///   one place this type cannot follow ``ContinuousDistribution/quantile(_:)``, which
	///   answers an unreadable probability with `nan`: the return type is `Int` and `Int`
	///   has no `nan` to return. `0` is this distribution's support minimum, matching what
	///   ``DistributionGeometric/quantile(_:)`` does with its own, and it is a real count —
	///   a caller cannot tell it from the answer to `p = 1e-300`. Prefer screening `p`
	///   before the call; the type cannot do it for you.
	@inlinable
	public func quantile(_ p: T) -> Int {
		return quantileResult(p).saturated
	}

	/// The quantile as ``DiscreteQuantileResult``: ``DiscreteQuantileResult/overflow`` where the true count is beyond `Int`
	/// (or, for a probability of one, does not exist). ``quantile(_:)`` is this, saturated. See ``DiscreteDistribution/quantileResult(_:)``.
	@inlinable
	public func quantileResult(_ p: T) -> DiscreteQuantileResult {
		guard p > 0 else { return .value(0) }
		// The degenerate distribution has every quantile at zero.
		guard lambda > 0 else { return .value(0) }

		// Ten standard deviations past the mean, plus a floor for small rates. The
		// Poisson tail beyond this is far below the resolution of a Double, so the
		// bound costs nothing and guarantees termination for p >= 1.
		let spread: T = 10 * lambda.squareRoot()
		let upper: T = lambda + spread
		// `init(lambda:)` bounds `lambda` by 2^53, so `upper` is far inside an `Int` and the conversion
		// has an answer; the fallback is the support's own largest representable count and is not reached.
		let whole: Int = truncatedInteger(of: upper) ?? (1 << 53)
		let ceiling: Int = whole + 40
		// The documented answer for a probability at or above one, reached without walking
		// the whole support to discover that the mass never gets there.
		guard p < 1 else { return .overflow }

		// In the upper half the question is put to the tail: `P(X > k) = P(k + 1, lambda)`, the lower regularized gamma, is
		// compared with `1 - p`, which is exact. The sum below cannot answer it: it stops at ten deviations past the mean,
		// where the tail is still near 1e-23 and more than `1 - 1e-25`, and even summed past that, a running total near one
		// carries the rounding of every term (about 1e-10 relative in a 53-bit type at a rate of 1e6) and cannot tell a count
		// short by one part in 1e15 from one that is not. Bracketing by doubling and bisecting costs a logarithmic number of
		// evaluations, and there is no ceiling to be returned in the answer's place.
		let half: T = T(1) / T(2)
		if p >= half {
			let allowed: T = 1 - p
			// A comparison that is false for a `nan`, so a failed evaluation never reads as "reached".
			func reaches(_ k: Int) -> Bool {
				let counted: T = T(k)
				let shape: T = counted + 1
				// A count the type cannot tell from its neighbour is not evaluated: it reads as "not reached".
				guard shape > counted else { return false }
				return poissonUpperTailProbability(from: k + 1, mean: lambda) <= allowed
			}
			// The answer may be zero itself (`P(X = 0) = exp(-lambda)` can exceed `p`); `low` below is a count known to fall short.
			if reaches(0) { return .value(0) }
			var low = 0
			var high: Int = Swift.max(1, truncatedInteger(of: lambda) ?? 1)
			while !reaches(high) {
				low = high
				// `lambda` is at most 2^53 (see `init(lambda:)`), so a working tail reaches `allowed` long before this.
				guard high <= Int.max / 2 else { return .overflow }
				high *= 2
			}
			while high - low > 1 {
				let middle: Int = low + (high - low) / 2
				if reaches(middle) { high = middle } else { low = middle }
			}
			return .value(high)
		}

		let start: Int = Self.firstCountWithRepresentableMass(lambda)
		var cumulative: T = 0
		for k in start...ceiling {
			cumulative += pmf(k)
			if cumulative >= p { return .value(k) }
		}
		return .value(ceiling)
	}

	/// The lowest count whose mass can still change a `Double` running total.
	///
	/// Twelve standard deviations below the mean, with the same floor of forty the ceiling
	/// uses so that a small rate is not clipped. Chernoff bounds the Poisson left tail by
	/// `exp(-t²/2)` at `t` standard deviations, so twelve leaves at most `5e-32` below the
	/// start — some `3e15` times smaller than the `1.1e-16` ulp of a probability near one,
	/// and smaller again than the rounding already accumulated by the terms that are
	/// summed. Twelve rather than the nine that bound alone would justify: the margin is
	/// free, since the cost is O(√λ) either way.
	///
	/// - Parameter lambda: The rate. `init(lambda:)` has already established that it is
	///   non-negative and no larger than 2^53.
	/// - Returns: The first count worth summing from, or 0 if nothing may be skipped: for any rate below about 144, where the
	///   whole support is in range, and for a rate that is not a number, which `init(lambda:)` does not admit. Zero is the
	///   answer that skips no mass, so it is the safe one wherever the bound above cannot be formed.
	@usableFromInline
	static func firstCountWithRepresentableMass(_ lambda: T) -> Int {
		let deviations: T = 12 * lambda.squareRoot()
		let lowered: T = lambda - deviations - 40

		// The upper bound is redundant against `init(lambda:)`, which already refuses a rate
		// above 2^53 — and `lowered` is strictly below `lambda`. It is stated here anyway so
		// the conversion is total *on its own terms* rather than by relying on an invariant
		// established in another function, which is the same reason
		// `InventorySimulator.boundedLeadTimePeriods` carries its own bound. `Int(_:)` traps
		// rather than answering, so the cost of the redundancy is one comparison and the cost
		// of omitting it is the process.
		let largestDistinctCount: T = T(9_007_199_254_740_992) // 2^53
		guard lowered > 0, lowered < largestDistinctCount else { return 0 }
		return truncatedInteger(of: lowered) ?? 0
	}
}
