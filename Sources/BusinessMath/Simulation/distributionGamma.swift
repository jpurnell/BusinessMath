//
//  distributionGamma.swift
//  
//
//  Created by Justin Purnell on 5/18/24.
//

import Foundation
import Numerics

// From https://personal.utdallas.edu/~pankaj/3341/SP07/NOTES/lecture_week_8.pdf

/// Generates a random number from a Gamma distribution with shape parameter `r` and rate parameter `λ`.
///
/// The Gamma distribution is a two-parameter family of continuous probability distributions. The parameters are referred to as the shape parameter `r` and the rate parameter `λ`. This function uses the relationship between the Gamma and Exponential distributions to generate a Gamma-distributed random variable.
///
/// - Parameters:
///   - r: The shape parameter of the Gamma distribution, which must be an integer indicating the number of exponential random variables to sum.
///   - λ: The rate parameter (inverse of the scale parameter) of the Gamma distribution.
///   - seed: Seed for a private ``DeterministicRNG``. The same seed with the same `r`
///     and `λ` reproduces the same value exactly. `nil` (the default) draws from system
///     entropy and is non-reproducible by contract — use `seed:` or
///     ``distributionGamma(r:λ:using:)`` when reproducibility matters.
/// - Returns: A random number generated from the Gamma distribution with shape parameter `r` and rate parameter `λ`.
///
/// - Note: The function generates `r` exponential random variables with rate parameter `λ` and returns their sum. This approaches the Gamma distribution using the definition that a Gamma distribution with integer shape parameter `r` can be constructed from the sum of `r` exponential variables.
///
/// - Example:
///   ```swift
///   let shapeParameter: Int = 3
///   let rateParameter: Double = 2.0
///   let randomValue: Double = distributionGamma(r: shapeParameter, λ: rateParameter, seed: 42)
///   // Same value on every run.
///   ```
@inlinable
public func distributionGamma<T: Real>(r: Int, λ: T, seed: UInt64? = nil) -> T {
	if let seed {
		var generator = DeterministicRNG(seed: seed)
		return distributionGamma(r: r, λ: λ, using: &generator)
	}
	var generator = SystemRandomNumberGenerator() // stochastic:exempt — the documented unseeded path; pass `seed:` for reproducibility
	return distributionGamma(r: r, λ: λ, using: &generator)
}

/// Generates a Gamma-distributed value, drawing every uniform from `generator`.
///
/// The generator-parameterized form of ``distributionGamma(r:λ:seed:)``, following the
/// same convention as ``SeedableDistribution/next(using:)``: all randomness comes from
/// the caller's generator, so the caller owns reproducibility and can interleave this
/// draw with others on a single stream.
///
/// - Parameters:
///   - r: The shape parameter — the number of exponential variates to sum (r > 0).
///   - λ: The rate parameter (λ > 0).
///   - generator: The random source. Advanced by exactly `r` draws.
/// - Returns: A Gamma(r, λ) variate, or `NaN` if `r <= 0` or `λ` is not a positive finite value.
@inlinable
public func distributionGamma<T: Real, G: RandomNumberGenerator>(r: Int, λ: T, using generator: inout G) -> T {
	// Validate parameters - return NaN for invalid inputs
	guard r > 0 else { return T.nan }
	guard λ > T(0), !λ.isNaN, λ.isFinite else { return T.nan }

	var sum: T = T(0)
	for _ in 0..<r {
		sum += distributionExponential(λ: λ, using: &generator)
	}
	return sum
}

/// Generates a random value from a Gamma distribution using Marsaglia and Tsang's method.
///
/// This is a more general and efficient implementation that works for any real-valued shape parameter.
/// Uses Marsaglia and Tsang's method for shape >= 1, and shape transformation for shape < 1.
///
/// ## Why there is no array-of-uniforms parameter
///
/// This function used to take `seeds: [Double]?` — a finite array of pre-drawn uniforms
/// consumed by index — and fell through to the system generator the moment the index ran
/// past the end. That cannot be used correctly here even in principle: rejection sampling
/// bounded at 10,000 outer by 1,000 inner iterations means the number of uniforms consumed
/// is data-dependent and unbounded, so no caller can size the array. Measured at shape 0.5,
/// consumption averaged 4.08 uniforms with a maximum of 13 over 20,000 draws. A seed sizes
/// itself.
///
/// - Parameters:
///   - shape: The shape parameter (k > 0)
///   - scale: The scale parameter (θ > 0)
///   - seed: Seed for a private ``DeterministicRNG``. The same seed reproduces the same
///     value exactly, however many rejection iterations the draw happens to need. `nil`
///     (the default) draws from system entropy and is non-reproducible by contract — use
///     `seed:` or ``gammaVariate(shape:scale:using:)`` when reproducibility matters.
/// - Returns: A random value from Gamma(shape, scale)
@inlinable
public func gammaVariate<T: Real>(shape: T, scale: T, seed: UInt64? = nil) -> T {
	if let seed {
		var generator = DeterministicRNG(seed: seed)
		return gammaVariate(shape: shape, scale: scale, using: &generator)
	}
	var generator = SystemRandomNumberGenerator() // stochastic:exempt — the documented unseeded path; pass `seed:` for reproducibility
	return gammaVariate(shape: shape, scale: scale, using: &generator)
}

/// Generates a random value from a Gamma distribution, drawing all randomness from a generator.
///
/// Generator-parameterized variant of ``gammaVariate(shape:scale:seed:)``. It follows
/// the identical probability law — Marsaglia and Tsang's rejection-sampling method for
/// shape ≥ 1, and the shape transformation property for shape < 1 — but sources every
/// uniform draw (including those inside the rejection loop) from `generator`, so a seeded
/// generator such as ``SplitMix64`` reproduces the identical sample stream on every run.
///
/// - Parameters:
///   - shape: The shape parameter (k > 0)
///   - scale: The scale parameter (θ > 0)
///   - generator: The random source for every uniform draw; a seeded generator makes the
///     returned stream fully reproducible.
/// - Returns: A random value from Gamma(shape, scale)
@inlinable
public func gammaVariate<T: Real, G: RandomNumberGenerator>(shape: T, scale: T, using generator: inout G) -> T {
	guard shape > T(0) && scale > T(0) else {
		preconditionFailure("Gamma shape and scale must be positive")
	}

	// For shape < 1, use the transformation property
	if shape < T(1) {
		let u: T = distributionUniform(min: T(0), max: T(1), openUnitUniform(Double.self, using: &generator))
		let x = gammaVariate(shape: shape + T(1), scale: scale, using: &generator)
		return x * T.pow(u, T(1) / shape) // fp-safety:disable — shape > 0 guarded at function entry
	}

	// Marsaglia and Tsang's method for shape >= 1
	// Acceptance rate is typically >95%, but add safety limit
	let maxIterations = 10000
	let maxInnerIterations = 1000

	let oneThird: T = T(1) / T(3) // fp-safety:disable — constant T(3)
	let d = shape - oneThird
	let c = T(1) / T.sqrt(T(9) * d) // fp-safety:disable — shape >= 1 so d >= 2/3 > 0

	for _ in 0..<maxIterations {
		var x: T
		var v: T

		// Generate v = (1 + c×Z)³ where Z ~ N(0,1)
		var innerIterations = 0
		repeat {
			let u1Seed = openUnitUniform(Double.self, using: &generator)
			let u2Seed = openUnitUniform(Double.self, using: &generator)
			x = distributionNormal(mean: T(0), stdDev: T(1), u1Seed, u2Seed)
			v = T(1) + c * x
			innerIterations += 1
			// Safety: break inner loop if stuck (shouldn't happen with valid parameters)
			if innerIterations >= maxInnerIterations {
				break
			}
		} while v <= T(0)

		// If inner loop exhausted, try outer loop again
		guard v > T(0) else { continue }

		v = v * v * v

		// Generate U ~ Uniform(0,1)
		let u: T = distributionUniform(min: T(0), max: T(1), openUnitUniform(Double.self, using: &generator))

		// Acceptance test
		let x2 = x * x
		let x4 = x2 * x2
		let constant: T = T(331) / T(10000)  // 0.0331
		let threshold1 = T(1) - constant * x4
		if u < threshold1 {
			return d * v * scale
		}

		let logU = T.log(u)
		let logV = T.log(v)
		let half: T = T(1) / T(2)
		let term1 = half * x2
		let term2 = d * (T(1) - v + logV)
		let threshold2 = term1 + term2
		if logU < threshold2 {
			return d * v * scale
		}
	}

	// Fallback: return mean of gamma distribution if rejection sampling exhausted
	// This should never happen with valid parameters
	return shape * scale
}

/// A Gamma distribution generator for producing random values.
///
/// The Gamma distribution is useful for modeling waiting times and is a generalization
/// of the exponential distribution. Common in queuing theory and reliability analysis.
///
/// Generic over the number type: sampling, density, distribution function and quantile all
/// compute in `T`. A bare `DistributionGamma(shape:rate:)` with literal arguments is a
/// `DistributionGamma<Double>`.
public struct DistributionGamma<T: Real & Sendable>: DistributionRandom, Sendable {

	/// The shape, `k`. Any positive real — an integer makes this an Erlang, which is
	/// the special case, not the general one.
	@usableFromInline let shape: T

	/// The rate, `λ`. The scale is its reciprocal.
	@usableFromInline let rate: T

	/// The scale, `θ = 1/λ`.
	@inlinable
	public var scale: T {
		// `rate` is positive by construction in every initialiser.
		guard rate > 0 else { return T.nan }
		return 1 / rate
	}

	/// The shape when it is exactly a positive integer, which is what decides whether
	/// the sampler can take the exact Erlang route.
	@usableFromInline
	var integerShape: Int? {
		guard shape > 0, shape <= 1_000_000 else { return nil }
		// Deliberate exact IEEE comparison: the question is whether this shape *is* a
		// whole number, not whether it is near one. A tolerance here would route a
		// shape of 3.0000001 down the Erlang path and silently fit the wrong family.
		guard shape.isEqual(to: shape.rounded()) else { return nil }
		// A whole number no larger than a million is exact in a `Double`, so the
		// conversion cannot change it, whatever radix `T` has.
		return Int(exactly: approximateDouble(of: shape))
	}

	/// Creates an Erlang — a Gamma whose shape is a whole number.
	///
	/// - Parameters:
	///   - r: Shape parameter (integer number of exponential variables to sum)
	///   - λ: Rate parameter (inverse of scale parameter)
	@inlinable
	public init(r: Int, λ: T) {
		self.shape = T(r)
		self.rate = λ
	}

	/// Creates a Gamma with any positive real shape.
	///
	/// The general case, and the one Risk Solver's `PsiGammaAlt` needs: its shape is
	/// continuous, so the Erlang initialiser above cannot express it. Nothing else
	/// here changes — ``cdf(_:)`` and ``quantile(_:)`` were always computed through
	/// the continuous incomplete gamma and merely had an integer handed to them.
	///
	/// - Parameters:
	///   - shape: `k`, strictly positive.
	///   - rate: `λ`, strictly positive. The scale is `1/λ`.
	/// - Returns: `nil` unless both are positive and finite.
	@inlinable
	public init?(shape: T, rate: T) {
		guard shape > 0, shape.isFinite else { return nil }
		guard rate > 0, rate.isFinite else { return nil }
		self.shape = shape
		self.rate = rate
	}

	/// Creates a Gamma from a shape and a **scale**, the other common convention.
	///
	/// Offered separately rather than as a flag because the two parameterisations are
	/// reciprocals of one another: a caller who passes a scale where a rate is wanted
	/// gets a distribution that is wrong by a factor of `θ²` and looks entirely
	/// plausible. Two names cannot be confused the way one name and a Boolean can.
	///
	/// - Parameters:
	///   - shape: `k`, strictly positive.
	///   - scale: `θ`, strictly positive.
	/// - Returns: `nil` unless both are positive and finite.
	@inlinable
	public init?(shape: T, scale: T) {
		guard scale > 0, scale.isFinite else { return nil }
		let derivedRate: T = 1 / scale
		self.init(shape: shape, rate: derivedRate)
	}

	/// Generates a random value from the Gamma distribution.
	/// - Returns: A random value from the Gamma distribution
	@inlinable
	public func random() -> T {
		guard let whole = integerShape else {
			return gammaVariate(shape: shape, scale: scale)
		}
		return distributionGamma(r: whole, λ: rate)
	}

	/// Generates the next random value from the Gamma distribution.
	/// - Returns: A random value from the Gamma distribution
	@inlinable
	public func next() -> T {
		return random()
	}
}

extension DistributionGamma: SeedableDistribution {
	/// Generates the next random value, drawing all exponential-summation uniforms from `generator`.
	///
	/// Follows the same probability law as ``next()`` — a Gamma(r, λ) variate built as the sum
	/// of `r` exponential variates with rate `λ` — sourcing every uniform draw from `generator`;
	/// a seeded generator makes the stream fully reproducible.
	///
	/// - Parameter generator: The random source for the `r` uniform draws.
	/// - Returns: A random value from the Gamma distribution with configured shape and rate, or NaN for invalid parameters
	@inlinable
	public func next<G: RandomNumberGenerator>(using generator: inout G) -> T {
		// Whole shapes keep the exponential-summation route. That is not compatibility
		// theatre: summing `k` exponentials is the exact construction of an Erlang, it
		// consumes exactly `k` uniforms where Marsaglia–Tsang consumes an unbounded
		// data-dependent number, and `SeededStreamRegressionTests` pins the stream it
		// produces. Rejection sampling is what a fractional shape needs, not what an
		// integer one should be switched to.
		guard let whole = integerShape else {
			return gammaVariate(shape: shape, scale: scale, using: &generator)
		}
		return distributionGamma(r: whole, λ: rate, using: &generator)
	}
}

extension DistributionGamma: ContinuousDistribution {
	/// The density: x^(k−1)·e^(−x/θ) / (Γ(k)·θ^k) on x > 0, and zero below.
	///
	/// Assembled in logs — `Γ(k)·θ^k` overflows long before the density does — and
	/// three-way at zero: unbounded below a shape of one, exactly 1/θ at one, zero above.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard rate > 0, shape > 0 else { return T.nan }
		let theta: T = scale
		guard x > 0 else {
			if shape > 1 { return 0 }
			return shape == 1 ? 1 / theta : T.infinity
		}
		// Subtracted left to right, as the `Double` version always was, so a `Double`
		// gamma returns the same bits it did before the type was generic.
		let scaledX: T = x / theta
		if let large = logGammaDensityLargeShape(shape: shape, scaled: scaledX, argument: x) { return T.exp(large) }
		let logX: T = T.log(x)
		let powerTerm: T = (shape - 1) * logX
		let afterRate: T = powerTerm - x / theta
		let afterGamma: T = afterRate - T.logGamma(shape)
		let logDensity: T = afterGamma - shape * T.log(theta)
		return T.exp(logDensity)
	}

	/// P(X ≤ x) for Gamma(shape `r`, **rate** `λ`).
	///
	/// This type is rate-parameterised, so the scale handed to
	/// ``gammaCDF(_:shape:scale:)`` is `1/λ`.
	@_specialize(exported: true, where T == Double)
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard rate > 0 else { return T.nan }
		return gammaCDF(x, shape: shape, scale: scale)
	}

	/// The value at which the CDF equals `p`.
	///
	/// Root-found, through ``inverseRegularizedLowerIncompleteGamma(p:a:)``, so it is
	/// held to a relative rather than absolute tolerance in the conformance battery.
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
		guard rate > 0 else { return T.nan }
		// The two ends of the support are answered here: the root-finder is defined on the open interval and refuses them with a
		// throw, which `totalizedResult` turns into `nan`. A `p` outside [0, 1] still reaches it and still answers `nan`.
		if p.isZero { return 0 }
		if p.isEqual(to: 1) { return T.infinity }
		return totalizedResult { try gammaQuantile(p: p, shape: shape, scale: scale) }
	}

	// Keeps its own `next(using:)`: Marsaglia–Tsang rejection, which draws an
	// unbounded number of uniforms. `SeededStreamRegressionTests` pins the stream.
	//
	// That makes this distribution ineligible for nothing — quasi-random sampling
	// reads `quantile(_:)`, which is a one-uniform inverse transform by construction.
}
