//
//  distributionHeavyTailed.swift
//  BusinessMath
//

import Foundation
import Numerics

// MARK: - Cauchy

/// A Cauchy distribution: symmetric, and so heavy-tailed that it has **no mean**.
///
/// Not a pathological curiosity — it is the ratio of two independent standard normals,
/// and it is what a t-distribution becomes at one degree of freedom. Its tails are heavy
/// enough that the sample mean of `n` draws is itself Cauchy with the same scale, so
/// averaging does not converge and the law of large numbers does not apply. Any code
/// that computes a mean from Cauchy draws is computing noise.
///
/// Binds Risk Solver's `PsiCauchy(loc, lambda)`.
///
/// ```
/// F(x) = 1/2 + arctan((x − loc)/λ)/π
/// Q(u) = loc + λ·tan(π·(u − 1/2))
/// ```
///
/// ## The first argument is the location
///
/// Frontline's prose contradicts its own signature about whether argument one is the
/// location or the scale. The work list resolves it the way it resolves the same clash
/// in ``DistributionLaplace``: **the signature is authoritative**, so `loc` is the
/// location and `lambda` the scale, matching `scipy.stats.cauchy(loc:scale:)`.
public struct DistributionCauchy<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The median and mode. Not the mean — a Cauchy has none.
	public let location: T

	/// The half-width at half-maximum, Frontline's `lambda`. Positive.
	public let scale: T

	/// `1/scale`, formed beside the guard proving it non-zero.
	@usableFromInline let inverseScale: T

	/// `1/π`, formed once in the initialiser from `T.pi`.
	///
	/// The guard in the initialiser is not ceremony even though `T.pi` is a constant: it is where
	/// the invariant behind every use is stated, and it makes the division total rather than
	/// resting on a fact recorded only in a comment.
	@usableFromInline let inversePi: T

	/// Creates a Cauchy distribution.
	///
	/// - Parameters:
	///   - location: The median.
	///   - scale: The half-width at half-maximum, positive and finite.
	/// - Returns: `nil` if `scale` is not positive and finite, or `location` not finite.
	@inlinable
	public init?(location: T, scale: T) {
		guard location.isFinite, scale > 0, scale.isFinite else { return nil }
		let halfTurn: T = T.pi
		guard halfTurn > 0 else { return nil }
		self.location = location
		self.scale = scale
		self.inverseScale = 1 / scale
		self.inversePi = 1 / halfTurn
	}

	/// The density: 1 / (πγ(1 + z²)), for z = (x − x₀)/γ.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, strictly positive everywhere.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard scale > 0 else { return T.nan }
		let z: T = (x - location) * inverseScale
		// π(1 + z²) never reaches zero, but the floor is named rather than argued from the
		// algebra — the reader checking for a division by zero should not have to derive it.
		let zSquared: T = z * z
		let spread: T = 1 + zSquared
		let denominator: T = T.pi * spread
		guard denominator > 0 else { return 0 }
		return inverseScale / denominator
	}

	/// P(X ≤ x).
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		let standardised: T = (x - location) * inverseScale
		let negativeOne: T = -1
		if standardised < negativeOne {
			// `1/2 + atan(z)/pi` is `1/2 - (pi/2 - atan(1/|z|))/pi` for `z` below minus one, a difference of two numbers
			// near one half that is a probability of 1e-25 far out: it kept nine digits of thirty-four. The angle's
			// complement, `atan(1/|z|)`, is the small quantity itself.
			let reciprocal: T = -1 / standardised
			let tailAngle: T = T.atan(reciprocal)
			return tailAngle * inversePi
		}
		let angle: T = T.atan(standardised)
		let scaledAngle: T = angle * inversePi
		let half: T = T(1) / T(2)
		return half + scaledAngle
	}

	/// The value at which the CDF equals `p`.
	///
	/// ## Why not `tan(π(p − ½))`
	///
	/// That is the textbook form, and it loses accuracy in exactly the place a
	/// heavy-tailed distribution is read. For `p = 1e-8` the argument sits a hair from
	/// `−π/2`, where `tan` is near-vertical, so a one-ulp error in the angle becomes a
	/// large relative error in the result — measured against SciPy it was 1.7e-9, small
	/// in absolute terms and wrong in the digits that matter for a tail quantile.
	///
	/// The cotangent identity `tan(π(u − ½)) = −1/tan(πu)` avoids it. For small `u`,
	/// `tan(πu)` is close to `πu` and computed accurately, and its reciprocal is stable.
	/// The upper tail mirrors through `1 − u`. Near the median `tan(πu)` is large, so
	/// the quotient is a small, accurate correction to `location` rather than a
	/// difference of two big numbers.
	///
	/// - Parameter p: A probability in (0, 1); the endpoints are infinite.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return -.infinity }
		guard p < 1 else { return .infinity }
		// The median, where both branches would divide by an effectively infinite
		// tangent. The distribution is symmetric, so the answer is the location. The
		// comparison is a deliberate IEEE one: 0.5 is exact in binary and the caller
		// either passed it or did not.
		let half: T = T(1) / T(2)
		guard !p.isEqual(to: half) else { return location }

		if p < half {
			let lowerAngle: T = T.pi * p
			let tangent: T = T.tan(lowerAngle)
			guard tangent != 0 else { return -.infinity }
			return location - scale / tangent
		}
		let complement: T = 1 - p
		let upperAngle: T = T.pi * complement
		let tangent: T = T.tan(upperAngle)
		guard tangent != 0 else { return .infinity }
		return location + scale / tangent
	}
}

// MARK: - Laplace

/// A Laplace distribution: two exponential tails back to back, meeting in a peak.
///
/// Sharper at the centre and heavier in the tails than a normal of the same variance,
/// which is why it turns up wherever errors are usually small but occasionally large —
/// and why minimising absolute error, rather than squared error, is the maximum
/// likelihood fit for it.
///
/// Binds Risk Solver's `PsiLaplace(loc, beta)`.
///
/// ```
/// F(x) = ½·exp((x − loc)/β)          for x ≤ loc
/// F(x) = 1 − ½·exp(−(x − loc)/β)     for x > loc
/// Q(u) = loc + β·ln(2u)              for u < ½
/// Q(u) = loc − β·ln(2(1 − u))        for u ≥ ½
/// ```
///
/// ## The first argument is the location
///
/// The same prose-versus-signature clash as ``DistributionCauchy``, which the work list
/// notes runs "in reverse" between the two. Resolved the same way and for the same
/// reason: the signature is authoritative, so this matches
/// `scipy.stats.laplace(loc:scale:)`.
public struct DistributionLaplace<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The mean, median and mode, which coincide.
	public let location: T

	/// The scale, Frontline's `beta`. Positive. The variance is `2β²`.
	public let scale: T

	/// `1/scale`, formed beside the guard proving it non-zero.
	@usableFromInline let inverseScale: T

	/// Creates a Laplace distribution.
	///
	/// - Parameters:
	///   - location: The centre.
	///   - scale: The scale, positive and finite.
	/// - Returns: `nil` if `scale` is not positive and finite, or `location` not finite.
	@inlinable
	public init?(location: T, scale: T) {
		guard location.isFinite, scale > 0, scale.isFinite else { return nil }
		self.location = location
		self.scale = scale
		self.inverseScale = 1 / scale
	}

	/// The density: e^(−|x − μ|/b) / 2b.
	///
	/// Symmetric about the location, and the only continuous density here with a corner: its
	/// derivative jumps at `x = μ`, which is a fact about the distribution rather than a
	/// numerical artefact, and the reason a central-difference check of the CDF is taken
	/// slightly off the peak.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, strictly positive everywhere.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard scale > 0 else { return T.nan }
		let distance: T = Swift.abs(x - location)
		let exponent: T = -distance * inverseScale
		let half: T = T(1) / T(2)
		let weight: T = half * inverseScale
		return weight * T.exp(exponent)
	}

	/// P(X ≤ x).
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		let standardised: T = (x - location) * inverseScale
		let half: T = T(1) / T(2)
		if standardised <= 0 {
			let lowerTail: T = half * T.exp(standardised)
			return lowerTail
		}
		let upperTail: T = half * T.exp(-standardised)
		return 1 - upperTail
	}

	/// The value at which the CDF equals `p`.
	///
	/// - Parameter p: A probability in (0, 1); the endpoints are infinite.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return -.infinity }
		guard p < 1 else { return .infinity }
		let half: T = T(1) / T(2)
		if p < half {
			let logTerm: T = T.log(2 * p)
			return location + scale * logTerm
		}
		// `log1p` rather than `log(1 - p)`: for p close to one the subtraction throws
		// away the significant digits, and the upper tail is the half being computed.
		let logComplement: T = T.log(2) + T.log(onePlus: -p)
		return location - scale * logComplement
	}
}

// MARK: - Lévy

/// A Lévy distribution: one-sided, and so heavy-tailed that its **mean is infinite**.
///
/// The stable distribution with α = ½ and β = 1, and the hitting-time law for Brownian
/// motion reaching a fixed level. Its tail decays as `x^(−3/2)`, slowly enough that no
/// moment exists, so a simulation that averages Lévy draws produces a number that grows
/// with the sample size rather than converging to anything.
///
/// Binds Risk Solver's `PsiLevy(loc, scale)`.
///
/// ```
/// F(x) = erfc(√(scale / (2·(x − loc))))     for x > loc
/// Q(u) = loc + scale / Φ⁻¹(1 − u/2)²
/// ```
///
/// where `Φ⁻¹` is the standard normal quantile.
public struct DistributionLevy<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The lower bound of the support; the distribution has no mass at or below it.
	public let location: T

	/// The scale. Positive.
	public let scale: T

	/// Creates a Lévy distribution.
	///
	/// - Parameters:
	///   - location: The lower bound of the support.
	///   - scale: The scale, positive and finite.
	/// - Returns: `nil` if `scale` is not positive and finite, or `location` not finite.
	@inlinable
	public init?(location: T, scale: T) {
		guard location.isFinite, scale > 0, scale.isFinite else { return nil }
		self.location = location
		self.scale = scale
	}

	/// The density: √(c/2π) · e^(−c/(2(x−μ))) / (x−μ)^(3/2) on x > μ, and zero at or below.
	///
	/// The heaviest tail in this file: the Lévy has no finite mean, so a sample average of
	/// draws from it does not converge and a density plot is the only honest summary.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard scale > 0 else { return T.nan }
		let displacement: T = x - location
		guard displacement > 0 else { return 0 }
		let twoPi: T = 2 * T.pi
		let twiceDisplacement: T = 2 * displacement
		guard twiceDisplacement > 0 else { return 0 }
		// A difference of logs rather than the log of a ratio: no constant divisor to
		// justify, and the two terms stay the same size.
		let logScale: T = T.log(scale)
		let logTwoPi: T = T.log(twoPi)
		let half: T = T(1) / T(2)
		let halfNormaliser: T = half * (logScale - logTwoPi)
		let decay: T = scale / twiceDisplacement
		let afterDecay: T = halfNormaliser - decay
		let threeHalves: T = T(3) / T(2)
		let powerTerm: T = threeHalves * T.log(displacement)
		let logDensity: T = afterDecay - powerTerm
		return T.exp(logDensity)
	}

	/// P(X ≤ x), zero at or below `location`.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > location else { return 0 }
		let doubledDisplacement: T = 2 * (x - location)
		guard doubledDisplacement > 0 else { return 0 }
		let ratio: T = scale / doubledDisplacement
		return T.erfc(ratio.squareRoot())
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
		// `Φ⁻¹(1 − p/2)²`, taken as `Φ⁻¹(p/2)²`: the two are equal by symmetry, and `p/2` is exact where `1 − p/2`
		// is not. For `p` below the machine epsilon `1 − p/2` rounds to one, whose normal quantile is infinite, and
		// the quantile came out as `location`; for `p` near one the rounded argument was the whole error.
		let halfProbability: T = p / 2
		let z: T = inverseNormalCDF(p: halfProbability)
		let zSquared: T = z * z
		// Zero only if the normal quantile returned zero, which happens at p = 1 —
		// already handled above. Guarded so the division is total rather than relying
		// on that argument holding.
		guard zSquared > 0 else { return .infinity }
		return location + scale / zSquared
	}
}
