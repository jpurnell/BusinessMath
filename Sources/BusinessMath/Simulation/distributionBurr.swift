//
//  distributionBurr.swift
//  BusinessMath
//

import Foundation
import Numerics

// MARK: - Burr type XII

/// A Burr type XII distribution: two shape parameters over a positive support.
///
/// The Burr family is what you reach for when one shape parameter is not enough — the
/// pair lets skewness and kurtosis be set somewhat independently, so it can be fitted to
/// data that a log-normal or Weibull cannot follow. It contains several of them as
/// special cases: `d = 1` is the log-logistic, and the Pareto and Weibull appear in
/// limits.
///
/// Binds Risk Solver's `PsiBurr12(loc, scale, shape1, shape2)`, which is
/// `scipy.stats.burr12(c: shape1, d: shape2, loc:, scale:)`.
///
/// ```
/// F(x) = 1 − (1 + y^c)^(−d)                for y = (x − loc)/scale > 0
/// Q(u) = loc + scale·((1 − u)^(−1/d) − 1)^(1/c)
/// ```
///
/// The moments exist only up to order `c·d`, so a small `c·d` gives a distribution with
/// no mean.
///
/// - SeeAlso: ``DistributionDagum``, which is Burr type **III** — a different
///   distribution reached through the same argument slots.
public struct DistributionBurr12<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The lower bound of the support; no mass at or below it.
	public let location: T

	/// The scale. Positive.
	public let scale: T

	/// The first shape parameter, SciPy's `c`. Positive.
	public let shape1: T

	/// The second shape parameter, SciPy's `d`. Positive.
	public let shape2: T

	@usableFromInline let inverseScale: T
	@usableFromInline let inverseShape1: T
	@usableFromInline let negativeInverseShape2: T

	/// Creates a Burr type XII distribution.
	///
	/// - Parameters:
	///   - location: The lower bound of the support.
	///   - scale: The scale, positive and finite.
	///   - shape1: SciPy's `c`, positive and finite.
	///   - shape2: SciPy's `d`, positive and finite.
	/// - Returns: `nil` if any of `scale`, `shape1`, `shape2` is not positive and
	///   finite, or if `location` is not finite.
	@inlinable
	public init?(location: T, scale: T, shape1: T, shape2: T) {
		guard location.isFinite, scale > 0, scale.isFinite else { return nil }
		guard shape1 > 0, shape1.isFinite, shape2 > 0, shape2.isFinite else { return nil }
		self.location = location
		self.scale = scale
		self.shape1 = shape1
		self.shape2 = shape2
		self.inverseScale = 1 / scale
		self.inverseShape1 = 1 / shape1
		self.negativeInverseShape2 = -1 / shape2
	}

	/// The density: (ck/σ)·z^(c−1)·(1 + z^c)^(−k−1) on x > μ, for z = (x − μ)/σ.
	///
	/// Assembled in logs: `z^(c−1)` and `(1 + z^c)^(−k−1)` move against each other across the
	/// tail, and forming either alone reaches the ends of a `Double` while their product
	/// stays ordinary.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard scale > 0, shape1 > 0, shape2 > 0 else { return T.nan }
		guard x > location else { return 0 }
		let distance: T = x - location
		let z: T = distance * inverseScale
		// `z` is a rounded product once it is below the smallest normal number: its logarithm is taken from the factors.
		let logZ: T = logOfScaledProduct(distance, inverseScale, product: z)
		guard logZ.isFinite else { return 0 }
		let raised: T = powerOfScaledProduct(z, logBase: logZ, exponent: shape1)
		let scaleProduct: T = shape1 * shape2 * inverseScale
		let logScale: T = T.log(scaleProduct)
		let shapeTerm: T = (shape1 - 1) * logZ
		let afterShape: T = logScale + shapeTerm
		let tailTerm: T = (shape2 + 1) * T.log(onePlus: raised)
		let logDensity: T = afterShape - tailTerm
		return T.exp(logDensity)
	}

	/// P(X ≤ x), zero at or below `location`.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > location else { return 0 }
		let distance: T = x - location
		let standardised: T = distance * inverseScale
		let logStandardised: T = logOfScaledProduct(distance, inverseScale, product: standardised)
		let raised: T = powerOfScaledProduct(standardised, logBase: logStandardised, exponent: shape1)
		// `1 - (1 + r)^(-d)` as `-expm1(-d log1p(r))`: near the lower end the power is within rounding of one.
		let logBase: T = T.log(onePlus: raised)
		let exponent: T = -shape2 * logBase
		return -T.expMinusOne(exponent)
	}

	/// The value at which the CDF equals `p`.
	///
	/// ## Why `expm1` and `log1p` rather than the formula as written
	///
	/// `(1 − p)^(−1/d) − 1` is the textbook expression and it loses the answer in the
	/// lower tail. At `p = 1e-8` with `d = 3` the power is `1.0000000033…`, so
	/// subtracting one discards nine significant digits before the result is used —
	/// measured against SciPy the error was 4.7e-9 relative.
	///
	/// The same quantity is `expm1(−log1p(−p)/d)`: `log1p` keeps the precision of
	/// `1 − p` for small `p`, and `expm1` computes `eˣ − 1` without ever forming the
	/// intermediate `1` that the cancellation destroys.
	///
	/// - Parameter p: A probability in (0, 1). At or below zero the answer is
	///   `location`; at or above one it is infinite.
	@inlinable
	public func quantile(_ p: T) -> T {
		return quantileResult(p).saturated
	}

	/// The quantile with the range of `T` made explicit: ``QuantileResult/overflow(sign:)`` where the true value is beyond
	/// the range, ``QuantileResult/underflow`` where it is positive and rounds to zero, a value otherwise.
	/// See ``ContinuousDistribution/quantileResult(_:)``.
	@inlinable
	public func quantileResult(_ p: T) -> QuantileResult<T> {
		return QuantileResult.classify(unsaturatedQuantile(p), p: p, lowerBound: location)
	}

	/// The quantile as computed, before an underflow is raised from zero to the smallest positive number.
	@usableFromInline
	@_specialize(where T == Double)
	internal func unsaturatedQuantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return location }
		guard p < 1 else { return .infinity }
		let logComplement: T = T.log(onePlus: -p)
		let inner: T = T.expMinusOne(logComplement * negativeInverseShape2)
		let raised: T = T.pow(inner, inverseShape1)
		return location + scale * raised
	}
}

// MARK: - Dagum, which is Burr type III

/// A Dagum distribution: Burr type **III**, used for modelling income and wealth.
///
/// Binds Risk Solver's `PsiDagum(loc, scale, shape1, shape2)`.
///
/// ## Type III and type XII share argument slots and are not the same distribution
///
/// The work list flags this and says to check before binding, so it was checked against
/// SciPy directly rather than inferred from the names:
///
/// ```
/// scipy.stats.burr    is type III   F = (1 + y^(−c))^(−d)
/// scipy.stats.burr12  is type XII   F = 1 − (1 + y^c)^(−d)
/// ```
///
/// Both take `c` then `d`, so **the argument mapping is identical and only the
/// distribution differs**. That is the shape of mistake that survives review: binding
/// `PsiDagum` to `burr12` would compile, round-trip, stay monotone, respect its support,
/// and be a different distribution. The fixture pins both at two parameter sets each.
///
/// ```
/// F(x) = (1 + y^(−c))^(−d)                 for y = (x − loc)/scale > 0
/// Q(u) = loc + scale·(u^(−1/d) − 1)^(−1/c)
/// ```
///
/// - SeeAlso: ``DistributionBurr12``
public struct DistributionDagum<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The lower bound of the support; no mass at or below it.
	public let location: T

	/// The scale. Positive.
	public let scale: T

	/// The first shape parameter, SciPy's `c`. Positive.
	public let shape1: T

	/// The second shape parameter, SciPy's `d`. Positive.
	public let shape2: T

	@usableFromInline let inverseScale: T
	@usableFromInline let negativeInverseShape1: T
	@usableFromInline let negativeInverseShape2: T

	/// Creates a Dagum (Burr type III) distribution.
	///
	/// - Parameters:
	///   - location: The lower bound of the support.
	///   - scale: The scale, positive and finite.
	///   - shape1: SciPy's `c`, positive and finite.
	///   - shape2: SciPy's `d`, positive and finite.
	/// - Returns: `nil` if any of `scale`, `shape1`, `shape2` is not positive and
	///   finite, or if `location` is not finite.
	@inlinable
	public init?(location: T, scale: T, shape1: T, shape2: T) {
		guard location.isFinite, scale > 0, scale.isFinite else { return nil }
		guard shape1 > 0, shape1.isFinite, shape2 > 0, shape2.isFinite else { return nil }
		self.location = location
		self.scale = scale
		self.shape1 = shape1
		self.shape2 = shape2
		self.inverseScale = 1 / scale
		self.negativeInverseShape1 = -1 / shape1
		self.negativeInverseShape2 = -1 / shape2
	}

	/// The density: (ak/σ)·z^(−a−1)·(1 + z^(−a))^(−k−1) on x > μ, for z = (x − μ)/σ.
	///
	/// The Burr III, or Dagum — the Burr XII with its shape inverted, which is why the signs
	/// on the exponents differ and the structure does not.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard scale > 0, shape1 > 0, shape2 > 0 else { return T.nan }
		guard x > location else { return 0 }
		let distance: T = x - location
		let z: T = distance * inverseScale
		let logZ: T = logOfScaledProduct(distance, inverseScale, product: z)
		guard logZ.isFinite else { return 0 }
		let raised: T = powerOfScaledProduct(z, logBase: logZ, exponent: -shape1)
		let scaleProduct: T = shape1 * shape2 * inverseScale
		let logScale: T = T.log(scaleProduct)
		let shapeTerm: T = (shape1 + 1) * logZ
		let afterShape: T = logScale - shapeTerm
		let tailTerm: T = (shape2 + 1) * T.log(onePlus: raised)
		let logDensity: T = afterShape - tailTerm
		return T.exp(logDensity)
	}

	/// P(X ≤ x), zero at or below `location`.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > location else { return 0 }
		let distance: T = x - location
		let standardised: T = distance * inverseScale
		let logStandardised: T = logOfScaledProduct(distance, inverseScale, product: standardised)
		let raised: T = powerOfScaledProduct(standardised, logBase: logStandardised, exponent: -shape1)
		let base: T = 1 + raised
		return T.pow(base, -shape2)
	}

	/// The value at which the CDF equals `p`.
	///
	/// - Parameter p: A probability in (0, 1). At or below zero the answer is
	///   `location`; at or above one it is infinite. A root that overflows is `+infinity`, and a positive root that rounds to zero
	///   (for a `location` of zero) is the smallest positive number: see ``quantileResult(_:)``.
	@inlinable
	public func quantile(_ p: T) -> T {
		return quantileResult(p).saturated
	}

	/// The quantile with the range of `T` made explicit: ``QuantileResult/overflow(sign:)`` where the true value is beyond
	/// the range, ``QuantileResult/underflow`` where it is positive and rounds to zero, a value otherwise.
	/// See ``ContinuousDistribution/quantileResult(_:)``.
	@inlinable
	public func quantileResult(_ p: T) -> QuantileResult<T> {
		return QuantileResult.classify(unsaturatedQuantile(p), p: p, lowerBound: location)
	}

	/// The quantile as computed, before an underflow is raised from zero to the smallest positive number.
	@usableFromInline
	@_specialize(where T == Double)
	internal func unsaturatedQuantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return location }
		guard p < 1 else { return .infinity }
		// `expm1` for the same reason as ``DistributionBurr12/quantile(_:)``: as `p`
		// approaches one the power approaches one, and `pow(p, -1/d) - 1` cancels away
		// the digits that carry the answer.
		let logP: T = T.log(p)
		let exponent: T = logP * negativeInverseShape2
		let inner: T = T.expMinusOne(exponent)
		guard inner.isFinite else {
			// `p^(-1/d) - 1` overflows (a small `d` and a small `p`) while the root `(p^(-1/d) - 1)^(-1/c)` may not: with
			// `x = -log(p)/d` the logarithm of the base is `x + log(1 - e^-x)`, and the root is `exp(-that / c)`. Measured
			// in `RealDecimal128`, a root of 1e-6160 (representable, subnormal) came back as an underflow through the overflowed base.
			let decay: T = T.exp(-exponent)
			let logBase: T = exponent + T.log(onePlus: -decay)
			let logRaised: T = logBase * negativeInverseShape1
			return location + scale * T.exp(logRaised)
		}
		let raised: T = T.pow(inner, negativeInverseShape1)
		return location + scale * raised
	}
}
