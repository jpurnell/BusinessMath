//
//  distributionF.swift
//  BusinessMath
//
//  Created by Justin Purnell on 10/15/25.
//

import Foundation
import Numerics
#if canImport(OSLog)
import OSLog
#endif

/// Generates a random value from an F-distribution with the specified degrees of freedom.
///
/// The F-distribution is a continuous probability distribution that arises frequently in
/// statistical inference, particularly in the analysis of variance (ANOVA) and in comparing
/// variances of two populations.
///
/// ## Distribution Properties
///
/// - **Domain**: [0, +∞)
/// - **Mean**: df2/(df2-2) for df2 > 2, undefined otherwise
/// - **Variance**: [2×df2²×(df1+df2-2)] / [df1×(df2-2)²×(df2-4)] for df2 > 4
/// - **Mode**: [(df1-2)/df1] × [df2/(df2+2)] for df1 > 2
///
/// ## Key Characteristics
///
/// - Always positive (non-negative)
/// - Right-skewed distribution
/// - As both df1 and df2 increase, approaches normal distribution
/// - Reciprocal relationship: F(df1, df2) ~ 1/F(df2, df1)
///
/// ## Common Use Cases
///
/// - Analysis of Variance (ANOVA)
/// - Comparing variances of two populations
/// - Testing equality of multiple means
/// - Model comparison and regression analysis
/// - Ratio of two chi-squared distributions
///
/// ## Implementation
///
/// This function uses the relationship between F and Chi-squared distributions:
/// F(df1, df2) = (χ²(df1)/df1) / (χ²(df2)/df2)
///
/// - Parameters:
///   - df1: The first degrees of freedom parameter (numerator, df1 > 0)
///   - df2: The second degrees of freedom parameter (denominator, df2 > 0)
///   - seed: Seed for a private ``DeterministicRNG``. The same seed with the same degrees
///     of freedom reproduces the same value exactly. `nil` (the default) draws from system
///     entropy and is non-reproducible by contract — use `seed:` or
///     ``distributionF(df1:df2:using:)`` when reproducibility matters.
/// - Returns: A random value sampled from the F(df1, df2) distribution, or NaN if df1 ≤ 0 or df2 ≤ 0
///
/// ## Example
///
/// ```swift
/// let returns = [0.10, 0.05, -0.15, -0.10, 0.20, 0.05]
/// // Test variance ratio in ANOVA
/// let fStat: Double = distributionF(df1: 5, df2: 20)
/// print("F-statistic: \(fStat)")
///
/// // The same value on every run
/// let reproducible: Double = distributionF(df1: 5, df2: 20, seed: 42)
///
/// // Invalid degrees of freedom returns NaN
/// let invalid: Double = distributionF(df1: 0, df2: 10)
/// print(invalid.isNaN)  // true
/// ```
@available(macOS 11.0, *)
public func distributionF<T: Real>(df1: Int, df2: Int, seed: UInt64? = nil) -> T {
	if let seed {
		var generator = DeterministicRNG(seed: seed)
		return distributionF(df1: df1, df2: df2, using: &generator)
	}
	var generator = SystemRandomNumberGenerator() // stochastic:exempt — the documented unseeded path; pass `seed:` for reproducibility
	return distributionF(df1: df1, df2: df2, using: &generator)
}

/// Generates an F variate, drawing every uniform from `generator`.
///
/// The generator-parameterized form of ``distributionF(df1:df2:seed:)``, following the
/// same convention as ``SeedableDistribution/next(using:)``: all randomness comes from the
/// caller's generator, so the caller owns reproducibility and can interleave this draw
/// with others on a single stream.
///
/// The two chi-squared variates are drawn in sequence from the one stream. The array form
/// this replaced split a fixed `[Double]` down the middle and handed half to each — so
/// neither chi-squared got a stream it could finish, and at df1 = df2 = 1 the draw
/// silently left the supplied uniforms on 5.5% of calls.
///
/// - Parameters:
///   - df1: The first degrees of freedom parameter (numerator, df1 > 0)
///   - df2: The second degrees of freedom parameter (denominator, df2 > 0)
///   - generator: The random source. Advanced by a data-dependent number of draws.
/// - Returns: A random value sampled from the F(df1, df2) distribution, or NaN if df1 ≤ 0 or df2 ≤ 0
@available(macOS 11.0, *)
public func distributionF<T: Real, G: RandomNumberGenerator>(df1: Int, df2: Int, using generator: inout G) -> T {
	// F-distribution is undefined for df1 ≤ 0 or df2 ≤ 0
	guard df1 > 0, df2 > 0 else {
		return T.nan
	}

	// F(df1, df2) = (χ²(df1)/df1) / (χ²(df2)/df2)
	// where χ²(df) = Gamma(df/2, 2)

	let dfOne = T(df1)
	let dfTwo = T(df2)

	let chi1: T = distributionChiSquared(degreesOfFreedom: df1, using: &generator)
	let chi2: T = distributionChiSquared(degreesOfFreedom: df2, using: &generator)

	// F = (χ²₁/df1) / (χ²₂/df2)
	let numerator = chi1 / dfOne // fp-safety:disable — df1 > 0 guarded above
	let denominator = chi2 / dfTwo // fp-safety:disable — df2 > 0 guarded above

	guard denominator > T(0) else {
		// Degenerate underflow (measure zero for valid df2): mirror the NaN convention
		return T.nan
	}
	return numerator / denominator // fp-safety:disable — guarded by denominator > 0 above
}

/// A type that represents an F-distribution.
///
/// The F-distribution is a continuous probability distribution that arises when comparing
/// variances or in the analysis of variance (ANOVA). It is the ratio of two scaled
/// chi-squared distributions.
///
/// ## Properties
///
/// - **df1**: The first degrees of freedom (numerator, df1 > 0)
/// - **df2**: The second degrees of freedom (denominator, df2 > 0)
/// - **Mean**: df2/(df2-2) for df2 > 2
///
/// ## Distribution Behavior
///
/// - **Small df**: More right-skewed, heavier tails
/// - **Large df**: More symmetric, approaches normal
/// - **df2 ≤ 2**: Mean undefined
/// - **df2 ≤ 4**: Variance undefined
///
/// ## Example
///
/// ```swift
/// // Create a distribution for ANOVA with 5 groups and 20 observations
/// let fDist = DistributionF<Double>(df1: 4, df2: 15)
/// let testStatistic = fDist.random()
/// print("F-statistic: \(testStatistic)")
///
/// // Create a distribution for variance comparison
/// let varianceTest = DistributionF<Double>(df1: 10, df2: 12)
/// let ratio = varianceTest.next()
/// ```
@available(macOS 11.0, *)
public struct DistributionF<T: Real & Sendable>: DistributionRandom, Sendable {
	/// The first degrees of freedom (numerator, df1 > 0)
	@usableFromInline let df1: Int

	/// The second degrees of freedom (denominator, df2 > 0)
	@usableFromInline let df2: Int

	/// Creates a new instance of `DistributionF` with the specified degrees of freedom.
	///
	/// - Parameters:
	///   - df1: The first degrees of freedom (numerator, df1 > 0)
	///   - df2: The second degrees of freedom (denominator, df2 > 0)
	@inlinable
	public init(df1: Int, df2: Int) {
		guard df1 > 0 else {
			preconditionFailure("First degrees of freedom must be positive")
		}
		guard df2 > 0 else {
			preconditionFailure("Second degrees of freedom must be positive")
		}
		self.df1 = df1
		self.df2 = df2
	}

	/// Generates a random value from the F-distribution.
	///
	/// - Returns: A random value sampled from F(df1, df2), always non-negative
	@inlinable
	public func random() -> T {
		return distributionF(df1: df1, df2: df2)
	}

	/// Generates the next random value from the F-distribution.
	///
	/// This is an alias for `random()` to conform to the `DistributionRandom` protocol.
	///
	/// - Returns: The next random value sampled from F(df1, df2), always non-negative
	@inlinable
	public func next() -> T {
		return random()
	}
}

@available(macOS 11.0, *)
extension DistributionF: SeedableDistribution {
	/// Generates the next random value, drawing all randomness from `generator`.
	///
	/// Follows the same probability law as ``next()`` — F = (χ²(df1)/df1) / (χ²(df2)/df2),
	/// with each chi-squared variate built as Gamma(df/2, 2) via Marsaglia-Tsang (the same
	/// construction `distributionChiSquared` uses) — sourcing every uniform draw from
	/// `generator`; a seeded generator makes the stream fully reproducible.
	///
	/// - Parameter generator: The random source for every uniform draw.
	/// - Returns: A random Double sampled from F(df1, df2), always non-negative
	@inlinable
	public func next<G: RandomNumberGenerator>(using generator: inout G) -> T {
		return distributionF(df1: df1, df2: df2, using: &generator)
	}
}


extension DistributionF: ContinuousDistribution {
	/// The density: √((d₁x)^d₁ · d₂^d₂ / (d₁x + d₂)^(d₁+d₂)) / (x·B(d₁/2, d₂/2)).
	///
	/// Assembled in logs, which here is not an optimisation: at even moderate degrees of
	/// freedom `(d₁x)^d₁` overflows a `Double` while the density is an ordinary number, and
	/// the direct expression returns `inf/inf`.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		let n1: T = T(df1)
		let n2: T = T(df2)
		guard n1 > 0, n2 > 0 else { return T.nan }
		guard x > 0 else {
			// Three-way at zero, as everywhere a shape sits under a power of x.
			if n1 > 2 { return 0 }
			return n1.isEqual(to: 2) ? 1 : T.infinity
		}
		let halfN1: T = n1 / 2
		let halfN2: T = n2 / 2
		let halfTotal: T = (n1 + n2) / 2
		// `d1 X / (d1 X + d2)` is beta(d1/2, d2/2) and the density is the beta density times `d1 d2 / (d1 x + d2)²`: at large
		// degrees of freedom that is Loader's form, where the sums below are of size `d ln d`.
		if let large = logFisherDensityExact(df1: n1, df2: n2, x: x, belowThreshold: true) { return T.exp(large) }
		let gammaSum: T = T.logGamma(halfN1) + T.logGamma(halfN2)
		let logBeta: T = gammaSum - T.logGamma(halfTotal)
		let firstTerm: T = halfN1 * T.log(n1)
		let secondTerm: T = halfN2 * T.log(n2)
		let heads: T = firstTerm + secondTerm
		let powerTerm: T = (halfN1 - 1) * T.log(x)
		let afterPower: T = heads + powerTerm
		let mixed: T = n2 + n1 * x
		let tailTerm: T = halfTotal * T.log(mixed)
		let afterTail: T = afterPower - tailTerm
		let logDensity: T = afterTail - logBeta
		return T.exp(logDensity)
	}

	/// P(X ≤ x) for this F distribution.
	///
	/// The support is `[0, ∞)`, so the limits are 0 below zero and 1 at `+infinity`, which is
	/// what ``ContinuousDistribution/cdf(_:)`` promises and what the two guards below supply.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		// Below the support `fCDF` throws ("F-statistic must be non-negative"), so every
		// negative argument — `-1` as much as `-infinity` — came back from `totalizedResult` as
		// `nan` where the answer is 0.
		guard x > 0 else { return 0 }
		// At `+infinity` `fCDF` forms `d₁x / (d₁x + d₂)` = `inf/inf` = `nan` internally, which
		// `regularizedIncompleteBeta`'s `guard x >= 0 && x <= 1` then throws on — so the answer
		// was `nan` at the one point where a CDF is certainly 1.
		//
		// Both are answered here rather than in `fCDF` on purpose. `fCDF` is a *throwing* free
		// function whose callers can act on a bad statistic, and contract §3.6 names its refusal
		// of an infinite one as correct. It is the conformer that owes the limits, because it is
		// the conformer that is documented to be total.
		guard x < T.infinity else { return 1 }
		return totalizedResult { try fCDF(f: x, df1: df1, df2: df2) }
	}

	/// The value at which the CDF equals `p`.
	@inlinable
	public func quantile(_ p: T) -> T {
		return quantileResult(p).saturated
	}

	/// The quantile with the range of `T` made explicit: ``QuantileResult/underflow`` where the true value is positive and rounds
	/// to zero (`p` tiny against `df1 = 1`, where the root goes like `p²`). The upper tail cannot overflow: a representable `p < 1`
	/// leaves `1 - p` at least one unit in the last place, and the root grows only like `(1 - p)^(-2/df2)`.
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
		// The two ends of the support, `[0, infinity)`, are answered here: `fQuantile` is defined on the open interval and throws at
		// them, which `totalizedResult` turned into `nan`. A `p` outside [0, 1] still reaches it and still answers `nan`.
		if p.isZero { return 0 }
		if p.isEqual(to: 1) { return T.infinity }
		return totalizedResult { try fQuantile(p: p, df1: df1, df2: df2) }
	}

	// Keeps its own `next(using:)`: a ratio of two chi-squared variates.
}
