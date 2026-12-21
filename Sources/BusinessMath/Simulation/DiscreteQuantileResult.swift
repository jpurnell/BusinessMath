//
//  DiscreteQuantileResult.swift
//  BusinessMath
//
//  Created 2026-12-21. The range-aware answer of a discrete quantile.
//

import Foundation

/// A discrete quantile that says whether its true count lies inside the range of `Int`.
///
/// The discrete sibling of ``QuantileResult``, with the same reading. The quantile of a count distribution is the **generalised
/// inverse** of its distribution function: the smallest `k` with `cdf(k) >= p`. A count can be larger than `Int.max`
/// (a negative binomial with a success probability of `1e-20` has a median near `7e19` failures), and a family with an unbounded
/// support has no count at all that reaches a probability of one. In both cases no representable `k` has `cdf(k) >= p`: the set
/// is empty, and ``overflow`` says so.
///
/// - ``value(_:)``: the true count fits in `Int`, and this is it.
/// - ``overflow``: the true count is beyond `Int.max`, or infinite (a probability of one for an unbounded support). `Int` has
///   no infinity and no "at least this many", so the type cannot state the answer.
///
/// ## What `quantile` returns
///
/// ``DiscreteDistribution/quantile(_:)`` keeps its signature and stays total, so for an overflow it returns `Int.max` as the
/// **documented saturation** of the generalised inverse. That number is not a count the distribution reaches; it is the largest
/// thing `Int` can say. ``saturated`` is that mapping, and `quantile` is `quantileResult(p).saturated` in every family that can
/// overflow. Anything that uses a quantile as a count, a loop bound or an index must ask ``DiscreteDistribution/quantileResult(_:)``
/// instead, or it will treat `Int.max` as an answer.
///
/// A `nan` probability, or a probability at or below zero, is not a range matter and is answered as `quantile` answers it: as
/// the smallest count of the support, `.value(_:)`.
public enum DiscreteQuantileResult: Equatable, Sendable {

	/// The true count, representable in `Int`.
	case value(Int)

	/// The true count is beyond `Int.max` (or infinite): no representable count reaches the probability.
	case overflow

	/// The number ``DiscreteDistribution/quantile(_:)`` returns for this result: the count for a value, `Int.max` for an overflow.
	public var saturated: Int {
		switch self {
		case .value(let count): return count
		case .overflow: return Int.max
		}
	}

	/// `true` when the true count is beyond the range of `Int`.
	public var isOverflow: Bool {
		switch self {
		case .value: return false
		case .overflow: return true
		}
	}
}
