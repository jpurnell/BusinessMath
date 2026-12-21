//
//  DistributionRayleigh.swift
//  BusinessMath
//
//  Created by Justin Purnell on 8/25/25.
//

import Foundation
import Numerics

/// Generates a random value from a Rayleigh distribution with the specified scale.
///
/// The Rayleigh distribution is a continuous probability distribution for non-negative-valued random variables.
///
/// ## Distribution properties
///
/// - **Domain**: x ≥ 0
/// - **Mean**: σ√(π/2) ≈ 1.2533σ
/// - **Variance**: (4−π)/2·σ² ≈ 0.4292σ²
/// - **Mode**: σ
/// - **Median**: σ√(2 ln 2) ≈ 1.1774σ
///
/// - Parameter scale: The scale parameter σ (σ > 0). This is *not* the mean; the mean
///   is `σ√(π/2)`. To sample a Rayleigh with a target mean `m`, pass
///   `scale: m / (π/2).squareRoot()`, i.e. `m / 1.2533141373155003`.
/// - Parameter u: The probability at which to evaluate the quantile, in `[0, 1]`. Not a
///   stream seed — see ``distributionRayleigh(scale:seed:)`` for that.
/// - Returns: A random value sampled from the Rayleigh(σ) distribution.
///
/// - Note: A Rayleigh variate is the *radius* of the Box-Muller transform, so this
///   is ``boxMullerRadius(_:)`` scaled by `scale`. Routing through the shared radius
///   rather than the shared pair matters: the pair would consume a second uniform
///   and compute a sine and a cosine only to discard them.
///
/// - Note: This parameter was called `mean:` and documented as the mean until the
///   arithmetic was checked against it. It never was: `σ · boxMullerRadius()` has mean
///   `σ√(π/2)`, so a caller asking for a mean of 2 measured 2.5039 over 400,000 draws —
///   a 25.2% overshoot. Two repairs were available, and both break callers. Dividing by
///   √(π/2) would have kept the label and changed every existing caller's numbers
///   *silently*, since the code would still compile. Renaming changes no number and
///   fails the build instead, which is the break that gets looked at. It also puts
///   Rayleigh where it belongs in this library's naming: the scale families —
///   ``distributionWeibull(shape:scale:seed:)``, of which Rayleigh is the k = 2 case,
///   and ``distributionPareto(scale:shape:seed:)`` — take `scale:`, while `mean:`
///   is reserved for the location families where the parameter genuinely is the mean
///   (``distributionNormal(mean:stdDev:_:_:)``, ``distributionLogistic(_:_:seed:)``).
///   Rayleigh has no location parameter at all. The package's own Rayleigh tests had
///   already reached this conclusion on their own — they name the argument `scale` and
///   `σ` and assert `mean ≈ σ√(π/2)` — so only the label and the prose were wrong.
public func distributionRayleigh<T: Real>(scale: T, quantileAt u: Double) -> T {
    // Validate parameters - return NaN for invalid inputs
    guard scale > T(0), !scale.isNaN, scale.isFinite else { return T.nan }

    // Two things this used to do for itself and no longer needs to.
    //
    // It ran the seed through `distributionUniform`, which quantizes to multiples
    // of 1e-7. That is what made the `log(0)` pole a real event rather than a
    // vanishing one: every seed below 1e-7 — one draw in ten million — landed on
    // exactly zero and returned `+infinity`. Seeds now reach the transform at full
    // precision, so a seed of 1e-9 is the legitimate 6.07-sigma radius it should
    // always have been, and only an exact zero is degenerate.
    //
    // And it folded the uniform as `1 - u`, which was the right guard for a
    // quantized [0, 1] with a fat atom at the bottom. With the quantization gone
    // the shared rule applies instead: only the single point `u = 0` moves, to 1,
    // which is a set of measure zero mapped onto another. The seeded *values*
    // change because a seed now indexes the distribution the other way round; the
    // distribution itself is identical.
    // σ·√(−2 ln(1 − u)), which is exactly ``DistributionRayleigh/quantile(_:)``.
    //
    // The transform underneath consumes its uniform as the radius driver, so it *decreases*
    // in that uniform — `boxMullerRadius(u)` is σ·√(−2 ln u). That is the right shape for a
    // Box–Muller radius and the wrong shape for a parameter named `quantileAt`, where every
    // other family increases and the type's own `quantile(_:)` increases too. Folding once
    // here makes one identity true across the whole API:
    //
    //     distributionRayleigh(scale: s, quantileAt: p) == DistributionRayleigh(scale: s).quantile(p)
    //
    // and the fold costs nothing distributionally, since `u` and `1 − u` are both uniform.
    //
    // `log(onePlus:)` rather than `log(1 - u)`: for small `u` the subtraction rounds its
    // argument to 1 and the logarithm to zero, which is the whole lower tail.
    let uniform: T = realValue(of: u)
	let negativeLog: T = -T.log(onePlus: -uniform)
    let doubled: T = T(2) * negativeLog
    return scale * T.sqrt(doubled)
}

/// A type that represents a Rayleigh distribution.
///
/// The Rayleigh distribution is a continuous probability distribution for non-negative-valued random variables.
/// It is often used to model the magnitude of a two-dimensional vector whose components are uncorrelated, normally distributed with equal variance, and zero mean.
///
/// The parameter is the scale σ, not the mean; the mean is `σ√(π/2)`. See
/// ``distributionRayleigh(scale:seed:)`` for the conversion and for why the parameter
/// was renamed.
public struct DistributionRayleigh<T: Real & Sendable>: DistributionRandom, Sendable {
    /// The scale parameter σ of the Rayleigh distribution. The mean is `σ√(π/2)`.
    @usableFromInline let scale: T

    /// Creates a new instance of `DistributionRayleigh` with the specified scale.
    ///
    /// - Parameter scale: The scale parameter σ (σ > 0). Not the mean — for a target
    ///   mean `m`, pass `m / 1.2533141373155003`.
    @inlinable
    public init(scale: T) {
        self.scale = scale
    }

    /// Generates a random value from the Rayleigh distribution.
    ///
    /// - Returns: A random value sampled from the Rayleigh distribution.
    @inlinable
    public func random() -> T {
        return distributionRayleigh(scale: scale)
    }
    
    /// Generates the next random value from the Rayleigh distribution.
    ///
    /// - Returns: The next random value sampled from the Rayleigh distribution.
    @inlinable
    public func next() -> T {
        return random()
    }
}

extension DistributionRayleigh: SeedableDistribution {
    /// Generates the next random value, drawing the uniform seed from `generator`.
    ///
    /// Follows the same probability law as ``next()``; a seeded generator makes the
    /// stream fully reproducible.
    ///
    /// - Parameter generator: The random source for the uniform draw.
    /// - Returns: A random value sampled from the Rayleigh distribution
    @inlinable
    public func next<G: RandomNumberGenerator>(using generator: inout G) -> T {
        // Straight to the shared radius rather than through the seed form: the
        // generator path draws `1 - Double.random(in: 0..<1)`, which is exact on
        // (0, 1] and never has to remap anything.
        return scale * boxMullerRadius(using: &generator)
    }
}


extension DistributionRayleigh: ContinuousDistribution {
    /// The density: (x/σ²)·e^(−x²/(2σ²)) on x ≥ 0, and zero below.
    ///
    /// - Parameter x: Any finite value.
    /// - Returns: The density, zero outside the support.
    @inlinable
    public func pdf(_ x: T) -> T {
        guard x.isFinite else { return 0 }
        guard scale > 0 else { return T.nan }
        guard x >= 0 else { return 0 }
        let ratio: T = x / scale
        let density: T = ratio / scale
        let negated: T = -ratio
        let squared: T = negated * ratio
        let exponent: T = squared / 2
        let product: T = density * T.exp(exponent)
        // `x / scale / scale` overflows to infinity while the exponential underflows to zero, and their product is
        // `infinity * 0 = nan` where the density is 0 (x = 1.7e308, scale 0.001): formed in logarithms then.
        guard product.isNaN else { return product }
        let logX: T = T.log(x)
        let logScale: T = T.log(scale)
        let logDensity: T = logX - 2 * logScale + exponent
        return T.exp(logDensity)
    }

    /// P(X ≤ x) = 1 − exp(−x² / 2σ²).
    @inlinable
    public func cdf(_ x: T) -> T {
        guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
        guard scale > 0 else { return T.nan }
        guard x > 0 else { return 0 }
        let ratio: T = x / scale
        let squared: T = ratio * ratio
        let exponent: T = squared / 2
        // expMinusOne, not `1 - exp`: see ``exponentialCDF(_:λ:)``.
        return -T.expMinusOne(-exponent)
    }

    /// The value at which the CDF equals `p`: σ·√(−2 ln(1 − p)).
    @inlinable
    public func quantile(_ p: T) -> T {
        guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
        guard scale > 0 else { return T.nan }
        guard p < 1 else { return T.infinity }
        // log(onePlus: -p), not log(1 - p): for small p the subtraction rounds the
        // argument to 1 and the log to zero.
        let negativeLog = -T.log(onePlus: -p)
        return scale * (2 * negativeLog).squareRoot()
    }
}


// MARK: - Seeded and generator-driven draws

/// A draw from the Rayleigh distribution, reproducible from `seed`.
///
/// The sampler, as distinct from ``distributionRayleigh(scale:quantileAt:)``, which is the quantile function and
/// evaluates it at a point you supply. This one chooses the point.
///
/// `seed:` means the same thing here as on every other sampler in this library — a `UInt64`
/// naming a stream, not a uniform in `(0, 1)`. It used to mean the second, which put the
/// inverse-transform families in a different seeding regime from the rejection-based ones and
/// left `seed:` meaning two different things across one API.
///
/// - Parameters:
///   - scale: The scale parameter.
///   - seed: The stream to draw from, or `nil` to draw unseeded.
/// - Returns: A value distributed as Rayleigh.
public func distributionRayleigh<T: Real>(scale: T, seed: UInt64? = nil) -> T {
	if let seed {
		var generator = DeterministicRNG(seed: seed)
		return distributionRayleigh(scale: scale, using: &generator)
	}
	var generator = SystemRandomNumberGenerator() // stochastic:exempt — the documented unseeded path; pass `seed:` for reproducibility
	return distributionRayleigh(scale: scale, using: &generator)
}

/// A draw from the Rayleigh distribution, taking its uniform from `generator`.
///
/// All randomness comes from the caller's generator, so the caller owns reproducibility and can
/// interleave this draw with others on one stream.
///
/// The uniform is drawn on the **open** interval. This family's quantile takes a logarithm or a
/// reciprocal, so an endpoint would turn a legal uniform into a non-finite variate — rarely
/// enough to survive testing and often enough to reach production.
///
/// - Parameters:
///   - scale: The scale parameter.
///   - generator: The random source. Advanced by exactly one draw.
/// - Returns: A value distributed as Rayleigh.
public func distributionRayleigh<T: Real, G: RandomNumberGenerator>(scale: T, using generator: inout G) -> T {
	let u: Double = openUnitUniform(Double.self, using: &generator)
	return distributionRayleigh(scale: scale, quantileAt: u)
}
