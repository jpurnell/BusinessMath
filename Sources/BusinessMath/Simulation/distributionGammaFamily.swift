//
//  distributionGammaFamily.swift
//  BusinessMath
//

import Foundation
import Numerics

// MARK: - Erlang

/// An Erlang distribution: the waiting time until the `k`-th event of a Poisson process.
///
/// A gamma distribution whose shape is a whole number, and that restriction is what
/// gives it its meaning: `k` independent exponential waits laid end to end. Queueing and
/// reliability models reach for it because the parameter is a *count* of stages, which
/// is something a modeller can state from the structure of the system rather than fit.
///
/// Binds Risk Solver's `PsiErlang(k, beta)`, which is
/// `scipy.stats.erlang(a: k, scale: beta)`.
///
/// ```
/// F(x) = P(k, x/β)         the regularized lower incomplete gamma
/// Q(u) = β · P⁻¹(k, u)
/// ```
///
/// - SeeAlso: ``DistributionGamma``, which is the same law with a real-valued shape.
public struct DistributionErlang<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The number of stages, `k`. A positive whole number.
	public let stages: Int

	/// The scale of each stage, Frontline's `beta`. Positive; the mean is `k·β`.
	public let scale: T

	@usableFromInline let shape: T
	@usableFromInline let inverseScale: T

	/// Creates an Erlang distribution.
	///
	/// - Parameters:
	///   - stages: The shape `k`, a positive whole number. The restriction to integers
	///     is the distribution's definition, not a limitation — for a fractional shape
	///     the law is a gamma and ``DistributionGamma`` is the type.
	///   - scale: Frontline's `beta`, positive and finite.
	/// - Returns: `nil` if `stages` is not positive, or `scale` is not positive and
	///   finite.
	@inlinable
	public init?(stages: Int, scale: T) {
		guard stages > 0, scale > 0, scale.isFinite else { return nil }
		self.stages = stages
		self.scale = scale
		self.shape = T(stages)
		self.inverseScale = 1 / scale
	}

	/// The density: x^(k−1)·e^(−x/θ) / (Γ(k)·θ^k) on x > 0 — the gamma, with a whole shape.
	///
	/// An Erlang *is* a gamma whose shape is an integer, so the density is the same formula.
	/// It is written out rather than delegated because this type stores its stages as an
	/// `Int` and reaching for a `DistributionGamma` to answer would build one per call.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard scale > 0, shape > 0 else { return T.nan }
		guard x > 0 else {
			if shape > 1 { return 0 }
			return shape.isEqual(to: 1) ? inverseScale : T.infinity
		}
		let scaledX: T = x * inverseScale
		if let large = logGammaDensityLargeShape(shape: shape, scaled: scaledX, argument: x) { return T.exp(large) }
		let powerTerm: T = (shape - 1) * T.log(x)
		let rateTerm: T = x * inverseScale
		let afterRate: T = powerTerm - rateTerm
		let afterGamma: T = afterRate - T.logGamma(shape)
		let normaliser: T = shape * T.log(inverseScale)
		let logDensity: T = afterGamma + normaliser
		return T.exp(logDensity)
	}

	/// P(X ≤ x), zero at or below the origin.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > 0 else { return 0 }
		let scaled: T = x * inverseScale
		return regularizedLowerIncompleteGamma(a: shape, x: x, scaled: scaled, inverseScale: inverseScale)
	}

	/// The value at which the CDF equals `p`.
	///
	/// - Parameter p: A probability in (0, 1). At or below zero the answer is zero, the
	///   lower bound of the support; at or above one it is infinite.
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
		guard p > 0 else { return 0 }
		guard p < 1 else { return .infinity }
		// `ContinuousDistribution` declares `quantile` non-throwing, so an error has to
		// become a value. NaN is the honest one: it says "no answer" and propagates,
		// where any finite substitute would be a number the caller could mistake for a
		// quantile. The catch is written out rather than hidden behind `try?` so the
		// conversion is visible at the point it happens.
		do {
			return try scaledInverseGammaQuantile(p: p, shape: shape, scale: scale)
		} catch { // logging: unreachable — the initialiser and the guards above exclude every input this throws on
			return .nan
		}
	}
}

// MARK: - Pearson type V, the inverse gamma

/// A Pearson type V distribution — the inverse gamma: the reciprocal of a gamma variate.
///
/// Right-skewed with a heavy right tail, and used as the conjugate prior for the
/// variance of a normal, which is where most people meet it. In risk work it models a
/// duration or a cost that is usually modest but occasionally very large.
///
/// Binds Risk Solver's `PsiPearson5(alpha, beta)`, which is
/// `scipy.stats.invgamma(a: alpha, scale: beta)`.
///
/// ```
/// F(x) = Q(α, β/x)         the UPPER regularized incomplete gamma, at β/x
/// Q(u) = β / P⁻¹(α, 1 − u)
/// ```
///
/// Two things are easy to get backwards here and both were checked against SciPy rather
/// than derived from memory: the argument is the **reciprocal** `β/x`, and the tail is
/// the **upper** one. Using `P` instead of `Q`, or `x/β` instead of `β/x`, each produces
/// a monotone function on the right support that round-trips against its own inverse.
///
/// The mean exists only for `α > 1` and the variance only for `α > 2`.
public struct DistributionPearson5<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The shape, Frontline's `alpha`. Positive.
	public let alpha: T

	/// The scale, Frontline's `beta`. Positive.
	public let beta: T

	/// Creates a Pearson type V distribution.
	///
	/// - Parameters:
	///   - alpha: The shape, positive and finite.
	///   - beta: The scale, positive and finite.
	/// - Returns: `nil` if either is not positive and finite.
	@inlinable
	public init?(alpha: T, beta: T) {
		guard alpha > 0, alpha.isFinite, beta > 0, beta.isFinite else { return nil }
		self.alpha = alpha
		self.beta = beta
	}

	/// The density: β^α·x^(−α−1)·e^(−β/x) / Γ(α) on x > 0 — the inverse gamma.
	///
	/// The CDF is the *upper* incomplete gamma at β/x, which is why the sign of the exponent
	/// and the direction of the ratio both invert relative to the gamma above.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard alpha > 0, beta > 0 else { return T.nan }
		guard x > 0 else { return 0 }
		let reciprocalScaled: T = beta / x
		if let large = logGammaDensityLargeShape(shape: alpha, scaled: reciprocalScaled, argument: x) { return T.exp(large) }
		let head: T = alpha * T.log(beta)
		let powerTerm: T = (alpha + 1) * T.log(x)
		let afterPower: T = head - powerTerm
		let rateTerm: T = beta / x
		let afterRate: T = afterPower - rateTerm
		let logDensity: T = afterRate - T.logGamma(alpha)
		return T.exp(logDensity)
	}

	/// P(X ≤ x), zero at or below the origin.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > 0 else { return 0 }
		return regularizedUpperIncompleteGamma(a: alpha, x: beta / x)
	}

	/// The value at which the CDF equals `p`.
	///
	/// - Parameter p: A probability in (0, 1). At or below zero the answer is zero; at
	///   or above one it is infinite.
	@inlinable
	public func quantile(_ p: T) -> T {
		return quantileResult(p).saturated
	}

	/// The quantile with the range of `T` made explicit: ``QuantileResult/overflow(sign:)`` where the true value `β / y` is beyond
	/// the range (a root `y` of the inverse gamma too small to divide by), ``QuantileResult/underflow`` where it is positive and
	/// rounds to zero (a tiny `β` over a large `y`). See ``ContinuousDistribution/quantileResult(_:)``.
	@inlinable
	public func quantileResult(_ p: T) -> QuantileResult<T> {
		return QuantileResult.classify(unsaturatedQuantile(p), p: p, lowerBound: T.zero)
	}

	/// The quantile as computed, before an underflow is raised from zero to the smallest positive number.
	@usableFromInline
	@_specialize(where T == Double)
	internal func unsaturatedQuantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return 0 }
		guard p < 1 else { return .infinity }
		// Inverting `Q(α, β/x) = p` is the *upper* inverse at `p` itself. It used to ask the lower inverse
		// for `1 − p`, which is exactly one below 1.1e-16 (NaN) and keeps `ε/p` of the answer above it. NaN on
		// failure, for the reason given on ``DistributionErlang/quantile(_:)``.
		do {
			return try scaledReciprocalInverseUpperGammaQuantile(q: p, shape: alpha, scale: beta)
		} catch { // logging: unreachable — alpha is positive and 1-p lies in (0,1) by the guards above
			return .nan
		}
	}
}

// MARK: - Pearson type VI, the beta prime

/// A Pearson type VI distribution — the beta prime: the odds of a beta variate, scaled.
///
/// If `B` is beta-distributed on (0,1), then `β·B/(1−B)` follows this law on (0,∞). It
/// is the distribution of a ratio of two gamma variates, which is why it turns up when
/// modelling a quantity defined as one uncertain amount divided by another.
///
/// Binds Risk Solver's `PsiPearson6(alpha1, alpha2, beta)`, which is
/// `scipy.stats.betaprime(a: alpha1, b: alpha2, scale: beta)`.
///
/// ```
/// F(x) = I(y/(1+y); α₁, α₂)      for y = x/β
/// Q(u) = β·z/(1 − z)             for z = I⁻¹(u; α₁, α₂)
/// ```
///
/// The mean exists only for `α₂ > 1`.
public struct DistributionPearson6<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The first shape, Frontline's `alpha1`. Positive.
	public let alpha1: T

	/// The second shape, Frontline's `alpha2`. Positive; controls the tail.
	public let alpha2: T

	/// The scale, Frontline's `beta`. Positive.
	public let beta: T

	@usableFromInline let inverseBeta: T

	/// Creates a Pearson type VI distribution.
	///
	/// - Parameters:
	///   - alpha1: The first shape, positive and finite.
	///   - alpha2: The second shape, positive and finite.
	///   - beta: The scale, positive and finite.
	/// - Returns: `nil` if any of the three is not positive and finite.
	@inlinable
	public init?(alpha1: T, alpha2: T, beta: T) {
		guard alpha1 > 0, alpha1.isFinite, alpha2 > 0, alpha2.isFinite else { return nil }
		guard beta > 0, beta.isFinite else { return nil }
		self.alpha1 = alpha1
		self.alpha2 = alpha2
		self.beta = beta
		self.inverseBeta = 1 / beta
	}

	/// The density: the beta-prime, `(x/β)^(α₁−1) / (β·B(α₁,α₂)·(1 + x/β)^(α₁+α₂))`.
	///
	/// The CDF maps `y = x/β` to `y/(1+y)` and takes a regularized incomplete beta there, so
	/// the density carries that map's derivative — `1/(1+y)²` — folded into the exponent.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard alpha1 > 0, alpha2 > 0, beta > 0 else { return T.nan }
		guard x > 0 else {
			if alpha1 > 1 { return 0 }
			return alpha1.isEqual(to: 1) ? alpha2 * inverseBeta : T.infinity
		}
		let y: T = x * inverseBeta
		// `y` is a rounded product once it is below the smallest normal number: its logarithm is taken from the factors.
		let logY: T = logOfScaledProduct(x, inverseBeta, product: y)
		// A beta-prime density is a beta density at `y/(1+y)` times `1/(β (1+y)²)`: at large shapes that is Loader's form.
		let onePlusY: T = 1 + y
		let mapped: T = y / onePlusY
		let gap: T = 1 / onePlusY
		if let large = logBetaDensityLargeShape(a: alpha1, b: alpha2, x: mapped, complement: gap) {
			let jacobian: T = T.log(beta) + 2 * T.log(onePlusY)
			return T.exp(large - jacobian)
		}
		let gammaSum: T = T.logGamma(alpha1) + T.logGamma(alpha2)
		let logBeta: T = gammaSum - T.logGamma(alpha1 + alpha2)
		let powerTerm: T = (alpha1 - 1) * logY
		let tailTerm: T = (alpha1 + alpha2) * T.log(onePlus: y)
		let afterTail: T = powerTerm - tailTerm
		let afterBeta: T = afterTail - logBeta
		let logDensity: T = afterBeta + T.log(inverseBeta)
		return T.exp(logDensity)
	}

	/// P(X ≤ x), zero at or below the origin and one at `+infinity`.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > 0 else { return 0 } // Below the support, including -infinity: no mass there. ``ContinuousDistribution/cdf(_:)``
		// `+infinity` is the upper limit of the support and its CDF is 1. Without this the map
		// below formed `y = inf`, `denominator = inf`, `mapped = inf/inf` = `nan`;
		// `regularizedIncompleteBeta`'s `guard x >= 0 && x <= 1` threw on the `nan`, and the
		// `catch` — annotated "unreachable" — returned `nan` where the protocol promises 1. The
		// screen is against `+infinity` specifically, not `isFinite`: `-infinity` is a genuine
		// observation below the support and was already answered 0 on the line above (§3.6).
		guard x < T.infinity else { return 1 }
		// The argument `x / (x + β)` in two words wherever it can be formed; the one-word map below is for the ends of the range.
		if let byWords = pearson6DistributionByWords(x: x, beta: beta, alpha1: alpha1, alpha2: alpha2) { return byWords }
		let y: T = x * inverseBeta
		// `x * inverseBeta` overflows for `x` near the largest finite number (`inf / inf = nan` below); the distance of the
		// mapped argument from one is `beta / x` there, and the answer is one less a tail that is (distance)^alpha2 at most.
		guard y.isFinite else {
			let distance: T = beta / x
			return DistributionBeta(alpha: alpha1, beta: alpha2).cdf(1, complement: distance)
		}
		// `1 + y` exceeds one for any positive `y`, and `x > 0` was checked above.
		let denominator: T = 1 + y
		guard denominator > 0 else { return 0 }
		let mapped: T = y / denominator
		// `mapped` below the smallest normal number is a rounded quotient: the incomplete beta is then its one-term series,
		// from the logarithm of the unrounded product `x * inverseBeta`.
		if mapped < T.leastNormalMagnitude {
			let logY: T = logOfScaledProduct(x, inverseBeta, product: y)
			return regularizedIncompleteBetaBelowNormal(a: alpha1, b: alpha2, logArgument: logY)
		}
		// Above the median `mapped` is within rounding of one and cannot say how far: for `y` beyond `1/epsilon` it is
		// exactly one, and the cdf came back as 1 where the survival is `y^-α₂` (a relative error of 4e-6 in `RealDecimal128`
		// at the far points of the seeded sweep). The distance from one is `1/(1 + y)`, formed without a subtraction, and
		// the incomplete beta takes it beside `mapped`, as `fCDF` does.
		let half: T = T(1) / T(2)
		do {
			guard mapped > half else { return try regularizedIncompleteBeta(x: mapped, a: alpha1, b: alpha2) }
			let distance: T = 1 / denominator
			return DistributionBeta(alpha: alpha1, beta: alpha2).cdf(mapped, complement: distance)
		} catch { // logging: unreachable — mapped lies in (0,1) and both shapes are positive
			return .nan
		}
	}

	/// The value at which the CDF equals `p`.
	///
	/// `x = β·z/(1 − z)` for `z = I⁻¹(p; α₁, α₂)`, but `z` is the wrong thing to hold when `p` is near one: it
	/// is within rounding of one there, so `1 − z` keeps no digits (infinity when `z` rounds to one, which it
	/// did for 27 of 100 cases with both shapes in `[0.05, 0.3)`, and a relative error of 1.9e-9 for shapes
	/// near one). From the median up this takes the complementary variate directly, `w = I⁻¹(1 − p; α₂, α₁)`
	/// (that is `1 − z`, held with its own relative accuracy), and answers `β·(1 − w)/w`. `1 − p` is exact
	/// for `p` in `[1/2, 1]`.
	///
	/// - Parameter p: A probability in (0, 1). At or below zero the answer is zero; at
	///   or above one it is infinite.
	/// - Returns: The quantile, or infinity where the true value is beyond the range of `T`.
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
		guard p > 0 else { return 0 }
		guard p < 1 else { return .infinity }
		let half: T = T(1) / T(2)
		do {
			if p >= half {
				let upperTail: T = 1 - p
				let complement: T = try inverseRegularizedIncompleteBeta(p: upperTail, a: alpha2, b: alpha1)
				// The variate underflowed: the quantile is beyond the range of `T`.
				guard complement > 0 else { return .infinity }
				let lower: T = 1 - complement
				let odds: T = lower / complement
				return beta * odds
			}
			let z: T = try inverseRegularizedIncompleteBeta(p: p, a: alpha1, b: alpha2)
			let complement: T = 1 - z
			guard complement > 0 else { return .infinity }
			let odds: T = z / complement
			return beta * odds
		} catch { // logging: unreachable — p lies in (0,1) and both shapes are positive
			return .nan
		}
	}
}
