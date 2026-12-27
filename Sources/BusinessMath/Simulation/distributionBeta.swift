//
//  distributionBeta.swift
//  BusinessMath
//
//  Created by Justin Purnell on 10/15/25.
//

import Foundation
import Numerics

/// Generates a random value from a Beta distribution with the specified shape parameters.
///
/// The Beta distribution is a continuous probability distribution defined on the interval [0, 1].
/// It is parameterized by two positive shape parameters, alpha (α) and beta (β), which control
/// the shape of the distribution.
///
/// ## Distribution Properties
///
/// - **Domain**: [0, 1]
/// - **Mean**: α / (α + β)
/// - **Mode**: (α - 1) / (α + β - 2) when α > 1 and β > 1
/// - **Variance**: (α × β) / [(α + β)² × (α + β + 1)]
///
/// ## Common Use Cases
///
/// - Project completion percentages
/// - Market share modeling
/// - Success rates and probabilities
/// - Bayesian analysis (as a conjugate prior for Bernoulli/Binomial distributions)
///
/// ## Implementation
///
/// This function uses the relationship between Beta and Gamma distributions:
/// If X ~ Gamma(α, 1) and Y ~ Gamma(β, 1), then X/(X + Y) ~ Beta(α, β)
///
/// - Parameters:
///   - alpha: The first shape parameter (α > 0)
///   - beta: The second shape parameter (β > 0)
///   - seed: Seed for a private ``DeterministicRNG``. The same seed with the same α and β
///     reproduces the same value exactly. `nil` (the default) draws from system entropy
///     and is non-reproducible by contract — use `seed:` or
///     ``distributionBeta(alpha:beta:using:)`` when reproducibility matters.
/// - Returns: A random value sampled from the Beta(α, β) distribution
///
/// ## Example
///
/// ```swift
/// // Generate project completion percentage (skewed toward completion)
/// let completion: Double = distributionBeta(alpha: 8.0, beta: 2.0)
/// print("Project is \(completion * 100)% complete")
///
/// // The same value on every run
/// let reproducible: Double = distributionBeta(alpha: 8.0, beta: 2.0, seed: 42)
/// ```
@inlinable
public func distributionBeta<T: Real>(alpha: T, beta: T, seed: UInt64? = nil) -> T {
	if let seed {
		var generator = DeterministicRNG(seed: seed)
		return distributionBeta(alpha: alpha, beta: beta, using: &generator)
	}
	var generator = SystemRandomNumberGenerator() // stochastic:exempt — the documented unseeded path; pass `seed:` for reproducibility
	return distributionBeta(alpha: alpha, beta: beta, using: &generator)
}

/// Generates a Beta variate, drawing every uniform from `generator`.
///
/// The generator-parameterized form of ``distributionBeta(alpha:beta:seed:)``, following
/// the same convention as ``SeedableDistribution/next(using:)``: all randomness comes
/// from the caller's generator, so the caller owns reproducibility and can interleave
/// this draw with others on a single stream.
///
/// The two gamma variates are drawn in sequence from the one stream. The array form this
/// replaced split a fixed `[Double]` down the middle and handed half to each — so neither
/// gamma got a stream it could finish, and at α = β = 0.5 the draw silently left the
/// supplied uniforms on 5.1% of calls.
///
/// - Parameters:
///   - alpha: The first shape parameter (α > 0)
///   - beta: The second shape parameter (β > 0)
///   - generator: The random source. Advanced by a data-dependent number of draws.
/// - Returns: A random value sampled from the Beta(α, β) distribution, in [0, 1]
@inlinable
public func distributionBeta<T: Real, G: RandomNumberGenerator>(alpha: T, beta: T, using generator: inout G) -> T {
	// Special case: Beta(1, 1) is Uniform(0, 1)
	if alpha == T(1) && beta == T(1) {
		return distributionUniform(min: T(0), max: T(1), openUnitUniform(Double.self, using: &generator))
	}

	// Below 1, the gamma boost underflows and the ratio becomes 0/0. See the log-space
	// form below, which is the same construction with the arithmetic moved somewhere it
	// stays finite.
	if alpha < T(1) || beta < T(1) {
		return logSpaceBeta(alpha: alpha, beta: beta, using: &generator)
	}

	// Use the Beta-Gamma relationship: X/(X+Y) where X~Gamma(α,1), Y~Gamma(β,1)
	let x = gammaVariate(shape: alpha, scale: T(1), using: &generator)
	let y = gammaVariate(shape: beta, scale: T(1), using: &generator)

	let total = x + y
	guard total > T(0) else {
		// Degenerate underflow (measure zero for valid α, β): fall back to the distribution mean
		return alpha / (alpha + beta) // fp-safety:disable — alpha and beta are positive
	}
	return x / total // fp-safety:disable — guarded by total > 0 above
}

/// The Beta-Gamma ratio evaluated in logs, for shapes small enough to underflow.
///
/// `gammaVariate` reaches a shape below 1 through the boost `Gamma(α) = Gamma(α+1) · U^(1/α)`.
/// The exponent `1/α` is 1000 at α = 0.001, so `pow(u, 1000)` is zero unless `u` is within
/// about 0.7% of 1 — both gammas underflow together and `X/(X+Y)` is 0/0. Measured over
/// 20,000 seeded draws at α = β = 0.001, that happened on **22.375%** of them.
///
/// The guard on that ratio returned the distribution mean, which is a plausible number in the
/// middle of a support whose mass is entirely at its two ends. This library's rule is to fail
/// rather than return a plausible-but-wrong result, and returning `α/(α+β)` for a fifth of all
/// draws does neither.
///
/// In logs the boost is a division instead of a power, and a division of finite quantities
/// stays finite at any shape:
///
/// ```
/// log X = log Gamma(α+1) + log(u)/α
/// X/(X+Y) = 1/(1 + exp(log Y − log X))
/// ```
///
/// The logistic form is what makes this total. As `log Y − log X` grows the exponential
/// saturates to `+infinity` and the quotient goes to zero; as it falls the exponential goes to
/// zero and the quotient goes to one. Both are the right answers, reached without either
/// operand ever underflowing.
@inlinable
func logSpaceBeta<T: Real, G: RandomNumberGenerator>(
	alpha: T,
	beta: T,
	using generator: inout G
) -> T {
	let logX: T = logGammaVariate(shape: alpha, using: &generator)
	let logY: T = logGammaVariate(shape: beta, using: &generator)
	let difference: T = logY - logX

	// Both gammas landing on the same infinity is the one case logs cannot separate. It is
	// measure zero here rather than 22% of draws, and the mean remains the only answer
	// available when the ratio carries no information at all.
	guard !difference.isNaN else {
		return alpha / (alpha + beta) // fp-safety:disable — alpha and beta are positive
	}
	let denominator: T = T(1) + T.exp(difference)
	return T(1) / denominator // fp-safety:disable — exp is non-negative so the sum is at least 1
}

/// `log` of a Gamma(shape, 1) variate, keeping the sub-1 boost in log space.
///
/// At or above 1 this is the logarithm of the ordinary draw. Below 1 it applies
/// `Gamma(α) = Gamma(α+1) · U^(1/α)` as `log Gamma(α+1) + log(u)/α`, which is the identity
/// ``gammaVariate(shape:scale:using:)`` already uses — written so the `pow` that underflows
/// never happens. The boosted shape is at least 1, so the draw itself takes the
/// Marsaglia–Tsang path and cannot underflow.
@inlinable
func logGammaVariate<T: Real, G: RandomNumberGenerator>(
	shape: T,
	using generator: inout G
) -> T {
	guard shape < T(1) else {
		return T.log(gammaVariate(shape: shape, scale: T(1), using: &generator))
	}
	let boosted: T = gammaVariate(shape: shape + T(1), scale: T(1), using: &generator)
	// Open interval: `log(0)` would hand back a negative infinity from a legal uniform.
	let u: T = openUnitUniform(T.self, using: &generator)
	let boost: T = T.log(u) / shape // fp-safety:disable — shape > 0 guarded by the caller
	return T.log(boosted) + boost
}

/// A type that represents a Beta distribution.
///
/// The Beta distribution is a continuous probability distribution defined on [0, 1],
/// parameterized by two positive shape parameters alpha (α) and beta (β).
///
/// ## Properties
///
/// - **alpha**: First shape parameter (α > 0)
/// - **beta**: Second shape parameter (β > 0)
/// - **Mean**: α / (α + β)
///
/// ## Distribution Shapes
///
/// - α = β: Symmetric around 0.5
/// - α > β: Right-skewed (higher values more likely)
/// - α < β: Left-skewed (lower values more likely)
/// - α = β = 1: Uniform distribution
/// - α, β < 1: U-shaped distribution
/// - α, β > 1: Unimodal distribution
///
/// ## Example
///
/// ```swift
/// // Create a distribution for project completion (skewed toward high completion)
/// let completion = DistributionBeta(alpha: 8.0, beta: 2.0)
/// let percentage = completion.random() * 100
/// print("Project is \(percentage)% complete")
///
/// // Create a symmetric distribution
/// let symmetric = DistributionBeta(alpha: 5.0, beta: 5.0)
/// let value = symmetric.next()
/// ```
public struct DistributionBeta<T: Real & Sendable>: DistributionRandom, Sendable {
	/// The first shape parameter (α > 0)
	@usableFromInline let alpha: T

	/// The second shape parameter (β > 0)
	@usableFromInline let beta: T

	/// Creates a new instance of `DistributionBeta` with the specified shape parameters.
	///
	/// - Parameters:
	///   - alpha: The first shape parameter (α > 0)
	///   - beta: The second shape parameter (β > 0)
	@inlinable
	public init(alpha: T, beta: T) {
		guard alpha > 0 else {
			preconditionFailure("Beta distribution alpha parameter must be positive")
		}
		guard beta > 0 else {
			preconditionFailure("Beta distribution beta parameter must be positive")
		}
		self.alpha = alpha
		self.beta = beta
	}

	/// Generates a random value from the Beta distribution.
	///
	/// - Returns: A random value sampled from Beta(α, β), in the range [0, 1]
	@inlinable
	public func random() -> T {
		return distributionBeta(alpha: alpha, beta: beta)
	}

	/// Generates the next random value from the Beta distribution.
	///
	/// This is an alias for `random()` to conform to the `DistributionRandom` protocol.
	///
	/// - Returns: The next random value sampled from Beta(α, β), in the range [0, 1]
	@inlinable
	public func next() -> T {
		return random()
	}
}

extension DistributionBeta: SeedableDistribution {
	/// Generates the next random value, drawing all randomness from `generator`.
	///
	/// Follows the same probability law as ``next()`` — the Beta-Gamma relationship
	/// X/(X+Y) where X ~ Gamma(α, 1) and Y ~ Gamma(β, 1), with Beta(1, 1) reducing to
	/// Uniform(0, 1) — sourcing every uniform draw from `generator`; a seeded generator
	/// makes the stream fully reproducible.
	///
	/// - Parameter generator: The random source for every uniform draw.
	/// - Returns: A random value sampled from Beta(α, β), in the range [0, 1]
	@inlinable
	public func next<G: RandomNumberGenerator>(using generator: inout G) -> T {
		return distributionBeta(alpha: alpha, beta: beta, using: &generator)
	}
}

extension DistributionBeta: ContinuousDistribution {
	/// The density: x^(α−1)(1−x)^(β−1) / B(α, β) on `[0, 1]`, and zero outside.
	///
	/// Assembled in logs — the beta function is a ratio of gammas and overflows long before
	/// the density does — and unbounded at an endpoint when the corresponding shape is below
	/// one, which is a fact about the distribution rather than a boundary convention.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard alpha > 0, beta > 0 else { return T.nan }
		guard x >= 0, x <= 1 else { return 0 }
		if x <= 0 { return alpha < 1 ? T.infinity : (alpha == 1 ? beta : 0) }
		if x >= 1 { return beta < 1 ? T.infinity : (beta == 1 ? alpha : 0) }
		// Each sum is formed in the order the `Double` version always used, so a `Double`
		// beta returns the same bits it did before the type was generic.
		let upperGap: T = 1 - x
		if let large = logBetaDensityExact(a: alpha, b: beta, x: x, complement: upperGap, belowThreshold: true) { return T.exp(large) }
		let gammaSum: T = T.logGamma(alpha) + T.logGamma(beta)
		let logBeta: T = gammaSum - T.logGamma(alpha + beta)
		let leftTerm: T = (alpha - 1) * T.log(x)
		let rightTerm: T = (beta - 1) * T.log(1 - x)
		let combined: T = leftTerm + rightTerm
		let logDensity: T = combined - logBeta
		return T.exp(logDensity)
	}

	/// The density at `x` when the caller knows the distance `1 - x` more accurately than `x` does.
	///
	/// A bounded variable stretched onto `[0, 1]` has its distance to the upper bound as `(max - x)/width`, exact where
	/// `1 - (x - min)/width` rounds a gap of 1e-30 away in 34 digits. Each logarithm is taken at the argument that is
	/// accurate for it.
	///
	/// - Parameters:
	///   - x: The position in `[0, 1]`.
	///   - complement: `1 - x`, to full precision.
	@usableFromInline
	func pdf(_ x: T, complement: T) -> T {
		guard x.isFinite, complement.isFinite else { return 0 }
		guard alpha > 0, beta > 0 else { return T.nan }
		guard x >= 0, complement >= 0 else { return 0 }
		if x <= 0 { return alpha < 1 ? T.infinity : (alpha == 1 ? beta : 0) }
		if complement <= 0 { return beta < 1 ? T.infinity : (beta == 1 ? alpha : 0) }
		if let large = logBetaDensityExact(a: alpha, b: beta, x: x, complement: complement, belowThreshold: true) { return T.exp(large) }
		let half: T = T(1) / T(2)
		let logX: T = x <= half ? T.log(x) : T.log(onePlus: -complement)
		let logComplement: T = complement <= half ? T.log(complement) : T.log(onePlus: -x)
		let gammaSum: T = T.logGamma(alpha) + T.logGamma(beta)
		let logBeta: T = gammaSum - T.logGamma(alpha + beta)
		let leftTerm: T = (alpha - 1) * logX
		let rightTerm: T = (beta - 1) * logComplement
		let combined: T = leftTerm + rightTerm
		let logDensity: T = combined - logBeta
		return T.exp(logDensity)
	}

	/// P(X ≤ x) at an `x` whose distance `1 - x` the caller knows more accurately than `x` itself (see
	/// `pdf(_:complement:)`).
	@usableFromInline
	func cdf(_ x: T, complement: T) -> T {
		guard !x.isNaN, !complement.isNaN else { return T.nan }
		guard x > 0 else { return 0 }
		guard complement > 0 else { return 1 }
		return totalizedResult { try regularizedIncompleteBeta(x: x, complement: complement, a: alpha, b: beta, iterationLimit: nil) }
	}

	/// P(X ≤ x) = I_x(α, β), the regularized incomplete beta.
	///
	/// The support is `[0, 1]`, and the two guards below carry the whole of the rest of
	/// ``ContinuousDistribution/cdf(_:)``'s contract: 0 below the support, 1 above it, and the
	/// same two answers at `-infinity` and `+infinity`, which are ordered points on the line
	/// and not contamination (contract §3.6).
	@_specialize(exported: true, where T == Double)
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		// Outside `[0, 1]` the answer had to be given here, because `regularizedIncompleteBeta`
		// cannot: its `guard x >= 0 && x <= 1` **throws**, `totalizedResult` turns a throw into
		// `nan`, and a caller asking P(X ≤ 1.5) of a Beta was told the probability could not be
		// computed when it is exactly 1. `-infinity` and `+infinity` failed the same guard and
		// answered `nan` too, where the protocol promises 0 and 1.
		//
		// Screening `x <= 0` / `x >= 1` rather than `isFinite` is the point: a finiteness screen
		// gets every assertion about a finite out-of-support argument right and every assertion
		// about an infinity wrong, which is the most likely way to get this backwards.
		// At the endpoints themselves nothing moves — `regularizedIncompleteBeta` already
		// short-circuits `x == 0` to 0 and `x == 1` to 1.
		guard x > 0 else { return 0 }
		guard x < 1 else { return 1 }
		return totalizedResult { try regularizedIncompleteBeta(x: x, a: alpha, b: beta) }
	}

	/// The value at which the CDF equals `p`.
	///
	/// Root-found, through ``inverseRegularizedIncompleteBeta(p:a:b:)``.
	///
	/// The support is `[0, 1]`, so `p` at or below 0 is 0 and `p` at or above 1 is 1, as for every other bounded family here
	/// (this returned `nan` there, with no value to give where the support has an end).
	@_specialize(exported: true, where T == Double)
	public func quantile(_ p: T) -> T {
		return quantileResult(p).saturated
	}

	/// The quantile with the range of `T` made explicit: ``QuantileResult/overflow(sign:)`` where the true value is beyond
	/// the range, ``QuantileResult/underflow`` where it is positive and rounds to zero, a value otherwise.
	/// See ``ContinuousDistribution/quantileResult(_:)``.
	@_specialize(where T == Double)
	public func quantileResult(_ p: T) -> QuantileResult<T> {
		return QuantileResult.classify(unsaturatedQuantile(p), p: p, lowerBound: T.zero)
	}

	/// The quantile as computed, before an underflow is raised from zero to the smallest positive number.
	internal func unsaturatedQuantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return 0 }
		guard p < 1 else { return 1 }
		return totalizedResult { try inverseRegularizedIncompleteBeta(p: p, a: alpha, b: beta) }
	}

	// Keeps its own `next(using:)`: a ratio of two gamma variates, each of which is
	// itself rejection-sampled.
}
