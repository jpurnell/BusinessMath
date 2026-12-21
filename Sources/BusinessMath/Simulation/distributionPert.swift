//
//  distributionPert.swift
//  BusinessMath
//

import Foundation
import Numerics

/// A PERT distribution: a three-point estimate that trusts the middle one.
///
/// The standard distribution for project risk. Someone gives you an optimistic case,
/// a most-likely case and a pessimistic case, and PERT turns those into a smooth
/// distribution over `[min, max]` — unlike a triangular, which puts a corner at the
/// mode and gives the extremes more weight than anyone intended.
///
/// Binds Risk Solver's `PsiPert(a, c, b)` — minimum, likely, maximum.
///
/// ```swift
/// // A task: 4 days if everything goes right, 6 most likely, 16 if it does not.
/// if let duration = DistributionPert(min: 4, likely: 6, max: 16) {
///     print(duration.mean)          // 7.333... — pulled toward the mode, not the midpoint
///     print(duration.quantile(0.9))
/// }
/// ```
///
/// ## The re-parameterisation
///
/// PERT is a Beta on `[min, max]` whose shapes come from where the mode sits:
///
/// ```
/// μ = (min + λ·likely + max) / (λ + 2)          λ = 4 by convention
/// α = (μ − min)(2·likely − min − max) / ((likely − μ)(max − min))
/// β = α(max − μ) / (μ − min)
/// ```
///
/// The `λ = 4` is what makes it PERT rather than any other Beta: it is the weight the
/// technique places on the modal estimate, and it is why the mean sits four-sixths of
/// the way toward the mode rather than at the midpoint of the range.
///
/// Where the mode is exactly central the general formula for `α` is `0/0`, and the
/// limit is `α = β = λ/2 + 1 = 3` — a symmetric Beta. Implemented as that limit rather
/// than special-cased, so a symmetric estimate gives a symmetric distribution because
/// the algebra says so.
///
/// **Built on ``DistributionBeta``, not beside it.** A second Beta that could disagree
/// with the first about its own tail is the failure this package's structure exists to
/// prevent.
public struct DistributionPert<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The numeric type produced by this distribution.

	/// The optimistic case — the lower bound of the support.
	public let min: T

	/// The most likely case, strictly inside the range.
	public let likely: T

	/// The pessimistic case — the upper bound of the support.
	public let max: T

	/// The weight placed on the modal estimate. Four is the PERT convention.
	public let lambda: T

	/// The underlying Beta on `[0, 1]`, which owns the mathematics.
	@usableFromInline let beta: DistributionBeta<T>

	/// `max - min`, and its reciprocal, formed once beside the guard proving it
	/// positive so the hot paths multiply rather than divide.
	@usableFromInline let width: T
	@usableFromInline let inverseWidth: T

	/// Creates a PERT distribution from a three-point estimate.
	///
	/// - Parameters:
	///   - min: The optimistic case.
	///   - likely: The most likely case, strictly between `min` and `max`.
	///   - max: The pessimistic case.
	///   - lambda: The weight on the modal estimate. Defaults to 4, which is what
	///     makes this PERT; Risk Solver exposes no other value.
	/// - Returns: `nil` unless `min < likely < max` with every value finite, or if
	///   `lambda` is not positive. A mode on a bound is refused rather than nudged:
	///   the Beta shapes diverge there, and the distribution a nudge would produce is
	///   not the one that was asked for.
	@inlinable
	public init?(min: T, likely: T, max: T, lambda: T = 4) {
		guard min.isFinite, likely.isFinite, max.isFinite else { return nil }
		guard min < likely, likely < max else { return nil }
		guard lambda > 0, lambda.isFinite else { return nil }

		let span: T = max - min
		guard span > 0 else { return nil }

		// The λ-form: α = 1 + λ(m−a)/(b−a), β = 1 + λ(b−m)/(b−a).
		//
		// The same shapes as the mean-based expression this replaced — at (0, 1, 4) both
		// give (2, 4); at (0, 3, 4) both give (4, 2) — so this is a change of arithmetic,
		// not of distribution.
		//
		// What it removes is a singularity that was never PERT's. Written through the mean,
		// `α = (μ−a)(2m−a−b) / ((m−μ)(b−a))` has both factors of its denominator vanish
		// when the mode is central, so it was `0/0` there and ill-conditioned around there,
		// and needed a hand-placed `1e-12` window to step over its own removable
		// discontinuity. Measured just outside that window, the shapes were wrong by a
		// **relative 2.5e-4** — four significant digits, from an expression that is exact
		// in this form.
		//
		// Here every quantity is a positive length over a positive span. Nothing cancels,
		// nothing is removable, and the branch and its continuity test both stop existing
		// rather than being made more careful.
		let lowerArm: T = likely - min
		let upperArm: T = max - likely
		guard lowerArm > 0, upperArm > 0 else { return nil }

		let lowerFraction: T = lowerArm / span
		let upperFraction: T = upperArm / span
		let alpha: T = 1 + lambda * lowerFraction
		let betaShape: T = 1 + lambda * upperFraction
		guard alpha.isFinite, betaShape.isFinite else { return nil }

		self.min = min
		self.likely = likely
		self.max = max
		self.lambda = lambda
		self.width = span
		self.inverseWidth = 1 / span
		self.beta = DistributionBeta(alpha: alpha, beta: betaShape)
	}

	/// The first shape parameter of the underlying Beta.
	@inlinable
	public var alpha: T { beta.alpha }

	/// The second shape parameter of the underlying Beta.
	@inlinable
	public var betaShape: T { beta.beta }

	/// The mean, `(min + λ·likely + max) / (λ + 2)`.
	///
	/// Note this is *not* the midpoint of the range, and not the mode either: it sits
	/// four-sixths of the way from the midpoint toward the mode, which is the whole
	/// point of the technique.
	@inlinable
	public var mean: T {
		let weighted: T = min + lambda * likely + max
		let divisor: T = lambda + 2
		guard divisor > 0 else { return likely }
		return weighted / divisor
	}

	/// The density, by way of the beta this distribution is a reparameterisation of.
	///
	/// Delegates rather than restates, for the reason `cdf(_:)` below does: PERT *is* a beta
	/// on `[min, max]` with shapes derived from the mode and `lambda`, and two copies of the
	/// beta density would be two things to keep in step. The `inverseWidth` factor is the
	/// change of variable — a density scales when its support is stretched, where a CDF does
	/// not.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard max > min else { return T.nan }
		guard x >= min, x <= max else { return 0 }
		if let exact = affineBetaDensity(alpha: beta.alpha, beta: beta.beta, x: x, min: min, max: max) { return exact }
		let position: T = (x - min) * inverseWidth
		let half: T = T(1) / T(2)
		guard position > half else { return beta.pdf(position) * inverseWidth }
		// The distance to the upper bound from the bound itself (see ``DistributionBetaGeneralised/pdf(_:)``).
		let gap: T = (max - x) * inverseWidth
		return beta.pdf(position, complement: gap) * inverseWidth
	}

	/// The probability that a draw falls at or below `x`.
	///
	/// - Parameter x: Any value. Outside `[min, max]` this returns 0 or 1.
	/// - Returns: A probability in [0, 1], or `nan` for a `nan` `x` — see
	///   ``ContinuousDistribution/cdf(_:)``.
	@_specialize(exported: true, where T == Double)
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > min else { return 0 }
		guard x < max else { return 1 }
		if let exact = affineBetaDistribution(alpha: beta.alpha, beta: beta.beta, x: x, min: min, max: max) { return exact }
		let offset: T = x - min
		let scaled: T = offset * inverseWidth
		let half: T = T(1) / T(2)
		guard scaled > half else { return beta.cdf(scaled) }
		let gap: T = (max - x) * inverseWidth
		return beta.cdf(scaled, complement: gap)
	}

	/// The value below which a draw falls with probability `p`.
	///
	/// - Parameter p: A probability in the open interval (0, 1).
	/// - Returns: The quantile, inside `[min, max]`; `nan` for a `nan` `p`.
	@_specialize(exported: true, where T == Double)
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return min }
		guard p < 1 else { return max }
		let unit: T = beta.quantile(p)
		let scaled: T = unit * width
		let point: T = min + scaled
		return point > max ? max : point // the sum can round one unit in the last place past `max`; a quantile is a point of the support
	}
}
