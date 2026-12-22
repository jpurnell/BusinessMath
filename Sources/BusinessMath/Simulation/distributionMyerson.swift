//
//  distributionMyerson.swift
//  BusinessMath
//

import Foundation
import Numerics

/// A Myerson distribution: a three-point elicitation turned into a continuous one.
///
/// Someone who knows a business well can rarely name a distribution, but can usually
/// name three numbers — a low case, a most-likely case and a high case — and say how
/// confident they are in the outer two. The Myerson distribution is the standard way
/// to turn that into something you can sample.
///
/// Binds Risk Solver's `PsiMyerson(low, mode, high, probability)`.
///
/// ```swift
/// // A revenue forecast: 5th percentile 80, median 100, 95th percentile 150.
/// if let revenue = DistributionMyerson(low: 80, mode: 100, high: 150) {
///     print(revenue.quantile(0.5))    // 100.0 — the mode is the median
///     print(revenue.quantile(0.05))   // 80.0
///     print(revenue.quantile(0.95))   // 150.0
/// }
/// ```
///
/// ## What it is underneath
///
/// A shifted lognormal, chosen so the three elicited points land exactly where they
/// were elicited. Writing `z` for the standard normal quantile at the confidence
/// level and `b = (high − mode)/(mode − low)` for the asymmetry:
///
/// ```
/// Q(p) = mode + (high − mode) · (b^(Φ⁻¹(p)/z) − 1) / (b − 1)      b ≠ 1
/// Q(p) = mode + (high − low)/(2z) · Φ⁻¹(p)                        b = 1
/// ```
///
/// The `b = 1` branch is not a special case bolted on: when the two arms are equal
/// the general form is `0/0`, and its limit is exactly the normal distribution above.
/// A symmetric elicitation gives a symmetric distribution, which is the answer anyone
/// would expect and is worth having fall out of the algebra rather than being
/// asserted.
///
/// ## Why the three points come back exactly
///
/// This is the whole point of the family, and it is checkable without reference to
/// any other implementation — §2.2 of the coverage proposal. At `p = 0.5`,
/// `Φ⁻¹(p) = 0`, so `b⁰ = 1` and the numerator vanishes: `Q(0.5) = mode`. At the
/// upper confidence point `Φ⁻¹(p) = z`, so `b¹ = b` and the fraction is 1:
/// `Q = mode + (high − mode) = high`. At the lower point the same algebra gives
/// `mode − (mode − low) = low`.
///
/// So the elicited numbers are not fitted, they are reproduced. `DistributionMyerson`
/// is exact where a moment-matched alternative would be approximate.
///
/// ## Support
///
/// Unbounded on the long side and bounded on the short one, which is what makes it
/// suitable for quantities that cannot go below zero but have no ceiling — revenue,
/// duration, cost. For a right-skewed elicitation (`b > 1`) the lower bound is
/// `mode − (high − mode)/(b − 1)`; for a left-skewed one the bound is above. A
/// symmetric elicitation is unbounded both ways, being a normal.
public struct DistributionMyerson<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The low case, returned exactly by `quantile((1 − probability)/2)`.
	public let low: T

	/// The most likely case, which is also the median.
	public let mode: T

	/// The high case, returned exactly by `quantile(1 − (1 − probability)/2)`.
	public let high: T

	/// The confidence that a draw falls between `low` and `high`.
	public let probability: T

	/// `Φ⁻¹` at the upper confidence point — the `z` in the formulas above.
	@usableFromInline let z: T

	/// `(high − mode)/(mode − low)`, the asymmetry of the elicitation.
	///
	/// Greater than one means the upper arm is longer, which is the usual shape for a
	/// quantity with a floor and no ceiling.
	public let asymmetry: T

	/// Whether the two arms are equal to working precision, in which case the
	/// distribution is normal and the general formula is `0/0`.
	@usableFromInline let isSymmetric: Bool

	/// `high − mode`, and `1/(b − 1)` and `1/log(b)` for the asymmetric branch —
	/// formed once here, beside the guards that prove each divisor non-zero.
	@usableFromInline let upperArm: T
	@usableFromInline let inverseAsymmetryLessOne: T
	@usableFromInline let inverseLogAsymmetry: T
	/// `b − 1`, kept alongside its reciprocal so the CDF can use `log1p` on it.
	@usableFromInline let asymmetryLessOne: T
	/// `log b`, computed as `log1p(b − 1)` so it stays exact as `b` approaches 1.
	@usableFromInline let logAsymmetry: T

	/// The standard deviation of the normal branch, `(high − low)/(2z)`.
	@usableFromInline let symmetricScale: T

	/// `1/z`, `1/symmetricScale` and `1/upperArm`, formed once in the initialiser
	/// where the guards proving each divisor non-zero sit on the adjacent lines. The
	/// hot paths then multiply, keeping each division beside the invariant that makes
	/// it safe instead of leaving a bare divide far from its proof.
	@usableFromInline let inverseZ: T
	@usableFromInline let inverseSymmetricScale: T
	@usableFromInline let inverseUpperArm: T

	/// Creates a Myerson distribution from a three-point elicitation.
	///
	/// - Parameters:
	///   - low: The low case. Must be strictly below `mode`.
	///   - mode: The most likely case, which becomes the median.
	///   - high: The high case. Must be strictly above `mode`.
	///   - probability: The confidence that a draw lies between `low` and `high`,
	///     in the open interval (0, 1). Defaults to 0.9, so `low` and `high` are the
	///     5th and 95th percentiles — the convention Risk Solver uses and the one
	///     most elicitation protocols are written around.
	/// - Returns: `nil` unless `low < mode < high` and every value is finite, or if
	///   `probability` is outside (0, 1). A collapsed arm is refused rather than
	///   nudged: `mode == low` means the elicitation says the median is also the
	///   lower confidence bound, which is not a statement this family can represent,
	///   and inventing a small positive width would answer a question nobody asked.
	@inlinable
	public init?(low: T, mode: T, high: T, probability: T = T(9) / T(10)) {
		guard low.isFinite, mode.isFinite, high.isFinite else { return nil }
		guard low < mode, mode < high else { return nil }
		guard probability > 0, probability < 1 else { return nil }

		self.low = low
		self.mode = mode
		self.high = high
		self.probability = probability

		// The upper confidence point. For probability 0.9 this is Φ⁻¹(0.95) ≈ 1.6449.
		// From the tail, `−Φ⁻¹(t)`, not `Φ⁻¹(1 − t)`: forming `1 − t` rounds it, and the quantile there is the mirror of the
		// tail anyway, so the rounding was pure loss — amplified by `1/(φ(z) z)` in `z`, and by `s²` in the cdf at a
		// standard score of `s` (about 100 at the bounded end of `MyersonConditioningTests`).
		let upperTail: T = (1 - probability) / 2
		let lowerQuantile: T = inverseNormalCDF(p: upperTail, mean: 0, stdDev: 1)
		let zValue: T = -lowerQuantile
		guard zValue.isFinite, zValue > 0 else { return nil }
		self.z = zValue

		let lowerArm: T = mode - low
		let upper: T = high - mode
		guard lowerArm > 0, upper > 0 else { return nil }
		self.upperArm = upper

		let ratio: T = upper / lowerArm
		guard ratio.isFinite, ratio > 0 else { return nil }
		let ratioLessOne: T = myersonAsymmetryLessOne(low: low, mode: mode, high: high)
		self.asymmetry = ratio

		// Only where `b − 1` is not a normal number: zero, subnormal, or non-finite. Those
		// are exactly the offsets whose reciprocal overflows, and they are the only ones the
		// general form cannot handle.
		//
		// The window used to be `1e-9`, on the reasoning that the general formula lost more
		// to cancellation in `b − 1` than the limit lost by being a limit. That was true of
		// the formula as written — `pow(b, r) − 1` discards the information the answer is
		// made of when `b` is near 1 — and it made the branch *least* accurate exactly where
		// it handed over. Measured at `b − 1 = 1e-9`, the quantile sat 4.89e-6 from the
		// limit where the perturbation justifies 5e-8: about a hundred times too far.
		//
		// `expm1(r · log1p(b − 1))` never forms `bʳ` and never subtracts 1 from something
		// near 1, so it is exact to rounding at any `b`, and the window can close to nothing.
		let symmetric = !(ratio - 1).isNormal
		self.isSymmetric = symmetric

		let span: T = high - low
		let twiceZ: T = 2 * zValue
		guard twiceZ > 0 else { return nil }
		let scale: T = span / twiceZ
		guard scale > 0 else { return nil }
		self.symmetricScale = scale
		self.inverseZ = 1 / zValue
		self.inverseSymmetricScale = 1 / scale
		self.inverseUpperArm = 1 / upper

		if symmetric {
			self.inverseAsymmetryLessOne = 0
			self.inverseLogAsymmetry = 0
			self.asymmetryLessOne = 0
			self.logAsymmetry = 0
		} else {
			let offset: T = ratioLessOne
			// `log1p(b − 1)` rather than `log(b)`: the two agree away from 1, and only the
			// first keeps its significant digits as `b` approaches it.
			let logRatio: T = T.log(onePlus: offset)
			guard offset.isFinite, offset != 0, logRatio != 0, logRatio.isFinite else { return nil }
			self.inverseAsymmetryLessOne = 1 / offset
			self.inverseLogAsymmetry = 1 / logRatio
			self.asymmetryLessOne = offset
			self.logAsymmetry = logRatio
		}
	}

	/// The value below which a draw falls with probability `p`.
	///
	/// - Parameter p: A probability in the open interval (0, 1).
	/// - Returns: The quantile. Exactly `low`, `mode` and `high` at the three
	///   elicited probabilities.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0, p < 1 else { return p <= 0 ? -T.infinity : T.infinity }
		let standard: T = inverseNormalCDF(p: p, mean: 0, stdDev: 1)
		guard standard.isFinite else { return standard > 0 ? T.infinity : -T.infinity }

		if isSymmetric {
			return mode + symmetricScale * standard
		}
		let exponent: T = standard * inverseZ
		// `bʳ − 1` written so the subtraction never happens. `pow(b, r) - 1` loses every
		// significant digit when `bʳ` is near 1, which is the whole near-symmetric regime.
		let scaled: T = exponent * logAsymmetry
		let shifted: T = T.expMinusOne(scaled)
		let weighted: T = upperArm * shifted
		return mode + weighted * inverseAsymmetryLessOne
	}

	/// The density, by the chain rule on `cdf(_:)`.
	///
	/// **In closed form, not numerically.** Myerson is defined by its quantile, which is the
	/// case the proposal named as the one where a numerical derivative would be legitimate —
	/// but its CDF is written out here rather than root-found, so the derivative is too.
	///
	/// Symmetric: a normal density at the mode. Otherwise the CDF is `Φ(z·ln(1 + d)/ln b)`
	/// for `d` the scaled deviation, so the density is that normal density times
	/// `z/(ln b · (1 + d))` times the scaling — each factor one link of the chain.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero beyond the bounded end of the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }

		if isSymmetric {
			let standardised: T = (x - mode) * inverseSymmetricScale
			let normal: T = johnsonKernel(standardised)
			return normal * inverseSymmetricScale
		}

		let deviation: T = x - mode
		let scaled: T = deviation * inverseUpperArm
		let displacement: T = scaled * asymmetryLessOne
		let (inner, logInner) = innerAndLogarithm(x: x, displacement: displacement)
		// Past the bounded end there is no density, for the same reason `cdf(_:)` saturates.
		guard inner > 0 else { return 0 }

		let standard: T = z * logInner * inverseLogAsymmetry
		let normal: T = johnsonKernel(standard)
		// d(standard)/dx: the logarithm's derivative, then the scaling into `displacement`.
		let slope: T = z * inverseLogAsymmetry
		let slopeOverInner: T = slope / inner
		let widened: T = slopeOverInner * asymmetryLessOne
		let chain: T = widened * inverseUpperArm
		return normal * Swift.abs(chain)
	}

	/// The probability that a draw falls at or below `x`.
	///
	/// - Parameter x: Any value. Outside the support this returns 0 or 1 rather than
	///   failing, and an infinity is answered with the same limit; a `nan` is `nan`, not
	///   the 0 the `isFinite` guard below used to give it.
	/// - Returns: A probability in [0, 1], or `nan` for a `nan` `x` — see
	///   ``ContinuousDistribution/cdf(_:)``.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x.isFinite else { return x > 0 ? 1 : 0 }

		if isSymmetric {
			let deviation: T = x - mode
			let standardised: T = deviation * inverseSymmetricScale
			return normalCDF(x: standardised, mean: 0, stdDev: 1)
		}

		// Invert the quantile: b^(Φ⁻¹(p)/z) = 1 + (x − mode)(b − 1)/(high − mode).
		let deviation: T = x - mode
		let scaled: T = deviation * inverseUpperArm
		let displacement: T = scaled * asymmetryLessOne
		// `log1p` on the displacement, matching `expm1` in the quantile: the two are
		// inverses of each other and both avoid forming a value near 1 only to take its
		// logarithm. Near the bounded end, two words (``innerAndLogarithm(x:displacement:)``).
		let (inner, logInner) = innerAndLogarithm(x: x, displacement: displacement)

		// Off the bounded end of the support. The bound is where `inner` reaches zero,
		// and beyond it there is no `p` to solve for — the distribution simply does not
		// reach. Answering 0 or 1 is the protocol's requirement and is also the truth.
		guard inner > 0 else { return asymmetryLessOne > 0 ? 0 : 1 }

		let standard: T = z * logInner * inverseLogAsymmetry
		return normalCDF(x: standard, mean: 0, stdDev: 1)
	}

	/// `1 + d` and `ln(1 + d)` for the displacement `d = (x − mode)(b − 1)/(high − mode)`.
	///
	/// Where `1 + d` is at least one half, `d` rounded in one word is enough: `log1p` there has a condition number below 1.5.
	/// Below one half, toward the bounded end of the support, `1 + d` is a difference of two numbers of size one and the
	/// relative rounding of `d` becomes an absolute error of `1 + d`, amplified by `1/(1 + d)`: 23 digits of 34 in
	/// `RealDecimal128` at `1 + d = 1.8e-10` (`MyersonConditioningTests`). There it is formed from the exact inputs in two
	/// words by ``myersonBoundedEndInner(x:low:mode:high:)``. A non-positive first estimate is recomputed too, so a point just
	/// inside the bound is not refused by the rounding of `d`.
	///
	/// - Returns: `inner` (zero or negative beyond the bound, where `logInner` is not used) and `logInner`.
	@inlinable
	func innerAndLogarithm(x: T, displacement: T) -> (inner: T, logInner: T) {
		let inner: T = 1 + displacement
		let half: T = T(1) / T(2)
		if inner < half, let words = myersonBoundedEndInner(x: x, low: low, mode: mode, high: high) {
			return words
		}
		guard inner > 0 else { return (inner, -T.infinity) }
		return (inner, T.log(onePlus: displacement))
	}
}

/// `b − 1 = (high − mode)/(mode − low) − 1` for a Myerson elicitation, to a few units of rounding however near `b` is to one.
///
/// Formed as `((high − mode) − (mode − low))/(mode − low)` with each arm an exact two-word difference, so the subtraction of
/// the arms cancels nothing that was rounded. `ratio − 1` instead rounds the ratio first: a relative error of `ε b/(b − 1)`,
/// which near the bounded end of the support reaches `1 + d` undivided.
@inlinable
func myersonAsymmetryLessOne<T: Real>(low: T, mode: T, high: T) -> T {
	let upper = DoubleWord<T>.exactDifference(high, mode)
	let lower = DoubleWord<T>.exactDifference(mode, low)
	let skewHigh: T = upper.high - lower.high
	let skewLow: T = upper.low - lower.low
	let skew: T = skewHigh + skewLow
	let lowerRounded: T = lower.rounded
	return skew / lowerRounded
}

/// `1 + d` and `ln(1 + d)` for `d = (x − mode)(b − 1)/(high − mode)`, `b = (high − mode)/(mode − low)`, from the exact inputs in
/// two words; `nil` where a value is beyond the range in which the words can be split.
///
/// `1 + d = 1 + ((x − mode)/(high − mode)) · (((high − mode) − (mode − low))/(mode − low))`: every difference of inputs is
/// exact as a ``DoubleWord``, each quotient is good to about twice the type's digits, and the sum with one is then exact to
/// that precision whatever the cancellation. Rounded to one word `1 + d` carries a relative error of the type's own `ε`,
/// where the single-word form `1 + (x − mode)(1/(high − mode))(b − 1)` carries `ε/(1 + d)`.
///
/// - Returns: `inner = 1 + d` rounded to the type and `logInner = ln(1 + d)` from both words (`-∞` where `inner` is not
///   positive, beyond the bound, where the caller does not use it).
@inlinable
func myersonBoundedEndInner<T: Real>(x: T, low: T, mode: T, high: T) -> (inner: T, logInner: T)? {
	let arithmetic = DoubleWordArithmetic<T>()
	let range: T = T.sqrt(T.greatestFiniteMagnitude) / (4 * arithmetic.splitter)
	guard abs(x) < range, abs(low) < range, abs(mode) < range, abs(high) < range else { return nil }
	let deviation = DoubleWord<T>.exactDifference(x, mode)
	let upper = DoubleWord<T>.exactDifference(high, mode)
	let lower = DoubleWord<T>.exactDifference(mode, low)
	let skew = arithmetic.subtract(upper, lower)
	let position = arithmetic.divide(deviation, upper)
	let asymmetryLessOne = arithmetic.divide(skew, lower)
	guard abs(position.high) < range, abs(asymmetryLessOne.high) < range else { return nil }
	let displacement = arithmetic.multiply(position, asymmetryLessOne)
	let inner = arithmetic.add(displacement, T(1))
	let rounded: T = inner.rounded
	guard inner.high > 0, rounded > 0 else { return (rounded, -T.infinity) }
	return (rounded, wordLogarithm(inner))
}
