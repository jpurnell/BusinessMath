//
//  distributionErf.swift
//  BusinessMath
//

import Foundation
import Numerics

/// An error-function distribution — a normal wearing a physicist's parameterisation.
///
/// Binds Risk Solver's `PsiErf(h)`. The single parameter `h` is an *inverse* scale:
/// larger `h` means a narrower distribution, which is the opposite of what a reader
/// expecting a standard deviation will assume, and is the only thing about this family
/// that catches anyone out.
///
/// ```swift
/// if let noise = DistributionErf(h: 2.5) {
///     print(noise.standardDeviation)   // 0.282842712475 — narrow, because h is large
/// }
/// ```
///
/// ## It is a normal
///
/// ```
/// σ = 1 / (h·√2)      centred at zero
/// ```
///
/// The name comes from writing the CDF with the error function, `½(1 + erf(h·x))`,
/// which is the same curve as `Φ(x/σ)` with that `σ`. There is no distinct
/// mathematics here, which is exactly why it delegates to ``DistributionNormal``
/// rather than restating it: a second normal that could disagree with the first about
/// its own tail is the failure this package's structure exists to prevent.
public struct DistributionErf<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The inverse scale. **Larger `h` gives a narrower distribution.**
	public let h: T

	/// The equivalent normal, which owns the mathematics.
	@usableFromInline let normal: DistributionNormal<T>

	/// Creates an error-function distribution.
	///
	/// - Parameter h: The inverse scale, strictly positive.
	/// - Returns: `nil` if `h` is not positive and finite. At `h = 0` the distribution
	///   has infinite spread and no density to sample from.
	@inlinable
	public init?(h: T) {
		guard h > 0, h.isFinite else { return nil }
		let root: T = T(2).squareRoot()
		let denominator: T = h * root
		guard denominator > 0 else { return nil }
		self.h = h
		self.normal = DistributionNormal(0, 1 / denominator)
	}

	/// The standard deviation, `1/(h√2)`.
	@inlinable
	public var standardDeviation: T { normal.stdDev }

	/// The mean, which is zero: this family is centred by definition.
	@inlinable
	public var mean: T { 0 }

	/// The density, by way of the normal this distribution is a reparameterisation of.
	///
	/// Delegates rather than restates, exactly as `cdf(_:)` below does: the error-function
	/// form *is* a normal with σ = 1/(h√2), and two copies of the normal density would be
	/// two things to keep in step.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, strictly positive everywhere.
	@inlinable
	public func pdf(_ x: T) -> T { normal.pdf(x) }

	/// The probability that a draw falls at or below `x`.
	///
	/// - Parameter x: Any value.
	/// - Returns: A probability in [0, 1], or `nan` for a `nan` `x` — see
	///   ``ContinuousDistribution/cdf(_:)``.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		return normal.cdf(x)
	}

	/// The value below which a draw falls with probability `p`.
	///
	/// - Parameter p: A probability in the open interval (0, 1).
	/// - Returns: The quantile; `nan` for a `nan` `p`.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		return normal.quantile(p)
	}
}
