//
//  distributionHistogram.swift
//  BusinessMath
//

import Foundation
import Numerics

/// A histogram distribution: equal-width bins over `[min, max]`, each with a weight.
///
/// The shape you have when the evidence is a bar chart. Binds Risk Solver's
/// `PsiHistogram(a, b, {w₁..wₙ})`.
///
/// ```swift
/// // Four quarters of the range, with the third the most likely.
/// if let demand = DistributionHistogram(min: 0, max: 100, weights: [1, 3, 5, 2]) {
///     print(demand.quantile(0.5))   // 55.0
///     print(demand.mean)            // 54.545...
/// }
/// ```
///
/// ## What it is
///
/// Piecewise uniform. Within a bin the density is flat, so the CDF is piecewise linear
/// and the quantile is its exact inverse — no root-finding, and every value returned
/// lies inside the stated range by construction.
///
/// The weights are relative and need not sum to anything in particular; they are
/// normalised on the way in. A zero weight is allowed and means exactly what it says:
/// that bin cannot occur, and the quantile function steps across it. All-zero is
/// refused, because a distribution with no mass is not a distribution.
///
/// ## Why not just a `DistributionCumul`
///
/// ``DistributionCumul`` takes a *cumulative* curve at arbitrary abscissae; this takes
/// *densities* on a uniform grid. The two are convertible, and the conversion is
/// exactly the arithmetic below — but a caller holding bar heights should not have to
/// integrate them by hand, and a caller holding a cumulative curve should not have to
/// difference it.
public struct DistributionHistogram<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The lower bound of the support.
	public let min: T

	/// The upper bound of the support.
	public let max: T

	/// The bin weights as supplied, before normalisation.
	public let weights: [T]

	/// Cumulative probability at each bin edge, `0` first and `1` last.
	@usableFromInline let cumulative: [T]

	/// The width of one bin, and its reciprocal.
	@usableFromInline let binWidth: T
	@usableFromInline let inverseBinWidth: T

	/// Creates a histogram distribution.
	///
	/// - Parameters:
	///   - min: The lower bound.
	///   - max: The upper bound, strictly greater than `min`.
	///   - weights: One relative weight per equal-width bin, all non-negative and at
	///     least one positive.
	/// - Returns: `nil` if the range has no width, if any weight is negative or not
	///   finite, or if every weight is zero.
	@inlinable
	public init?(min: T, max: T, weights: [T]) {
		guard min.isFinite, max.isFinite, max > min else { return nil }
		guard !weights.isEmpty else { return nil }
		guard weights.allSatisfy({ $0 >= 0 && $0.isFinite }) else { return nil }

		let total: T = weights.reduce(0, +)
		guard total > 0 else { return nil }

		let span: T = max - min
		guard span > 0 else { return nil }
		let width: T = span / T(weights.count)
		guard width > 0 else { return nil }

		var edges = [T](repeating: 0, count: weights.count + 1)
		var running: T = 0
		for (index, weight) in weights.enumerated() {
			running += weight
			// Divided by the total, which the guard above proves positive.
			edges[index + 1] = running / total
		}
		// The last edge is 1 by construction; set it exactly so a quantile at p near 1
		// cannot fall off the end through accumulated rounding.
		edges[weights.count] = 1

		self.min = min
		self.max = max
		self.weights = weights
		self.cumulative = edges
		self.binWidth = width
		self.inverseBinWidth = 1 / width
	}

	/// The number of bins.
	@inlinable
	public var binCount: Int { weights.count }

	/// The mean, `Σ wᵢ·midpointᵢ / Σ wᵢ`.
	@inlinable
	public var mean: T {
		var total: T = 0
		for index in 0..<weights.count {
			let probability: T = cumulative[index + 1] - cumulative[index]
			let left: T = min + T(index) * binWidth
			let midpoint: T = left + binWidth / 2
			total += probability * midpoint
		}
		return total
	}

	/// The density: piecewise **constant**, one value per bin, and exact.
	///
	/// The CDF rises linearly across each bin, so the density is that bin's share of the mass
	/// divided by its width. A histogram's density is the thing a histogram *is*; computing
	/// it numerically would be differentiating a straight line.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		guard x >= min, x <= max, binWidth > 0 else { return 0 }
		let position: T = (x - min) * inverseBinWidth
		var index: Int = truncatedInteger(of: position) ?? 0
		if index >= weights.count { index = weights.count - 1 }
		guard index >= 0, index + 1 < cumulative.count else { return 0 }
		let rise: T = cumulative[index + 1] - cumulative[index]
		return rise * inverseBinWidth
	}

	/// The probability that a draw falls at or below `x`.
	///
	/// - Parameter x: Any value; outside `[min, max]` this returns 0 or 1.
	/// - Returns: A probability in [0, 1], or `nan` for a `nan` `x` — see
	///   ``ContinuousDistribution/cdf(_:)``.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x > min else { return 0 }
		guard x < max else { return 1 }
		let offset: T = x - min
		let position: T = offset * inverseBinWidth
		var index: Int = truncatedInteger(of: position) ?? 0
		if index >= weights.count { index = weights.count - 1 }
		let left: T = min + T(index) * binWidth
		let within: T = (x - left) * inverseBinWidth
		let base: T = cumulative[index]
		let rise: T = cumulative[index + 1] - base
		return base + rise * within
	}

	/// The value below which a draw falls with probability `p`.
	///
	/// - Parameter p: A probability in the open interval (0, 1).
	/// - Returns: The quantile, inside `[min, max]`; `nan` for a `nan` `p`.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0 else { return min }
		guard p < 1 else { return max }

		// The first bin whose cumulative edge reaches `p`. A zero-weight bin has equal
		// edges and is stepped over, which is what "that bin cannot occur" means.
		var index = 0
		while index < weights.count, cumulative[index + 1] < p { index += 1 }
		if index >= weights.count { index = weights.count - 1 }

		let base: T = cumulative[index]
		let rise: T = cumulative[index + 1] - base
		let left: T = min + T(index) * binWidth
		guard rise > 0 else { return left }
		let within: T = (p - base) / rise
		return left + within * binWidth
	}
}
