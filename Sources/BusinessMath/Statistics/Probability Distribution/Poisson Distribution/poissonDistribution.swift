//
//  poissonDistribution.swift
//  
//
//  Created by Justin Purnell on 3/21/22.
//

import Foundation
import Numerics

// MARK: - Poisson Distribution: Measures the probability of a random event happening over some interval of some time or space. Assumes two things: 1) Probability of the occurence is constant for any two intervals of time or space. 2) The occurence of the even in any interval is independent of the occurence in any other interval
/// Computes the Poisson probability for a given event.
///
/// The Poisson distribution expresses the probability of a given number of events occurring in a fixed interval of time or space, if these events occur with a constant mean rate and are independent of the time since the last event.
///
/// - Parameters:
///     - x: The number of successes that result from the experiment (non-negative).
///     - µ: The mean number of successes that occur in a specified region.
///
/// - Returns: The Poisson probability of observing exactly `x` occurrences in the interval.
///
/// - Precondition: `x` must be a non-negative integer and `µ` has to be a non-negative value.
/// - Complexity: O(1). Evaluated in log space, so no factorial is formed.
///
/// ## Why log space
///
/// This was `pow(µ, x) * exp(-µ) / x.factorial()`, which **trapped the process** for any
/// `x` above 20: `Int.factorial()` returns an `Int` and 21! exceeds `Int64.max`. A rate of
/// 25 arrivals is ordinary, so the crash was reachable from ordinary input — and a trap is
/// worse than a wrong number, because there is no value to inspect and nothing to catch.
/// `pow(µ, x)` overflowed to infinity on the same inputs for its own reasons.
///
/// The identity used after that was
///
/// ```
/// P(X = k) = exp(k·ln µ − µ − ln Γ(k+1))
/// ```
///
/// which forms no large intermediate but is only as right as its largest logarithm: a relative error of 4.7e-11 at a count
/// of 19,575 and a mean of 20,000. Since 2026-12-25 the probability is the incomplete gamma's step term, a product of two-word
/// powers with its exponent carried apart, within a unit or two in the last place; the logarithm remains past a count of 2^52.
///
///    let x = 5
///    let µ = 3.5
///    let result = poisson(x, µ: µ)
///    print(result)
///
/// Use this function when you need to model the number of times an event happened in a time interval.

@_specialize(exported: true, where T == Double)
public func poisson<T: Real>(_ x: Int, µ: T) -> T {
	// Below the support. Not an error: the mass there is zero.
	guard x >= 0 else { return T(0) }
	// A negative rate is not a Poisson. Say so, rather than letting `log` say it.
	guard µ >= T(0) else { return T.nan }
	// The degenerate case. All the mass sits at zero, and `log(0)` must not be reached.
	guard µ > T(0) else { return x == 0 ? T(1) : T(0) }

	// An infinite rate has no probability to give: the logarithm's form answered `nan` there too.
	guard µ.isFinite else { return T.nan }
	// The probability is the step term of the incomplete gamma's recurrence at the shape `x` and the argument `µ`,
	// `µ^x e^-µ / x!`, formed as a product of two-word powers with its exponent carried apart. Until 2026-12-25 it was the
	// exponential of the logarithm below, whose error is that of its largest part: 4.7e-11 of the answer in `Double` at a count
	// of 19,575 and a mean of 20,000 (`DiscreteProbabilityFixtureTests`).
	// In `Double`, at a count up to 1,024 and a mean up to 1,024: the same number from a tabulated constant, a whole power and a
	// short exponential, within 0.5001 units in the last place by the bounds proved on ``DoubleDiscrete``.
	if let mean = µ as? Double, let fast = DoubleDiscrete.poisson(count: x, mean: mean), let value = fast as? T { return value }
	let arithmetic = DoubleWordArithmetic<T>()
	let mean = DoubleWord<T>(high: µ, low: 0)
	if x == 0 {
		return arithmetic.collapsed(poissonWeightScaled(count: 0, mean: mean, arithmetic: arithmetic))
	}
	if let term = incompleteGammaStepTermScaled(shape: T(x), argument: mean, arithmetic: arithmetic) {
		return arithmetic.collapsed(term)
	}
	// Past a count of 2^52 only.
	let count: T = T(x)
	let logRate: T = count * T.log(µ)
	let logFactorial: T = T.logGamma(count + T(1))
	let logProbability: T = logRate - µ - logFactorial
	return T.exp(logProbability)
}
