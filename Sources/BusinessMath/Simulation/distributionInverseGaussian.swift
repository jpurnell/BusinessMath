//
//  distributionInverseGaussian.swift
//  BusinessMath
//

import Foundation
import Numerics

/// An inverse Gaussian distribution: the first time Brownian motion with drift reaches a
/// fixed level.
///
/// "Inverse" refers to the relationship, not to a reciprocal — a normal describes how far
/// a process has travelled in a fixed *time*, and this describes how much *time* it takes
/// to travel a fixed distance. That makes it the natural law for a duration driven by an
/// accumulating process: time to failure, time to a sales target, time to a threshold.
///
/// Binds Risk Solver's `PsiInvNormal(mu, lambda)`.
///
/// ## SciPy's first argument is the ratio, not the mean
///
/// `scipy.stats.invgauss` is parameterised as `invgauss(mu/lambda, scale: lambda)` — its
/// first argument is the **ratio** `μ/λ`, and the mean is recovered as `mu × scale`.
/// Passing Frontline's `mu` straight into it produces a different distribution, one
/// whose mean is `μ·λ` rather than `μ`. The work list flags this row as needing explicit
/// conversion; the conversion lives in the fixture generator and this type takes `mu`
/// and `lambda` as Frontline states them.
///
/// ```
/// F(x) = Φ(√(λ/x)·(x/μ − 1)) + exp(2λ/μ)·Φ(−√(λ/x)·(x/μ + 1))
/// ```
///
/// ## The quantile has no closed form
///
/// There is no elementary inverse of that CDF, so ``quantile(_:)`` bisects. The CDF is
/// strictly increasing on the support, which makes bisection unconditionally
/// convergent — Newton would be faster but can leave the support on a bad step, and a
/// quantile that occasionally returns a negative duration is worse than one that takes
/// a few more iterations. The step count is derived from the numeric type rather than
/// chosen, so it reaches full precision for whatever `T` is in use.
public struct DistributionInverseGaussian<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The mean, Frontline's `mu`. Positive.
	public let mu: T

	/// The shape, Frontline's `lambda`. Positive — larger values make the distribution
	/// more symmetric and more concentrated.
	public let lambda: T

	@usableFromInline let inverseMu: T

	/// Creates an inverse Gaussian distribution.
	///
	/// - Parameters:
	///   - mu: The mean, positive and finite.
	///   - lambda: The shape, positive and finite.
	/// - Returns: `nil` if either is not positive and finite.
	@inlinable
	public init?(mu: T, lambda: T) {
		guard mu > 0, mu.isFinite, lambda > 0, lambda.isFinite else { return nil }
		self.mu = mu
		self.lambda = lambda
		self.inverseMu = 1 / mu
	}

	/// The density: √(λ/2πx³) · e^(−λ(x−μ)²/(2μ²x)) on x > 0, and zero at or below.
	///
	/// Assembled in logs: `x³` under a root and an exponential of a ratio both reach the ends
	/// of a `Double` well before the density does.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard mu > 0, lambda > 0 else { return T.nan }
		guard x > 0 else { return 0 }
		let displacement: T = x - mu
		let twoPi: T = 2 * T.pi
		let logLambda: T = T.log(lambda)
		let logTwoPi: T = T.log(twoPi)
		let half: T = T(1) / T(2)
		let threeHalves: T = T(3) / T(2)
		let halfNormaliser: T = half * (logLambda - logTwoPi)
		let powerTerm: T = threeHalves * T.log(x)
		let afterPower: T = halfNormaliser - powerTerm
		let weighted: T = lambda * displacement
		let numerator: T = weighted * displacement
		let twiceMu: T = 2 * mu
		let scaledMu: T = twiceMu * mu
		let denominator: T = scaledMu * x
		let exponentTerm: T = numerator / denominator
		let logDensity: T = afterPower - exponentTerm
		return T.exp(logDensity)
	}

	/// P(X ≤ x), zero at or below the origin.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > 0 else { return 0 }
		let root: T = (lambda / x).squareRoot()
		let ratio: T = x * inverseMu
		let lower: T = normalCDF(x: root * (ratio - 1))
		let upper: T = normalCDF(x: -root * (ratio + 1))
		// `exp(2λ/μ)` overflows for a large ratio, but it multiplies a normal tail that
		// underflows faster, and the product's true value is negligible there. Guarding
		// on the exponent keeps `inf × 0` from becoming a NaN.
		let exponent: T = 2 * lambda * inverseMu
		guard exponent < 700 else { return lower }
		let growth: T = T.exp(exponent)
		return lower + growth * upper
	}

	/// The value at which the CDF equals `p`, found by bisection.
	///
	/// - Parameter p: A probability in (0, 1). At or below zero the answer is zero, the
	///   lower bound of the support; at or above one it is infinite.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return 0 }
		guard p < 1 else { return .infinity }

		// Bracket by doubling out from the mean. The CDF is increasing, so the first
		// point whose CDF exceeds `p` is an upper bound and the one before it a lower.
		var low: T = 0
		var high: T = mu
		var guard_ = 0
		while cdf(high) < p, guard_ < 200 {
			low = high
			high *= 2
			guard_ += 1
			if !high.isFinite { return .infinity }
		}

		// Enough halvings to exhaust the significand for this type — derived, not chosen.
		let steps = bisectionStepsToFullPrecision(of: T.self)
		for _ in 0..<steps {
			let middle: T = (low + high) / 2
			// The interval has closed to adjacent representable values; halving again
			// would return one of the endpoints for ever.
			if middle <= low || middle >= high { break }
			if cdf(middle) < p {
				low = middle
			} else {
				high = middle
			}
		}
		return (low + high) / 2
	}
}
