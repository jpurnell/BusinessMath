//
//  distributionLogLogisticAndReciprocal.swift
//  BusinessMath
//

import Foundation
import Numerics

// MARK: - Log-logistic

/// A log-logistic distribution: a variable whose logarithm is logistic.
///
/// Stands to the logistic as the log-normal stands to the normal. Used for survival and
/// time-to-event modelling, where its advantage over the log-normal is a closed-form
/// CDF — the hazard rate can be written down rather than integrated.
///
/// Binds Risk Solver's `PsiLogLogistic(gamma, beta, alpha)`. **SciPy calls it `fisk`**,
/// and orders the arguments differently: `fisk(c: alpha, loc: gamma, scale: beta)`.
/// Frontline's order is location, scale, shape.
///
/// ```
/// F(x) = 1 / (1 + ((x − γ)/β)^(−α))     for x > γ
/// Q(u) = γ + β·(u/(1 − u))^(1/α)
/// ```
///
/// The mean exists only for `alpha > 1`; below that the tail is too heavy.
public struct DistributionLogLogistic<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The lower bound of the support, Frontline's `gamma`.
	public let location: T

	/// The scale, Frontline's `beta`, which is also the median when `location` is zero.
	/// Positive.
	public let scale: T

	/// The shape, Frontline's `alpha`. Positive — larger values concentrate the mass.
	public let shape: T

	/// `1/scale` and `1/shape`, formed beside the guards proving them non-zero.
	@usableFromInline let inverseScale: T
	@usableFromInline let inverseShape: T

	/// Creates a log-logistic distribution.
	///
	/// - Parameters:
	///   - location: The lower bound of the support, Frontline's `gamma`.
	///   - scale: The scale, Frontline's `beta`. Positive and finite.
	///   - shape: The shape, Frontline's `alpha`. Positive and finite.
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
		self.inverseShape = 1 / shape
	}

	/// The density: (β/α)z^(β−1) / (1 + z^β)² on x > μ, for z = (x − μ)/α.
	///
	/// Assembled in logs. Unbounded at the location when the shape is below one, finite when
	/// it is exactly one, zero above — the same three-way split as the Weibull, and for the
	/// same reason.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard scale > 0, shape > 0 else { return T.nan }
		guard x > location else { return 0 }
		let distance: T = x - location
		let z: T = distance * inverseScale
		// `z` is a rounded product once it is below the smallest normal number: its logarithm is taken from the factors.
		let logZ: T = logOfScaledProduct(distance, inverseScale, product: z)
		guard logZ.isFinite else {
			if shape > 1 { return 0 }
			return shape.isEqual(to: 1) ? inverseScale : T.infinity
		}
		let logScale: T = T.log(shape * inverseScale)
		let shapeTerm: T = (shape - 1) * logZ
		let afterShape: T = logScale + shapeTerm
		let raised: T = powerOfScaledProduct(z, logBase: logZ, exponent: shape)
		let tailTerm: T = 2 * T.log(onePlus: raised)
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
		let raised: T = powerOfScaledProduct(standardised, logBase: logStandardised, exponent: -shape)
		let denominator: T = 1 + raised
		return 1 / denominator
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
		let odds: T = p / (1 - p)
		let raised: T = T.pow(odds, inverseShape)
		return location + scale * raised
	}
}

// MARK: - Reciprocal / log-uniform

/// A log-uniform distribution: uniform on the **logarithm** of the value.
///
/// The right prior for a quantity whose order of magnitude is uncertain. Uniform on
/// [1, 1000] puts 90% of its mass above 100; log-uniform on the same range puts equal
/// mass in [1, 10], [10, 100] and [100, 1000], which is usually what "somewhere between
/// one and a thousand, no idea where" actually means.
///
/// Binds Risk Solver's `PsiReciprocal(min, max)`. **SciPy renamed `reciprocal` to
/// `loguniform`** — the old name is the one Frontline kept, and the work list flags the
/// rename because a fixture generated against the wrong one would silently be the wrong
/// distribution.
///
/// The density is proportional to `1/x`, which is where the older name comes from.
///
/// ```
/// F(x) = ln(x/min) / ln(max/min)
/// Q(u) = min·(max/min)^u
/// ```
public struct DistributionReciprocal<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The lower bound of the support. Strictly positive — the logarithm of zero is not
	/// defined, so a log-uniform cannot reach it.
	public let min: T

	/// The upper bound of the support.
	public let max: T

	/// `ln(max/min)`, the normalising constant, and its reciprocal. Both formed in the
	/// initialiser beside the guard proving `max > min`.
	@usableFromInline let logRange: T
	@usableFromInline let inverseLogRange: T

	/// `1/min`, so ``cdf(_:)`` multiplies rather than divides.
	@usableFromInline let inverseMin: T

	/// Creates a log-uniform distribution on `[min, max]`.
	///
	/// - Parameters:
	///   - min: The lower bound. Must be **strictly positive**.
	///   - max: The upper bound, strictly greater than `min`.
	/// - Returns: `nil` unless `0 < min < max` with both finite. A lower bound of zero
	///   is rejected rather than clamped: the density goes as `1/x`, so the mass near
	///   zero diverges and there is no distribution to return.
	@inlinable
	public init?(min: T, max: T) {
		guard min > 0, min.isFinite, max.isFinite, max > min else { return nil }
		self.min = min
		self.max = max

		// `min` is positive, guarded on the first line of this initialiser.
		self.inverseMin = 1 / min
		let span: T = T.log(max / min)
		guard span > 0, span.isFinite else { return nil }
		self.logRange = span
		self.inverseLogRange = 1 / span
	}

	/// The density: 1 / (x·ln(max/min)) on `[min, max]`, and zero outside.
	///
	/// The log-uniform: uniform in the *logarithm*, so the density falls as 1/x. It is the
	/// right prior for a quantity whose order of magnitude is what is uncertain.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard min > 0, max > min else { return T.nan }
		guard x >= min, x <= max else { return 0 }
		guard x > 0 else { return 0 }
		return inverseLogRange / x
	}

	/// P(X ≤ x), zero below the support and one above it.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > min else { return 0 }
		guard x < max else { return 1 }
		// Within a factor of two of the lower bound `x/min` is within rounding of one in the digits that matter and its
		// logarithm is lost; `log1p((x - min)/min)` takes the gap from the subtraction, which is exact there.
		let ratio: T = x * inverseMin
		let two: T = 2
		let gap: T = (x - min) * inverseMin
		let position: T = ratio < two ? T.log(onePlus: gap) : T.log(ratio)
		return position * inverseLogRange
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
		let exponent: T = p * logRange
		let point: T = min * T.exp(exponent)
		return point > max ? max : point // the product can round one unit in the last place past `max`; a quantile is a point of the support
	}
}
