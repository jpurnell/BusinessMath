//
//  distributionMetalogShape.swift
//  BusinessMath
//
//  The shape statistics Risk Solver's `PsiMetalog2` reports over `PsiMetalog`:
//  modes, anti-modes, and a feasibility answer a caller can ask for rather than
//  catch.
//
//  The rest of what `PsiMetalog2` adds, ``DistributionMetalog`` already had. Its
//  headline difference upstream is that it "guarantees a feasible or valid
//  distribution", and this initialiser has always refused an infeasible coefficient
//  set rather than handing back a quantile function that runs backwards; and Frontline
//  says the two behave identically for six or fewer coefficients, which is the regime
//  where feasibility is rarely in question anyway.
//

import Foundation
import Numerics

public extension DistributionMetalog {

	// MARK: - The slope of the quantile function

	/// `dQ/dp`, the derivative of the quantile function.
	///
	/// The quantity everything else here is built on, because the density is its
	/// reciprocal: if `x = Q(p)` then `f(x) = 1 / Q'(p)`. So a *maximum* of the density
	/// is a *minimum* of this, which is why ``modes(gridSteps:)`` searches for minima.
	///
	/// Analytic rather than a finite difference. A difference of a quantile function
	/// near the ends subtracts two nearly equal large numbers, and the cancellation
	/// arrives exactly where a metalog's curvature lives — so the numerical version is
	/// least trustworthy in the region that decides feasibility and tail shape.
	///
	/// - Parameter p: A probability in the open interval (0, 1).
	/// - Returns: The slope, or `nil` outside the open interval.
	func quantileSlope(at p: T) -> T? {
		guard let derivative = Self.basisDerivative(at: p, terms: coefficients.count) else {
			return nil
		}
		var inner: T = 0
		for index in 0..<coefficients.count {
			inner += coefficients[index] * derivative[index]
		}
		// The chain rule through the boundedness transform. Omitting it would give the
		// modes of the *unbounded* metalog, which for a bounded one are somewhere else
		// entirely — the transform is what bends the density against its bounds.
		let unbounded: T = Self.evaluate(coefficients: coefficients, at: p)
		let outer: T = Self.transformDerivative(unbounded, boundedness)
		let slope: T = outer * inner
		return slope.isFinite ? slope : nil
	}

	/// The probability density at the value the quantile function returns for `p`.
	///
	/// Indexed by probability rather than by value because that is the direction a
	/// metalog runs: `Q` is closed form and `F` is a bisection, so asking at `p` costs
	/// one evaluation where asking at `x` costs eighty.
	///
	/// - Parameter p: A probability in the open interval (0, 1).
	/// - Returns: `f(Q(p))`, or `nil` outside the interval or where the slope has
	///   collapsed — which a feasible metalog does not do, so `nil` here means the
	///   coefficients were never feasible.
	func density(atProbability p: T) -> T? {
		guard let slope = quantileSlope(at: p), slope > 0 else { return nil }
		return 1 / slope
	}

	// MARK: - Modes and anti-modes

	/// Every local maximum of the density, as values on the x axis.
	///
	/// A metalog with enough terms is free to be multimodal, and that is a property
	/// worth reporting rather than discovering during a simulation: a fit that looks
	/// reasonable by its percentiles can carry a second bump nobody elicited.
	///
	/// - Parameter gridSteps: How finely to bracket before refining. A parameter
	///   rather than a literal so the resolution is stateable, and so the guard on it
	///   is a real runtime check.
	/// - Returns: The modes, in increasing order of value. Empty when the density has
	///   no interior turning point, which cannot happen for a proper density on an
	///   unbounded support but can for a bounded one whose mass piles against an edge.
	func modes(gridSteps: Int = 2_000) -> [T] {
		turningPoints(gridSteps: gridSteps, minimisingSlope: true)
	}

	/// Every local minimum of the density, as values on the x axis.
	///
	/// A dip between two bumps. There cannot be one without at least two modes on
	/// either side of it, so this is empty whenever ``modes(gridSteps:)`` returns fewer
	/// than two — a consistency the tests check rather than a claim made here.
	///
	/// - Parameter gridSteps: As for ``modes(gridSteps:)``.
	/// - Returns: The anti-modes, in increasing order of value.
	func antiModes(gridSteps: Int = 2_000) -> [T] {
		turningPoints(gridSteps: gridSteps, minimisingSlope: false)
	}

	/// Whether a coefficient set describes a distribution at all.
	///
	/// The same test the initialiser applies, exposed so a caller can ask before
	/// building rather than by catching ``MetalogError/infeasible``. Useful when
	/// coefficients are being searched over: a rejected candidate is an ordinary step
	/// in a fit, not an error condition.
	///
	/// - Parameters:
	///   - coefficients: The candidate coefficients.
	///   - boundedness: Where the support ends.
	/// - Returns: `true` when the quantile function increases across the interval.
	static func describesADistribution(coefficients: [T],
									   boundedness: MetalogBoundedness<T> = .unbounded) -> Bool {
		isFeasible(coefficients: coefficients, boundedness: boundedness)
	}

	// MARK: - Private

	/// Brackets the turning points of the slope on a grid, then refines each.
	///
	/// - Parameters:
	///   - gridSteps: Bracketing resolution.
	///   - minimisingSlope: `true` finds minima of `Q'`, which are density maxima.
	/// - Returns: The turning points as x values, increasing, de-duplicated.
	private func turningPoints(gridSteps: Int, minimisingSlope: Bool) -> [T] {
		guard gridSteps > 2 else { return [] }
		let probabilities = Self.shapeGrid(gridSteps: gridSteps)
		guard probabilities.count > 2 else { return [] }

		var slopes = [T]()
		slopes.reserveCapacity(probabilities.count)
		for p in probabilities {
			guard let slope = quantileSlope(at: p) else { return [] }
			slopes.append(slope)
		}

		var found = [T]()
		for index in 1..<(probabilities.count - 1) {
			let left: T = slopes[index - 1]
			let here: T = slopes[index]
			let right: T = slopes[index + 1]
			let isTurning = minimisingSlope ? (here < left && here < right)
										    : (here > left && here > right)
			guard isTurning else { continue }
			let refined = refine(lower: probabilities[index - 1],
								 upper: probabilities[index + 1],
								 minimising: minimisingSlope)
			found.append(quantile(refined))
		}

		// Two adjacent grid cells can bracket the same turning point once the grid is
		// refined at the ends, where consecutive probabilities differ by less than the
		// resolution of the refinement.
		var unique = [T]()
		for value in found.sorted() {
			guard let last = unique.last else { unique.append(value); continue }
			let separation: T = Swift.abs(value - last)
			let scale: T = Swift.max(Swift.abs(value), 1)
			let tolerance: T = scale * Self.mergeTolerance
			if separation > tolerance { unique.append(value) }
		}
		return unique
	}

	/// Golden-section refinement of a bracketed turning point of the slope.
	///
	/// Golden section rather than a Newton step on the second derivative: it needs
	/// only the slope itself, converges on any continuous function, and cannot leave
	/// the bracket the grid established — which matters because a metalog's slope can
	/// have several turning points close together and a Newton step is entitled to
	/// jump to a different one.
	///
	/// - Parameters:
	///   - lower: The left edge of the bracket, in probability.
	///   - upper: The right edge.
	///   - minimising: Whether the turning point is a minimum of the slope.
	/// - Returns: The probability at the turning point.
	private func refine(lower: T, upper: T, minimising: Bool) -> T {
		let root: T = T(5).squareRoot()
		let inversePhi: T = (root - 1) / 2
		// Below this the bracket is at the resolution of the probabilities themselves: 64 units in the last
		// place, `1.4e-14` for `Double` (it was the literal `1e-14`).
		let floor: T = T.ulpOfOne * T(64)
		var left: T = lower
		var right: T = upper
		for _ in 0..<200 {
			let width: T = right - left
			guard width > floor else { break }
			let step: T = width * inversePhi
			let probeLeft: T = right - step
			let probeRight: T = left + step
			guard let valueLeft = quantileSlope(at: probeLeft),
				  let valueRight = quantileSlope(at: probeRight) else { break }
			let takeLeft = minimising ? (valueLeft < valueRight) : (valueLeft > valueRight)
			if takeLeft { right = probeRight } else { left = probeLeft }
		}
		let total: T = left + right
		return total / 2
	}

	/// The probability grid the shape search runs on.
	///
	/// Uniform through the middle and geometric at both ends, for the reason
	/// ``isFeasible(coefficients:boundedness:gridSteps:)`` uses the same shape: the
	/// basis carries `ln(y/(1−y))`, so all the curvature lives within a whisker of 0
	/// and 1, and a uniform grid alone would step straight over a bump that only
	/// exists in the last 1e-4 of the interval.
	///
	/// - Parameter gridSteps: The uniform resolution.
	/// - Returns: Probabilities in increasing order, strictly inside (0, 1).
	private static func shapeGrid(gridSteps: Int) -> [T] {
		guard gridSteps > 2 else { return [] }
		return probabilityGrid(gridSteps: gridSteps)
	}

	/// Two turning points closer than this, relative to their size, are the same one found from two grid cells:
	/// the square root of the type's epsilon, `1.5e-8` for `Double` (it was the literal `1e-7`).
	static var mergeTolerance: T { T.ulpOfOne.squareRoot() }
}

extension DistributionMetalog {

	/// `dM/dy` for each basis function, matching ``basis(at:terms:)`` term for term.
	///
	/// With `L = ln(y/(1−y))`, `L' = 1/(y(1−y))` and `c = y − 1/2`:
	///
	/// | k | term | derivative |
	/// |---|---|---|
	/// | 1 | `1` | `0` |
	/// | 2 | `L` | `L'` |
	/// | 3 | `c·L` | `L + c·L'` |
	/// | 4 | `c` | `1` |
	/// | odd ≥ 5 | `c^m`, `m = (k−1)/2` | `m·c^(m−1)` |
	/// | even ≥ 6 | `c^m·L`, `m = k/2 − 1` | `m·c^(m−1)·L + c^m·L'` |
	///
	/// - Parameters:
	///   - y: A probability in the open interval (0, 1).
	///   - terms: How many basis functions to differentiate.
	/// - Returns: One derivative per term, or `nil` outside the open interval.
	static func basisDerivative(at y: T, terms: Int) -> [T]? {
		guard y > 0, y < 1 else { return nil }
		return basisDerivative(at: y, complement: 1 - y, terms: terms)
	}

	/// ``basisDerivative(at:terms:)`` for a probability given with its complement, so a tail probability held
	/// as `1 − y` at full relative precision (see ``cdf(_:)``) is not rebuilt from a `y` that has lost it.
	///
	/// - Parameters:
	///   - y: The probability.
	///   - complement: `1 − y`.
	///   - terms: How many basis functions to differentiate.
	/// - Returns: One derivative per term, or `nil` unless both `y` and `complement` are positive.
	static func basisDerivative(at y: T, complement: T, terms: Int) -> [T]? {
		guard y > 0, complement > 0 else { return nil }
		let span: T = y * complement
		guard span > 0 else { return nil }
		let logit: T = T.log(y / complement)
		let logitSlope: T = 1 / span
		let half: T = T(1) / T(2)
		let centred: T = y - half
		var out = [T](repeating: 0, count: terms)
		for index in 0..<terms {
			let k = index + 1
			switch k {
			case 1: out[index] = 0
			case 2: out[index] = logitSlope
			case 3:
				let carried: T = centred * logitSlope
				out[index] = logit + carried
			case 4: out[index] = 1
			default:
				if k % 2 == 1 {
					let power = (k - 1) / 2
					let lowered: T = T.pow(centred, power - 1)
					out[index] = T(power) * lowered
				} else {
					let power = k / 2 - 1
					let lowered: T = T.pow(centred, power - 1)
					let raised: T = T.pow(centred, power)
					let sized: T = T(power) * lowered
					let first: T = sized * logit
					let second: T = raised * logitSlope
					out[index] = first + second
				}
			}
		}
		return out
	}

	/// `dT/dz` for the boundedness transform, matching ``fromUnbounded(_:_:)``.
	///
	/// - Parameters:
	///   - z: A point on the unbounded scale.
	///   - boundedness: Which transform is in force.
	/// - Returns: The transform's derivative there.
	static func transformDerivative(_ z: T, _ boundedness: MetalogBoundedness<T>) -> T {
		switch boundedness {
		case .unbounded:
			return 1
		case .boundedBelow:
			return T.exp(z)
		case .boundedAbove:
			return T.exp(-z)
		case .bounded(let lower, let upper):
			// σ(z)(1 − σ(z)), written through `expit` for the same saturation reason
			// `fromUnbounded` is. The complement is `expit(−z)` itself and not `1 − σ(z)`: beside the upper
			// bound `σ` rounds to one and the difference is the digits that say how near the bound the point is.
			let weight: T = 1 / (1 + T.exp(-z))
			let complement: T = 1 / (1 + T.exp(z))
			let range: T = upper - lower
			let bell: T = weight * complement
			return range * bell
		}
	}
}
