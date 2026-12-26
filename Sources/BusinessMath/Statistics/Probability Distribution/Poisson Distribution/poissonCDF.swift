//
//  File.swift
//  
//
//  Created by Justin Purnell on 5/18/24.
//

import Foundation
import Numerics

/// Computes the cumulative distribution function (CDF) of the Poisson distribution.
///
/// The Poisson distribution is commonly used to model the number of events occurring within a fixed interval of time or space.
/// This function calculates the cumulative probability that the number of events will be less than or equal to a given value.
///
/// - Parameters:
///   - x: The number of occurrences for which the CDF is to be calculated. This must be a non-negative number.
///   - µ: The average number of occurrences in the given interval (mean of the Poisson distribution). This must be a non-negative number.
/// - Returns: The cumulative probability `P(X ≤ x)` where `X` is a Poisson random variable.
///
/// - Note: The value is `Q(floor(x) + 1, µ)`, the regularized upper incomplete gamma (``regularizedUpperIncompleteGamma(a:x:)``), which is the
///   sum of the probabilities from `0` to `floor(x)`. It is `nan` where that function has no answer (an expansion past its budget). An
///   argument so large that the type cannot tell it from the next count (2^53 in `Double`) returns `1` where the mean is at most half of it,
///   which is exact there, and `nan` otherwise.
///
/// - Note: A degenerate Poisson (`µ = 0`) is the point mass at zero, so the CDF is `1` for every `k ≥ 0`. That case is written out rather than
///   summed, because the general term evaluates `pow(0, 0)`, which is `NaN` here rather than the `1` the limit requires.
@_specialize(exported: true, where T == Double)
public func poissonCDF<T: Real>(_ x: T, µ: T) -> T {
	// The rate guard below already answers `nan` for a rate it cannot read; this is the same
	// input arriving through the argument, and it used to be answered `T(0)` — a definite
	// `P(X ≤ x) = 0`, and a survival probability of exactly 1 for the caller who takes the
	// complement. Taken before the support guard so that below-support still means zero mass.
	guard !x.isNaN else { return T.nan }
	guard x >= 0 else { return T(0) }
	// A negative or NaN rate is not a Poisson; the sum would evaluate pow(negative, k),
	// which is already NaN, so say so directly rather than by accident.
	guard µ >= 0 else { return T.nan }
	// The degenerate distribution: all of the mass sits at zero, so the CDF is 1
	// everywhere on the support. Taken before the sum can reach pow(0, 0).
	guard µ > 0 else { return T(1) }
	// `P(X ≤ +∞) = 1`, exactly — every Poisson outcome is below it. Stated rather than
	// computed because `(+∞).rounded(.down)` is `+∞`, and the `while T(n) < floored` loop
	// that follows would then never terminate: a hang, which is worse than a wrong answer
	// because there is no value to inspect. Negative infinity is already below the support.
	guard x.isFinite else { return T(1) }
	// floor(x), the real one. This used to count up while `counter < x`, which
	// overshoots by one at every exact integer: for x = 3 the loop ran to counter = 3,
	// stopped, and took `floorInt - 1` = 2, so the sum ran k = 0...2 and the function
	// returned P(X ≤ 2). Non-integer arguments were unaffected, which is why a test on
	// any half-integer grid passed. `Real` refines `FloatingPoint`, so `.rounded(.down)`
	// is available for every conforming type.
	let floored = x.rounded(.down)
	// `P(X ≤ k) = Q(k + 1, µ)`, the regularized upper incomplete gamma. Until 2026-12-25 this summed `k + 1` terms, each the
	// exponential of a logarithm: 1,642 units in the last place from exact in `Double` at `(747, 1000.25)`
	// (`DiscreteProbabilityFixtureTests`), and a loop of `x` steps to turn the argument into a count, which did not end in any
	// useful time for an argument in the billions.
	// In `Double`, at a count up to 128 and a mean up to 100: the terms themselves, summed in two words (``DoubleDiscrete``).
	// `Int(exactly:)` is `nil` for a number that is not a whole one an `Int` holds, so nothing here can stop the process; the
	// floor of a finite `x >= 0` is whole, and the short evaluation itself refuses a count above 128.
	if let mean = µ as? Double, let count = floored as? Double, let whole = Int(exactly: count),
	   let fast = DoubleDiscrete.poissonLowerTail(through: whole, mean: mean), let value = fast as? T {
		return value
	}
	let shape: T = floored + 1
	// Past the last count the type can tell from its successor there is no `k + 1` to take. Where the mean is at most half the
	// count the answer is one all the same: for `k > µ`, `P(X > k) <= e^-µ (e µ / k)^k` (Chernoff), which at `µ <= k / 2` is at
	// most `(sqrt(e) / 2)^k = 0.83^k`, and `k` here is at least 2^53 in `Double` and 10^34 in a decimal128. Nearer the mean
	// than that nothing here can say how close to one it is, and there is no answer.
	guard shape > floored else {
		let twice: T = 2 * µ
		return twice <= floored ? T(1) : T.nan
	}
	return regularizedUpperIncompleteGamma(a: shape, x: µ)
}
