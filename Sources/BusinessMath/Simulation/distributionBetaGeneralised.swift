//
//  distributionBetaGeneralised.swift
//  BusinessMath
//

import Foundation
import Numerics

/// A Beta distribution over an arbitrary interval rather than `[0, 1]`.
///
/// The Beta's shape flexibility with the units the quantity is actually measured in.
/// Binds Risk Solver's `PsiBetaGen(alpha1, alpha2, a, b)`.
///
/// ```swift
/// if let utilisation = DistributionBetaGeneralised(shape1: 2, shape2: 3, min: 10, max: 30) {
///     print(utilisation.quantile(0.25))   // 14.860441675122
/// }
/// ```
///
/// **Built on ``DistributionBeta``.** The affine map is the whole of the difference,
/// and a second Beta that could disagree with the first about its own tail is the
/// failure this package's structure exists to prevent.
public struct DistributionBetaGeneralised<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The first shape parameter, `α > 0`.
	public let shape1: T

	/// The second shape parameter, `β > 0`.
	public let shape2: T

	/// The lower bound of the support.
	public let min: T

	/// The upper bound of the support.
	public let max: T

	/// The unit-interval Beta this scales.
	@usableFromInline let beta: DistributionBeta<T>

	/// `max - min`, and its reciprocal, formed beside the guard proving it positive.
	@usableFromInline let width: T
	@usableFromInline let inverseWidth: T

	/// Creates a Beta over `[min, max]`.
	///
	/// - Parameters:
	///   - shape1: `α`, positive.
	///   - shape2: `β`, positive.
	///   - min: The lower bound.
	///   - max: The upper bound, strictly greater than `min`.
	/// - Returns: `nil` if either shape is non-positive, either bound is not finite, or
	///   the interval has no width. A zero-width support is not a distribution — every
	///   quantile would be the same point — so it is refused rather than collapsed.
	@inlinable
	public init?(shape1: T, shape2: T, min: T, max: T) {
		guard shape1 > 0, shape1.isFinite, shape2 > 0, shape2.isFinite else { return nil }
		guard min.isFinite, max.isFinite, max > min else { return nil }
		let span: T = max - min
		guard span > 0 else { return nil }
		self.shape1 = shape1
		self.shape2 = shape2
		self.min = min
		self.max = max
		self.width = span
		self.inverseWidth = 1 / span
		self.beta = DistributionBeta(alpha: shape1, beta: shape2)
	}

	/// The mean, `min + (max − min)·α/(α + β)`.
	@inlinable
	public var mean: T {
		let total: T = shape1 + shape2
		guard total > 0 else { return min }
		let fraction: T = shape1 / total
		return min + width * fraction
	}

	/// The density, by way of the unit beta this stretches onto `[min, max]`.
	///
	/// The `inverseWidth` factor is the change of variable: a density scales when its support
	/// is stretched, where a CDF does not. Leaving it out is the classic error here and would
	/// integrate to `max − min` instead of one.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard max > min else { return T.nan }
		guard x >= min, x <= max else { return 0 }
		if let exact = affineBetaDensity(alpha: shape1, beta: shape2, x: x, min: min, max: max) { return exact }
		let position: T = (x - min) * inverseWidth
		let half: T = T(1) / T(2)
		guard position > half else { return beta.pdf(position) * inverseWidth }
		// Above the middle the distance to the upper bound is taken from the bound: `1 - position` rounds away a gap
		// below an ulp of one, and with it every digit of a density that diverges at the bound.
		let gap: T = (max - x) * inverseWidth
		return beta.pdf(position, complement: gap) * inverseWidth
	}

	/// The probability that a draw falls at or below `x`.
	///
	/// - Parameter x: Any value; outside `[min, max]` this returns 0 or 1.
	/// - Returns: A probability in [0, 1], or `nan` for a `nan` `x` — see
	///   ``ContinuousDistribution/cdf(_:)``.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > min else { return 0 }
		guard x < max else { return 1 }
		if let exact = affineBetaDistribution(alpha: shape1, beta: shape2, x: x, min: min, max: max) { return exact }
		let offset: T = x - min
		let position: T = offset * inverseWidth
		let half: T = T(1) / T(2)
		guard position > half else { return beta.cdf(position) }
		let gap: T = (max - x) * inverseWidth
		return beta.cdf(position, complement: gap)
	}

	/// The value below which a draw falls with probability `p`.
	///
	/// - Parameter p: A probability in the open interval (0, 1).
	/// - Returns: The quantile, inside `[min, max]`; `nan` for a `nan` `p`.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return min }
		guard p < 1 else { return max }
		let unit: T = beta.quantile(p)
		let point: T = min + unit * width
		return point > max ? max : point // the sum can round one unit in the last place past `max`; a quantile is a point of the support
	}
}

/// A Beta fitted to a three-point estimate **and** a stated mean.
///
/// Where ``DistributionPert`` derives its mean from the estimate, this takes the mean
/// as given — which is what a modeller wants when they know the average outcome
/// separately from the most likely one, and the two disagree.
///
/// Binds Risk Solver's `PsiBetaSubj(a, c, mean, b)`.
///
/// ```swift
/// // Most likely 3, but experience says the average comes out at 4.
/// if let cost = DistributionBetaSubjective(min: 0, likely: 3, mean: 4, max: 10) {
///     print(cost.quantile(0.9))   // 7.107159771878
/// }
/// ```
///
/// ## Why the mean is constrained, not free
///
/// The shapes come from the same expression PERT uses, with the stated mean in place
/// of PERT's derived one:
///
/// ```
/// α = (mean − min)(2·likely − min − max) / ((likely − mean)(max − min))
/// β = α(max − mean) / (mean − min)
/// ```
///
/// Both must come out positive, and they do not for every combination a caller might
/// type: a mean on the wrong side of the mode, or too close to a bound, describes no
/// Beta at all. Those are refused rather than clamped, because the nearest Beta that
/// does exist is an answer to a question nobody asked.
public struct DistributionBetaSubjective<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The lower bound of the support.
	public let min: T

	/// The most likely value.
	public let likely: T

	/// The mean, as stated rather than as derived.
	public let mean: T

	/// The upper bound of the support.
	public let max: T

	/// The generalised Beta this resolves to.
	@usableFromInline let scaled: DistributionBetaGeneralised<T>

	/// Creates a Beta from a three-point estimate and a stated mean.
	///
	/// - Parameters:
	///   - min: The lower bound.
	///   - likely: The most likely value, strictly inside the range.
	///   - mean: The mean, strictly inside the range.
	///   - max: The upper bound.
	/// - Returns: `nil` unless `min < likely < max`, `min < mean < max`, and the
	///   resulting shapes are both positive — which they are not for every
	///   combination. A mean and a mode that cannot belong to the same Beta is a
	///   contradiction in the estimate, not a rounding problem.
	@inlinable
	public init?(min: T, likely: T, mean: T, max: T) {
		guard min.isFinite, likely.isFinite, mean.isFinite, max.isFinite else { return nil }
		guard min < likely, likely < max else { return nil }
		guard mean > min, mean < max else { return nil }

		let span: T = max - min
		guard span > 0 else { return nil }
		let offsetFromMean: T = likely - mean
		let tolerance: T = T(1) / T(1_000_000_000_000)
		guard Swift.abs(offsetFromMean) > tolerance else { return nil }

		let centrality: T = 2 * likely - min - max
		let numerator: T = (mean - min) * centrality
		let denominator: T = offsetFromMean * span
		guard denominator != 0 else { return nil }
		let alpha: T = numerator / denominator
		guard alpha > 0, alpha.isFinite else { return nil }

		let lowerArm: T = mean - min
		guard lowerArm > 0 else { return nil }
		let upperArm: T = max - mean
		let betaShape: T = alpha * upperArm / lowerArm
		guard betaShape > 0, betaShape.isFinite else { return nil }

		guard let built = DistributionBetaGeneralised(shape1: alpha, shape2: betaShape,
													  min: min, max: max) else { return nil }
		self.min = min
		self.likely = likely
		self.mean = mean
		self.max = max
		self.scaled = built
	}

	/// The first shape parameter of the underlying Beta.
	@inlinable
	public var shape1: T { scaled.shape1 }

	/// The second shape parameter of the underlying Beta.
	@inlinable
	public var shape2: T { scaled.shape2 }

	/// The density, by way of the generalised beta this is parameterised into.
	///
	/// Delegates, exactly as `cdf(_:)` and `quantile(_:)` below do — the subjective form is a
	/// way of *choosing* shapes from a mode and a mean, not a different distribution.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T { scaled.pdf(x) }

	/// The probability that a draw falls at or below `x`.
	///
	/// - Parameter x: Any value; outside `[min, max]` this returns 0 or 1.
	/// - Returns: A probability in [0, 1], or `nan` for a `nan` `x` — see
	///   ``ContinuousDistribution/cdf(_:)``.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		return scaled.cdf(x)
	}

	/// The value below which a draw falls with probability `p`.
	///
	/// - Parameter p: A probability in the open interval (0, 1).
	/// - Returns: The quantile, inside `[min, max]`; `nan` for a `nan` `p`.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		return scaled.quantile(p)
	}
}
