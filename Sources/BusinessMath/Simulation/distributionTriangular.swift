//
//  distributionTriangular.swift
//  
//
//  Created by Justin Purnell on 3/21/22.
//

import Foundation
import Numerics
#if canImport(OSLog)
import OSLog
#endif

// Triangular Distribution function
// From https://en.wikipedia.org/wiki/Triangular_distribution#Generating_triangular-distributed_random_variates

/// Generates a random number from a triangular distribution over the interval [a, b] with mode at c.
///
/// The triangular distribution is a continuous probability distribution with lower limit `a`, upper limit `b`, and mode `c`.
/// It is often used in simulation because of its simplicity and computational efficiency.
///
/// - Parameters:
///   - a: The lower bound of the interval.
///   - b: The upper bound of the interval.
///   - c: The mode (most frequent value) of the distribution. It must be within the interval [a, b].
///   - uSeed: Random seed value in [0, 1] (default: newly generated). Outside that
///     interval, or not a number, the call returns `NaN` rather than a value outside
///     the support.
/// - Returns: A random number generated from the triangular distribution between `a` and `b` with mode `c`, or `NaN` if any parameter is outside its stated domain.
///
/// - Note: The function uses the inverse transform sampling method to generate a random number from the triangular distribution. The method distinguishes between two cases based on the cumulative distribution function (CDF) of the triangular distribution:
///   \[ F(x) = \frac{(x - a)^2}{(b - a)(c - a)} \] when \( a \leq x \leq c \)
///   \[ F(x) = 1 - \frac{(b - x)^2}{(b - a)(b - c)} \] when \( c < x \leq b \)
///
/// - Example:
///   ```swift
///   let lowerBound: Double = 0.0
///   let upperBound: Double = 10.0
///   let mode: Double = 5.0
///   let randomValue: Double = triangularDistribution(low: lowerBound, high: upperBound, base: mode)
///   // randomValue will be a random number generated from the triangular distribution with parameters a = 0.0, b = 10.0, and c = 5.0

@inlinable
public func triangularDistribution<T: Real>(low a: T, high b: T, base c: T, _ uSeed: Double = openUnitUniform()) -> T { // stochastic:exempt — the uniform arguments default to fresh draws; pass them explicitly for reproducibility
	// Validate parameters - return NaN for invalid inputs
	guard !a.isNaN, !b.isNaN, !c.isNaN else { return T.nan }
	guard a.isFinite, b.isFinite, c.isFinite else { return T.nan }
	guard a <= b else { return T.nan }  // low must be < high
	// `uSeed` is the public fourth parameter and was the only one of the four not screened
	// in this block — and it is the one that reached an `Int(uSeed * 1_000_000)` conversion (since removed), where a
	// `nan`, an infinity, or simply `1e300` **traps**: the caller is told nothing at all
	// because the process ends. Screened against its documented domain rather than merely
	// for finiteness, because a finite `uSeed` outside [0, 1] is the worse failure — a
	// negative one takes the `else` branch and returns a plausible number *below* `a`,
	// outside the support this function promises, with nothing to mark it as wrong.
	guard c >= a, c <= b, uSeed >= 0, uSeed <= 1 else { return T.nan }  // base in [low, high], uSeed in [0, 1]
	guard b > a else { return a }  // degenerate case: single point

    let fc = (c - a) / (b - a) // fp-safety:disable — guarded by b > a above
	// The seed is used at full precision. It used to be rounded down to a millionth here,
	// which limited the sampler to about a million distinct values and sent every draw below
	// 1e-6 to exactly zero.
	let u: T = realValue(of: uSeed)
	// `u > 0` was the whole defect and it guarded nothing. `uSeed` is screened to [0, 1]
	// three guards above, so `u` is never negative and the only value the extra clause
	// excluded was exactly zero — which then fell to the `else` arm and returned
	// `high − √((high−low)(high−base))`: **2.9289 for [0, 10] with a mode of 5**, where the
	// inverse CDF at zero is the lower bound, 0. A plausible interior value, inside the
	// support, with nothing to mark it wrong. Reachable twice over — `uSeed` is public and
	// documented as accepting 0, and the quantisation that used to sit below sent every draw
	// below 1e-6 to exactly zero, so an unseeded run hits it about once per million.
	//
	// Written as `u < fc` alone, both arms answer `a` at zero, which is why no third branch
	// is needed: for `fc > 0` the first arm is `a + √0`; for `fc == 0` (the mode at the lower
	// bound) the second arm is `b − √((b−a)²)` = `a`. It is also what the Metal kernel in
	// `MonteCarloGPUDevice` has always computed — `u < fc ? … : …`, no `u > 0` — so this is
	// the CPU catching up with the backend it is checked against, not a new convention.
	if u < fc {
        let s = u * (b - a) * (c - a)
        return a + s.squareRoot()
    } else {
        let s = (1 - u) * (b - a) * (b - c)
        return b - s.squareRoot()
    }
}

/// A triangular distribution generator for producing random values with a specified mode.
///
/// The triangular distribution is useful in simulation when you know the minimum, maximum,
/// and most likely value but don't have enough data for more complex distributions.
public struct DistributionTriangular<T: Real & Sendable>: DistributionRandom, Sendable {
	@usableFromInline let low: T
	@usableFromInline let high: T
	@usableFromInline let base: T

	/// Creates a triangular distribution generator.
	/// - Parameters:
	///   - low: Lower bound of the distribution
	///   - high: Upper bound of the distribution
	///   - base: Mode (most likely value) within [low, high]
	@inlinable
	public init(low: T, high: T, base: T) {
		self.low = low
		self.high = high
		self.base = base
	}

	/// Generates a random value from the triangular distribution.
	/// - Returns: A random Double from the triangular distribution
	@inlinable
	public func random() -> T {
		triangularDistribution(low: low, high: high, base: base)
	}

	/// Generates the next random value from the triangular distribution.
	/// - Returns: A random Double from the triangular distribution
	@inlinable
	public func next() -> T {
		return random()
	}
}

extension DistributionTriangular: SeedableDistribution {
	/// Generates the next random value, drawing the uniform seed from `generator`.
	///
	/// Follows the same probability law as ``next()``; a seeded generator makes the
	/// stream fully reproducible.
	///
	/// - Parameter generator: The random source for the uniform draw.
	/// - Returns: A random Double from the triangular distribution
	@inlinable
	public func next<G: RandomNumberGenerator>(using generator: inout G) -> T {
		return triangularDistribution(low: low, high: high, base: base, openUnitUniform(Double.self, using: &generator))
	}
}


extension DistributionTriangular: ContinuousDistribution {
	/// The density: two straight lines meeting at the mode, zero outside `[a, b]`.
	///
	/// The peak is 2/(b − a) whatever the mode — the area has to be one, so the triangle's
	/// height is fixed by its base alone.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	@inlinable
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		let a = low, b = high, c = base
		guard b > a, c >= a, c <= b else { return T.nan }
		guard x >= a, x <= b else { return 0 }
		let span = b - a
		if x < c {
			let left = c - a
			guard left > 0 else { return 0 }
			return 2 * (x - a) / (span * left)
		}
		if x > c {
			let right = b - c
			guard right > 0 else { return 0 }
			return 2 * (b - x) / (span * right)
		}
		return 2 / span
	}

	/// P(X ≤ x) for the triangle on `[low, high]` with its mode at `base`.
	///
	/// Two parabolic arcs meeting at the mode, where the CDF equals
	/// `(base − low) / (high − low)`.
	@inlinable
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		let a = low, b = high, c = base
		guard b > a, c >= a, c <= b else { return T.nan }
		if x <= a { return 0 }
		if x >= b { return 1 }

		let width = b - a
		if x < c {
			let leftSpan = c - a
			guard leftSpan > 0 else { return 0 }
			let numerator = (x - a) * (x - a)
			return numerator / (width * leftSpan)
		}

		let rightSpan = b - c
		guard rightSpan > 0 else { return 1 }

		// Not `1 - (b−x)²/(W·R)`. With the mode at the lower bound the right arc
		// covers the whole support, so that form is asked for values near zero and
		// computes them as one minus something near one — no digits survive.
		//
		// Writing e = x − c and L = c − a, the same quantity is
		//     W·R − (R−e)²  =  R·L + e(2R − e)
		// which is a sum of non-negative terms and cancels nowhere.
		let leftSpan = c - a
		let above = x - c
		let base = rightSpan * leftSpan
		let arc = above * (2 * rightSpan - above)
		return (base + arc) / (width * rightSpan)
	}

	/// The value at which the CDF equals `p`.
	///
	/// ``next(using:)`` inverts the same function at a uniform it draws, so a draw and
	/// this method agree at the same point.
	@inlinable
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		let a = low, b = high, c = base
		guard b > a, c >= a, c <= b else { return T.nan }
		// The ends are the ends, whatever the rounding of `a + width * fraction` would give.
		if p <= 0 { return a }
		if p >= 1 { return b }

		// Everything below is done on the unit interval, where nothing can overflow or underflow, and mapped back at the end.
		// Computed in the bounds' own units, `p * width * (c - a)` overflows for a width near 1e200 and underflows to zero for a
		// subnormal one, and `b - a` overflows outright for bounds far apart on both sides of zero.
		let spanIsFinite: Bool = (b - a).isFinite
		let lowBound: T = spanIsFinite ? a : a / 2
		let highBound: T = spanIsFinite ? b : b / 2
		let modeBound: T = spanIsFinite ? c : c / 2
		let width: T = highBound - lowBound
		let modeFraction: T = (modeBound - lowBound) / width

		let unit: T
		if p < modeFraction {
			unit = (p * modeFraction).squareRoot()
		} else {
			// Not `1 - sqrt((1 - p)(1 - u))`: with the mode at the lower bound that is asked for values near zero and computes
			// them as one minus something near one. Rationalised, with s = sqrt((1 - p)(1 - u)):
			//     1 - s = (1 - s^2) / (1 + s) = (u + p (1 - u)) / (1 + s)
			// so the answer is built up from the lower bound rather than down from the upper.
			let rightFraction: T = 1 - modeFraction
			let root: T = ((1 - p) * rightFraction).squareRoot()
			let numerator: T = modeFraction + p * rightFraction
			unit = numerator / (1 + root)
		}
		let offset: T = width * unit
		let mapped: T = lowBound + offset
		let value: T = spanIsFinite ? mapped : 2 * mapped
		// Rounding can put an interior value one unit in the last place past a bound; the quantile is in the support.
		return T.minimum(T.maximum(value, a), b)
	}
}
