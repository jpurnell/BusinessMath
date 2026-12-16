//
//  distributionExtremeValue.swift
//  BusinessMath
//

import Foundation
import Numerics

// MARK: - Gumbel, right-skewed

/// The distribution of the **maximum** of many samples: a Gumbel with a long right tail.
///
/// Extreme value type I. Where a normal describes an average, this describes a record —
/// the largest flood in a century, the worst loss in a portfolio's history — and it is
/// the limit that block maxima converge to whatever the underlying distribution was,
/// provided its tail is not too heavy.
///
/// Binds Risk Solver's `PsiMaxExtreme(m, s)`, which is `scipy.stats.gumbel_r(loc: m,
/// scale: s)`.
///
/// ```swift
/// if let annualMax = DistributionMaxExtreme(location: 10, scale: 3) {
///     print(annualMax.quantile(0.99))   // the hundred-year level
/// }
/// ```
///
/// ```
/// F(x) = exp(−exp(−(x − m)/s))
/// Q(u) = m − s·ln(−ln u)
/// ```
///
/// - SeeAlso: ``DistributionMinExtreme``, the distribution of the *minimum*, which is a
///   different distribution and not this one negated.
public struct DistributionMaxExtreme<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The mode of the distribution, Frontline's `m`.
	public let location: T

	/// The scale, Frontline's `s`. Positive.
	public let scale: T

	/// `1/scale`, formed in the initialiser beside the guard that proves it non-zero.
	@usableFromInline let inverseScale: T

	/// Creates a right-skewed Gumbel distribution.
	///
	/// - Parameters:
	///   - location: The mode.
	///   - scale: The scale, positive and finite.
	/// - Returns: `nil` if `scale` is not positive and finite, or `location` not finite.
	@inlinable
	public init?(location: T, scale: T) {
		guard location.isFinite, scale > 0, scale.isFinite else { return nil }
		self.location = location
		self.scale = scale
		self.inverseScale = 1 / scale
	}

	/// The density: e^(−z − e^(−z)) / σ, for z = (x − μ)/σ.
	///
	/// The Gumbel for maxima. In the far left tail `e^(−z)` overflows while the density is
	/// legitimately zero, so the exponent is formed once and checked rather than
	/// exponentiated twice.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, strictly positive on the finite range.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard scale > 0 else { return T.nan }
		let z: T = (x - location) * inverseScale
		let inner: T = T.exp(-z)
		guard inner.isFinite else { return 0 }
		let exponent: T = -z - inner
		return inverseScale * T.exp(exponent)
	}

	/// P(X ≤ x).
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		let standardised: T = (x - location) * inverseScale
		let inner: T = T.exp(-standardised)
		return T.exp(-inner)
	}

	/// The value at which the CDF equals `p`.
	///
	/// - Parameter p: A probability in (0, 1). The support is unbounded, so the
	///   endpoints return ∓infinity rather than a NaN.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return -.infinity }
		guard p < 1 else { return .infinity }
		let logP: T = T.log(p)
		let doubleLog: T = T.log(-logP)
		return location - scale * doubleLog
	}
}

// MARK: - Gumbel, left-skewed

/// The distribution of the **minimum** of many samples: a Gumbel with a long left tail.
///
/// Binds Risk Solver's `PsiMinExtreme(m, s)`, which is `scipy.stats.gumbel_l(loc: m,
/// scale: s)`.
///
/// ```
/// F(x) = 1 − exp(−exp((x − m)/s))
/// Q(u) = m + s·ln(−ln(1 − u))
/// ```
///
/// ## Not the maximum negated
///
/// The work list is explicit: *"Distinct from PsiMaxExtreme; do not implement one and
/// negate."* The two are mirror images **about the origin, not about their own
/// location**, so `−MaxExtreme(m, s)` is `MinExtreme(−m, s)` — negating the draw
/// silently moves the mode to the wrong side of zero. It agrees only when `m` is zero,
/// which is exactly the case a quick test is most likely to use. Each is implemented
/// from its own quantile here, and the fixture checks both against SciPy at a non-zero
/// location for that reason.
///
/// - SeeAlso: ``DistributionMaxExtreme``
public struct DistributionMinExtreme<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The mode of the distribution, Frontline's `m`.
	public let location: T

	/// The scale, Frontline's `s`. Positive.
	public let scale: T

	/// `1/scale`, formed in the initialiser beside the guard that proves it non-zero.
	@usableFromInline let inverseScale: T

	/// Creates a left-skewed Gumbel distribution.
	///
	/// - Parameters:
	///   - location: The mode.
	///   - scale: The scale, positive and finite.
	/// - Returns: `nil` if `scale` is not positive and finite, or `location` not finite.
	@inlinable
	public init?(location: T, scale: T) {
		guard location.isFinite, scale > 0, scale.isFinite else { return nil }
		self.location = location
		self.scale = scale
		self.inverseScale = 1 / scale
	}

	/// The density: e^(z − e^(z)) / σ, for z = (x − μ)/σ.
	///
	/// The Gumbel for minima — the maxima form reflected, which is why the signs differ and
	/// nothing else does.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, strictly positive on the finite range.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard scale > 0 else { return T.nan }
		let z: T = (x - location) * inverseScale
		let inner: T = T.exp(z)
		guard inner.isFinite else { return 0 }
		let exponent: T = z - inner
		return inverseScale * T.exp(exponent)
	}

	/// P(X ≤ x).
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		let standardised: T = (x - location) * inverseScale
		let inner: T = T.exp(standardised)
		// `1 - exp(-inner)` as `-expm1(-inner)`: in the lower tail `inner` is small and the exponential is within rounding of one.
		return -T.expMinusOne(-inner)
	}

	/// The value at which the CDF equals `p`.
	///
	/// - Parameter p: A probability in (0, 1). The support is unbounded, so the
	///   endpoints return ∓infinity rather than a NaN.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return -.infinity }
		guard p < 1 else { return .infinity }
		// `log(onePlus:)` keeps the precision that `log(1 - p)` loses for small p, and
		// the tail is where an extreme value distribution is actually read.
		let logComplement: T = T.log(onePlus: -p)
		let doubleLog: T = T.log(-logComplement)
		return location + scale * doubleLog
	}
}

// MARK: - Fréchet

/// A Fréchet distribution: extreme value type II, heavy-tailed.
///
/// The limit for block maxima drawn from a heavy-tailed parent — where a Gumbel assumes
/// the parent's tail decays exponentially, this one does not, and the difference shows
/// up precisely in the extreme quantiles a risk model is built to read.
///
/// Binds Risk Solver's `PsiFrechet(loc, scale, shape)`. **SciPy calls it `invweibull`,
/// not `frechet`** — the name in the reference is not the name of the distribution.
///
/// ```
/// F(x) = exp(−((x − loc)/scale)^(−shape))     for x > loc
/// Q(u) = loc + scale·(−ln u)^(−1/shape)
/// ```
///
/// The mean exists only for `shape > 1` and the variance only for `shape > 2`; below
/// those the moments diverge, which is a property of the distribution rather than a
/// limitation here.
public struct DistributionFrechet<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The lower bound of the support; the distribution has no mass at or below it.
	public let location: T

	/// The scale. Positive.
	public let scale: T

	/// The tail index. Positive — smaller values give a heavier tail.
	public let shape: T

	/// `1/scale` and `−1/shape`, formed beside the guards proving them non-zero.
	@usableFromInline let inverseScale: T
	@usableFromInline let negativeInverseShape: T

	/// Creates a Fréchet distribution.
	///
	/// - Parameters:
	///   - location: The lower bound of the support.
	///   - scale: The scale, positive and finite.
	///   - shape: The tail index, positive and finite.
	/// - Returns: `nil` if `scale` or `shape` is not positive and finite, or if
	///   `location` is not finite.
	@inlinable
	public init?(location: T, scale: T, shape: T) {
		guard location.isFinite, scale > 0, scale.isFinite, shape > 0, shape.isFinite else {
			return nil
		}
		self.location = location
		self.scale = scale
		self.shape = shape
		self.inverseScale = 1 / scale
		self.negativeInverseShape = -1 / shape
	}

	/// The density: (α/σ)·z^(−1−α)·e^(−z^(−α)) on x > μ, for z = (x − μ)/σ.
	///
	/// Assembled in logs: `z^(−1−α)` reaches the ends of a `Double` for a large shape near
	/// the location while the density is ordinary a little further out.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard scale > 0, shape > 0 else { return T.nan }
		guard x > location else { return 0 }
		let z: T = (x - location) * inverseScale
		guard z > 0 else { return 0 }
		let raised: T = T.pow(z, -shape)
		let logScale: T = T.log(shape * inverseScale)
		let shapeTerm: T = (1 + shape) * T.log(z)
		let afterShape: T = logScale - shapeTerm
		let logDensity: T = afterShape - raised
		return T.exp(logDensity)
	}

	/// P(X ≤ x), zero at or below `location`.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > location else { return 0 }
		let standardised: T = (x - location) * inverseScale
		let raised: T = T.pow(standardised, -shape)
		return T.exp(-raised)
	}

	/// The value at which the CDF equals `p`.
	///
	/// - Parameter p: A probability in (0, 1). At or below zero the answer is
	///   `location`, the lower bound; at or above one it is infinite.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return location }
		guard p < 1 else { return .infinity }
		let negativeLog: T = -T.log(p)
		let raised: T = T.pow(negativeLog, negativeInverseShape)
		return location + scale * raised
	}
}
