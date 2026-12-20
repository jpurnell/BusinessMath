//
//  distributionJohnson.swift
//  BusinessMath
//

import Foundation
import Numerics

/// The standard normal density's kernel, `exp(−z²/2) / √(2π)`, shared by the three families below.
///
/// One expression in one place, so the type-checker budget is spent once and the three densities cannot
/// drift apart in how they round.
@usableFromInline
func johnsonKernel<T: Real>(_ z: T) -> T {
	let negativeSquare: T = -z * z
	let exponent: T = negativeSquare / 2
	let twoPi: T = 2 * T.pi
	let norming: T = twoPi.squareRoot()
	return T.exp(exponent) / norming
}

// MARK: - Johnson SB, bounded

/// A Johnson SB distribution: a normal variable squeezed onto a **bounded** interval by
/// a logit transform.
///
/// The Johnson system exists to fit a distribution to a stated mean, variance, skewness
/// and kurtosis — four moments, four parameters. SB is the member used when the quantity
/// has hard limits, which in a business model is most of them: a market share, a
/// utilisation rate, a recovery percentage.
///
/// Binds Risk Solver's `PsiJohnsonSB(shape1, shape2, min, max)`, which is
/// `scipy.stats.johnsonsb(a: shape1, b: shape2, loc: min, scale: max − min)`.
///
/// ## SciPy's `scale` is the width, not the upper bound
///
/// Frontline states the interval as `min, max`; SciPy takes `loc` and `scale`, and its
/// support is `[loc, loc + scale]`. Passing `max` where `scale` belongs would place the
/// upper bound at `min + max` — right when `min` is zero, which is exactly the case a
/// quick test would use. The conversion happens in the initialiser here so a caller
/// states the bounds and cannot get it wrong.
///
/// ```
/// F(x) = Φ(a + b·ln(y/(1 − y)))            for y = (x − min)/(max − min) in (0, 1)
/// Q(u) = min + (max − min)/(1 + exp(−(Φ⁻¹(u) − a)/b))
/// ```
public struct DistributionJohnsonSB<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The first shape parameter, SciPy's `a`. Shifts the mass toward one bound; any
	/// finite value.
	public let shape1: T

	/// The second shape parameter, SciPy's `b`. Positive — larger values concentrate the
	/// mass away from the bounds.
	public let shape2: T

	/// The lower bound of the support.
	public let min: T

	/// The upper bound of the support.
	public let max: T

	@usableFromInline let width: T
	@usableFromInline let inverseWidth: T
	@usableFromInline let inverseShape2: T

	/// Creates a bounded Johnson distribution.
	///
	/// - Parameters:
	///   - shape1: SciPy's `a`, any finite value.
	///   - shape2: SciPy's `b`, positive and finite.
	///   - min: The lower bound.
	///   - max: The upper bound, strictly greater than `min`.
	/// - Returns: `nil` if `shape2` is not positive and finite, if `shape1` is not
	///   finite, or if the bounds are not ordered and finite.
	@inlinable
	public init?(shape1: T, shape2: T, min: T, max: T) {
		guard shape1.isFinite, shape2 > 0, shape2.isFinite else { return nil }
		guard min.isFinite, max.isFinite, max > min else { return nil }
		self.shape1 = shape1
		self.shape2 = shape2
		self.min = min
		self.max = max

		let span: T = max - min
		guard span > 0 else { return nil }
		self.width = span
		self.inverseWidth = 1 / span
		self.inverseShape2 = 1 / shape2
	}

	/// The density of the bounded Johnson S\u{42}.
	///
	/// The CDF is `Φ(γ + δ·ln(y/(1−y)))` for `y` the position in `[0, 1]`, so the density is
	/// that normal density times the logit's derivative, `δ/(y(1−y))`, times `1/(max − min)`
	/// for the change of variable.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard shape2 > 0, max > min else { return T.nan }
		guard x > min, x < max else { return 0 }
		let y: T = (x - min) * inverseWidth
		// The distance to the upper bound from the bound itself: `1 - y` rounds away a gap of 1e-30 in 34 digits.
		let complement: T = (max - x) * inverseWidth
		guard y > 0, complement > 0 else { return 0 }
		let ratio: T = y / complement
		let z: T = shape1 + shape2 * T.log(ratio)
		let normal: T = johnsonKernel(z)
		let denominator: T = y * complement
		guard denominator > 0 else { return 0 }
		let weighted: T = normal * shape2
		let scaledDensity: T = weighted * inverseWidth
		return scaledDensity / denominator
	}

	/// P(X ≤ x), zero at or below `min` and one at or above `max`.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > min else { return 0 }
		guard x < max else { return 1 }
		let y: T = (x - min) * inverseWidth
		// `x < max` was checked above, but the scaled `y` can still round to exactly 1
		// for an `x` within an ulp of the bound. The limit there is 1, so say so rather
		// than dividing by zero and arriving at the same answer through an infinity.
		let complement: T = (max - x) * inverseWidth
		guard complement > 0 else { return 1 }
		let odds: T = y / complement
		let logOdds: T = T.log(odds)
		let z: T = shape1 + shape2 * logOdds
		return normalCDF(x: z)
	}

	/// The value at which the CDF equals `p`.
	///
	/// - Parameter p: A probability. Values at or outside the endpoints clamp to the
	///   bounds, which are finite here.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return min }
		guard p < 1 else { return max }
		let z: T = inverseNormalCDF(p: p)
		let standardised: T = (z - shape1) * inverseShape2
		// The logistic transform back onto (0, 1). `exp(-standardised)` overflows to
		// infinity for a large negative argument, where `1/(1+∞)` is 0 — the correct
		// limit, reached without a NaN.
		let growth: T = T.exp(-standardised)
		let denominator: T = 1 + growth
		let y: T = 1 / denominator
		let point: T = min + width * y
		return point > max ? max : point // the sum can round one unit in the last place past `max`; a quantile is a point of the support
	}
}

// MARK: - Johnson SU, unbounded

/// A Johnson SU distribution: a normal variable stretched by an inverse hyperbolic sine,
/// giving an **unbounded** support with adjustable tails.
///
/// The member of the Johnson system for a quantity with no natural limits but tails
/// heavier or lighter than a normal's — a return series, a forecast error. Like SB it
/// takes four parameters and so can be fitted to four moments.
///
/// Binds Risk Solver's `PsiJohnsonSU(shape1, shape2, loc, scale)`, which is
/// `scipy.stats.johnsonsu(a: shape1, b: shape2, loc:, scale:)`. Unbounded, so `loc` and
/// `scale` are the ordinary pair — unlike ``DistributionJohnsonSB``, where `scale` is a
/// width derived from stated bounds.
///
/// ```
/// F(x) = Φ(a + b·asinh(y))                 for y = (x − loc)/scale
/// Q(u) = loc + scale·sinh((Φ⁻¹(u) − a)/b)
/// ```
public struct DistributionJohnsonSU<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The first shape parameter, SciPy's `a`, which controls skewness. Any finite value.
	public let shape1: T

	/// The second shape parameter, SciPy's `b`, which controls kurtosis. Positive.
	public let shape2: T

	/// The location.
	public let location: T

	/// The scale. Positive.
	public let scale: T

	@usableFromInline let inverseScale: T
	@usableFromInline let inverseShape2: T

	/// Creates an unbounded Johnson distribution.
	///
	/// - Parameters:
	///   - shape1: SciPy's `a`, any finite value.
	///   - shape2: SciPy's `b`, positive and finite.
	///   - location: The location, any finite value.
	///   - scale: The scale, positive and finite.
	/// - Returns: `nil` if `shape2` or `scale` is not positive and finite, or if
	///   `shape1` or `location` is not finite.
	@inlinable
	public init?(shape1: T, shape2: T, location: T, scale: T) {
		guard shape1.isFinite, shape2 > 0, shape2.isFinite else { return nil }
		guard location.isFinite, scale > 0, scale.isFinite else { return nil }
		self.shape1 = shape1
		self.shape2 = shape2
		self.location = location
		self.scale = scale
		self.inverseScale = 1 / scale
		self.inverseShape2 = 1 / shape2
	}

	/// The density of the unbounded Johnson S\u{55}.
	///
	/// The CDF is `Φ(γ + δ·asinh(y))` for `y = (x − ξ)/λ`, so the density is that normal
	/// density times `δ/√(1 + y²)` — the derivative of `asinh` — times `1/λ`.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, strictly positive everywhere.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard shape2 > 0, scale > 0 else { return T.nan }
		let y: T = (x - location) * inverseScale
		let arcsine: T = T.asinh(y)
		let z: T = shape1 + shape2 * arcsine
		let normal: T = johnsonKernel(z)
		let ySquared: T = y * y
		let radicand: T = 1 + ySquared
		let stretch: T = radicand.squareRoot()
		guard stretch > 0 else { return 0 }
		let weighted: T = normal * shape2
		let scaledDensity: T = weighted * inverseScale
		return scaledDensity / stretch
	}

	/// P(X ≤ x).
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		let y: T = (x - location) * inverseScale
		let arcsine: T = T.asinh(y)
		let z: T = shape1 + shape2 * arcsine
		return normalCDF(x: z)
	}

	/// The value at which the CDF equals `p`.
	///
	/// - Parameter p: A probability in (0, 1). The support is unbounded, so the
	///   endpoints return ∓infinity.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return -.infinity }
		guard p < 1 else { return .infinity }
		let z: T = inverseNormalCDF(p: p)
		let standardised: T = (z - shape1) * inverseShape2
		let hyperbolic: T = T.sinh(standardised)
		return location + scale * hyperbolic
	}
}

// MARK: - Birnbaum–Saunders

/// A Birnbaum–Saunders distribution: the classic model for time to failure by fatigue.
///
/// Derived from a physical argument rather than fitted convenience — cracks grow by a
/// random increment each cycle, and failure comes when the accumulated damage crosses a
/// threshold. The central limit theorem applied to that accumulation gives this law, so
/// it comes with a story about why the data should follow it.
///
/// Binds Risk Solver's `PsiFatigueLife(loc, scale, shape)`, which is
/// `scipy.stats.fatiguelife(c: shape, loc:, scale:)`.
///
/// ```
/// F(x) = Φ((√y − 1/√y)/c)                  for y = (x − loc)/scale > 0
/// Q(u) = loc + scale·(c·z/2 + √((c·z/2)² + 1))²      where z = Φ⁻¹(u)
/// ```
///
/// The quantile is the positive root of the quadratic that inverts the CDF's
/// `√y − 1/√y`, which is why it appears as a square of a sum rather than something
/// simpler.
public struct DistributionFatigueLife<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The lower bound of the support; no mass at or below it.
	public let location: T

	/// The scale, which is also the median when `location` is zero. Positive.
	public let scale: T

	/// The shape, SciPy's `c`. Positive — larger values give a more dispersed lifetime.
	public let shape: T

	@usableFromInline let inverseScale: T
	@usableFromInline let inverseShape: T

	/// Creates a Birnbaum–Saunders distribution.
	///
	/// - Parameters:
	///   - location: The lower bound of the support.
	///   - scale: The scale, positive and finite.
	///   - shape: SciPy's `c`, positive and finite.
	/// - Returns: `nil` if `scale` or `shape` is not positive and finite, or if
	///   `location` is not finite.
	@inlinable
	public init?(location: T, scale: T, shape: T) {
		guard location.isFinite, scale > 0, scale.isFinite else { return nil }
		guard shape > 0, shape.isFinite else { return nil }
		self.location = location
		self.scale = scale
		self.shape = shape
		self.inverseScale = 1 / scale
		self.inverseShape = 1 / shape
	}

	/// The density of the Birnbaum–Saunders (fatigue-life) distribution.
	///
	/// The CDF is `Φ((√y − 1/√y)/γ)` for `y = (x − μ)/β`, so the density is that normal
	/// density times the inner derivative — `(√y + 1/√y) / (2γy)` — by the chain rule.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard scale > 0, shape > 0 else { return T.nan }
		guard x > location else { return 0 }
		let y: T = (x - location) * inverseScale
		let root: T = y.squareRoot()
		guard root > 0 else { return 0 }
		let reciprocalRoot: T = 1 / root
		let gap: T = root - reciprocalRoot
		let difference: T = gap * inverseShape
		let normal: T = johnsonKernel(difference)
		// d/dx of (√y − 1/√y)/γ, with dy/dx = 1/β folded in.
		let twiceY: T = 2 * y
		guard twiceY > 0 else { return 0 }
		let rootSum: T = root + reciprocalRoot
		let weighted: T = rootSum * inverseShape
		let scaledSum: T = weighted * inverseScale
		let innerDerivative: T = scaledSum / twiceY
		let product: T = normal * innerDerivative
		// Near the origin the kernel underflows to zero while the derivative overflows to infinity, and their product is
		// `0 * infinity = nan` where the density is zero or a subnormal number: it is formed from the logarithms instead.
		guard product.isNaN else { return product }
		let squared: T = difference * difference
		let halfSquared: T = squared / 2
		guard halfSquared.isFinite else { return 0 }
		let norming: T = (2 * T.pi).squareRoot()
		let logKernel: T = -halfSquared - T.log(norming)
		let logWeighted: T = T.log(weighted) + T.log(inverseScale)
		let logInner: T = logWeighted - T.log(twiceY)
		let logDensity: T = logKernel + logInner
		return T.exp(logDensity)
	}

	/// P(X ≤ x), zero at or below `location`.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > location else { return 0 }
		let y: T = (x - location) * inverseScale
		let root: T = y.squareRoot()
		guard root > 0 else { return 0 }
		let difference: T = root - 1 / root
		return normalCDF(x: difference * inverseShape)
	}

	/// The value at which the CDF equals `p`.
	///
	/// - Parameter p: A probability in (0, 1). At or below zero the answer is
	///   `location`; at or above one it is infinite.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return location }
		guard p < 1 else { return .infinity }
		let z: T = inverseNormalCDF(p: p)
		let scaledZ: T = shape * z
		let half: T = scaledZ / 2
		let halfSquared: T = half * half
		let radicand: T = halfSquared + 1
		let root: T = radicand.squareRoot()
		let sum: T = half + root
		let y: T = sum * sum
		return location + scale * y
	}
}
