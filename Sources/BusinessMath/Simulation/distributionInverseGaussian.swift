//
//  distributionInverseGaussian.swift
//  BusinessMath
//

import Foundation
import Numerics

/// An inverse Gaussian distribution: the first time Brownian motion with drift reaches a
/// fixed level.
///
/// "Inverse" refers to the relationship, not to a reciprocal — a normal describes how far
/// a process has travelled in a fixed *time*, and this describes how much *time* it takes
/// to travel a fixed distance. That makes it the natural law for a duration driven by an
/// accumulating process: time to failure, time to a sales target, time to a threshold.
///
/// Binds Risk Solver's `PsiInvNormal(mu, lambda)`.
///
/// ## SciPy's first argument is the ratio, not the mean
///
/// `scipy.stats.invgauss` is parameterised as `invgauss(mu/lambda, scale: lambda)` — its
/// first argument is the **ratio** `μ/λ`, and the mean is recovered as `mu × scale`.
/// Passing Frontline's `mu` straight into it produces a different distribution, one
/// whose mean is `μ·λ` rather than `μ`. The work list flags this row as needing explicit
/// conversion; the conversion lives in the fixture generator and this type takes `mu`
/// and `lambda` as Frontline states them.
///
/// ```
/// F(x) = Φ(√(λ/x)·(x/μ − 1)) + exp(2λ/μ)·Φ(−√(λ/x)·(x/μ + 1))
/// ```
///
/// ## The quantile has no closed form
///
/// There is no elementary inverse of that CDF, so ``quantile(_:)`` bisects. The CDF is
/// strictly increasing on the support, which makes bisection unconditionally
/// convergent — Newton would be faster but can leave the support on a bad step, and a
/// quantile that occasionally returns a negative duration is worse than one that takes
/// a few more iterations. The step count is derived from the numeric type rather than
/// chosen, so it reaches full precision for whatever `T` is in use.
public struct DistributionInverseGaussian<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The mean, Frontline's `mu`. Positive.
	public let mu: T

	/// The shape, Frontline's `lambda`. Positive — larger values make the distribution
	/// more symmetric and more concentrated.
	public let lambda: T

	@usableFromInline let inverseMu: T

	/// Creates an inverse Gaussian distribution.
	///
	/// - Parameters:
	///   - mu: The mean, positive and finite.
	///   - lambda: The shape, positive and finite.
	/// - Returns: `nil` if either is not positive and finite.
	@inlinable
	public init?(mu: T, lambda: T) {
		guard mu > 0, mu.isFinite, lambda > 0, lambda.isFinite else { return nil }
		self.mu = mu
		self.lambda = lambda
		self.inverseMu = 1 / mu
	}

	/// The density: √(λ/2πx³) · e^(−λ(x−μ)²/(2μ²x)) on x > 0, and zero at or below.
	///
	/// Assembled in logs: `x³` under a root and an exponential of a ratio both reach the ends
	/// of a `Double` well before the density does.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard mu > 0, lambda > 0 else { return T.nan }
		guard x > 0 else { return 0 }
		let displacement: T = x - mu
		let twoPi: T = 2 * T.pi
		let logLambda: T = T.log(lambda)
		let logTwoPi: T = T.log(twoPi)
		let half: T = T(1) / T(2)
		let threeHalves: T = T(3) / T(2)
		let halfNormaliser: T = half * (logLambda - logTwoPi)
		let powerTerm: T = threeHalves * T.log(x)
		let afterPower: T = halfNormaliser - powerTerm
		let weighted: T = lambda * displacement
		let numerator: T = weighted * displacement
		let twiceMu: T = 2 * mu
		let scaledMu: T = twiceMu * mu
		let denominator: T = scaledMu * x
		let direct: T = numerator / denominator
		// Both the numerator and the denominator overflow for `x` near the largest finite number (`inf / inf = nan`); the same
		// term, `λ/(2μ²) · (x - μ) · ((x - μ)/x)`, is finite there.
		let ratioToX: T = displacement / x
		let rate: T = lambda / scaledMu
		let spread: T = displacement * ratioToX
		let exponentTerm: T = direct.isNaN ? rate * spread : direct
		let logDensity: T = afterPower - exponentTerm
		return T.exp(logDensity)
	}

	/// P(X ≤ x), zero at or below the origin.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > 0 else { return 0 }
		let root: T = (lambda / x).squareRoot()
		let ratio: T = x * inverseMu
		let lower: T = normalCDF(x: root * (ratio - 1))
		let upper: T = normalCDF(x: -root * (ratio + 1))
		// `exp(2λ/μ)` overflows `Double` for a ratio above about 709, and it multiplies a normal tail that
		// underflows with it. The product does not vanish: with `z = √(λ/x)(x/μ + 1)` it is
		// `exp(−λ(x−μ)²/(2μ²x)) · Φ(−z)·exp(z²/2)`, which is about 1% of the answer near `x = μ` at
		// λ/μ = 400. Both factors are well scaled, so the second term is formed from them.
		let exponent: T = 2 * lambda * inverseMu
		guard exponent < 700 else {
			let z: T = root * (ratio + 1)
			let displacement: T = x - mu
			let weighted: T = lambda * displacement
			let numerator: T = weighted * displacement
			let twiceMu: T = 2 * mu
			let scaledMu: T = twiceMu * mu
			let denominator: T = scaledMu * x
			let decay: T = numerator / denominator
			let tail: T = scaledNormalUpperTail(z)
			let second: T = T.exp(-decay) * tail
			return Swift.min(lower + second, 1)
		}
		let growth: T = T.exp(exponent)
		return lower + growth * upper
	}

	/// The value at which the CDF equals `p`, found by bisection.
	///
	/// - Parameter p: A probability in (0, 1). At or below zero the answer is zero, the
	///   lower bound of the support; at or above one it is infinite.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return 0 }
		guard p < 1 else { return .infinity }

		// Above the median the root is found on the survival function, `P(X > x) <= 1 - p`: `1 - p` is exact there, and the
		// survival function has its own relative precision, where `cdf(x) < p` compares two numbers that share their
		// leading digits (at `p = 1 - 1e-25` in 34 digits it resolves the tail to about one part in 1e9).
		let half: T = T(1) / T(2)
		let useSurvival: Bool = p > half
		let allowed: T = 1 - p
		func reaches(_ x: T) -> Bool {
			useSurvival ? survival(x) <= allowed : cdf(x) >= p
		}

		// Bracket by doubling out from the mean. The CDF is increasing, so the first
		// point whose CDF exceeds `p` is an upper bound and the one before it a lower.
		var low: T = 0
		var high: T = mu
		var guard_ = 0
		while !reaches(high), guard_ < 200 {
			low = high
			high *= 2
			guard_ += 1
			if !high.isFinite { return .infinity }
		}

		// Enough halvings to exhaust the significand for this type — derived, not chosen.
		let steps = bisectionStepsToFullPrecision(of: T.self)
		for _ in 0..<steps {
			let middle: T = (low + high) / 2
			// The interval has closed to adjacent representable values; halving again
			// would return one of the endpoints for ever.
			if middle <= low || middle >= high { break }
			if reaches(middle) {
				high = middle
			} else {
				low = middle
			}
		}
		return (low + high) / 2
	}

	/// P(X > x): the upper tail, formed without subtracting from one.
	///
	/// With `z₁ = √(λ/x)(x/μ − 1)` and `z₂ = √(λ/x)(x/μ + 1)` the two normal tails of the distribution function share
	/// the Gaussian factor `exp(−z₁²/2)`, so the survival function is `exp(−z₁²/2) · (S(z₁) − S(z₂))` with
	/// `S(z) = Φ(−z) exp(z²/2)`: `scaledNormalUpperTail(_:)`. The difference loses about `log10(x/μ)` digits, far
	/// fewer than `1 − cdf` loses in the tail. At or below the mean the survival function is not small, and `1 − cdf`
	/// is used.
	@usableFromInline
	@_specialize(where T == Double)
	func survival(_ x: T) -> T {
		guard x > 0 else { return 1 }
		let root: T = (lambda / x).squareRoot()
		let ratio: T = x * inverseMu
		let first: T = root * (ratio - 1)
		guard first > 0 else { return 1 - cdf(x) }
		let second: T = root * (ratio + 1)
		let displacement: T = x - mu
		let weighted: T = lambda * displacement
		let numerator: T = weighted * displacement
		let twiceMu: T = 2 * mu
		let scaledMu: T = twiceMu * mu
		let denominator: T = scaledMu * x
		let decay: T = numerator / denominator
		let difference: T = scaledNormalUpperTail(first) - scaledNormalUpperTail(second)
		return T.exp(-decay) * difference
	}
}

/// `Φ(−z)·exp(z²/2)` for `z >= 0`: the normal upper tail with its Gaussian factor taken out, so that the product of
/// a huge exponential and an underflowing tail can be formed without either.
///
/// Below `z = 3` the tail (at least 1e-3) is multiplied by the exponential directly. From there the Mills ratio
/// continued fraction `1 / (z + 1/(z + 2/(z + 3/(z + …))))` is evaluated backwards from a depth derived from the
/// type. With `L = ln(1/ulpOfOne)` the truncation error falls like `exp(−2z√(2n))` once `n` is large, which asks for
/// `n = (L / 2z)²/2` terms at `z` near 3, and like `n!/z^(2n)` while `n` is small, which at large `z` asks for about
/// `L/2` terms (the first measurement, with only the first count, left 1e-29 at `z = 40` in a 34-digit type). The
/// depth is the sum of the two counts at their largest, doubled for the first, plus ten.
///
/// - Parameter z: A non-negative number.
@usableFromInline
func scaledNormalUpperTail<T: Real>(_ z: T) -> T {
	let switchPoint: T = 3
	if z < switchPoint {
		let tail: T = normalCDF(x: -z)
		let squared: T = z * z
		let half: T = squared / 2
		return tail * T.exp(half)
	}
	let digits: T = -T.log(T.ulpOfOne)
	let twiceZ: T = 2 * z
	let ratio: T = digits / twiceZ
	let squaredRatio: T = ratio * ratio
	let halfDigits: T = digits / 2
	let depth: Int = (truncatedInteger(of: squaredRatio) ?? 0) + (truncatedInteger(of: halfDigits) ?? 0) + 10
	var fraction: T = z
	for k in stride(from: depth, to: 0, by: -1) {
		let step: T = T(k) / fraction
		fraction = z + step
	}
	let normaliser: T = (2 * T.pi).squareRoot()
	let product: T = fraction * normaliser
	return 1 / product
}
