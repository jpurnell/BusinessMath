//
//  distributionStudentT.swift
//  BusinessMath
//

import Foundation
import Numerics

/// Student's t, with any positive real degrees of freedom.
///
/// Binds Risk Solver's `PsiStudent` and, through ``PercentileParameterisable``,
/// `PsiStudentAlt`.
///
/// ```swift
/// let heavy = DistributionStudentT(degreesOfFreedom: 3)
/// let tail = heavy?.quantile(0.99)     // far beyond a normal's 2.33
/// ```
///
/// ## Why this exists separately from the t tests
///
/// The library already had ``tCDF(t:df:)`` and ``studentTPDF(t:df:)``, which is what a
/// hypothesis test needs: a p-value from a statistic. A *distribution* needs the
/// inverse as well, and needs to be a value that can be sampled, composed into a Monte
/// Carlo model, and handed to anything expecting a ``ContinuousDistribution``. Those
/// free functions also take an `Int`, which is right for a test — degrees of freedom
/// there come from counting observations — and wrong here, where a t is often used as a
/// heavy-tailed model in its own right and `ν` is a fitted shape with no obligation to
/// be whole.
///
/// ## The tails are the point
///
/// At `ν = 1` this is Cauchy and has no mean at all; below `ν = 2` there is no
/// variance; below `ν = 4` no kurtosis. ``mean`` and ``variance`` return `nil` in those
/// ranges rather than a number, because the alternative is a risk model that reports a
/// finite expected loss for a distribution that does not have one.
public struct DistributionStudentT<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The degrees of freedom, `ν`. Any positive real; small values are heavy-tailed.
	public let degreesOfFreedom: T

	/// Creates a Student's t.
	///
	/// - Parameter degreesOfFreedom: `ν`, strictly positive and finite.
	/// - Returns: `nil` otherwise.
	@inlinable
	public init?(degreesOfFreedom: T) {
		guard degreesOfFreedom > 0, degreesOfFreedom.isFinite else { return nil }
		self.degreesOfFreedom = degreesOfFreedom
	}

	/// Creates a Student's t with whole degrees of freedom.
	///
	/// - Parameter degreesOfFreedom: `ν`, at least one.
	/// - Returns: `nil` for a non-positive count.
	@inlinable
	public init?(degreesOfFreedom: Int) {
		self.init(degreesOfFreedom: T(degreesOfFreedom))
	}

	// MARK: - The distribution

	/// The density at `t`.
	///
	/// Assembled in logs. The normalising constant is a ratio of gamma functions that
	/// overflows a `Double` around `ν = 340` while the density it belongs to is a
	/// perfectly ordinary number near one — here the two really do move against each
	/// other, unlike the APARCH moment, because `Γ((ν+1)/2)/Γ(ν/2)` grows only like
	/// `√(ν/2)` while each half overflows on its own.
	///
	/// - Parameter t: Any finite value.
	/// - Returns: The density, which is strictly positive everywhere.
	@inlinable
	public func pdf(_ t: T) -> T {
		guard t.isFinite else { return 0 }
		guard degreesOfFreedom > 0 else { return T.nan }
		let half: T = degreesOfFreedom / 2
		let halfPlus: T = (degreesOfFreedom + 1) / 2
		let logNumerator: T = T.logGamma(halfPlus)
		let logDenominator: T = T.logGamma(half)
		// At a large `ν` the two log gammas are numbers of size `ν ln ν / 2` and their difference is `(1/2) ln(ν/2)`: it is formed
		// from Stirling's series where it is a sum of terms of order one.
		let logGammaRatio: T = logGammaHalfStep(half) ?? (logNumerator - logDenominator)
		let logSpread: T = T.log(degreesOfFreedom * T.pi) / 2
		let normaliser: T = logGammaRatio - logSpread
		let squared: T = t * t
		let scaled: T = squared / degreesOfFreedom
		// Beyond about 1.3e154 `t * t` is infinity and the kernel `log(1 + t²/ν)` with it, where the density is 1e-250: the one
		// then lost is below rounding, so the logarithm is `2 log|t| - log ν`.
		let logKernel: T
		if squared.isFinite {
			logKernel = T.log(onePlus: scaled)
		} else {
			let logMagnitude: T = T.log(abs(t))
			logKernel = 2 * logMagnitude - T.log(degreesOfFreedom)
		}
		let shaped: T = halfPlus * logKernel
		let total: T = normaliser - shaped
		return T.exp(total)
	}

	/// `P(X ≤ t)`.
	///
	/// Through the regularised incomplete beta, which is the standard route and the one
	/// ``tCDF(t:df:)`` already takes; the difference here is that `ν` never passes
	/// through an `Int`.
	///
	/// - Parameter t: Any value. An infinity is answered with its limit, 0 or 1; a `nan`
	///   is answered with `nan`, not with the 0 the `isFinite` guard below used to give it.
	/// - Returns: A probability in [0, 1], or `nan` for a `nan` `t` — see
	///   ``ContinuousDistribution/cdf(_:)``.
	@inlinable
	public func cdf(_ t: T) -> T {
		guard !t.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard t.isFinite else { return t > 0 ? 1 : 0 }
		let half: T = T(1) / T(2)
		if t == 0 { return half }
		let squared: T = t * t
		let denominator: T = degreesOfFreedom + squared
		guard denominator > 0 else { return T.nan }
		let x: T = degreesOfFreedom / denominator
		let halfDegrees: T = degreesOfFreedom / 2
		// `x = ν/(ν + t²)` is zero or subnormal for |t| beyond 1e154, where the lower tail is a tiny number but not zero
		// (1e-12 for ν near 0.05 at |t| = 1e235). The incomplete beta's leading term `x^a / (a B(a, 1/2))` is exact there
		// (the correction is `O(x)`, below rounding), taken in logs from `log x = log ν - log(ν + t²)`.
		if !(x >= T.leastNormalMagnitude) {
			let logDegrees: T = T.log(degreesOfFreedom)
			let logTotal: T = denominator.isFinite ? T.log(denominator) : 2 * T.log(abs(t))
			let logX: T = logDegrees - logTotal
			let logBetaFunction: T = T.logGamma(halfDegrees) + T.logGamma(half) - T.logGamma(halfDegrees + half)
			let logIncomplete: T = halfDegrees * logX - T.log(halfDegrees) - logBetaFunction
			let tail: T = T.exp(logIncomplete) / 2
			return t > 0 ? 1 - tail : tail
		}
		// `1 - x = t²/(ν + t²)` formed directly where the shape is large, as the beta's exponent `a ln x` is rounded by `ν/2 · ε`
		// otherwise; below the saddle-point threshold the call is the one this method has always made (bit for bit).
		let incomplete: T
		if halfDegrees > saddlePointShapeThreshold() {
			let gap: T = squared / denominator
			incomplete = DistributionBeta(alpha: halfDegrees, beta: half).cdf(x, complement: gap)
		} else {
			incomplete = totalizedResult {
				try regularizedIncompleteBeta(x: x, a: halfDegrees, b: half)
			}
		}
		guard incomplete.isFinite else { return T.nan }
		let tailMass: T = incomplete / 2
		return t > 0 ? 1 - tailMass : tailMass
	}

	/// The value below which a draw falls with probability `p`.
	///
	/// Inverts the CDF's beta relation rather than root-finding on ``cdf(_:)``: with
	/// `x = I⁻¹(2·min(p, 1−p); ν/2, ½)` the quantile is `±√(ν(1−x)/x)`, signed by which
	/// side of the median `p` falls on. Exact inversion matters more here than for most
	/// distributions, because a bisection on a t with small `ν` is bisecting something
	/// that runs to infinity fast.
	///
	/// - Parameter p: A probability in the open interval (0, 1).
	/// - Returns: The quantile; `±infinity` at the closed ends, `nan` for a `nan` `p`.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0, p < 1 else { return p <= 0 ? -.infinity : .infinity }
		// Exact by intent: the median of a `t` is exactly zero, and this is the one
		// probability where the beta inversion below would be handed `I⁻¹(1; a, b)`.
		let half: T = T(1) / T(2)
		if p.isEqual(to: half) { return 0 }
		// The odds of a beta root and its complement, from ``studentTQuantile(nu:p:)``: exact where the root is near one
		// (small real degrees of freedom) and where it is below the smallest normal number (a quantile of 1e200). NaN on
		// failure, for the reason given on ``DistributionErlang/quantile(_:)``; it used to read as an infinite quantile.
		return totalizedResult { try studentTQuantile(nu: degreesOfFreedom, p: p) }
	}

	// MARK: - Moments, where they exist

	/// Zero for `ν > 1`, and `nil` at or below it.
	///
	/// `nil` rather than zero at `ν ≤ 1`: the density is symmetric there too, so zero
	/// looks like the obvious answer, but the defining integral does not converge and
	/// a Cauchy has no mean. Sample averages from one do not settle anywhere.
	@inlinable
	public var mean: T? {
		degreesOfFreedom > 1 ? 0 : nil
	}

	/// `ν/(ν−2)` for `ν > 2`, and `nil` at or below it.
	@inlinable
	public var variance: T? {
		guard degreesOfFreedom > 2 else { return nil }
		let shortfall: T = degreesOfFreedom - 2
		guard shortfall > 0 else { return nil }
		return degreesOfFreedom / shortfall
	}

	/// The square root of ``variance``, where that exists.
	@inlinable
	public var standardDeviation: T? {
		guard let variance else { return nil }
		return variance.squareRoot()
	}

	/// The excess kurtosis: `6/(ν−4)` for `ν > 4`, and `nil` at or below it.
	///
	/// Worth having explicitly because it is the number that says how much heavier than
	/// normal the tails are, and because the range where it stops existing — `ν ≤ 4`,
	/// well inside where people fit t distributions to returns — is exactly where a
	/// moment-matching routine would otherwise be handed an infinity.
	@inlinable
	public var excessKurtosis: T? {
		guard degreesOfFreedom > 4 else { return nil }
		let shortfall: T = degreesOfFreedom - 4
		guard shortfall > 0 else { return nil }
		return 6 / shortfall
	}
}

extension DistributionStudentT: SeedableDistribution {

	/// Draws by inverse transform, so one uniform makes one draw.
	///
	/// The ratio construction — `Z / √(V/ν)` with `V ~ χ²(ν)` — is the textbook one and
	/// is not used here: it consumes a normal plus a chi-squared draw, and the
	/// chi-squared consumes an unbounded number of uniforms once `ν` is fractional.
	/// Inverse transform keeps the draw to one uniform, which is what quasi-random and
	/// stratified sampling require to work at all.
	///
	/// - Parameter generator: The random source.
	/// - Returns: A draw from `t(ν)`.
	@inlinable
	public func next<G: RandomNumberGenerator>(using generator: inout G) -> T {
		return drawn { openUnitUniform(T.self, using: &generator) }
	}

	/// A draw from system entropy, not reproducible by contract.
	///
	/// ## Why this is built differently from `next(using:)`
	///
	/// The ratio construction, `Z / √(V/ν)` with `V ~ χ²(ν)`, rather than the inverse
	/// transform above. The two produce the same distribution by different routes, and
	/// each is right for its own path.
	///
	/// `next(using:)` must spend exactly one uniform, because quasi-random and
	/// stratified sampling read a distribution through its quantile and break if a
	/// draw consumes an unpredictable number of points. Nothing here has that
	/// obligation — this path is documented as non-reproducible — and building it from
	/// ``distributionNormal(mean:stdDev:_:_:)`` and ``gammaVariate(shape:scale:seed:)``
	/// keeps the unseeded entry point in the two free functions that already own it,
	/// rather than opening a third.
	///
	/// - Returns: A draw from `t(ν)`.
	@inlinable
	public func random() -> T {
		guard degreesOfFreedom > 0 else { return T.nan }
		let normal: T = distributionNormal(mean: T(0), stdDev: T(1))
		let half: T = degreesOfFreedom / 2
		let chiSquare: T = gammaVariate(shape: half, scale: 2)
		let scaled: T = chiSquare / degreesOfFreedom
		guard scaled > 0 else { return normal }
		let root: T = scaled.squareRoot()
		guard root > 0 else { return normal }
		return normal / root
	}

	/// A draw from system entropy. An alias for ``random()``.
	///
	/// - Returns: A draw from `t(ν)`.
	@inlinable
	public func next() -> T {
		return random()
	}

	/// Inverse transform on one uniform, with the closed ends kept out of reach.
	///
	/// - Parameter uniform: Produces a value in `[0, 1)`.
	/// - Returns: The quantile there.
	@usableFromInline
	func drawn(_ uniform: () -> T) -> T {
		let u: T = uniform()
		let smallest: T = T.ulpOfOne
		let largest: T = 1 - smallest
		let clamped: T = Swift.min(Swift.max(u, smallest), largest)
		return quantile(clamped)
	}
}
