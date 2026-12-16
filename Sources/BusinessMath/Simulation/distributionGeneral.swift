//
//  distributionGeneral.swift
//  BusinessMath
//

import Foundation
import Numerics

/// A distribution stated by its density: a piecewise-linear probability density
/// through weighted points the caller supplies.
///
/// The companion to ``DistributionCumul``. Where that one takes points on the
/// cumulative curve, this takes the *shape* of the density and normalises it — which
/// is the more natural way to say "twice as likely around here as around there"
/// without having to work out the percentiles that implies.
///
/// Binds Risk Solver's `PsiGeneral(a, b, {x₁..xₙ}, {w₁..wₙ})`.
///
/// ```swift
/// // A hump centred on 5, tailing off toward both bounds.
/// if let shape = DistributionGeneral(lower: 0, upper: 10,
///                                    values: [2, 5, 8],
///                                    weights: [1, 4, 1]) {
///     print(shape.quantile(0.5))   // 5, by symmetry
/// }
/// ```
///
/// ## Weights are relative, not probabilities
///
/// They need not sum to anything in particular. `[1, 4, 1]` and `[10, 40, 10]` describe
/// the same distribution; only the ratios matter. The curve is scaled so the area under
/// it is one.
///
/// ## The density at the bounds, which the reference does not state
///
/// Frontline defines `PsiGeneral` as "a custom continuous distribution with lower and
/// upper bounds equal to a and b … and with user specified values and corresponding
/// weights", and says it is "similar to a `PsiCumul` … where the probabilities are
/// calculated using the weights". It does not say what the density is at `a` and `b`
/// when no point is supplied there, and that changes the distribution.
///
/// **This type takes the density to be zero at any bound not given an explicit point.**
/// So `lower: 0, upper: 10, values: [2, 5, 8]` describes a density rising from zero at
/// 0, through the three weights, and falling back to zero at 10. Supplying a point at a
/// bound overrides that: `values: [0, 5, 10]` anchors the density to the weights you
/// give there.
///
/// The reason to pick this reading over constant extrapolation is that it is the one
/// the caller can override. If the intent were a non-zero density at the bound, saying
/// so takes one more point; if the convention were extrapolation, a caller wanting zero
/// at the bound would have no way to ask for it, since a point *at* the bound with
/// weight zero and constant extrapolation are the same thing. A convention that can be
/// overridden is safer than one that cannot.
///
/// Where the distinction matters to a result, state the endpoints explicitly and the
/// question does not arise.
///
/// ## The mathematics
///
/// Between consecutive knots the density is linear, so each segment contributes a
/// trapezoid of area `(w₁ + w₂)·(x₂ − x₁)/2` and the CDF over that segment is a
/// **quadratic** in `x`. Inverting it means solving that quadratic:
///
/// ```
/// F(x) = F(x₁) + [w₁·t + (w₂ − w₁)·t²/2]·(x₂ − x₁)/A ,  t = (x − x₁)/(x₂ − x₁)
/// ```
///
/// where `A` is the total unnormalised area. For a segment of constant weight the
/// quadratic term vanishes and the inverse is linear; ``quantile(_:)`` solves the
/// quadratic in a form that reduces to that line, with no division by the vanishing coefficient.
///
/// - SeeAlso: ``DistributionCumul``
public struct DistributionGeneral<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The lower bound of the support.
	public let lower: T

	/// The upper bound of the support.
	public let upper: T

	/// Knot abscissae, spanning `lower` to `upper`.
	@usableFromInline let xs: [T]

	/// Normalised density at each knot, so the area under the curve is one.
	@usableFromInline let densities: [T]

	/// Cumulative probability at each knot. First entry 0, last exactly 1.
	@usableFromInline let cumulative: [T]

	/// The probability above each knot: the area of the segments to its right, summed from the top. First entry
	/// exactly 1, last 0. The quantile of an upper-tail probability reads this instead of `1 - cumulative`, which
	/// subtracts a rounded running sum from one and so keeps none of a probability like `1e-25`.
	@usableFromInline let survival: [T]

	/// Creates a distribution from the shape of its density.
	///
	/// - Parameters:
	///   - lower: The lower bound.
	///   - upper: The upper bound. Must exceed `lower`.
	///   - values: Abscissae, strictly increasing, each within `lower...upper`.
	///   - weights: A relative density at each of `values`. Non-negative and finite,
	///     not all zero.
	/// - Returns: `nil` if the arrays differ in length or are empty, if anything is
	///   non-finite, if `values` is not strictly increasing or strays outside the
	///   bounds, if any weight is negative, or if the resulting curve encloses no area.
	@inlinable
	public init?(lower: T, upper: T, values: [T], weights: [T]) {
		guard lower.isFinite, upper.isFinite, upper > lower else { return nil }
		guard !values.isEmpty, values.count == weights.count else { return nil }
		guard values.allSatisfy({ $0.isFinite }), weights.allSatisfy({ $0.isFinite }) else {
			return nil
		}
		guard values.allSatisfy({ $0 >= lower && $0 <= upper }) else { return nil }
		guard weights.allSatisfy({ $0 >= 0 }) else { return nil }
		for i in 1..<values.count where values[i] <= values[i - 1] { return nil }

		// Anchor the curve at each bound not already carrying a point — see the note on
		// the type about why the anchor is zero and why that is the overridable choice.
		var knotX = values
		var knotW = weights
		if let first = values.first, first > lower {
			knotX.insert(lower, at: 0)
			knotW.insert(0, at: 0)
		}
		if let last = values.last, last < upper {
			knotX.append(upper)
			knotW.append(0)
		}

		// Trapezoidal area under the unnormalised curve.
		var area: T = 0
		for i in 1..<knotX.count {
			let span: T = knotX[i] - knotX[i - 1]
			let averageHeight: T = (knotW[i] + knotW[i - 1]) / 2
			area += span * averageHeight
		}
		guard area > 0, area.isFinite else { return nil }

		// `area` is positive, guarded on the line above.
		let inverseArea: T = 1 / area
		let normalised: [T] = knotW.map { $0 * inverseArea }

		// One reciprocal per segment; each span is positive because the abscissae
		// strictly increase and the anchors sit outside them.
		var spanReciprocals: [T] = []
		spanReciprocals.reserveCapacity(knotX.count - 1)
		for i in 1..<knotX.count {
			let span: T = knotX[i] - knotX[i - 1]
			guard span > 0 else { return nil }
			spanReciprocals.append(1 / span)
		}

		var running: T = 0
		var sums: [T] = [0]
		sums.reserveCapacity(knotX.count)
		for i in 1..<knotX.count {
			let span: T = knotX[i] - knotX[i - 1]
			let averageHeight: T = (normalised[i] + normalised[i - 1]) / 2
			running += span * averageHeight
			sums.append(running)
		}
		// Pin the top. The trapezoids sum to one only to within rounding, and both
		// `cdf` and `quantile` rely on the last entry being exactly the upper limit.
		sums[sums.count - 1] = 1

		// The same areas summed from the other end, so that a probability in the upper tail is measured from the
		// top. The first entry is pinned for the reason the last of `sums` is.
		var above: [T] = [T](repeating: 0, count: knotX.count)
		var fromTop: T = 0
		for i in stride(from: knotX.count - 1, to: 0, by: -1) {
			let span: T = knotX[i] - knotX[i - 1]
			let averageHeight: T = (normalised[i] + normalised[i - 1]) / 2
			fromTop += span * averageHeight
			above[i - 1] = fromTop
		}
		above[0] = 1

		self.lower = lower
		self.upper = upper
		self.xs = knotX
		self.densities = normalised
		self.cumulative = sums
		self.survival = above
		self.inverseSpans = spanReciprocals
	}

	/// `1/(xs[i] − xs[i−1])` for each segment, formed in the initialiser beside the
	/// guard proving each span positive.
	@usableFromInline let inverseSpans: [T]

	/// The normalised probability density at `x`, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x >= lower, x <= upper else { return 0 }
		for i in 1..<xs.count where x <= xs[i] {
			let position: T = (x - xs[i - 1]) * inverseSpans[i - 1]
			let rise: T = densities[i] - densities[i - 1]
			// Interpolate from the nearer knot. From the left knot, a density that falls to zero at the right knot is
			// a difference of two numbers of the size of `densities[i - 1]` and keeps nothing of a value 1e-13 of that.
			guard position > T(1) / T(2) else { return densities[i - 1] + position * rise }
			let remaining: T = (xs[i] - x) * inverseSpans[i - 1]
			return densities[i] - remaining * rise
		}
		return densities[densities.count - 1]
	}

	/// P(X ≤ x). Quadratic within each segment, because the density is linear there.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > lower else { return 0 }
		guard x < upper else { return 1 }

		for i in 1..<xs.count where x <= xs[i] {
			let span: T = xs[i] - xs[i - 1]
			let t: T = (x - xs[i - 1]) * inverseSpans[i - 1]
			let base: T = densities[i - 1] * t
			let rise: T = densities[i] - densities[i - 1]
			let riseTimesT: T = rise * t
			let curve: T = riseTimesT * t / 2
			let added: T = (base + curve) * span
			return Swift.min(cumulative[i - 1] + added, 1)
		}
		return 1
	}

	/// The value at which the CDF equals `p`.
	///
	/// Inverts the per-segment quadratic in the form with no cancellation, which is also exact for a segment of
	/// constant density (the quadratic degenerates to a line) without a flatness threshold.
	///
	/// - Parameter p: A probability. Values at or outside the endpoints clamp to the
	///   bounds, which are finite here.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return lower }
		guard p < 1 else { return upper }

		// From the median up, measure from the top: `1 - p` is exact for `p` in [1/2, 1], and `survival` is summed from
		// the top, so a probability of `1 - 1e-25` is resolved to the digits of the type. `p - cumulative[i - 1]`
		// below subtracts a running sum that carries an absolute error of a few units in the last place, which is all of
		// a tail probability that small (9.4e-22 relative error in the quantile, 855 ulp in `Double` at `p = 1 - 1e-9`).
		if p >= T(1) / T(2) {
			let tail: T = 1 - p
			for i in stride(from: xs.count - 1, to: 0, by: -1) where tail <= survival[i - 1] {
				let span: T = xs[i] - xs[i - 1]
				// Distance from the right knot `u`: the density is `densities[i] + (densities[i - 1] - densities[i])·u`.
				let startDensity: T = densities[i]
				let rise: T = densities[i - 1] - densities[i]
				let target: T = (tail - survival[i]) * inverseSpans[i - 1]
				guard target > 0 else { return xs[i] }
				let scaledRise: T = 2 * rise
				let curvature: T = scaledRise * target
				let squaredDensity: T = startDensity * startDensity
				let discriminant: T = squaredDensity + curvature
				let root: T = Swift.max(discriminant, 0).squareRoot()
				let denominator: T = startDensity + root
				guard denominator > 0 else { return xs[i] }
				let numerator: T = 2 * target
				let u: T = numerator / denominator
				let clamped: T = Swift.min(Swift.max(u, 0), 1)
				return xs[i] - span * clamped
			}
			return lower
		}

		for i in 1..<cumulative.count where p <= cumulative[i] {
			let needed: T = p - cumulative[i - 1]
			let span: T = xs[i] - xs[i - 1]
			let startDensity: T = densities[i - 1]
			let rise: T = densities[i] - densities[i - 1]

			// Solve  startDensity·t + rise·t²/2 = needed/span  for t in [0, 1].
			let target: T = needed * inverseSpans[i - 1]
			guard target > 0 else { return xs[i - 1] }

			// (rise/2)·t² + startDensity·t − target = 0, and `startDensity >= 0`, so the root that lies in [0, 1] is
			//
			//     t = (√(startDensity² + 2·rise·target) − startDensity) / rise
			//       = 2·target / (startDensity + √(startDensity² + 2·rise·target)).
			//
			// The first form subtracts two nearly equal numbers when the density is nearly flat across the segment
			// and divides the loss by a small `rise`; it was limited to about 2e-28 in a 34-digit type. The second has
			// no subtraction and no `rise` in a denominator, and for `rise == 0` it is the rectangle's
			// `target / startDensity` exactly, so no flatness threshold is needed.
			let scaledRise: T = 2 * rise
			let curvature: T = scaledRise * target
			let squaredDensity: T = startDensity * startDensity
			let discriminant: T = squaredDensity + curvature
			let root: T = Swift.max(discriminant, 0).squareRoot()
			let denominator: T = startDensity + root
			// Zero only for a zero-density segment, which carries no mass and so is first reached at its left edge.
			guard denominator > 0 else { return xs[i - 1] }
			let numerator: T = 2 * target
			let t: T = numerator / denominator
			let clamped: T = Swift.min(Swift.max(t, 0), 1)
			return xs[i - 1] + span * clamped
		}
		return upper
	}
}
