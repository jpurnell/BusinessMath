//
//  QuantileResult.swift
//  BusinessMath
//
//  Created 2026-12-20. The range-aware answer of a quantile.
//

import Foundation
import Numerics

/// A quantile that says whether its true value lies inside the range of the type.
///
/// The quantile of a distribution is the **generalised inverse** of its distribution function: the smallest
/// representable `x` for which `cdf(x) >= p`. A type has a finite range, and a true quantile can lie outside it. The plain
/// ``ContinuousDistribution/quantile(_:)`` stays total and returns a number in every case; this says which case it was.
///
/// - ``value(_:)``: the true quantile is representable, and this is it.
/// - ``overflow(sign:)``: the true quantile is finite but beyond `±greatestFiniteMagnitude` (or is infinite, as for `p = 1` of an
///   unbounded support). No representable `x` has `cdf(x) >= p`, the set is empty, and the answer is an infinity of that sign.
/// - ``underflow``: the true quantile is positive but rounds to zero. `cdf(0)` is `0 < p`, so zero is **not** the answer; the
///   smallest representable `x` with `cdf(x) >= p` is the smallest positive number, `leastNonzeroMagnitude`.
///
/// ## What `quantile` returns in each case
///
/// | Result | `quantile(_:)` returns |
/// |---|---|
/// | `.value(x)` | `x` |
/// | `.overflow(sign: .plus)` | `+infinity` |
/// | `.overflow(sign: .minus)` | `-infinity` |
/// | `.underflow` | `T.leastNonzeroMagnitude` (the smallest positive number: `4.9e-324` in `Double`, `1e-6176` in `RealDecimal128`) |
///
/// ``saturated`` is that mapping. A `nan` (a `nan` probability, or invalid parameters) is not a range matter and is carried as
/// `.value(.nan)`, as the plain `quantile` answers it.
public enum QuantileResult<T: Real>: Equatable {

	/// The true quantile, representable in `T`.
	case value(T)

	/// The true quantile is beyond the range of `T` on the side `sign` names (or infinite): the answer is `sign` infinity.
	case overflow(sign: FloatingPointSign)

	/// The true quantile is positive and below the smallest positive number: the answer is `T.leastNonzeroMagnitude`.
	case underflow

	/// The number ``ContinuousDistribution/quantile(_:)`` returns for this result.
	public var saturated: T {
		switch self {
		case .value(let x): return x
		case .overflow(let sign): return sign == .minus ? -T.infinity : T.infinity
		case .underflow: return T.leastNonzeroMagnitude
		}
	}

	/// Classifies a computed quantile `raw` of a variable whose support starts at `lowerBound`.
	///
	/// An infinity is an overflow of its sign. A `raw` of exactly zero at a probability above zero, for a support bounded below
	/// by zero, is an underflow: the true value is positive (`cdf(0) = 0 < p`) and rounded to nothing. Anything else is a value.
	///
	/// - Parameters:
	///   - raw: The quantile as the family computed it, before any saturation.
	///   - p: The probability it was computed for.
	///   - lowerBound: The lower end of the support, or `nil` for an unbounded one. Only `0` makes a zero an underflow.
	@usableFromInline
	internal static func classify(_ raw: T, p: T, lowerBound: T?) -> QuantileResult<T> {
		guard !raw.isNaN else { return .value(raw) }
		guard raw.isFinite else { return .overflow(sign: raw < 0 ? .minus : .plus) }
		if let lowerBound, lowerBound == 0, raw == 0, p > 0 { return .underflow }
		return .value(raw)
	}
}

extension QuantileResult: Sendable where T: Sendable {}
