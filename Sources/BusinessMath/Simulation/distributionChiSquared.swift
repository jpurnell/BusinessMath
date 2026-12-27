//
//  distributionChiSquared.swift
//  BusinessMath
//
//  Created by Justin Purnell on 10/15/25.
//

import Foundation
import Numerics
#if canImport(OSLog)
import OSLog
#endif

/// Generates a random value from a Chi-squared distribution with the specified degrees of freedom.
///
/// The Chi-squared distribution is a continuous probability distribution that arises in
/// statistical inference, particularly in hypothesis testing and confidence interval estimation.
/// It is the distribution of the sum of squares of independent standard normal random variables.
///
/// ## Distribution Properties
///
/// - **Domain**: [0, +∞)
/// - **Mean**: df (degrees of freedom)
/// - **Variance**: 2×df
/// - **Mode**: max(df - 2, 0) for df ≥ 2
///
/// ## Key Characteristics
///
/// - Always positive (non-negative)
/// - Right-skewed, especially for low degrees of freedom
/// - As df increases, becomes more symmetric and approaches a normal distribution
/// - Special case: df=2 is equivalent to Exponential(0.5)
///
/// ## Common Use Cases
///
/// - Goodness-of-fit tests
/// - Test of independence in contingency tables
/// - Variance estimation and hypothesis testing
/// - Confidence intervals for population variance
/// - Model comparison and likelihood ratio tests
///
/// ## Implementation
///
/// This function uses the relationship between Chi-squared and Gamma distributions:
/// χ²(df) = Gamma(df/2, 2)
///
/// - Parameters:
///   - degreesOfFreedom: The degrees of freedom parameter (df > 0)
///   - seed: Seed for a private ``DeterministicRNG``. The same seed and the same `df`
///     reproduce the same value exactly, however many rejection iterations the underlying
///     gamma draw happens to need. `nil` (the default) draws from system entropy and is
///     non-reproducible by contract — use `seed:` or
///     ``distributionChiSquared(degreesOfFreedom:using:)`` when reproducibility matters.
/// - Returns: A random value sampled from the χ²(df) distribution, or NaN if df ≤ 0
///
/// ## Example
///
/// ```swift
/// let returns = [0.10, 0.05, -0.15, -0.10, 0.20, 0.05]
/// let values = [100.0, 110.0, 120.0, 130.0]
/// // Generate chi-squared values for goodness-of-fit test
/// let chiSq: Double = distributionChiSquared(degreesOfFreedom: 10)
/// print("Chi-squared statistic: \(chiSq)")
///
/// // The same value on every run
/// let reproducible: Double = distributionChiSquared(degreesOfFreedom: 10, seed: 42)
///
/// // Invalid degrees of freedom returns NaN
/// let invalid: Double = distributionChiSquared(degreesOfFreedom: 0)
/// print(invalid.isNaN)  // true
/// ```
@available(macOS 11.0, *)
public func distributionChiSquared<T: Real>(degreesOfFreedom: Int, seed: UInt64? = nil) -> T {
	if let seed {
		var generator = DeterministicRNG(seed: seed)
		return distributionChiSquared(degreesOfFreedom: degreesOfFreedom, using: &generator)
	}
	var generator = SystemRandomNumberGenerator() // stochastic:exempt — the documented unseeded path; pass `seed:` for reproducibility
	return distributionChiSquared(degreesOfFreedom: degreesOfFreedom, using: &generator)
}

/// Generates a chi-squared variate, drawing every uniform from `generator`.
///
/// The generator-parameterized form of ``distributionChiSquared(degreesOfFreedom:seed:)``,
/// following the same convention as ``SeedableDistribution/next(using:)``: all randomness
/// comes from the caller's generator, so the caller owns reproducibility and can
/// interleave this draw with others on a single stream.
///
/// - Parameters:
///   - degreesOfFreedom: The degrees of freedom parameter (df > 0)
///   - generator: The random source. Advanced by a data-dependent number of draws, since
///     the underlying Marsaglia-Tsang sampler rejects.
/// - Returns: A random value sampled from the χ²(df) distribution, or NaN if df ≤ 0
@available(macOS 11.0, *)
public func distributionChiSquared<T: Real, G: RandomNumberGenerator>(degreesOfFreedom: Int, using generator: inout G) -> T {
	guard degreesOfFreedom > 0 else {
		// Chi-squared distribution is undefined for df ≤ 0
		return T.nan
	}

	// Chi-squared(df) = Gamma(df/2, 2)
	let df = T(degreesOfFreedom)
	let shape = df / T(2)
	let scale = T(2)

	return gammaVariate(shape: shape, scale: scale, using: &generator)
}

/// Generates a random value from a Chi-squared distribution with validation.
///
/// Same as ``distributionChiSquared(degreesOfFreedom:seed:)`` but throws an error instead
/// of returning NaN for invalid degrees of freedom.
///
/// - Parameters:
///   - degreesOfFreedom: The degrees of freedom parameter (must be > 0)
///   - seed: Seed for a private ``DeterministicRNG``; `nil` (the default) draws from
///     system entropy and is non-reproducible by contract.
/// - Returns: A random value sampled from the χ²(df) distribution
/// - Throws: ``BusinessMathError/invalidInput(message:value:expectedRange:)`` if df ≤ 0
@available(macOS 11.0, *)
public func distributionChiSquaredThrowing<T: Real>(degreesOfFreedom: Int, seed: UInt64? = nil) throws -> T {
	guard degreesOfFreedom > 0 else {
		throw BusinessMathError.invalidInput(
			message: "Degrees of freedom must be positive",
			value: "\(degreesOfFreedom)",
			expectedRange: "> 0"
		)
	}
	return distributionChiSquared(degreesOfFreedom: degreesOfFreedom, seed: seed)
}

/// Generates a validated chi-squared variate, drawing every uniform from `generator`.
///
/// The generator-parameterized form of
/// ``distributionChiSquaredThrowing(degreesOfFreedom:seed:)``.
///
/// - Parameters:
///   - degreesOfFreedom: The degrees of freedom parameter (must be > 0)
///   - generator: The random source.
/// - Returns: A random value sampled from the χ²(df) distribution
/// - Throws: ``BusinessMathError/invalidInput(message:value:expectedRange:)`` if df ≤ 0
@available(macOS 11.0, *)
public func distributionChiSquaredThrowing<T: Real, G: RandomNumberGenerator>(degreesOfFreedom: Int, using generator: inout G) throws -> T {
	guard degreesOfFreedom > 0 else {
		throw BusinessMathError.invalidInput(
			message: "Degrees of freedom must be positive",
			value: "\(degreesOfFreedom)",
			expectedRange: "> 0"
		)
	}
	return distributionChiSquared(degreesOfFreedom: degreesOfFreedom, using: &generator)
}

/// A type that represents a Chi-squared distribution.
///
/// The Chi-squared distribution is a continuous probability distribution that is widely used
/// in statistical inference, particularly for hypothesis testing involving variances and
/// categorical data analysis.
///
/// ## Properties
///
/// - **degreesOfFreedom**: The degrees of freedom parameter (df > 0)
/// - **Mean**: df
/// - **Variance**: 2×df
///
/// ## Distribution Behavior
///
/// - **Low df (1-5)**: Highly right-skewed
/// - **Medium df (5-20)**: Moderately skewed
/// - **High df (>30)**: Approaches normal distribution
///
/// ## Example
///
/// ```swift
/// // Create a distribution for goodness-of-fit testing
/// let chiSq = DistributionChiSquared<Double>(degreesOfFreedom: 10)
/// let testStatistic = chiSq.random()
/// print("Chi-squared test statistic: \(testStatistic)")
///
/// // Create a distribution for variance estimation
/// let varianceTest = DistributionChiSquared<Double>(degreesOfFreedom: 25)
/// let sample = varianceTest.next()
/// ```
@available(macOS 11.0, *)
public struct DistributionChiSquared<T: Real & Sendable>: DistributionRandom, Sendable {

	/// The degrees of freedom, `ν`. Any positive real.
	///
	/// Continuous rather than integer because it genuinely is: `χ²(ν)` is `Gamma(ν/2, 2)`
	/// and nothing in that requires `ν` to be whole. Fractional degrees of freedom are
	/// ordinary in practice — Satterthwaite and Welch–Satterthwaite approximations produce
	/// them, and so does any effective-sample-size correction.
	public let degreesOfFreedom: T

	/// `ν` when it is exactly a positive integer, which is what lets the sampler keep
	/// the route whose stream is pinned.
	@usableFromInline var integerDegreesOfFreedom: Int? {
		guard degreesOfFreedom > 0, degreesOfFreedom <= 1_000_000 else { return nil }
		// Exact by intent, as in `DistributionGamma.integerShape`: 4.0000001 degrees of
		// freedom is a fractional `ν`, and rounding it into the sum-of-squares path
		// would answer a different question from the one asked.
		guard degreesOfFreedom.isEqual(to: degreesOfFreedom.rounded()) else { return nil }
		// A whole number no larger than a million is exact in a `Double`, so the
		// conversion cannot change it, whatever radix `T` has.
		return Int(exactly: approximateDouble(of: degreesOfFreedom))
	}

	/// The equivalent Gamma: shape `ν/2`, scale `2`.
	///
	/// The identity every other member here is computed through, written once.
	@usableFromInline var asGamma: DistributionGamma<T>? {
		let halfDegrees: T = degreesOfFreedom / 2
		return DistributionGamma(shape: halfDegrees, scale: 2)
	}

	/// Creates a chi-squared with whole degrees of freedom.
	///
	/// - Parameters:
	///   - degreesOfFreedom: The degrees of freedom parameter (df > 0)
	@inlinable
	public init(degreesOfFreedom: Int) {
		guard degreesOfFreedom > 0 else {
			preconditionFailure("Degrees of freedom must be positive")
		}
		self.degreesOfFreedom = T(degreesOfFreedom)
	}

	/// Creates a chi-squared with any positive real degrees of freedom.
	///
	/// - Parameter realDegreesOfFreedom: `ν`, strictly positive and finite.
	/// - Returns: `nil` otherwise. Failable rather than trapping, unlike the integer
	///   initialiser above: a fractional `ν` usually arrives from a computation such as
	///   a Satterthwaite correction rather than from a literal, and a computation that
	///   produced a non-positive `ν` is a result to handle, not a programmer error.
	///
	/// The label differs from the integer initialiser's on purpose. With one label for both,
	/// `DistributionChiSquared(degreesOfFreedom: 5)` named no type and bound this failable
	/// initialiser with `T = Double`, returning an optional where it had returned a value; now it
	/// does not compile until the type is named (`DistributionChiSquared<Double>(degreesOfFreedom: 5)`).
	@inlinable
	public init?(realDegreesOfFreedom: T) {
		guard realDegreesOfFreedom > 0, realDegreesOfFreedom.isFinite else { return nil }
		self.degreesOfFreedom = realDegreesOfFreedom
	}

	/// Generates a random value from the Chi-squared distribution.
	///
	/// - Returns: A random value sampled from χ²(df), always non-negative
	@inlinable
	public func random() -> T {
		guard let whole = integerDegreesOfFreedom else {
			// The free function rather than `DistributionGamma.random()`, so the
			// unseeded entry point stays in one place — the same place every other
			// distribution in this directory keeps it.
			let halfDegrees: T = degreesOfFreedom / 2
			return gammaVariate(shape: halfDegrees, scale: 2)
		}
		return distributionChiSquared(degreesOfFreedom: whole)
	}

	/// Generates the next random value from the Chi-squared distribution.
	///
	/// This is an alias for `random()` to conform to the `DistributionRandom` protocol.
	///
	/// - Returns: The next random value sampled from χ²(df), always non-negative
	@inlinable
	public func next() -> T {
		return random()
	}
}

@available(macOS 11.0, *)
extension DistributionChiSquared: SeedableDistribution {
	/// Generates the next random value, drawing every underlying uniform from `generator`.
	///
	/// Uses the defining property χ²(df) = Σᵢ Zᵢ² over `df` independent standard
	/// normal draws, each produced by the seeded Box-Muller transform, so the result
	/// follows the same probability law as ``next()``; a seeded generator makes the
	/// stream fully reproducible.
	///
	/// - Parameter generator: The random source for all standard normal draws.
	/// - Returns: A random value sampled from χ²(df), always non-negative
	@inlinable
	public func next<G: RandomNumberGenerator>(using generator: inout G) -> T {
		// A sum of squared normals needs a whole number of them. That route is exact
		// for integer `ν` and its stream is pinned, so it stays; a fractional `ν` has
		// no such sum and goes through the Gamma this distribution is a case of.
		guard let whole = integerDegreesOfFreedom else {
			guard let gamma = asGamma else { return T.nan }
			return gamma.next(using: &generator)
		}
		let standardNormal = DistributionNormal<T>(0, 1)
		var sumOfSquares: T = 0
		for _ in 0..<whole {
			let z: T = standardNormal.next(using: &generator)
			let square: T = z * z
			sumOfSquares += square
		}
		return sumOfSquares
	}
}

extension DistributionChiSquared: ContinuousDistribution {
	/// The density at `x`: x^(ν/2 − 1) · e^(−x/2) / (2^(ν/2) · Γ(ν/2)).
	///
	/// Assembled in logs, for the reason ``chiSquaredPDF(x:df:)`` gives: the denominator
	/// overflows a `Double` around ν = 400 while the density it belongs to is an ordinary
	/// number near 0.02.
	///
	/// Written here rather than delegating, for the same reason `cdf(_:)` below does not
	/// delegate: the free function throws on a non-positive `ν` and on the unbounded point
	/// at zero, and this method has nowhere to send either. It answers `nan` for the first
	/// and `infinity` for the second, both of which are what the density *is*.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard degreesOfFreedom > 0 else { return T.nan }
		guard x > 0 else {
			// Below two degrees of freedom the density is unbounded at zero; at exactly two
			// it is ½; above, zero.
			if degreesOfFreedom > 2 { return 0 }
			guard degreesOfFreedom == 2 else { return T.infinity }
			return T(1) / T(2)
		}
		let shape: T = degreesOfFreedom / 2
		// At a large shape the three log terms below are of size `shape ln shape`; the saddle-point form is not.
		let halved: T = x / 2
		if let large = logGammaDensityLargeShape(shape: shape, scaled: halved, argument: x) { return T.exp(large) }
		let powerTerm: T = (shape - 1) * T.log(x)
		let rateTerm: T = x / 2
		let afterRate: T = powerTerm - rateTerm
		let scaleTerm: T = shape * T.log(2)
		let afterScale: T = afterRate - scaleTerm
		let logDensity: T = afterScale - T.logGamma(shape)
		return T.exp(logDensity)
	}

	/// P(X ≤ x) = P(ν/2, x/2).
	///
	/// Calls ``regularizedLowerIncompleteGamma(a:x:)`` directly rather than
	/// ``chiSquaredCDF(x:df:)``. The two compute the same thing, but the latter throws
	/// on a non-positive `df` and this method cannot propagate that — so the shorter
	/// route has no error to discard in the first place.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard degreesOfFreedom > 0 else { return T.nan }
		guard x >= 0 else { return 0 }
		let shape: T = degreesOfFreedom / 2
		let half: T = T(1) / T(2)
		let scaled: T = x / 2
		return regularizedLowerIncompleteGamma(a: shape, x: x, scaled: scaled, inverseScale: half)
	}

	/// The value at which the CDF equals `p`: 2·P⁻¹(p, ν/2).
	@inlinable
	public func quantile(_ p: T) -> T {
		return quantileResult(p).saturated
	}

	/// The quantile with the range of `T` made explicit: ``QuantileResult/overflow(sign:)`` where the true value is beyond
	/// the range, ``QuantileResult/underflow`` where it is positive and rounds to zero, a value otherwise.
	/// See ``ContinuousDistribution/quantileResult(_:)``.
	@inlinable
	public func quantileResult(_ p: T) -> QuantileResult<T> {
		return QuantileResult.classify(unsaturatedQuantile(p), p: p, lowerBound: T.zero)
	}

	/// The quantile as computed, before an underflow is raised from zero to the smallest positive number.
	@usableFromInline
	@_specialize(where T == Double)
	internal func unsaturatedQuantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		// The two ends of the support are answered here: the root-finder is defined on the open interval and refuses them with a
		// throw, which `totalizedResult` turns into `nan`. A `p` outside [0, 1] still reaches it and still answers `nan`.
		if p.isZero { return 0 }
		if p.isEqual(to: 1) { return T.infinity }
		let shape: T = degreesOfFreedom / 2
		return totalizedResult {
			try scaledInverseGammaQuantile(p: p, shape: shape, scale: T(2))
		}
	}

	// Keeps its own `next(using:)`: a sum of ν squared normals, so 2ν uniforms.
}
