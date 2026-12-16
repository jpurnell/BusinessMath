//
//  distributionHypSecant.swift
//  BusinessMath
//

import Foundation
import Numerics

/// A hyperbolic secant distribution: symmetric, bell-shaped, and heavier in the tails
/// than a normal.
///
/// Binds Risk Solver's `PsiHypSecant(loc, scale)`.
///
/// ```swift
/// if let error = DistributionHypSecant(loc: 0, scale: 1) {
///     print(error.cdf(0))   // 0.5 — symmetric about loc
/// }
/// ```
///
/// ## `scale` is the standard deviation here, and is not in SciPy
///
/// This is the parameterisation trap the coverage proposal warns about in §2.1, and it
/// is worth stating plainly because both conventions look identical from the outside.
///
/// The *standard* hyperbolic secant has density `1/(π·cosh x)` and quantile
/// `ln(tan(πu/2))`. `scipy.stats.hypsecant(loc, scale)` shifts and stretches that
/// directly, so its `scale` is a plain scale factor. Frontline's quantile instead reads
///
/// ```
/// Q(u) = loc + scale·(2/π)·ln(tan(πu/2))
/// ```
///
/// and that extra `2/π` is not decoration. The standard form has variance `π²/4`, so
/// dividing by `π/2` normalises it to variance one — which makes **Frontline's `scale`
/// the standard deviation**.
///
/// Binding Frontline's argument straight to SciPy's would produce a distribution too
/// wide by a factor of `π/2 ≈ 1.571`. Worse, a test that converted both sides the same
/// wrong way would agree perfectly and prove nothing, which is exactly the failure §2.1
/// describes. `hypSecantScaleIsStandardDeviation` measures the sample standard
/// deviation against the argument to pin the convention down.
///
/// ## The formulas
///
/// ```
/// Q(u) = loc + (2·scale/π)·ln(tan(πu/2))
/// F(x) = (2/π)·arctan(exp(π·(x − loc)/(2·scale)))
/// ```
///
/// The second is the first rearranged, and the pair round-trips by construction.
public struct DistributionHypSecant<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The numeric type produced by this distribution.

	/// The centre of the distribution, which is also its mean and median.
	public let loc: T

	/// The standard deviation — see the note on the type. Positive.
	public let scale: T

	/// Creates a hyperbolic secant distribution.
	///
	/// - Parameters:
	///   - loc: The centre. Any finite value.
	///   - scale: The **standard deviation**, positive and finite. Not SciPy's scale
	///     parameter; the two differ by `π/2`.
	/// - Returns: `nil` if `scale` is not positive and finite, or if `loc` is not
	///   finite.
	@inlinable
	public init?(loc: T, scale: T) {
		guard loc.isFinite, scale > 0, scale.isFinite else { return nil }
		self.loc = loc
		self.scale = scale

		// `spread` is the 2·scale/π of the quantile formula, which is just
		// `scale · (2/π)`. Formed here, on the line after the guard proving `scale`
		// positive, so `cdf` and `quantile` multiply rather than divide.
		let halfTurn: T = T.pi
		guard halfTurn > 0 else { return nil }
		let ratio: T = 2 / halfTurn
		self.piOverTwo = halfTurn / 2
		self.twoOverPi = ratio
		let widened: T = scale * ratio
		guard widened > 0 else { return nil }
		self.spread = widened
		self.inverseSpread = 1 / widened
	}

	/// `2·scale/π`, the multiplier in the quantile formula.
	/// `π/2`, formed once so no hot path divides by a variable.
	@usableFromInline let piOverTwo: T

	/// `2/π`, formed once in `init`. Naming the ratio keeps the division out of the hot
	/// paths, which multiply by it.
	@usableFromInline let twoOverPi: T

	@usableFromInline let spread: T

	/// `1/spread`, used by ``cdf(_:)``.
	@usableFromInline let inverseSpread: T

	/// The density: sech(z) / (2s) scaled, for z = π(x − μ)/(2s).
	///
	/// Written through `cosh` rather than `1/cosh`, and guarded on overflow: past an argument
	/// of about 710 `cosh` is infinite and the density is legitimately zero, which is the
	/// limit rather than a failure.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, strictly positive on the finite range.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard scale > 0 else { return T.nan }
		let exponent: T = (x - loc) * inverseSpread
		let cosine = T.cosh(exponent)
		guard cosine.isFinite, cosine > 0 else { return 0 }
		let denominator: T = T.pi * cosine
		guard denominator > 0 else { return 0 }
		return inverseSpread / denominator
	}

	/// P(X ≤ x).
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		let exponent: T = (x - loc) * inverseSpread
		// `exp` overflows to infinity for an exponent past about 710, where `atan(∞)`
		// is π/2 and the CDF is 1 — the correct limit, reached without a NaN.
		let scaled: T = T.atan(T.exp(exponent))
		return scaled * twoOverPi
	}

	/// The value at which the CDF equals `p`.
	///
	/// - Parameter p: A probability in the open interval (0, 1). The support is
	///   unbounded, so the endpoints are infinite; they return ∓`Double.infinity`
	///   rather than a NaN, which is the honest answer to `quantile(0)`.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return -.infinity }
		guard p < 1 else { return .infinity }
		// `tan(pi p / 2)` for `p` near one sits beside the pole and loses the answer. `tan(pi/2 - t) = 1/tan t`, so above the
		// median the quantile is the mirror image taken at the exact complement `1 - p`.
		let half: T = T(1) / T(2)
		if p > half {
			let mirrored: T = (1 - p) * piOverTwo
			let mirroredTangent: T = T.tan(mirrored)
			let mirroredStandard: T = T.log(mirroredTangent)
			return loc - spread * mirroredStandard
		}
		let angle: T = p * piOverTwo
		let tangent: T = T.tan(angle)
		let standardised: T = T.log(tangent)
		return loc + spread * standardised
	}
}
