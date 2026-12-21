//
//  distributionKumaraswamy.swift
//  BusinessMath
//

import Foundation
import Numerics

/// A Kumaraswamy distribution on `[min, max]`.
///
/// Shaped like a Beta — two positive shape parameters over a bounded interval — but
/// with a CDF and quantile in closed form, where Beta's need the incomplete beta
/// function and its inverse. That makes it the cheaper choice when what you want is a
/// flexible bounded distribution rather than Beta specifically, and it is the reason
/// simulation packages carry it.
///
/// Binds Risk Solver's `PsiKumaraswamy(shape1, shape2, min, max)`.
///
/// ```swift
/// if let utilisation = DistributionKumaraswamy(shape1: 2, shape2: 3, min: 0, max: 1) {
///     print(utilisation.cdf(0.5))   // 0.578125
/// }
/// ```
///
/// ## The formulas
///
/// On the unit interval, with shapes `a` and `b`:
///
/// ```
/// F(z) = 1 − (1 − z^a)^b
/// Q(u) = (1 − (1 − u)^(1/b))^(1/a)
/// ```
///
/// and the support is moved to `[min, max]` by `x = min + (max − min)·z`. Both are
/// elementary, so §2.2 of the coverage proposal applies: the formula *is* the
/// reference, and these need no cross-check against another implementation.
///
/// `a = b = 1` gives the uniform distribution, which is a useful thing to test against
/// because it falls out of the algebra rather than being special-cased.
public struct DistributionKumaraswamy<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The numeric type produced by this distribution.

	/// The first shape parameter, `a`. Positive.
	public let shape1: T

	/// The second shape parameter, `b`. Positive.
	public let shape2: T

	/// The lower bound of the support.
	public let min: T

	/// The upper bound of the support.
	public let max: T

	/// Creates a Kumaraswamy distribution.
	///
	/// - Parameters:
	///   - shape1: `a`, positive. Larger values push mass toward `max`.
	///   - shape2: `b`, positive. Larger values push mass toward `min`.
	///   - min: The lower bound.
	///   - max: The upper bound, strictly greater than `min`.
	/// - Returns: `nil` if either shape is non-positive or non-finite, if either bound
	///   is non-finite, or if `max` does not exceed `min`. A zero-width support is not
	///   a distribution — every quantile would be the same point and the CDF would have
	///   no interval to rise over — so it is refused rather than collapsed to a
	///   constant that would then behave like a distribution everywhere else.
	@inlinable
	public init?(shape1: T, shape2: T, min: T, max: T) {
		guard shape1 > 0, shape1.isFinite, shape2 > 0, shape2.isFinite else { return nil }
		guard min.isFinite, max.isFinite, max > min else { return nil }
		self.shape1 = shape1
		self.shape2 = shape2
		self.min = min
		self.max = max

		let span: T = max - min
		guard span > 0 else { return nil }
		self.width = span
		self.inverseWidth = 1 / span
		self.inverseShape1 = 1 / shape1
		self.inverseShape2 = 1 / shape2
	}

	/// The width of the support, `max - min`. Positive: the initialiser rejects
	/// anything else.
	public let width: T

	/// `1/width`, `1/shape1` and `1/shape2`, formed once in the initialiser where the
	/// guards proving each divisor non-zero are on the adjacent lines. The hot paths
	/// then multiply, which keeps the division and the proof of its safety together
	/// instead of leaving a bare divide far from the invariant that justifies it.
	@usableFromInline let inverseWidth: T
	@usableFromInline let inverseShape1: T
	@usableFromInline let inverseShape2: T

	/// The density: abz^(a−1)(1 − z^a)^(b−1) / (max − min), for z the position in `[0, 1]`.
	///
	/// Unbounded at an endpoint when the corresponding shape is below one — at `min` for
	/// `a < 1`, at `max` for `b < 1` — which is the beta's behaviour and is what the
	/// distribution is for.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard shape1 > 0, shape2 > 0, max > min else { return T.nan }
		guard x >= min, x <= max else { return 0 }
		let z: T = (x - min) * inverseWidth
		// The distance to the upper bound, taken from the bound itself: `1 - z` rounds away a gap of 1e-30 in 34 digits.
		let gap: T = (max - x) * inverseWidth
		if z <= 0 {
			return shape1 < 1 ? T.infinity
				: (shape1.isEqual(to: 1) ? shape2 * inverseWidth : 0)
		}
		if gap <= 0 {
			return shape2 < 1 ? T.infinity
				: (shape2.isEqual(to: 1) ? shape1 * inverseWidth : 0)
		}
		let half: T = T(1) / T(2)
		let logZ: T = affineLogPosition(shape: shape1, other: shape2, x: x, min: min, max: max) ?? (z <= half ? T.log(z) : T.log(onePlus: -gap))
		// `1 - z^a` as `-expm1(a ln z)`: with `z` near one, or `a` small, the power is within rounding of one.
		let exponent: T = shape1 * logZ
		let inner: T = -T.expMinusOne(exponent)
		guard inner > 0 else { return 0 }
		let logInner: T = logOneMinusExp(exponent)
		// Summed left to right, as the `Double` version always was.
		let shapeLogs: T = T.log(shape1) + T.log(shape2)
		let firstTerm: T = (shape1 - 1) * logZ
		let secondTerm: T = (shape2 - 1) * logInner
		let withFirst: T = shapeLogs + firstTerm
		let logDensity: T = withFirst + secondTerm
		return T.exp(logDensity) * inverseWidth
	}

	/// P(X ≤ x), zero below the support and one above it.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > min else { return 0 }
		guard x < max else { return 1 }
		let z: T = (x - min) * inverseWidth
		let gap: T = (max - x) * inverseWidth
		// `F = 1 - (1 - z^a)^b` is `-expm1(b ln(1 - z^a))`: the subtraction `1 - (near 1)` is where the lower tail was lost,
		// and `1 - z` is taken from the bound for the upper one.
		let half: T = T(1) / T(2)
		let logZ: T = affineLogPosition(shape: shape1, other: shape2, x: x, min: min, max: max) ?? (z <= half ? T.log(z) : T.log(onePlus: -gap))
		let exponent: T = shape1 * logZ
		let logInner: T = logOneMinusExp(exponent)
		return -T.expMinusOne(shape2 * logInner)
	}

	/// The value at which the CDF equals `p`.
	///
	/// - Parameter p: A probability in (0, 1). Values at or outside the endpoints are
	///   clamped to the support, which is finite here, so unlike an unbounded
	///   distribution there is a sensible answer to give.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return min }
		guard p < 1 else { return max }
		// `(1 - root)` is `-expm1(ln(1 - p)/b)`: for a small `p` the root is within rounding of one. `ln(1 - p)` is `log1p(-p)`
		// below the median and `log` of the exact complement above it.
		let half: T = T(1) / T(2)
		let logComplement: T = p < half ? T.log(onePlus: -p) : T.log(1 - p)
		let rootExponent: T = logComplement * inverseShape2
		let logOneMinusRoot: T = logOneMinusExp(rootExponent)
		let z: T = T.exp(logOneMinusRoot * inverseShape1)
		let point: T = min + width * z
		return point > max ? max : point // the sum can round one unit in the last place past `max`; a quantile is a point of the support
	}
}
