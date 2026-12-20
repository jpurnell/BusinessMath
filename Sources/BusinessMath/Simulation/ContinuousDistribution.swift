//
//  ContinuousDistribution.swift
//  BusinessMath
//
//  Created 2026-09-04. Phase 0 of the Excel/Risk Solver coverage work.
//

import Foundation
import Numerics
#if canImport(os)
import os

private let logger = Logger(subsystem: "com.businessmath", category: "ContinuousDistribution")
#endif

/// A distribution whose law is stated as a CDF and its inverse.
///
/// ``DistributionRandom`` asks a distribution only how to *draw*. That is enough to
/// run a simulation and not enough for anything else: it cannot be checked against a
/// reference CDF, it cannot be inverted, and it cannot be handed a chosen point in
/// the unit interval. `ContinuousDistribution` adds the two functions that make all
/// three possible.
///
/// ## What conformance buys
///
/// **A sampler, for free.** `next(using:)` is supplied by inverse transform — one
/// uniform in, one draw out. A conformer that states `cdf` and `quantile` and nothing
/// else is already a complete, seedable distribution.
///
/// **Admission to quasi-random sampling.** Latin hypercube and Sobol hand each input
/// one coordinate of a jointly-chosen point, which is only meaningful for a
/// distribution that can say what value sits at a given uniform. Conformance *is* the
/// eligibility test; a distribution without a quantile is refused rather than
/// silently sampled pseudo-randomly. See `SamplingMethod`.
///
/// **A single test template.** Every conformer is checked the same way: CDF against a
/// reference, `quantile(cdf(x)) == x`, monotonicity, and a Kolmogorov–Smirnov
/// statistic over a seeded sample.
///
/// ## Conforming
///
/// Three functions and a typealias. Both samplers come from the protocol.
///
/// ```swift
/// struct Kumaraswamy: ContinuousDistribution {
///     typealias T = Double
///     let a: Double, b: Double
///
///     func cdf(_ x: Double) -> Double {
///         1 - Double.pow(1 - Double.pow(x, a), b)
///     }
///
///     func quantile(_ p: Double) -> Double {
///         Double.pow(1 - Double.pow(1 - p, 1 / b), 1 / a)
///     }
///
///     func pdf(_ x: Double) -> Double {
///         guard x > 0, x < 1 else { return 0 }
///         return a * b * Double.pow(x, a - 1) * Double.pow(1 - Double.pow(x, a), b - 1)
///     }
/// }
/// ```
///
/// The density is written out rather than left to a default, and that is deliberate — see
/// ``pdf(_:)``. A protocol that defaulted it by differentiating `cdf(_:)` would let an
/// unconverted type ship a silently approximate density, which is the failure this module
/// has already had once.
///
/// The `typealias` is worth stating explicitly. `T` is inferable from `cdf` and
/// `quantile` alone, but once both samplers are defaulted there is little left to
/// infer from, and the diagnostic when inference fails names the associated type
/// rather than the line that confused it.
///
/// ## Overriding the sampler
///
/// A conformer may implement its own `next(using:)` — because rejection sampling is
/// faster, or because an existing seeded stream must not change. ``DistributionNormal``
/// keeps Box–Muller and ``DistributionGamma`` keeps Marsaglia–Tsang for exactly that
/// reason, and `SeededStreamRegressionTests` exists to notice if either stops.
///
/// Overriding does **not** forfeit quasi-random eligibility. The two paths are
/// independent: quasi-random runs call `quantile(_:)` directly and never consult
/// `next(using:)` at all.
///
/// ## Topics
/// ### Describing the distribution
/// - ``cdf(_:)``
/// - ``quantile(_:)``
/// - ``pdf(_:)``
public protocol ContinuousDistribution<T>: SeedableDistribution {

	/// The cumulative distribution function: P(X ≤ x).
	///
	/// Non-decreasing, and bounded by 0 and 1. Defined for every finite `x`,
	/// including values outside the support, where it returns 0 or 1 rather than
	/// failing.
	///
	/// ## The three answers outside the support
	///
	/// These are separate rules and a conformer must not collapse them into one guard.
	///
	/// - **A finite `x` below the support is `0`, above it `1`.** That is the clamping
	///   promised above, and it is the reason a caller can plot across a range without
	///   knowing where the support ends.
	/// - **`cdf(-infinity)` is `0` and `cdf(+infinity)` is `1`.** Not clamping but the
	///   limits themselves; an infinity is a perfectly well-ordered point on the line.
	/// - **`cdf(nan)` is `nan`.** A NaN argument names no point on the line, so there is
	///   no probability to report, and a conformer must say so rather than answer.
	///
	/// The third rule is stated because it was not being followed. Until
	/// `v3.0.0-alpha.7` roughly forty of the forty-six conformers answered a NaN with
	/// **`0`** — `P(X ≤ x) = 0`, the confident end of the scale, and a survival
	/// probability of exactly `1` for the reliability caller who takes the complement.
	/// Almost none of them meant to: `nan > min` is false like every other comparison
	/// against a NaN, so the support guard caught it and the contaminated argument came
	/// back as a definite answer through a branch written for something else. The
	/// remainder — those whose arithmetic happened to propagate, and the four that
	/// screened `isFinite` and so lumped a NaN in with an infinity — disagreed with
	/// them, which made the *inconsistency* the defect rather than any single file.
	///
	/// The shape that satisfies all three is to screen `x.isNaN` first and let the
	/// existing support and limit logic run untouched underneath. Screening `isFinite`
	/// instead breaks the second rule.
	///
	/// - Parameter x: Any value. A NaN is answered with a NaN; an infinity is answered
	///   with the limit.
	/// - Returns: The probability that a draw falls at or below `x`, or `nan` if `x` is
	///   `nan`.
	func cdf(_ x: T) -> T

	/// The value at which the CDF equals `p` — the inverse of `cdf(_:)`.
	///
	/// A `p` outside the open interval is clamped to the corresponding end of the
	/// support, which for an unbounded support is an infinity. A **NaN `p` is answered
	/// with `nan`**, for the reason given on ``cdf(_:)``: it is not a probability, so
	/// there is no value it can be the quantile of, and clamping has no end to clamp to.
	///
	/// This was the worse half of the same defect. A NaN `p` used to draw six different
	/// answers across the conformers — `nan`, the support minimum, the location
	/// parameter, `0`, `-infinity` and `+infinity` — because `p > 0` and `p < 1` are
	/// both false for a NaN and each file's guards happened to be ordered differently.
	/// Two distributions could therefore place the same unreadable probability at
	/// opposite ends of the real line.
	///
	/// The sampling path is unaffected: `next(using:)` draws from
	/// `openUnitRandom(using:)`, which is strictly inside (0, 1) and never NaN.
	///
	/// ## The two endpoints
	///
	/// `quantile(0)` is the lower end of the support and `quantile(1)` the upper end, or `-infinity` / `+infinity` where the
	/// support is unbounded on that side. ``quantileResult(_:)`` answers `.value(bound)` for a finite end and
	/// `.overflow(sign:)` for an infinite one: the true quantile is infinite, so no representable `x` has `cdf(x) >= p`.
	/// `QuantileEndpointTests` checks all of this for every conformer, in `Double` and in `RealDecimal128`, against supports
	/// written from each distribution's definition. ``DistributionGamma``, ``DistributionChiSquared``, ``DistributionF`` and
	/// ``DistributionT`` answered `nan` at both ends until the sweep that added that test.
	///
	/// - Parameter p: A probability in `[0, 1]`. The endpoints are the ends of the support (infinite for an unbounded one); a
	///   `p` outside the interval is not a probability and answers `nan` where the family's solver refuses it.
	/// - Returns: The `x` for which `cdf(x) == p`, or `nan` if `p` is `nan`.
	func quantile(_ p: T) -> T

	/// The quantile at `p`, with the range of `T` made explicit: a value, an overflow or an underflow.
	///
	/// The quantile is the generalised inverse of the distribution function, the smallest representable `x` with
	/// `cdf(x) >= p`. Where the true value is beyond `T`'s range that set is empty (an overflow, answered with an infinity), and
	/// where it is positive and rounds to zero, zero is not in the set (an underflow, answered with the smallest positive
	/// number). ``quantile(_:)`` returns those numbers and cannot say which case produced them; this says.
	///
	/// ## The default
	///
	/// A conformer gets this for free: it wraps ``quantile(_:)``, so a finite answer is `.value`, an infinity is `.overflow` of
	/// its sign, and a `nan` (a `nan` probability, or invalid parameters) is carried as `.value(.nan)` exactly as `quantile`
	/// answers it. The default **cannot detect an underflow**, because a `quantile` that returned zero or the smallest positive number
	/// looks like any other value to it. A family whose true quantile can underflow overrides this to say so; the ones that do are
	/// ``DistributionGamma``, ``DistributionChiSquared``, ``DistributionErlang``, ``DistributionBeta``, ``DistributionPearson6``,
	/// ``DistributionBurr12`` and ``DistributionMetalog``.
	///
	/// - Parameter p: A probability. As for ``quantile(_:)``.
	/// - Returns: `.value` when the true quantile is representable, `.overflow(sign:)` when it is beyond the range, `.underflow` when it
	///   is positive and below the smallest positive number.
	func quantileResult(_ p: T) -> QuantileResult<T>

	/// The probability density at `x` — the derivative of `cdf(_:)`.
	///
	/// A continuous distribution has a density by definition, and this protocol did not ask
	/// for one until 2026-09-18. Six of its forty-four conformers had written one anyway; the
	/// other thirty-eight had a CDF and a quantile and no way to answer "how likely is a draw
	/// to fall *near* here", which is the question every plot, every likelihood and every
	/// rejection sampler asks.
	///
	/// ## The contract
	///
	/// - **Non-negative everywhere**, and **zero outside the support** rather than undefined.
	///   A caller plotting across a range should not have to know where the support ends.
	/// - **The derivative of `cdf(_:)`.** `ContinuousDensityTests` checks exactly that for
	///   every conformer, by central difference, which is what makes the pair honest rather
	///   than merely both present. Matching one published value does not: an implementation
	///   can be wrong twice and still hit a point.
	/// - **Assembled in logs** wherever the normalising constant can overflow.
	///   `Γ((ν+1)/2)/Γ(ν/2)` overflows a `Double` around ν = 340 while the density it belongs
	///   to is an ordinary number near one.
	/// - **`infinity` where the density genuinely is unbounded** — a chi-squared with one
	///   degree of freedom at zero, a Weibull with k < 1, a beta with α < 1. That is what the
	///   density *is*, and the tests expect it.
	/// - **`nan` for invalid parameters**, matching what `cdf(_:)` already answers.
	///
	/// There is deliberately **no default implementation**. One that differentiated `cdf(_:)`
	/// numerically would compile everywhere at once and let an unconverted type ship a
	/// silently approximate density — which is how `chi2pdf` computed a cumulative sum for
	/// long enough to be found twice.
	///
	/// - Parameter x: Any finite value, inside the support or not.
	/// - Returns: The density at `x`, which is non-negative.
	func pdf(_ x: T) -> T
}

extension ContinuousDistribution {

	/// A finite quantile is a value, an infinity an overflow of its sign, and a `nan` a `nan` value; see
	/// ``ContinuousDistribution/quantileResult(_:)``. A family that can underflow overrides this.
	public func quantileResult(_ p: T) -> QuantileResult<T> {
		return QuantileResult.classify(quantile(p), p: p, lowerBound: nil)
	}

	/// Draws by inverse transform: one uniform in, one value out.
	///
	/// The uniform comes from `openUnitRandom(using:)`, which excludes
	/// both endpoints — `quantile(0)` is −∞ for most distributions and `quantile(1)`
	/// is +∞, and a sampler that occasionally returns an infinity is worse than one
	/// that is merely slow.
	///
	/// Exactly one 64-bit word is consumed per draw. That is a requirement, not an
	/// implementation detail: a quasi-random point set supplies one coordinate per
	/// input per iteration, so a sampler drawing twice would desynchronise from it.
	///
	/// - Parameter generator: The random source. A seeded generator makes the stream
	///   reproducible.
	/// - Returns: A draw following this distribution.
	public func next<G: RandomNumberGenerator>(using generator: inout G) -> T {
		let uniform = Double.openUnitRandom(using: &generator)
		return quantile(realValue(of: uniform))
	}

	/// Draws from the system random source.
	///
	/// The unseeded entry point required by ``DistributionRandom``. It follows the
	/// same law as `next(using:)` and differs only in where the randomness comes
	/// from; prefer the seeded form anywhere the result has to be reproducible.
	public func next() -> T {
		return quantile(realValue(of: Double.openUnitRandom()))
	}
}

// MARK: - The uniform a quantile can safely be given

extension Double {

	/// A uniform draw from the **open** interval (0, 1) — never 0, never 1.
	///
	/// Neither of the obvious spellings is open on both sides: `Double.random(in: 0..<1)`
	/// can return 0, and `1 - Double.random(in: 0..<1)` can return 1. Feeding either
	/// endpoint to a quantile function yields an infinity, which then propagates
	/// through a simulation as a NaN somewhere unrelated.
	///
	/// This instead takes a 53-bit integer *k* and returns `(k + ½) / 2⁵³`. The result
	/// is strictly inside the interval, symmetric about ½, and spans
	/// `[2⁻⁵⁴, 1 − 2⁻⁵⁴]` — about ±8.4σ on a standard normal, which is further into
	/// the tail than any simulation of practical size will reach.
	///
	/// Exactly one 64-bit word is consumed, which is what lets a quasi-random point
	/// set stay aligned with the inputs it feeds.
	///
	/// - Parameter generator: The random source.
	/// - Returns: A uniform value strictly between 0 and 1.
	public static func openUnitRandom<G: RandomNumberGenerator>(using generator: inout G) -> Double {
		// The high bits are the well-mixed ones in every generator we use.
		return openUnitValue(from: generator.next() >> Double.discardedRandomBits)
	}

	/// A uniform draw from the open interval (0, 1), taken from the system source.
	///
	/// The unseeded companion to `openUnitRandom(using:)`, with identical
	/// construction and range. Prefer the seeded form anywhere the result has to be
	/// reproducible.
	///
	/// - Returns: A uniform value strictly between 0 and 1.
	public static func openUnitRandom() -> Double {
		return openUnitValue(from: UInt64.random(in: 0...UInt64.max) >> Double.discardedRandomBits) // stochastic:exempt — the documented unseeded path; pass `using:` for reproducibility
	}

	/// Maps a 53-bit integer onto the open interval as `(k + ½) / 2⁵³`.
	///
	/// Shared by both entry points so the two cannot drift apart in range or in the
	/// half-ulp offset that keeps them off the endpoints.
	private static func openUnitValue(from bits: UInt64) -> Double {
		// Centre the value in its cell — the half is what keeps both endpoints out of
		// reach, symmetrically — then scale the cell index down to the unit interval.
		let half = Double(1) / Double(2)
		let offset = Double(bits) + half
		return offset * Double.randomCellWidth
	}

	/// How many bits of a 64-bit word are surplus to a significand.
	///
	/// A `Double` carries `significandBitCount` explicit bits plus the implicit
	/// leading one, so a draw uses that many of the word's high bits and discards the
	/// rest. Derived rather than written as 11, so the same code is right for any
	/// binary floating-point width.
	fileprivate static let discardedRandomBits =
		UInt64.bitWidth - (Double.significandBitCount + 1)

	/// The width of one cell of the unit interval, `2^−precision`.
	///
	/// `ulpOfOne` is `2^−(precision−1)` by definition, so half of it is the cell width
	/// for a full-precision significand.
	fileprivate static let randomCellWidth = Double.ulpOfOne / 2
}

// MARK: - Bridging the throwing special functions

/// Evaluates a throwing distribution function, reporting invalid parameters as `nan`.
///
/// `cdf` and `quantile` are **total** by contract: they are called from sampling
/// loops and from the quasi-random path, neither of which can propagate an error, and
/// both are documented to answer for every input. Several of the functions they
/// delegate to — `tCDF`, `fQuantile`, `regularizedIncompleteBeta` and the two
/// special-function inverses — throw instead, because their own callers *can* act on
/// a bad shape parameter.
///
/// The two contracts meet here, once, rather than at each of the twenty-odd
/// conformances. Concentrating it means there is a single place to read what happens
/// to a discarded error, and a single place to change it.
///
/// A thrown error means the distribution's parameters are invalid — a non-positive
/// degrees of freedom, a shape that is zero. `nan` is the signal every free-function
/// distribution in this package already uses for exactly that, it propagates rather
/// than being mistaken for a result, and it is what `assertConformance` checks for at
/// the endpoints.
///
/// - Parameter compute: The throwing evaluation.
/// - Returns: Its result, or `T.nan` if it threw.
@usableFromInline
internal func totalizedResult<T: Real>(_ compute: () throws -> T) -> T {
	do {
		return try compute()
	} catch {
		// The error is not discarded — it is the only account of *why* a nan
		// appeared, and a nan that propagates into a simulation result is otherwise
		// very hard to trace back to its parameters. This branch runs only on invalid
		// parameters, so it is off the sampling path entirely.
		#if canImport(os)
		logger.error("Distribution function failed; returning nan: \(error, privacy: .public)")
		#endif
		return T.nan
	}
}
