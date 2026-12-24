//
//  distributionMomentFit.swift
//  BusinessMath
//

import Foundation
import Numerics

/// Which member of the Johnson system a set of moments selects.
public enum JohnsonFamily: Sendable, Equatable {

	/// Skew zero and kurtosis three: the normal itself.
	case normal

	/// On the lognormal line. Bounded on one side, unbounded on the other.
	case lognormal

	/// Below the lognormal line: bounded on both sides.
	case bounded

	/// Above the lognormal line: unbounded, with tails heavier than a lognormal's.
	case unbounded
}

/// Why a set of moments could not be fitted.
public enum MomentFitError: Error, Sendable, Equatable {

	/// The standard deviation was zero, negative or not finite.
	case nonPositiveStandardDeviation

	/// The mean, skewness or kurtosis was not finite.
	case nonFiniteMoment

	/// `kurtosis ≤ skewness² + 1`, which no distribution satisfies.
	///
	/// The inequality `β₂ > β₁ + 1` is a theorem, not a limitation of this family:
	/// it follows from `Var[(X − μ)²] ≥ 0`. A request below the line describes
	/// nothing, and the moments were most likely estimated from too small a sample.
	case impossibleMoments(skewness: Double, kurtosis: Double)

	/// The shape solve did not converge from any starting point tried.
	case didNotConverge
}

/// A distribution fitted to a mean, standard deviation, skewness and kurtosis.
///
/// Someone with four summary statistics and no sample can still simulate, and this is
/// how.
///
/// Binds Risk Solver's `PsiMomentFit(mean, stdev, skew, kurt)`.
///
/// ```swift
/// // Right-skewed with fat tails — a loss distribution.
/// let fitted = try DistributionMomentFit(mean: 100, standardDeviation: 25,
///                                        skewness: 1.2, kurtosis: 6.0)
/// print(fitted.family)      // .unbounded  (Johnson SU)
/// print(fitted.quantile(0.99))
/// ```
///
/// ## The moments are matched, not approximated
///
/// The Johnson system exists precisely for this: its four parameters are in
/// one-to-one correspondence with the first four moments, so a fit **reproduces
/// them**. That makes the routine self-certifying — ``mean``, ``standardDeviation``,
/// ``skewness`` and ``kurtosis`` are the values asked for, and the moments of a large
/// sample must agree with them.
///
/// This is why the Johnson system is used here rather than a Cornish–Fisher expansion
/// of the quantile, which is simpler and much more common. Cornish–Fisher matches the
/// requested moments only asymptotically, so a routine built on it would return a
/// distribution whose moments are *not* the ones requested while being named after
/// them — a plausible-but-wrong answer of exactly the kind this package refuses.
///
/// ## Which family, and why the choice is forced
///
/// The four moments select the member; nothing is chosen by preference. Writing
/// `β₁ = skewness²` and `β₂ = kurtosis`, the **lognormal line** divides the plane. Its
/// position for a given skewness comes from solving `(ω + 2)²(ω − 1) = β₁`, after
/// which the line sits at `ω⁴ + 2ω³ + 3ω² − 3`:
///
/// - above it, the tails are too heavy for a bounded family → **Johnson SU**;
/// - below it, they are too light for an unbounded one → **Johnson SB**;
/// - on it → **lognormal**;
/// - and `β₁ = 0, β₂ = 3` is the normal.
///
/// Below `β₂ = β₁ + 1` there is nothing at all: that inequality follows from
/// `Var[(X − μ)²] ≥ 0` and holds for every distribution that has four moments. A
/// request there throws ``MomentFitError/impossibleMoments(skewness:kurtosis:)``
/// rather than returning the nearest feasible thing, because the nearest feasible
/// thing is an answer to a question nobody asked.
///
/// ## Next to the lognormal line, and on it
///
/// As the kurtosis approaches the line from either side the member does not disappear, it recedes: `γ` runs to `−∞` (unbounded
/// member) or `+∞` (bounded member) while `δ` tends to the lognormal's `1/√ln ω`, and at every finite gap the member is a different
/// distribution from the lognormal, so a set at gap `g` is fitted by the Johnson SU or SB member that has it, with `γ` of the order of
/// `δ ln(1/g)`. That fit is returned for every gap the type can tell from the line, and it reproduces the requested moments to the
/// tolerance of the solve (16,384 units in the last place of each residual).
///
/// Only a set **within 4,194,304 units in the last place of the line** (9.3e-10 in the kurtosis for `Double`, 4e-27 for
/// `RealDecimal128`) is taken for the lognormal itself and answered with `family == .lognormal`. That is a statement about the type's
/// resolution, and it is the one place where the fitted kurtosis differs from the requested one: by at most that amount, 2.5e5 times
/// the solve's own tolerance. It is a decision and not a derivation (the fit there is a solve of residuals smaller than the line's own
/// rounding, so it is stated and tested rather than approached). The
/// lognormal answered is the true member of the line at that skewness (the moment fit's own `lognormalLineKurtosis`, tested against mpmath), so
/// the result is a real distribution within the stated distance of the request, not a nearby-looking one. A gap above the tolerance is
/// never rounded to the lognormal, and a solve that cannot reach the moments throws ``MomentFitError/didNotConverge`` rather than
/// returning the nearest member.
///
/// ## Kurtosis is not excess kurtosis
///
/// `kurtosis` here is `E[(X − μ)⁴]/σ⁴`, which is **3** for a normal. Many tools report
/// excess kurtosis, which is that minus three. Passing an excess value of 3.0 asks for
/// something far more peaked than intended, and passing 0.0 asks for the impossible.
public struct DistributionMomentFit<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The mean that was requested and is reproduced.
	public let mean: T

	/// The standard deviation that was requested and is reproduced.
	public let standardDeviation: T

	/// The skewness that was requested and is reproduced.
	public let skewness: T

	/// The kurtosis that was requested and is reproduced. Three for a normal.
	public let kurtosis: T

	/// Which member of the system the moments selected.
	public let family: JohnsonFamily

	/// The fitted shape parameters, `γ` then `δ`, of the standardised member.
	public let shape: (gamma: T, delta: T)

	/// Whether the fit was performed on the mirrored variate.
	///
	/// The system is fitted for non-negative skewness and reflected afterwards, which
	/// halves the search space and costs nothing: reflection negates odd moments and
	/// leaves even ones alone.
	private let reflected: Bool

	/// `X = location + scale · W`, the affine map putting the standardised member on
	/// the requested mean and standard deviation.
	private let location: T
	private let scale: T

	// MARK: - Construction

	/// Fits a distribution to four moments.
	///
	/// - Parameters:
	///   - mean: The first moment.
	///   - standardDeviation: The second, strictly positive.
	///   - skewness: The standardised third moment. Zero is symmetric.
	///   - kurtosis: The standardised fourth moment, **not** excess: three for a
	///     normal.
	/// - Throws: ``MomentFitError`` naming which argument was rejected, or
	///   ``MomentFitError/didNotConverge`` if the shape solve failed.
	public init(mean: T,
				standardDeviation: T,
				skewness: T = 0,
				kurtosis: T = 3) throws {
		guard standardDeviation > 0, standardDeviation.isFinite else {
			throw MomentFitError.nonPositiveStandardDeviation
		}
		guard mean.isFinite, skewness.isFinite, kurtosis.isFinite else {
			throw MomentFitError.nonFiniteMoment
		}

		let beta1: T = skewness * skewness
		// The theorem, not a family limitation. Equality is the two-point
		// distribution, which has no density to sample from.
		guard kurtosis > beta1 + 1 else {
			throw MomentFitError.impossibleMoments(
				skewness: approximateDouble(of: skewness), kurtosis: approximateDouble(of: kurtosis))
		}

		self.mean = mean
		self.standardDeviation = standardDeviation
		self.skewness = skewness
		self.kurtosis = kurtosis

		let mirrored = skewness < 0
		self.reflected = mirrored
		let targetSkew: T = mirrored ? -skewness : skewness

		let selected = Self.selectFamily(skewness: targetSkew, kurtosis: kurtosis)
		self.family = selected

		let solved = try Self.solveShape(family: selected, skewness: targetSkew, kurtosis: kurtosis)
		self.shape = solved

		// The standardised member has whatever mean and spread it has; the affine map
		// is what makes the first two moments the requested ones. Skewness and
		// kurtosis are invariant under a positive affine map, so fixing them first and
		// the location and scale second is exact rather than iterative.
		let moments = Self.standardisedMoments(family: selected, gamma: solved.gamma, delta: solved.delta)
		guard moments.variance > 0, moments.variance.isFinite else {
			throw MomentFitError.didNotConverge
		}
		let spread: T = moments.variance.squareRoot()
		// The guard on `moments.variance` two lines up makes this positive.
		guard spread > 0 else { throw MomentFitError.didNotConverge }
		let mappedScale: T = standardDeviation / spread
		self.scale = mappedScale

		// The variate the quantile actually evaluates is `±W`, and reflection negates
		// its mean while leaving its variance alone. Centring on the unreflected mean
		// puts every left-skewed fit off by `2·scale·E[W]` — which is invisible in the
		// skewness and kurtosis, since those are what the shape solve fixed, and shows
		// up only in the first moment the routine is named for.
		let effectiveMean: T = mirrored ? -moments.mean : moments.mean
		self.location = mean - mappedScale * effectiveMean
	}

	// MARK: - The distribution

	/// The value below which a draw falls with probability `p`.
	///
	/// - Parameter p: A probability in the open interval (0, 1).
	/// - Returns: The quantile; `nan` for a `nan` `p`.
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0, p < 1 else { return p <= 0 ? -.infinity : .infinity }
		// Reflection swaps the tails, so the mirrored fit is read from the opposite
		// end of the probability scale.
		// `Φ⁻¹(1 − p) = −Φ⁻¹(p)`, and the right-hand side is the one that survives a small `p`: `1 − p` is `1` in the type
		// for `p` below its epsilon (1e-16 in `Double`), where the left-hand side is infinite or, one ulp from 1, wrong by a factor of three.
		let lower: T = inverseNormalCDF(p: p, mean: 0, stdDev: 1)
		let z: T = reflected ? -lower : lower
		let w: T = Self.transform(family: family, z: z, gamma: shape.gamma, delta: shape.delta)
		let signed: T = reflected ? -w : w
		return location + scale * signed
	}

	/// The density: the normal density at the standardised point, times the slope of the transform.
	///
	/// `F(x) = Φ(z(w))` with `w = ±(x − location)/scale` and `z` the inverse of the selected Johnson
	/// transform, so `f(x) = φ(z) · |dz/dw| / scale`, with `dz/dw` equal to `δ/√(1 + w²)` (unbounded),
	/// `δ/w` (lognormal), `δ/(w(1 − w))` (bounded) and 1 (normal). It was the magnitude of a central
	/// difference of ``cdf(_:)`` with a step of `scale · 1e-6`, whose error (about `1e-10` relative) no
	/// choice of type could reduce.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard scale > 0 else { return 0 }
		let standardised: T = (x - location) / scale
		let w: T = reflected ? -standardised : standardised
		guard let z = Self.inverseTransform(family: family, w: w, gamma: shape.gamma, delta: shape.delta),
			  let slope = Self.inverseTransformSlope(family: family, w: w, delta: shape.delta) else { return 0 }
		let density: T = normalPDF(x: z, mean: 0, stdDev: 1)
		let product: T = density * slope
		let result: T = product / scale
		return result.isFinite ? result : 0
	}

	/// The probability that a draw falls at or below `x`.
	///
	/// - Parameter x: Any value, and the three kinds are answered differently. A finite
	///   `x` outside the support is 0 or 1; `-infinity` is 0 and `+infinity` is 1, which
	///   are the limits rather than a clamp; a `nan` is `nan`. The `isFinite` guard below
	///   gets both infinities right and used to land a `nan` on `0` with them, which is the
	///   one case it was not deciding.
	/// - Returns: A probability in [0, 1], or `nan` for a `nan` `x` — see
	///   ``ContinuousDistribution/cdf(_:)``.
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x.isFinite else { return x > 0 ? 1 : 0 }
		guard scale > 0 else { return 0 }
		let standardised: T = (x - location) / scale
		let w: T = reflected ? -standardised : standardised
		guard let z = Self.inverseTransform(family: family, w: w, gamma: shape.gamma, delta: shape.delta) else {
			// Outside the support of a bounded member.
			let belowSupport: Bool = w <= 0
			let answer: T = belowSupport ? 0 : 1
			return reflected ? 1 - answer : answer
		}
		// `1 − Φ(z) = Φ(−z)`: the second is accurate where the first is `1 − 1`.
		let signed: T = reflected ? -z : z
		return normalCDF(x: signed, mean: 0, stdDev: 1)
	}

	// MARK: - Family selection

	/// The kurtosis of the lognormal with the given skewness — the dividing line.
	package static func lognormalLineKurtosis(skewness: T) -> T {
		guard skewness > 0 else { return 3 }
		let beta1: T = skewness * skewness
		// `(ω + 2)²(ω − 1)` increases strictly on ω > 1, so bisection is exact enough
		// and cannot pick the wrong root.
		var low: T = 1
		var high: T = 2
		let ceiling: T = T(1_000_000)
		while Self.lognormalBeta1(high) < beta1 && high < ceiling { high *= 2 }
		for _ in 0..<200 {
			let middle: T = (low + high) / 2
			if Self.lognormalBeta1(middle) < beta1 { low = middle } else { high = middle }
		}
		let omega: T = (low + high) / 2
		let squared: T = omega * omega
		let cubed: T = squared * omega
		let fourth: T = squared * squared
		return fourth + 2 * cubed + 3 * squared - 3
	}

	static func lognormalBeta1(_ omega: T) -> T {
		let offset: T = omega + 2
		return offset * offset * (omega - 1)
	}

	package static func selectFamily(skewness: T, kurtosis: T) -> JohnsonFamily {
		// A tolerance on how close to the normal and to the lognormal line a request must be to be taken as sitting on it:
		// 4,096 and 4,194,304 units in the last place, `9.1e-13` and `9.3e-10` for `Double` (they were the literals `1e-12` and
		// `1e-9`), `4e-30` and `4e-27` in a 34-digit decimal. Near the line the shape solve is ill-conditioned (`delta` grows
		// without bound), which is why the second is wider.
		let normalTolerance: T = T.ulpOfOne * T(4_096)
		let lineTolerance: T = T.ulpOfOne * T(4_194_304)
		let three: T = 3
		if skewness == 0 && abs(kurtosis - three) < normalTolerance { return .normal }
		let line: T = lognormalLineKurtosis(skewness: skewness)
		if abs(kurtosis - line) < lineTolerance { return .lognormal }
		return kurtosis > line ? .unbounded : .bounded
	}

	// MARK: - The standardised members

	/// `W = f((z − γ)/δ)` for the selected member.
	///
	/// - Returns: The transformed variate, or `nan` when `delta` is not positive. Every
	///   shape the solver returns has a positive `delta`; a zero one would put an infinity
	///   inside `exp`, which answers `0` for one sign of it.
	static func transform(family: JohnsonFamily, z: T, gamma: T, delta: T) -> T {
		guard delta > 0 else { return .nan }
		let inner: T = (z - gamma) / delta
		switch family {
		case .normal: return z
		case .unbounded: return T.sinh(inner)
		case .lognormal: return T.exp(inner)
		case .bounded: return 1 / (1 + T.exp(-inner))
		}
	}

	/// The inverse, or `nil` where `w` is outside the member's support.
	static func inverseTransform(family: JohnsonFamily, w: T, gamma: T, delta: T) -> T? {
		switch family {
		case .normal:
			return w
		case .unbounded:
			return gamma + delta * T.asinh(w)
		case .lognormal:
			guard w > 0 else { return nil }
			return gamma + delta * T.log(w)
		case .bounded:
			guard w > 0, w < 1 else { return nil }
			return gamma + delta * T.log(w / (1 - w))
		}
	}

	/// `dz/dw`, the slope of ``inverseTransform(family:w:gamma:delta:)``, or `nil` outside the member's support.
	///
	/// `δ/√(1 + w²)` for the unbounded member, `δ/w` for the lognormal, `δ/(w(1 − w))` for the bounded and 1 for the normal.
	static func inverseTransformSlope(family: JohnsonFamily, w: T, delta: T) -> T? {
		switch family {
		case .normal:
			return 1
		case .unbounded:
			let root: T = (1 + w * w).squareRoot()
			guard root > 0 else { return nil }
			return delta / root
		case .lognormal:
			guard w > 0 else { return nil }
			return delta / w
		case .bounded:
			guard w > 0, w < 1 else { return nil }
			let spread: T = w * (1 - w)
			guard spread > 0 else { return nil }
			return delta / spread
		}
	}

	/// The first four moments of the standardised member.
	///
	/// Closed form where one exists, quadrature only for the bounded member — whose
	/// transform is confined to (0, 1), so the integrand is a bounded function times a
	/// normal density, and the trapezoid rule converges geometrically (see ``boundedMoments(gamma:delta:)``).
	/// - Parameters:
	///   - family: Which member of the system.
	///   - gamma: The location shape parameter.
	///   - delta: The scale shape parameter.
	package static func standardisedMoments(family: JohnsonFamily, gamma: T, delta: T)
	-> (mean: T, variance: T, skewness: T, kurtosis: T) {
		switch family {
		case .normal:
			return (mean: 0, variance: 1, skewness: 0, kurtosis: 3)
		case .unbounded, .lognormal:
			return exponentialCentralMoments(family: family, gamma: gamma, delta: delta)
		case .bounded:
			return boundedMoments(gamma: gamma, delta: delta)
		}
	}

	/// Raw moments of the unbounded and lognormal members, in closed form.
	///
	/// Both are exponentials of a normal, so every raw moment is a finite sum of
	/// `E[e^{t(a + bZ)}] = e^{ta + t²b²/2}`. Exact, and much better conditioned than
	/// integrating `sinh⁴` against a density.
	///
	/// - Returns: `raw[0...4]`, with `raw[0]` equal to one — or five `nan`s when `delta` is not
	///   positive, which no caller passes: the shape solve carries `delta` as a logarithm and
	///   rejects a non-positive one before it gets here.
	static func exponentialRawMoments(
		family: JohnsonFamily, gamma: T, delta: T
	) -> [T] {
		guard delta > 0 else { return [T](repeating: .nan, count: 5) }
		var raw = [T](repeating: 0, count: 5)
		raw[0] = 1
		// Both are exponentials of a normal, so every raw moment is a finite sum
		// of `E[e^{t(a + bZ)}] = e^{ta + t²b²/2}`. Exact, and much better
		// conditioned than integrating sinh⁴ against a density.
		let a: T = -gamma / delta
		let b: T = 1 / delta
		func exponentialMoment(_ t: T) -> T {
			let linear: T = t * a
			let scaled: T = t * b
			let quadratic: T = scaled * scaled / 2
			return T.exp(linear + quadratic)
		}
		if family == .lognormal {
			for order in 1...4 { raw[order] = exponentialMoment(T(order)) }
		} else {
			// sinh(x)^n = 2^-n Σ_j C(n,j)(−1)^j e^{(n−2j)x}
			for order in 1...4 {
				var total: T = 0
				for j in 0...order {
					let coefficient: T = T(Self.binomial(order, j))
					let sign: T = j % 2 == 0 ? 1 : -1
					let power: T = T(order - 2 * j)
					total += sign * coefficient * exponentialMoment(power)
				}
				// 2^order for order in 1...4, so strictly positive by construction.
				let scaling: T = T(1 << order)
				guard scaling > 0 else { continue }
				raw[order] = total / scaling
			}
		}
		return raw
	}

	/// The logistic `1/(1 + e^{-a})`, with the exponential taken of a non-positive number so that neither sign of `a` overflows it.
	static func logistic(_ argument: T) -> T {
		if argument >= 0 {
			let decay: T = T.exp(-argument)
			return 1 / (1 + decay)
		}
		let growth: T = T.exp(argument)
		return growth / (1 + growth)
	}

	/// What one pass of the bounded member's quadrature yields: its moments and, when asked, their derivatives.
	///
	/// `jacobian` is `(∂S/∂γ, ∂S/∂ln δ, ∂K/∂γ, ∂K/∂ln δ)` for the skewness `S` and kurtosis `K`.
	struct BoundedEvaluation {
		let mean: T
		let variance: T
		let skewness: T
		let kurtosis: T
		let jacobian: (T, T, T, T)?
	}

	/// The nodes of the bounded member's quadrature: `z = γ + δ sinh t` at `count` equal steps of `t` from `low`.
	///
	/// **Why the substitution.** The member is `W = σ((z − γ)/δ)` for the logistic `σ`, and for a small `δ` (a member near
	/// the impossible-moments boundary has `δ` of the order of its margin to it) the integrand changes over a width `δ` of
	/// `z` while the normal density lives on a width of about ten. The trapezoid rule in `z` needs a step that is a fraction of
	/// `δ` and so about `10/δ` nodes: 50,000 a side at `δ = 6e-4`, a million at `δ = 1e-5`. In `t` the map `z = γ + δ sinh t`
	/// puts the nodes a fixed fraction of the layer's width apart where the logistic changes and spreads them geometrically where
	/// it does not, so the count grows as `ln(1/δ)` and not as `1/δ`.
	///
	/// **The step.** The integrand in `t` is analytic in the strip `|Im t| < d`, whose edge is the logistic's first pole
	/// (`sinh t = iπ`, at `Im t = π/2`) and the density's growth: along `Im t = d` the density is at most
	/// `exp(sin²d (γ²/cos 2d + δ²)/2)` times its largest real value, with `cos 2d ≥ 1/3` for `d ≤ 3/5`, so `d` is taken as
	/// `min(3/5, asin(2/√(3γ² + δ²)))` and that growth is at most `e²`. The trapezoid rule's error is then of order
	/// `exp(growth − 2πd/h)`, and `h = 2πd/(1.5 (L + growth + 2))` with `L = ln(1/ulpOfOne)` puts it below an ulp with the safety factor
	/// the former rule used. The range is the image of `z ∈ [−reach, reach]`, `t = asinh((z − γ)/δ)`, where `reach` is the point
	/// beyond which the density is below an ulp.
	///
	/// **Two refusals, both `nil`.** A `δ` below the type's epsilon is a member within an ulp of the two-point distribution that is
	/// the impossible-moments boundary (its kurtosis excess over `S² + 1` is about `1.06 δ` at skewness zero), so no representable
	/// request is answered by it. A member whose logistic is 0 or 1 to an ulp across the whole range of the density has no
	/// variance. The node count that a `δ` at the epsilon needs, `2 (ln(2 reach/ε) + 1)/h` with the widest step, is the limit; it
	/// is reached only by a `γ` far out where the strip is narrow.
	static func boundedQuadratureNodes(gamma: T, delta: T) -> (low: T, step: T, count: Int, direct: Bool)? {
		guard delta.isFinite, gamma.isFinite, delta >= T.ulpOfOne else { return nil }
		let digits: T = -T.log(T.ulpOfOne)
		let reach: T = (2 * (digits + 1)).squareRoot() + 1
		let outside: T = abs(gamma) - reach
		let saturation: T = delta * digits
		guard outside <= saturation else { return nil }
		// The integrand of the fourth moment is `W⁴` times the density, and `W` grows like `e^{(z − γ)/δ}` up to `z = γ`, so its peak
		// is at `z = 4/δ` (or at `γ` where that is nearer), not at the density's mode, and the density's reach alone cuts the
		// range short of it. `centre` is the peak of the side on which `W` grows (the upper for a positive `γ`, the lower for a
		// negative one), the range is carried a Gaussian reach beyond it, and with `γ` large and `δ` near one (the members next
		// to the lognormal line) the truncated moments were those of the lognormal itself, whatever `γ` was.
		let peakOffset: T = 4 / delta
		let upperCentre: T = Swift.min(peakOffset, Swift.max(gamma, 0))
		let lowerCentre: T = Swift.max(-peakOffset, Swift.min(gamma, 0))
		let lowEdge: T = (lowerCentre - reach - gamma) / delta
		let highEdge: T = (upperCentre + reach - gamma) / delta
		let low: T = T.asinh(lowEdge)
		let high: T = T.asinh(highEdge)
		let gammaSquared: T = gamma * gamma
		let deltaSquared: T = delta * delta
		let spread: T = 3 * gammaSquared + deltaSquared
		guard spread > 0, spread.isFinite else { return nil }
		let widest: T = T.sin(T(3) / T(5))
		let sine: T = Swift.min(widest, 2 / spread.squareRoot())
		let strip: T = T.asin(sine)
		let growth: T = sine * sine * spread / 2
		let exponent: T = digits + growth + 2
		let denominator: T = exponent * 3 / 2
		let numerator: T = 2 * T.pi * strip
		let step: T = numerator / denominator
		let span: T = high - low
		var substituted: (low: T, step: T, count: Int, direct: Bool)?
		if step > 0, span > 0, let intervals = truncatedInteger(of: span / step) {
			let widestExponent: T = digits + 4
			let widestDenominator: T = widestExponent * 3 / 2
			let widestNumerator: T = 2 * T.pi * T(3) / T(5)
			let widestStep: T = widestNumerator / widestDenominator
			let farthest: T = T.log(2 * reach / T.ulpOfOne) + 1
			if let limit = truncatedInteger(of: 2 * farthest / widestStep), intervals <= limit {
				let count: Int = intervals + 1
				substituted = (low: low, step: span / T(count), count: count, direct: false)
			}
		}
		// The same integral by the trapezoid rule in `z` itself. Its strip is the logistic's: the first pole is at `Im z = πδ`, and
		// the density grows across the strip by `e^{d²/2}`, so `d = min(3πδ/5, 2)` (growth at most `e²`, a margin of 0.6 on the
		// pole). It needs no more than `span/h` nodes with `h = 2πd/(1.5(L + d²/2 + 2))`, and where `δ` is not small that is
		// a few hundred, whereas the substitution above has a strip of `2/|γ|` once `|γ|` is large (the map stretches the
		// density's range past the layer, so `cosh t` grows across it) and takes ten thousand nodes at `γ = 30`.
		// The cheaper of the two is used: a comparison of two derived counts, not a threshold.
		let zLow: T = lowerCentre - reach
		let zHigh: T = upperCentre + reach
		let zSpan: T = zHigh - zLow
		let poleDistance: T = T(3) * T.pi * delta / 5
		let direct: T = Swift.min(poleDistance, 2)
		let directGrowth: T = direct * direct / 2
		let directExponent: T = digits + directGrowth + 2
		let directStep: T = 2 * T.pi * direct / (directExponent * 3 / 2)
		if directStep > 0, zSpan > 0, let intervals = truncatedInteger(of: (zSpan / directStep).rounded(.up)), intervals >= 1 {
			if substituted == nil || intervals + 1 < (substituted?.count ?? Int.max) {
				let count: Int = intervals + 1
				return (low: zLow, step: zSpan / T(intervals), count: count, direct: true)
			}
		}
		return substituted
	}

	/// The moments of the bounded member and, if asked, their derivatives with respect to `γ` and `ln δ`, by the trapezoid rule
	/// in `t` where `z = γ + δ sinh t` (see ``boundedQuadratureNodes(gamma:delta:)``).
	///
	/// The transform is a logistic, so `W` lies in `(0, 1)` and the integrand is dominated by the normal density: no growth.
	/// Quadrature is used here and nowhere else because this is the one member with no closed form.
	///
	/// **Centred in two passes, because the raw route cancels.** Raw moments `E[W^k]` followed by
	/// `m₄ − 4m₁m₃ + …` lose about `log10(m₁⁴ / μ₄)` digits, which is five or six for a narrow member (a large
	/// `δ`). The first pass finds the mean; the second sums `(W − m₁)^k` directly. The offset `W − σ(−γ/δ)` is
	/// `σ(a) − σ(b) = sinh((a − b)/2) / (2 cosh(a/2) cosh(b/2))` with `a − b = z/δ = γ/δ + sinh t` exactly, so a narrow member
	/// (`δ` large, whose variate varies by about `1/δ` of itself) keeps its relative precision.
	///
	/// **The derivatives are integrals, not differences.** At a fixed `z`, `∂W/∂γ = −W(1 − W)/δ` and
	/// `∂W/∂ln δ = −u W(1 − W)` with `u = (z − γ)/δ = sinh t` and `W(1 − W) = 1/(4 cosh²(u/2))`, so with `m` the mean and `c_k`
	/// the central moments `∂c₂ = 2E[(W − m) ∂W]`, `∂c₃ = 3E[(W − m)² ∂W] − 3 c₂ ∂m`, `∂c₄ = 4E[(W − m)³ ∂W] − 4 c₃ ∂m`, and
	/// `∂S = ∂c₃/c₂^{3/2} − 1.5 S ∂c₂/c₂`, `∂K = ∂c₄/c₂² − 2K ∂c₂/c₂`, summed over the same nodes and weights as the moments. A
	/// finite difference of the moments has a floor of noise near `ulp/√ulp`, which near the lognormal line (where `W` varies by
	/// about 1e-2 of itself) is as large as the slope the Newton step needs.
	///
	/// - Returns: The evaluation, or `nil` where `delta` is not positive and finite, the member is within an ulp of the
	///   two-point distribution, or it has no variance in the type.
	static func boundedEvaluation(gamma: T, delta: T, derivatives: Bool) -> BoundedEvaluation? {
		guard let nodes = boundedQuadratureNodes(gamma: gamma, delta: delta) else { return nil }
		let ratio: T = gamma / delta
		let halfRatio: T = ratio / 2
		// `cosh` of an argument beyond this is not worth forming in either type (`e^300` is `1e130`); the direct difference is exact there.
		let formulaLimit: T = 300
		let formulaReference: Bool = abs(halfRatio) < formulaLimit
		let referenceCosh: T = formulaReference ? T.cosh(halfRatio) : 1
		let base: T = logistic(-ratio)
		var weights: [T] = []
		var offsets: [T] = []
		var slopes: [T] = []
		var abscissae: [T] = []
		weights.reserveCapacity(nodes.count)
		offsets.reserveCapacity(nodes.count)
		if derivatives {
			slopes.reserveCapacity(nodes.count)
			abscissae.reserveCapacity(nodes.count)
		}
		for index in 0..<nodes.count {
			let advance: T = T(index) * nodes.step
			let at: T = nodes.low + advance
			// On the substituted grid `at` is `t` with `z = γ + δ sinh t`; on the direct grid it is `z`, and the constant `δ` in the
			// weight of the first is dropped with the normalising division.
			let u: T = nodes.direct ? (at - gamma) / delta : T.sinh(at)
			let jacobian: T = nodes.direct ? 1 : T.cosh(at)
			let z: T = nodes.direct ? at : gamma + delta * u
			let density: T = normalPDF(x: z, mean: 0, stdDev: 1)
			weights.append(density * jacobian)
			let halfArgument: T = u / 2
			let halfSpan: T = (ratio + u) / 2
			let formula: Bool = formulaReference && abs(halfArgument) < formulaLimit && abs(halfSpan) < formulaLimit
			if formula {
				let halfCosh: T = T.cosh(halfArgument)
				let product: T = halfCosh * referenceCosh
				let denominator: T = 2 * product
				offsets.append(T.sinh(halfSpan) / denominator)
				if derivatives {
					let square: T = halfCosh * halfCosh
					slopes.append(1 / (4 * square))
					abscissae.append(u)
				}
			} else {
				// A logistic this far into its tail is `0` or `1` to the type and the direct difference is exact there.
				let direct: T = logistic(u)
				offsets.append(direct - base)
				if derivatives {
					let tail: T = direct * (1 - direct)
					slopes.append(tail)
					abscissae.append(u)
				}
			}
		}
		var weightedSum: T = 0
		var total: T = 0
		for index in 0..<weights.count {
			weightedSum += weights[index] * offsets[index]
			total += weights[index]
		}
		// The weights sum to the integral of the density up to the quadrature's error; dividing by them makes the moments those of
		// a probability distribution to the last digit.
		guard total > 0, total.isFinite else { return nil }
		let meanOffset: T = weightedSum / total
		let mean: T = base + meanOffset
		var second: T = 0
		var third: T = 0
		var fourth: T = 0
		// Sums for the derivatives: `E[∂W]`, `E[(W − m) ∂W]`, `E[(W − m)² ∂W]` and `E[(W − m)³ ∂W]`, for `γ` and for `ln δ`.
		var meanGamma: T = 0
		var meanLog: T = 0
		var firstGamma: T = 0
		var firstLog: T = 0
		var secondGamma: T = 0
		var secondLog: T = 0
		var thirdGamma: T = 0
		var thirdLog: T = 0
		let reciprocalDelta: T = 1 / delta
		for index in 0..<weights.count {
			let weight: T = weights[index]
			let centred: T = offsets[index] - meanOffset
			let squared: T = centred * centred
			second += weight * squared
			third += weight * squared * centred
			fourth += weight * squared * squared
			if derivatives {
				let slope: T = slopes[index]
				let gammaRate: T = -slope * reciprocalDelta
				let logRate: T = -abscissae[index] * slope
				let gammaWeight: T = weight * gammaRate
				let logWeight: T = weight * logRate
				meanGamma += gammaWeight
				meanLog += logWeight
				firstGamma += gammaWeight * centred
				firstLog += logWeight * centred
				secondGamma += gammaWeight * squared
				secondLog += logWeight * squared
				thirdGamma += gammaWeight * squared * centred
				thirdLog += logWeight * squared * centred
			}
		}
		let variance: T = second / total
		guard variance > 0, variance.isFinite else { return nil }
		let sigma: T = variance.squareRoot()
		let cubedSigma: T = variance * sigma
		let fourthSigma: T = variance * variance
		guard cubedSigma > 0, fourthSigma > 0 else { return nil }
		let centralThird: T = third / total
		let centralFourth: T = fourth / total
		let skewness: T = centralThird / cubedSigma
		let kurtosis: T = centralFourth / fourthSigma
		guard skewness.isFinite, kurtosis.isFinite else { return nil }
		guard derivatives else {
			return BoundedEvaluation(mean: mean, variance: variance, skewness: skewness, kurtosis: kurtosis, jacobian: nil)
		}
		func rates(mean slopeOfMean: T, first: T, second twice: T, third thrice: T) -> (T, T) {
			let meanRate: T = slopeOfMean / total
			let secondRate: T = 2 * first / total
			let thirdTerm: T = 3 * twice / total
			let thirdShift: T = 3 * variance * meanRate
			let thirdRate: T = thirdTerm - thirdShift
			let fourthTerm: T = 4 * thrice / total
			let fourthShift: T = 4 * centralThird * meanRate
			let fourthRate: T = fourthTerm - fourthShift
			let relativeSecond: T = secondRate / variance
			let skewnessScale: T = T(3) / 2 * skewness
			let skewnessRate: T = thirdRate / cubedSigma - skewnessScale * relativeSecond
			let kurtosisScale: T = 2 * kurtosis
			let kurtosisRate: T = fourthRate / fourthSigma - kurtosisScale * relativeSecond
			return (skewnessRate, kurtosisRate)
		}
		let wrtGamma = rates(mean: meanGamma, first: firstGamma, second: secondGamma, third: thirdGamma)
		let wrtLog = rates(mean: meanLog, first: firstLog, second: secondLog, third: thirdLog)
		let jacobian: (T, T, T, T) = (wrtGamma.0, wrtLog.0, wrtGamma.1, wrtLog.1)
		return BoundedEvaluation(mean: mean, variance: variance, skewness: skewness, kurtosis: kurtosis, jacobian: jacobian)
	}

	/// The moments of the bounded member (see ``boundedEvaluation(gamma:delta:derivatives:)``).
	///
	/// - Returns: The mean, variance, skewness and kurtosis, or `nan`s where the member has no evaluation.
	static func boundedMoments(gamma: T, delta: T) -> (mean: T, variance: T, skewness: T, kurtosis: T) {
		guard let evaluation = boundedEvaluation(gamma: gamma, delta: delta, derivatives: false) else {
			return (T.nan, T.nan, T.nan, T.nan)
		}
		return (evaluation.mean, evaluation.variance, evaluation.skewness, evaluation.kurtosis)
	}

	/// The mean, variance, skewness and kurtosis of the unbounded and lognormal members, in closed form and without cancellation.
	///
	/// With `ω = e^{1/δ²}` and `Ω = γ/δ`, Johnson's (1949) central moments of `W = sinh((z − γ)/δ)` are
	///
	/// - mean `−√ω sinh Ω`,
	/// - variance `(ω − 1)(ω cosh 2Ω + 1) / 2`,
	/// - third `−√ω (ω − 1)² [ω(ω + 2) sinh 3Ω + 3 sinh Ω] / 4`,
	/// - fourth `(ω − 1)² [ω²(ω⁴ + 2ω³ + 3ω² − 3) cosh 4Ω + 4ω²(ω + 2) cosh 2Ω + 3(2ω + 1)] / 8`,
	///
	/// and the lognormal member (`W = e^{(z − γ)/δ}`) has mean `√ω e^{−Ω}`, variance `ω(ω − 1) e^{−2Ω}`, skewness `(ω + 2)√(ω − 1)` and
	/// kurtosis `ω⁴ + 2ω³ + 3ω² − 3`. **Why not the raw moments of ``exponentialRawMoments(family:gamma:delta:)``
	/// centred afterwards:** that route subtracts terms of the size of `m₁⁴` to leave a `μ₄` smaller by `(σ/m₁)⁴`, which near the
	/// lognormal line (`δ` large, `γ` large and negative) is five or more digits. The 40-digit mpmath value of the raw route
	/// disagrees with these formulas by `1e-36` in the kurtosis at `δ = 6.7`, `γ = −22`, and in `Double` the residual
	/// carried noise of `1e-12`, the size of the stopping tolerance, so a Newton step from a start next to the solution
	/// took the finite-difference Jacobian's noise for slope and walked away from it. Here `ω − 1` is `expm1(1/δ²)`, every
	/// factor is a product, and every sum has terms of one sign (`Ω` and `γ` agree in sign), so nothing cancels.
	///
	/// - Returns: The moments, or `nan`s where `delta` is not positive or a power overflows.
	static func exponentialCentralMoments(family: JohnsonFamily, gamma: T, delta: T)
	-> (mean: T, variance: T, skewness: T, kurtosis: T) {
		let invalid: (mean: T, variance: T, skewness: T, kurtosis: T) = (T.nan, T.nan, T.nan, T.nan)
		guard delta > 0, delta.isFinite, gamma.isFinite else { return invalid }
		let reciprocal: T = 1 / delta
		let exponent: T = reciprocal * reciprocal
		let excess: T = T.expMinusOne(exponent)
		let omega: T = excess + 1
		let root: T = omega.squareRoot()
		let omegaSquared: T = omega * omega
		let omegaCubed: T = omegaSquared * omega
		// The kurtosis of the lognormal with this `ω`: `ω⁴ + 2ω³ + 3ω² − 3`, and `ω(ω + 2)` etc. below are built from the same powers.
		let lineA: T = omegaSquared * omegaSquared + 2 * omegaCubed
		let lineB: T = 3 * omegaSquared - 3
		let line: T = lineA + lineB
		let capital: T = gamma * reciprocal
		if family == .lognormal {
			// `W = e^{(z − γ)/δ}`: the shape is unchanged by `γ` (a positive factor `e^{−γ/δ}`), the mean and spread are not.
			let factor: T = T.exp(-capital)
			let baseVariance: T = omega * excess
			let variance: T = baseVariance * factor * factor
			let mean: T = root * factor
			let spread: T = excess.squareRoot()
			let skewness: T = (omega + 2) * spread
			guard variance > 0, variance.isFinite, skewness.isFinite, line.isFinite else { return invalid }
			return (mean: mean, variance: variance, skewness: skewness, kurtosis: line)
		}
		let double: T = 2 * capital
		let triple: T = 3 * capital
		let quadruple: T = 4 * capital
		let coshDouble: T = T.cosh(double)
		let varianceFactor: T = omega * coshDouble + 1
		let variance: T = excess * varianceFactor / 2
		let mean: T = -root * T.sinh(capital)
		let excessSquared: T = excess * excess
		let shifted: T = omega + 2
		let thirdLeading: T = omega * shifted * T.sinh(triple)
		let thirdBracket: T = thirdLeading + 3 * T.sinh(capital)
		let thirdScale: T = root * excessSquared / 4
		let third: T = -thirdScale * thirdBracket
		let fourthLeading: T = omegaSquared * line * T.cosh(quadruple)
		let fourthFactor: T = omegaSquared * shifted
		let fourthMiddle: T = 4 * fourthFactor * coshDouble
		let fourthTail: T = 3 * (2 * omega + 1)
		let fourthBracket: T = fourthLeading + fourthMiddle + fourthTail
		let fourth: T = excessSquared * fourthBracket / 8
		guard variance > 0, variance.isFinite else { return invalid }
		let sigma: T = variance.squareRoot()
		let cubedSigma: T = variance * sigma
		let fourthSigma: T = variance * variance
		guard cubedSigma > 0, fourthSigma > 0 else { return invalid }
		let skewness: T = third / cubedSigma
		let kurtosis: T = fourth / fourthSigma
		return (mean: mean, variance: variance, skewness: skewness, kurtosis: kurtosis)
	}

	/// The Jacobian `(∂S/∂γ, ∂S/∂ln δ, ∂K/∂γ, ∂K/∂ln δ)` of the unbounded member's skewness `S` and kurtosis `K`, from the derivatives
	/// of Johnson's closed forms (see ``exponentialCentralMoments(family:gamma:delta:)``).
	///
	/// **Why not a difference.** Next to the lognormal line `γ` is large and negative and the moments depend on it through
	/// `cosh(2γ/δ)` and its kin, whose slope in `γ` is of the order of the distance to the line (`1e-9` at a gap of `1e-9`): a forward
	/// difference at the type's step `√ε` changes a residual of size 3 by less than one unit in its last place, so the
	/// Jacobian is rounding noise and a Newton step from the solution's own neighbourhood walks away from it (measured: skewness 0.2
	/// and kurtosis 1e-7 above the line, `Double`, residual stalls near `1e-10` against a tolerance of `3.6e-12`, every one of 51
	/// starts abandoned; the same set fits in `RealDecimal128`, whose step is `1e-17`).
	///
	/// With `ω = e^{1/δ²}`, `Ω = γ/δ`, `e = ω − 1`, the variance `V = e(ω cosh 2Ω + 1)/2`, third moment `M₃` and fourth `M₄` are
	/// functions of `(ω, Ω)`; their partials follow term by term, `S = M₃V^{-3/2}` and `K = M₄V^{-2}` by the quotient rule, and
	/// `∂Ω/∂γ = 1/δ`, `∂Ω/∂ln δ = −Ω`, `∂ω/∂ln δ = −2ω/δ²`.
	///
	/// - Returns: The Jacobian, or `nil` where the member has no moments (the same places ``exponentialCentralMoments(family:gamma:delta:)`` has none).
	static func unboundedJacobian(gamma: T, delta: T) -> (T, T, T, T)? {
		guard delta > 0, delta.isFinite, gamma.isFinite else { return nil }
		let reciprocal: T = 1 / delta
		let rate: T = reciprocal * reciprocal
		let excess: T = T.expMinusOne(rate)
		let omega: T = excess + 1
		let root: T = omega.squareRoot()
		let omegaSquared: T = omega * omega
		let omegaCubed: T = omegaSquared * omega
		let shifted: T = omega + 2
		let line: T = omegaSquared * omegaSquared + 2 * omegaCubed + 3 * omegaSquared - 3
		let lineSlope: T = 4 * omegaCubed + 6 * omegaSquared + 6 * omega
		let capital: T = gamma * reciprocal
		let sinhOne: T = T.sinh(capital)
		let coshOne: T = T.cosh(capital)
		let sinhTwo: T = T.sinh(2 * capital)
		let coshTwo: T = T.cosh(2 * capital)
		let sinhThree: T = T.sinh(3 * capital)
		let coshThree: T = T.cosh(3 * capital)
		let sinhFour: T = T.sinh(4 * capital)
		let coshFour: T = T.cosh(4 * capital)
		let excessSquared: T = excess * excess

		// Variance and its partials in `Ω` and `ω`.
		let varianceBracket: T = omega * coshTwo + 1
		let variance: T = excess * varianceBracket / 2
		let varianceCapital: T = excess * omega * sinhTwo
		let varianceOmega: T = (varianceBracket + excess * coshTwo) / 2

		// Third central moment `−√ω e² B / 4` with `B = ω(ω + 2) sinh 3Ω + 3 sinh Ω`.
		let thirdBracket: T = omega * shifted * sinhThree + 3 * sinhOne
		let thirdBracketCapital: T = 3 * omega * shifted * coshThree + 3 * coshOne
		let thirdBracketOmega: T = (2 * omega + 2) * sinhThree
		let third: T = -root * excessSquared * thirdBracket / 4
		let thirdCapital: T = -root * excessSquared * thirdBracketCapital / 4
		let thirdFirst: T = excessSquared * thirdBracket / (2 * root)
		let thirdSecond: T = 2 * excess * root * thirdBracket
		let thirdThird: T = root * excessSquared * thirdBracketOmega
		let thirdOmega: T = -(thirdFirst + thirdSecond + thirdThird) / 4

		// Fourth central moment `e² C / 8` with `C = ω² L cosh 4Ω + 4ω²(ω + 2) cosh 2Ω + 3(2ω + 1)`.
		// Split into named terms (same operations, same order): one expression of eight operators made Xcode 26.3's compiler
		// give up ("unable to type-check this expression in reasonable time"), which the newer toolchains in CI do not.
		let fourthLeading: T = omegaSquared * line * coshFour
		let fourthMiddle: T = 4 * omegaSquared * shifted * coshTwo
		let fourthConstant: T = 3 * (2 * omega + 1)
		let fourthSum: T = fourthLeading + fourthMiddle
		let fourthBracket: T = fourthSum + fourthConstant
		let fourthBracketCapital: T = 4 * omegaSquared * line * sinhFour + 8 * omegaSquared * shifted * sinhTwo
		let leadingSlope: T = 2 * omega * line + omegaSquared * lineSlope
		let middleSlope: T = 4 * (3 * omegaSquared + 4 * omega)
		let fourthBracketOmega: T = leadingSlope * coshFour + middleSlope * coshTwo + 6
		let fourth: T = excessSquared * fourthBracket / 8
		let fourthCapital: T = excessSquared * fourthBracketCapital / 8
		let fourthOmega: T = (2 * excess * fourthBracket + excessSquared * fourthBracketOmega) / 8

		guard variance > 0, variance.isFinite else { return nil }
		let sigma: T = variance.squareRoot()
		let cubedSigma: T = variance * sigma
		let fourthSigma: T = variance * variance
		guard cubedSigma > 0, fourthSigma > 0 else { return nil }
		let skewness: T = third / cubedSigma
		let kurtosis: T = fourth / fourthSigma
		let skewnessScale: T = T(3) / 2 * skewness
		let kurtosisScale: T = 2 * kurtosis
		let skewnessCapital: T = thirdCapital / cubedSigma - skewnessScale * varianceCapital / variance
		let skewnessOmega: T = thirdOmega / cubedSigma - skewnessScale * varianceOmega / variance
		let kurtosisCapital: T = fourthCapital / fourthSigma - kurtosisScale * varianceCapital / variance
		let kurtosisOmega: T = fourthOmega / fourthSigma - kurtosisScale * varianceOmega / variance
		let omegaRate: T = -2 * omega * rate
		let j11: T = skewnessCapital * reciprocal
		let j12: T = -capital * skewnessCapital + omegaRate * skewnessOmega
		let j21: T = kurtosisCapital * reciprocal
		let j22: T = -capital * kurtosisCapital + omegaRate * kurtosisOmega
		guard j11.isFinite, j12.isFinite, j21.isFinite, j22.isFinite else { return nil }
		return (j11, j12, j21, j22)
	}

	static func binomial(_ n: Int, _ k: Int) -> Int {
		guard k >= 0, k <= n else { return 0 }
		var result = 1
		for step in 0..<Swift.min(k, n - k) {
			result = result * (n - step) / (step + 1)
		}
		return result
	}

	// MARK: - The shape solve

	/// Solves `(γ, δ)` so the standardised member has the requested skewness and
	/// kurtosis.
	///
	/// Two equations in two unknowns, by Newton. The bounded member's Jacobian is analytic (see
	/// ``boundedEvaluation(gamma:delta:derivatives:)``); the others' is a finite difference of closed forms. `δ` is
	/// carried as `log δ` so it cannot step to zero or below, which is where the
	/// transforms lose their meaning.
	static func solveShape(family: JohnsonFamily, skewness: T, kurtosis: T) throws
	-> (gamma: T, delta: T) {
		guard let solved = solveShapeCounting(family: family, skewness: skewness, kurtosis: kurtosis).shape else {
			throw MomentFitError.didNotConverge
		}
		return solved
	}

	/// ``solveShape(family:skewness:kurtosis:)`` that also says how much work it did, and does not throw.
	///
	/// - Returns: The shape, or `nil` where no start converged, and the number of Newton iterations summed over every start tried
	///   (a deterministic measure of cost, which a wall-clock time is not), and the count of each start in the order tried.
	package static func solveShapeCounting(family: JohnsonFamily, skewness: T, kurtosis: T)
	-> (shape: (gamma: T, delta: T)?, iterations: Int, perStart: [Int]) {
		if family == .normal { return (shape: (gamma: 0, delta: 1), iterations: 0, perStart: []) }
		if family == .lognormal { return (shape: try? lognormalShape(skewness: skewness), iterations: 0, perStart: []) }

		var iterations = 0
		var perStart: [Int] = []
		// Three kinds of start. The grid below is a spread over `γ ∈ [−3, 3]`, `δ ∈ [1/4, 4]`, with no knowledge of the moments. The
		// others are read off the moments themselves: the leading-order member next to the impossible-moments boundary (width of
		// the order of the margin), the expansion about the normal, and the lognormal member displaced along `γ`. A derived
		// start whose position lies outside the grid's box is one the grid cannot reach and is tried first; one inside the box
		// is tried after the grid has failed, so a set that the grid solved is solved as before.
		var derived: [(gamma: T, delta: T)] = []
		if family == .bounded, let start = Self.boundaryStart(skewness: skewness, kurtosis: kurtosis) { derived.append(start) }
		derived.append(contentsOf: Self.nearNormalStarts(family: family, skewness: skewness, kurtosis: kurtosis))
		let reachGamma: T = 3
		let reachLow: T = T(1) / T(4)
		let reachHigh: T = 4
		func insideGrid(_ start: (gamma: T, delta: T)) -> Bool {
			abs(start.gamma) <= reachGamma && start.delta >= reachLow && start.delta <= reachHigh
		}
		// The outside starts are tried in the order they were generated, except that one whose residual is orders of magnitude
		// larger than another's goes after it: the starts are put in decades of the residual at the start (one evaluation each, against the
		// tens to hundreds of iterations a far start costs) and the decades are taken in order, the sort being stable. Ranking by the
		// residual itself was tried and was worse (9 iterations became 16 at skewness 1, kurtosis 3.5: a smaller residual is not a
		// nearer root), so only a difference of decades counts. The expansion about the normal puts `δ` at `2/√(K − 3)`, which for a
		// skewed set far from the normal is a member whose kurtosis is 1e27 times the request's, and Newton from there crawled 97
		// iterations (skewness 5, 1e-5 above the line, `RealDecimal128`) before the lognormal ladder's start, 14 iterations from
		// the solution, was tried. A start with no finite moments ranks last.
		func decade(_ start: (gamma: T, delta: T)) -> Int {
			guard let at = shapeEvaluation(family: family, gamma: start.gamma, logDelta: T.log(start.delta),
										   skewness: skewness, kurtosis: kurtosis) else { return Int.max }
			let size: T = Swift.max(abs(at.residual.0) + abs(at.residual.1), T.ulpOfOne)
			let exponent: T = T.log10(size).rounded(.down)
			return truncatedInteger(of: exponent) ?? Int.max
		}
		// Only for the unbounded member, whose residual is a closed form: a bounded member's costs a quadrature, and sixteen of them
		// to rank the starts doubled the time of the fits that the first start solved (measured: 0.06 s to 0.12 s at margins of 1e-5).
		let outside: [(gamma: T, delta: T)] = derived.filter { !insideGrid($0) }
		let ranked: [(start: (gamma: T, delta: T), decade: Int)] = outside.map {
			(start: $0, decade: family == .unbounded ? decade($0) : 0)
		}
		var candidates: [(gamma: T, delta: T)] = ranked.enumerated().sorted {
			$0.element.decade != $1.element.decade ? $0.element.decade < $1.element.decade : $0.offset < $1.offset
		}.map { $0.element.start }

		// Several starting points rather than one clever one. The residual surface is
		// smooth but not globally convex, and a fixed start fails on perfectly ordinary
		// moment sets; trying a spread of them is cheaper than a globalisation strategy
		// and easier to reason about.
		//
		// That is a claim about a *region* — somewhere in these thirty-five is a basin for
		// every moment set a caller can reach — and `SolveShapeSweepTests` is what tests it,
		// by generating moment sets from members of the family itself rather than by
		// inventing pairs and hoping they are attainable.
		let half: T = T(1) / T(2)
		let threeHalves: T = T(3) / T(2)
		let gammaStarts: [T] = [0, -half, half, -threeHalves, threeHalves, -3, 3]
		let deltaStarts: [T] = [half, 1, 2, 4, T(1) / T(4)]
		for gammaStart in gammaStarts {
			for deltaStart in deltaStarts { candidates.append((gamma: gammaStart, delta: deltaStart)) }
		}
		candidates.append(contentsOf: derived.filter { insideGrid($0) })

		for start in candidates {
			let attempt = newtonShapeSolve(
				family: family, skewness: skewness, kurtosis: kurtosis,
				gammaStart: start.gamma, deltaStart: start.delta)
			iterations += attempt.iterations
			perStart.append(attempt.iterations)
			if let solved = attempt.shape { return (shape: solved, iterations: iterations, perStart: perStart) }
		}
		return (shape: nil, iterations: iterations, perStart: perStart)
	}

	/// The bounded member that the moments' margin to the impossible-moments boundary selects, to leading order.
	///
	/// The boundary `K = S² + 1` is the two-point distribution, and the bounded member tends to it as `δ → 0`: `W` becomes `1`
	/// with probability `p` and `0` otherwise, where `S = (1 − 2p)/√(p(1 − p))`, that is `p = 2/(r(r + S))` with `r = √(S² + 4)`,
	/// and `γ` is the point with `P(z > γ) = p`. The margin `K − S² − 1` is `E[g(W)²]` for `g(w) = w(w − 1)/(p(1 − p))`
	/// in that limit (the quadratic `x² − Sx − 1` of the standardised variate, which vanishes on the two-point support), and
	/// `g` differs from zero only across the transition, where `W = σ(u)`: the margin is `φ(γ) δ ∫σ²(1 − σ)² du/(pq)²`
	/// with `∫σ²(1 − σ)² du = ∫₀¹ s(1 − s) ds = 1/6`. So `δ = 6 p²q² margin / φ(γ)`: `1.06 margin` at skewness zero, which
	/// an mpmath solve of the member at margin `1e-3` confirms (`9.39e-4`).
	///
	/// - Returns: The start, or `nil` where the expansion has no finite positive `δ`.
	static func boundaryStart(skewness: T, kurtosis: T) -> (gamma: T, delta: T)? {
		let beta1: T = skewness * skewness
		let margin: T = kurtosis - beta1 - 1
		guard skewness >= 0, margin > 0, margin.isFinite else { return nil }
		let root: T = (beta1 + 4).squareRoot()
		let denominator: T = root * (root + skewness)
		guard denominator > 0 else { return nil }
		let p: T = 2 / denominator
		let q: T = 1 - p
		guard p > 0, q > 0 else { return nil }
		let gamma: T = -inverseNormalCDF(p: p, mean: 0, stdDev: 1)
		let density: T = normalPDF(x: gamma, mean: 0, stdDev: 1)
		let spread: T = p * q
		let scaled: T = 6 * spread * spread
		let delta: T = scaled * margin / density
		guard gamma.isFinite, delta.isFinite, delta > 0 else { return nil }
		return (gamma: gamma, delta: delta)
	}

	/// Starting positions for moments close to the normal or to the lognormal line, where `delta` is large.
	///
	/// Two constructions, both read off the member's own expansions rather than searched for.
	///
	/// - **Near the normal.** For `W = sinh(z/δ)` the kurtosis is `3 + 4/δ² + O(δ⁻⁴)` and for the logistic
	///   `W = 1/(1 + e^{-(z-γ)/δ})` at `γ = 0` it is `3 − 2/δ² + O(δ⁻⁴)`, so a kurtosis `e` away from three puts `δ` at about
	///   `2/√e` (unbounded) or `√(2/e)` (bounded). With `γ` at zero, and at `±δ` and `±δ/2` for a skewed target.
	/// - **Near the lognormal line.** The member is that lognormal, `δ = 1/√(ln ω)` with `ω` the root of
	///   `(ω + 2)²(ω − 1) = skewness²`, displaced along `γ`: `γ = −mδ` for the unbounded member and `+mδ` for the bounded
	///   one, the member then differing from the lognormal by a term that falls off exponentially in `m`. The solution sits at
	///   `m = 2.06` for an unbounded member 3e-5 above the line and near 6 for a bounded one 2e-5 below it, and a start much
	///   past the solution makes the Jacobian nearly singular, so the ladder is wide and each rung is an independent try.
	///
	/// A start that is not finite or not positive is left out, so a target whose expansion has no real `δ` contributes none.
	static func nearNormalStarts(family: JohnsonFamily, skewness: T, kurtosis: T) -> [(gamma: T, delta: T)] {
		var starts: [(gamma: T, delta: T)] = []
		let three: T = 3
		let excess: T = abs(kurtosis - three)
		if excess > 0 {
			let root: T = excess.squareRoot()
			let estimate: T = family == .unbounded ? 2 / root : (2 / excess).squareRoot()
			if estimate.isFinite, estimate > 0 {
				let half: T = estimate / 2
				let sign: T = family == .unbounded ? -1 : 1
				starts.append((gamma: 0, delta: estimate))
				starts.append((gamma: 0, delta: half))
				starts.append((gamma: 0, delta: estimate * 2))
				starts.append((gamma: sign * estimate, delta: estimate))
				starts.append((gamma: sign * half, delta: estimate))
			}
		}
		guard skewness > 0, let lognormal = try? lognormalShape(skewness: skewness) else { return starts }
		let sign: T = family == .unbounded ? -1 : 1
		let ladder: [T] = [1, 2, 3, 4, 5, 6, 8, 10, 12, 16, 20]
		for multiple in ladder {
			let displacement: T = sign * multiple * lognormal.delta
			starts.append((gamma: displacement, delta: lognormal.delta))
		}
		return starts
	}

	/// The lognormal member's shape, which skewness alone fixes.
	///
	/// One free parameter, so there is nothing to iterate on: bisect `omega` until its
	/// `beta1` matches the requested skewness squared, then `delta = 1 / sqrt(log omega)`.
	///
	/// - Parameter skewness: The requested skewness.
	/// - Returns: `gamma` of zero and the solved `delta`.
	/// - Throws: ``MomentFitError/didNotConverge`` when the bisection lands on `omega <= 1`,
	///   where the logarithm is not positive and the shape has no meaning.
	static func lognormalShape(skewness: T) throws -> (gamma: T, delta: T) {
		let offset: T = T.ulpOfOne * T(4_096)
		var low: T = 1 + offset
		var high: T = 2
		let beta1: T = skewness * skewness
		let ceiling: T = T(1_000_000)
		while lognormalBeta1(high) < beta1 && high < ceiling { high *= 2 }
		for _ in 0..<200 {
			let middle: T = (low + high) / 2
			if lognormalBeta1(middle) < beta1 { low = middle } else { high = middle }
		}
		let omega: T = (low + high) / 2
		let logOmega: T = T.log(omega)
		guard logOmega > 0 else { throw MomentFitError.didNotConverge }
		let delta: T = 1 / logOmega.squareRoot()
		return (gamma: 0, delta: delta)
	}

	/// How far the member at `(gamma, exp(logDelta))` is from the requested moments.
	///
	/// `delta` is carried as its logarithm so a Newton step cannot reach zero or below,
	/// which is where the transforms lose their meaning.
	///
	/// - Returns: The skewness and kurtosis residuals, or `nil` where the member's moments
	///   are not finite — which a poor start reaches routinely, and which the caller treats
	///   as "abandon this start", not as an error.
	static func shapeResidual(
		family: JohnsonFamily, gamma: T, logDelta: T,
		skewness: T, kurtosis: T
	) -> (T, T)? {
		let delta: T = T.exp(logDelta)
		guard delta.isFinite, delta > 0 else { return nil }
		let moments = standardisedMoments(family: family, gamma: gamma, delta: delta)
		guard moments.skewness.isFinite, moments.kurtosis.isFinite else { return nil }
		return (moments.skewness - skewness, moments.kurtosis - kurtosis)
	}

	/// The residual at a position and, for the bounded member, its analytic Jacobian
	/// `(∂f₁/∂γ, ∂f₁/∂ln δ, ∂f₂/∂γ, ∂f₂/∂ln δ)`; `nil` where the member has no moments there.
	static func shapeEvaluation(
		family: JohnsonFamily, gamma: T, logDelta: T,
		skewness: T, kurtosis: T
	) -> (residual: (T, T), jacobian: (T, T, T, T)?)? {
		if family == .unbounded {
			guard let residual = shapeResidual(
				family: family, gamma: gamma, logDelta: logDelta, skewness: skewness, kurtosis: kurtosis) else { return nil }
			let delta: T = T.exp(logDelta)
			return (residual: residual, jacobian: unboundedJacobian(gamma: gamma, delta: delta))
		}
		guard family == .bounded else {
			guard let residual = shapeResidual(
				family: family, gamma: gamma, logDelta: logDelta, skewness: skewness, kurtosis: kurtosis) else { return nil }
			return (residual: residual, jacobian: nil)
		}
		let delta: T = T.exp(logDelta)
		guard delta.isFinite, delta > 0,
			  let evaluation = boundedEvaluation(gamma: gamma, delta: delta, derivatives: true) else { return nil }
		return (residual: (evaluation.skewness - skewness, evaluation.kurtosis - kurtosis), jacobian: evaluation.jacobian)
	}

	/// One Newton run from one starting position.
	///
	/// - Returns: The converged `(gamma, delta)`, or `nil` when this start does not reach
	///   the requested moments — the caller tries the next one — and the iterations used.
	package static func newtonShapeSolve(
		family: JohnsonFamily, skewness: T, kurtosis: T,
		gammaStart: T, deltaStart: T,
		trace: ((_ iteration: Int, _ gamma: T, _ logDelta: T, _ residual: (T, T), _ damping: T) -> Void)? = nil
	) -> (shape: (gamma: T, delta: T)?, iterations: Int) {
		var gamma = gammaStart
		var logDelta = T.log(deltaStart)
		// Both residuals within 16,384 units in the last place: `3.6e-12` for `Double` (it was the literal `1e-10`), `1.6e-29`
		// for a 34-digit decimal.
		let tolerance: T = T.ulpOfOne * T(16_384)
		var iterations = 0
		guard var current = shapeEvaluation(
			family: family, gamma: gamma, logDelta: logDelta,
			skewness: skewness, kurtosis: kurtosis) else { return (shape: nil, iterations: 0) }

		let bound: Int = iterationBound()
		for _ in 0..<bound {
			if family == .bounded, current.jacobian == nil {
				// The accepted position of a damped step was evaluated without derivatives (see `dampedStep`).
				guard let refreshed = shapeEvaluation(
					family: family, gamma: gamma, logDelta: logDelta,
					skewness: skewness, kurtosis: kurtosis) else { return (shape: nil, iterations: iterations) }
				current = refreshed
			}
			let (f1, f2) = current.residual
			if abs(f1) < tolerance && abs(f2) < tolerance {
				let polished = polishedPosition(
					family: family, gamma: gamma, logDelta: logDelta, skewness: skewness, kurtosis: kurtosis, current: current)
				let delta: T = T.exp(polished.logDelta)
				guard delta.isFinite, delta > 0 else { return (shape: nil, iterations: iterations) }
				return (shape: (gamma: polished.gamma, delta: delta), iterations: iterations + 1)
			}
			iterations += 1

			let jacobian: (T, T, T, T)
			if let analytic = current.jacobian {
				jacobian = analytic
			} else {
				guard let differenced = finiteDifferenceJacobian(
					family: family, gamma: gamma, logDelta: logDelta,
					skewness: skewness, kurtosis: kurtosis, residual: (f1, f2)) else {
					return (shape: nil, iterations: iterations)
				}
				jacobian = differenced
			}
			guard let direction = newtonDirection(jacobian: jacobian, residual: (f1, f2)) else {
				return (shape: nil, iterations: iterations)
			}
			guard let stepped = dampedStep(
				family: family, gamma: gamma, logDelta: logDelta,
				skewness: skewness, kurtosis: kurtosis,
				residual: (f1, f2), direction: direction) else {
				return (shape: nil, iterations: iterations)
			}
			gamma = stepped.gamma
			logDelta = stepped.logDelta
			current = stepped.evaluation
			trace?(iterations, gamma, logDelta, stepped.evaluation.residual, stepped.damping)
		}
		return (shape: nil, iterations: iterations)
	}

	/// One more Newton step from a position that has met the tolerance, kept only if it lowers the residual.
	///
	/// The stopping rule is a residual of 16,384 units in the last place, so a run that reaches it by a quadratic step from
	/// `1e-6` has a shape that is off by up to that (`3.6e-12` in `Double`), which a function of the shape such as the
	/// distribution function can amplify by its conditioning (measured: `1e-9` at moments near the lognormal line). A Newton step
	/// from there squares the error, to the noise of the moments themselves, for the price of one evaluation.
	static func polishedPosition(
		family: JohnsonFamily, gamma: T, logDelta: T, skewness: T, kurtosis: T,
		current: (residual: (T, T), jacobian: (T, T, T, T)?)
	) -> (gamma: T, logDelta: T) {
		let unchanged: (gamma: T, logDelta: T) = (gamma, logDelta)
		let jacobian: (T, T, T, T)
		if let analytic = current.jacobian {
			jacobian = analytic
		} else {
			guard let differenced = finiteDifferenceJacobian(
				family: family, gamma: gamma, logDelta: logDelta,
				skewness: skewness, kurtosis: kurtosis, residual: current.residual) else { return unchanged }
			jacobian = differenced
		}
		guard let direction = newtonDirection(jacobian: jacobian, residual: current.residual) else { return unchanged }
		let trialGamma: T = gamma - direction.gamma
		let trialLog: T = logDelta - direction.logDelta
		guard let trial = shapeResidual(
			family: family, gamma: trialGamma, logDelta: trialLog, skewness: skewness, kurtosis: kurtosis) else { return unchanged }
		let before: T = abs(current.residual.0) + abs(current.residual.1)
		let after: T = abs(trial.0) + abs(trial.1)
		return after < before ? (trialGamma, trialLog) : unchanged
	}

	/// The Jacobian of the residual by forward differences, for the members whose moments are closed forms.
	///
	/// The step is the square root of the type's epsilon (`1.5e-8` for `Double`, `3.2e-17` for a
	/// 34-digit decimal; it was the literal `1e-6`), the step at which truncation and rounding errors balance, and it is
	/// reciprocated once rather than divided four times. The Jacobian only steers a Newton iteration, whose stopping
	/// rule is the residual, so its own error costs iterations and not accuracy. The square root of a positive number
	/// is positive, so no zero check on the reciprocal is needed.
	static func finiteDifferenceJacobian(
		family: JohnsonFamily, gamma: T, logDelta: T,
		skewness: T, kurtosis: T, residual: (T, T)
	) -> (T, T, T, T)? {
		let (f1, f2) = residual
		let step: T = T.ulpOfOne.squareRoot()
		let inverseStep: T = 1 / step
		guard let (g1, g2) = shapeResidual(
				family: family, gamma: gamma + step, logDelta: logDelta,
				skewness: skewness, kurtosis: kurtosis),
			  let (h1, h2) = shapeResidual(
				family: family, gamma: gamma, logDelta: logDelta + step,
				skewness: skewness, kurtosis: kurtosis) else { return nil }
		let j11: T = (g1 - f1) * inverseStep
		let j12: T = (h1 - f1) * inverseStep
		let j21: T = (g2 - f2) * inverseStep
		let j22: T = (h2 - f2) * inverseStep
		return (j11, j12, j21, j22)
	}

	/// The undamped Newton direction for a Jacobian.
	///
	/// - Returns: The step to subtract from `(gamma, logDelta)`, or `nil` when the Jacobian
	///   is singular enough that the direction means nothing.
	static func newtonDirection(jacobian: (T, T, T, T), residual: (T, T)) -> (gamma: T, logDelta: T)? {
		let (f1, f2) = residual
		let (j11, j12, j21, j22) = jacobian
		let determinant: T = j11 * j22 - j12 * j21
		let singularBelow: T = T.ulpOfOne * T(64)
		guard abs(determinant) > singularBelow else { return nil }
		let deltaGamma: T = (f1 * j22 - f2 * j12) / determinant
		let deltaLog: T = (f2 * j11 - f1 * j21) / determinant
		return (gamma: deltaGamma, logDelta: deltaLog)
	}

	/// The digits of the type, `ln(1/ulpOfOne)`: 36 for `Double`, 78 for a 34-digit decimal. The scale of every bound below.
	static func typeDigits() -> T { -T.log(T.ulpOfOne) }

	/// How many halvings of a Newton step one line search may make: `⌈log₂ digits⌉`, which is also how many full steps the
	/// quadratic phase of a Newton iteration needs to take the correct digits from one to all of them (6 for `Double`, 7 for
	/// a 34-digit decimal).
	///
	/// A step that has to be cut by more than that is one on which the residual's curvature exceeds the linear model's
	/// prediction by a factor of `digits` or more; the iterate is then not within the quadratic convergence radius of any root, and
	/// the iterations that follow creep at a damping that does not recover (the runs this replaces went on for 50 to 170
	/// iterations at damping `1/128` and below, with the residual falling by a fraction of a percent each step). The
	/// start is abandoned, and the next one is tried: the shape solve's starts are many, and its cost is the failing ones.
	static func halvingLimit() -> Int {
		let digits: T = typeDigits()
		let levels: T = T.log2(digits)
		return truncatedInteger(of: levels.rounded(.up)) ?? 7
	}

	/// How many Newton iterations one start may take: `⌈1.5 digits⌉ + ⌈log₂ digits⌉ + 2`, 62 for `Double` and 126 for a
	/// 34-digit decimal.
	///
	/// `ln δ` of a representable solution lies between `ln ulpOfOne` (a narrower member is the two-point distribution to the
	/// type; see ``boundedQuadratureNodes(gamma:delta:)``) and `½ ln(1/ulpOfOne)` (a member closer to the normal than
	/// the family's own tolerance is selected as the normal), a range of `1.5 digits`; a Newton step on a residual that
	/// varies like `δ` or `δ⁻²` moves `ln δ` by at least `½`, so a start that converges has crossed the range by then, and
	/// takes `⌈log₂ digits⌉` steps more to finish. Reaching the bound is `didNotConverge`, never an answer.
	static func iterationBound() -> Int {
		let digits: T = typeDigits()
		let range: T = digits * 3 / 2
		let finishing: T = T.log2(digits)
		let total: T = range.rounded(.up) + finishing.rounded(.up) + 2
		return truncatedInteger(of: total) ?? 200
	}

	/// Halves the step until it actually reduces the residual, at most ``halvingLimit()`` times.
	///
	/// An undamped Newton step from a poor start routinely throws `logDelta` far enough
	/// that the moments overflow, so the direction is accepted only where it improves on
	/// where it started. The undamped step is evaluated with its derivatives (a converging start accepts it, and the next
	/// iteration needs them); the halved ones without, and the next iteration evaluates the one it accepts.
	///
	/// - Returns: The accepted position and its evaluation, or `nil` when the halvings do not improve — at
	///   which point this start is abandoned rather than stepped anyway.
	static func dampedStep(
		family: JohnsonFamily, gamma: T, logDelta: T,
		skewness: T, kurtosis: T,
		residual: (T, T), direction: (gamma: T, logDelta: T)
	) -> (gamma: T, logDelta: T, damping: T, evaluation: (residual: (T, T), jacobian: (T, T, T, T)?))? {
		let (f1, f2) = residual
		var damping: T = 1
		for halving in 0...halvingLimit() {
			let trialGamma: T = gamma - damping * direction.gamma
			let trialLog: T = logDelta - damping * direction.logDelta
			let trial: (residual: (T, T), jacobian: (T, T, T, T)?)?
			if halving == 0 {
				trial = shapeEvaluation(
					family: family, gamma: trialGamma, logDelta: trialLog, skewness: skewness, kurtosis: kurtosis)
			} else if let value = shapeResidual(
				family: family, gamma: trialGamma, logDelta: trialLog, skewness: skewness, kurtosis: kurtosis) {
				trial = (residual: value, jacobian: nil)
			} else {
				trial = nil
			}
			if let accepted = trial, abs(accepted.residual.0) + abs(accepted.residual.1) < abs(f1) + abs(f2) {
				return (gamma: trialGamma, logDelta: trialLog, damping: damping, evaluation: accepted)
			}
			damping /= 2
		}
		return nil
	}
}
