//
//  distributionMetalog.swift
//  BusinessMath
//

import Foundation
import Numerics

/// Where a metalog's support ends.
///
/// The unbounded metalog runs over the whole real line, which is wrong for a cost, a
/// duration or a market share. Keelin's transforms fix that without changing the
/// fitting machinery: the data is mapped onto the whole line, an ordinary metalog is
/// fitted there, and the inverse map is applied to every quantile coming out. The
/// shape flexibility survives the round trip and the bounds are exact rather than
/// approximate.
public enum MetalogBoundedness<T: Real & Sendable>: Sendable, Equatable {

	/// The whole real line.
	case unbounded

	/// `[lower, ∞)`. Fitted through `z = log(x − lower)`.
	case boundedBelow(lower: T)

	/// `(−∞, upper]`. Fitted through `z = −log(upper − x)`.
	case boundedAbove(upper: T)

	/// `[lower, upper]`. Fitted through the logit `z = log((x − lower)/(upper − x))`.
	case bounded(lower: T, upper: T)
}

/// Why a metalog could not be built.
public enum MetalogError: Error, Sendable, Equatable {

	/// Fewer probability/value pairs than terms requested, or fewer than two of
	/// either. A metalog with more terms than data is underdetermined.
	case insufficientData(pairs: Int, terms: Int)

	/// The probabilities and the values are different lengths.
	case dimensionMismatch

	/// A probability was outside the open interval (0, 1), or two were equal.
	case invalidProbability

	/// A value fell outside the bounds the boundedness declares, so the transform
	/// onto the real line is undefined.
	case valueOutsideBounds

	/// The fitted coefficients do not give an increasing quantile function.
	///
	/// Not every set of coefficients is a distribution — this is Keelin's feasibility
	/// condition — and the family gives no advance guarantee. Reported rather than
	/// silently repaired: a non-monotone quantile is not a distribution, and the fix
	/// is fewer terms or different data, which is the caller's decision.
	case infeasible

	/// The normal equations were singular, which means the requested terms are
	/// linearly dependent on the supplied probabilities.
	case singularFit
}

/// A metalog distribution: a quantile function flexible enough to fit almost any
/// shape, fitted directly to quantiles rather than to moments.
///
/// Most families are chosen first and fitted second, so the shape is whatever the
/// family allows. The metalog inverts that. Its quantile function is a linear
/// combination of fixed basis functions, so fitting it to a set of
/// (probability, value) pairs is ordinary least squares — and with as many terms as
/// pairs it passes through **every one of them exactly**.
///
/// Binds Risk Solver's `PsiMetalog` (coefficients given) and `PsiMetalogFit` (fitted
/// to data).
///
/// ```swift
/// // Three elicited points, three terms: reproduced exactly.
/// let forecast = try DistributionMetalog(
///     fittingProbabilities: [0.1, 0.5, 0.9],
///     values: [15.0, 40.0, 100.0]
/// )
/// print(forecast.quantile(0.5))   // 40.0
/// ```
///
/// ## The basis
///
/// Writing `L = ln(y/(1−y))` for the logit and `c = y − 0.5`:
///
/// ```
/// M(y) = a₁ + a₂·L + a₃·c·L + a₄·c + a₅·c² + a₆·c²·L + a₇·c³ + a₈·c³·L + …
/// ```
///
/// Two terms give the logistic distribution. Three add skew. Four add a shape the
/// usual families cannot reach at all, and so on — each pair of terms adds a power of
/// `c`, with and without the logit factor.
///
/// ## Feasibility is not free
///
/// A linear combination of these functions is a distribution only if it *increases*
/// in `y`, and nothing about least squares enforces that. Fitting too many terms to
/// too few or too noisy points routinely produces a quantile function that doubles
/// back, which is not a distribution at all. The initialiser checks monotonicity over
/// a fine grid and throws ``MetalogError/infeasible`` rather than returning something
/// that would sample happily and be wrong. The remedy is fewer terms.
///
/// ## What has no closed form
///
/// The CDF. The quantile is the primitive here and there is no analytic inverse for
/// it, so ``cdf(_:)`` bisects on the monotone quantile. That is exact to the
/// tolerance it converges to and costs about fifty evaluations; sampling does not use
/// it, because inverse-transform sampling calls `quantile` directly.
public struct DistributionMetalog<T: Real & Sendable>: ContinuousDistribution, Sendable {

	/// The fitted coefficients, `a₁` first.
	public let coefficients: [T]

	/// Where the support ends, and which transform was used to get there.
	public let boundedness: MetalogBoundedness<T>

	/// The number of terms, which is `coefficients.count`.
	public var terms: Int { coefficients.count }

	// MARK: - Construction

	/// Creates a metalog from coefficients that are already known.
	///
	/// - Parameters:
	///   - coefficients: `a₁` first, at least two.
	///   - boundedness: Where the support ends. Defaults to unbounded.
	/// - Throws: ``MetalogError/insufficientData(pairs:terms:)`` for fewer than two
	///   coefficients, or ``MetalogError/infeasible`` if they do not give an
	///   increasing quantile function.
	public init(coefficients: [T], boundedness: MetalogBoundedness<T> = .unbounded) throws {
		guard coefficients.count >= 2 else {
			throw MetalogError.insufficientData(pairs: 0, terms: coefficients.count)
		}
		guard coefficients.allSatisfy({ $0.isFinite }) else { throw MetalogError.infeasible }
		try Self.validateBounds(boundedness)
		self.coefficients = coefficients
		self.boundedness = boundedness
		guard Self.isFeasible(coefficients: coefficients, boundedness: boundedness) else {
			throw MetalogError.infeasible
		}
	}

	/// Fits a metalog to a set of (probability, value) pairs.
	///
	/// - Parameters:
	///   - fittingProbabilities: Probabilities in the open interval (0, 1), all
	///     distinct. Need not be sorted.
	///   - values: The value at each probability, same length.
	///   - terms: How many basis terms to fit. Defaults to one per pair, which makes
	///     the fit exact — the quantile function then passes through every supplied
	///     point. Fewer terms gives a least-squares fit, which is what to use when the
	///     points come from data rather than from elicitation.
	///   - boundedness: Where the support ends. Defaults to unbounded.
	/// - Throws: ``MetalogError`` naming which argument was rejected, or
	///   ``MetalogError/infeasible`` if the fit does not increase.
	public init(fittingProbabilities: [T],
				values: [T],
				terms: Int? = nil,
				boundedness: MetalogBoundedness<T> = .unbounded) throws {
		guard fittingProbabilities.count == values.count else { throw MetalogError.dimensionMismatch }
		let pairs = fittingProbabilities.count
		let requested = terms ?? pairs
		guard pairs >= 2, requested >= 2, requested <= pairs else {
			throw MetalogError.insufficientData(pairs: pairs, terms: requested)
		}
		guard fittingProbabilities.allSatisfy({ $0 > 0 && $0 < 1 }) else {
			throw MetalogError.invalidProbability
		}
		// Distinct: after sorting, equal neighbours are the only way two can coincide.
		let ordered: [T] = fittingProbabilities.sorted()
		for index in 1..<ordered.count where !(ordered[index] > ordered[index - 1]) {
			throw MetalogError.invalidProbability
		}
		guard values.allSatisfy({ $0.isFinite }) else { throw MetalogError.valueOutsideBounds }
		try Self.validateBounds(boundedness)

		// Onto the whole real line, where the basis lives. For the unbounded case
		// this is the identity.
		let transformed = try values.map { try Self.toUnbounded($0, boundedness) }

		// Least squares by normal equations: (XᵀX)a = Xᵀz. XᵀX is symmetric positive
		// definite when the columns are independent, so this is a Cholesky solve —
		// the package's own, which is checked against LAPACK.
		var design = [[T]]()
		design.reserveCapacity(pairs)
		for probability in fittingProbabilities {
			design.append(Self.basis(at: probability, terms: requested))
		}

		var normal = [[T]](repeating: [T](repeating: 0, count: requested), count: requested)
		var rightHandSide = [T](repeating: 0, count: requested)
		for row in 0..<pairs {
			for i in 0..<requested {
				rightHandSide[i] += design[row][i] * transformed[row]
				for j in 0..<requested {
					normal[i][j] += design[row][i] * design[row][j]
				}
			}
		}

		let solved: [T]
		do {
			let matrix = try DenseMatrix(normal)
			solved = try matrix.choleskySolve(rightHandSide)
		} catch {
			throw MetalogError.singularFit
		}
		guard solved.allSatisfy({ $0.isFinite }) else { throw MetalogError.singularFit }

		self.coefficients = solved
		self.boundedness = boundedness
		guard Self.isFeasible(coefficients: solved, boundedness: boundedness) else {
			throw MetalogError.infeasible
		}
	}

	/// Creates a metalog from a symmetric percentile triplet.
	///
	/// Keelin's SPT form: three points, the outer two placed symmetrically about the
	/// median. Three points fix three terms exactly, so the resulting distribution
	/// passes through all of them — and three terms is enough for a location, a spread
	/// and a skew, which is what a three-point elicitation carries and no more.
	///
	/// Binds Risk Solver's `PsiMetalogSPT(min, max, quantiles, prob, prop_fcns)`.
	///
	/// ```swift
	/// // 10th, 50th and 90th percentiles of a cost that cannot go below zero.
	/// let cost = try DistributionMetalog(
	///     symmetricPercentileTriplet: (low: 120, median: 200, high: 450),
	///     at: 0.10, boundedness: .boundedBelow(lower: 0))
	/// ```
	///
	/// - Parameters:
	///   - triplet: The values at the lower percentile, the median, and the upper one.
	///   - probability: The lower percentile, in `(0, 0.5)`. The upper is `1 − p`,
	///     which is what makes the triplet symmetric.
	///   - boundedness: Where the support ends. Defaults to unbounded.
	/// - Throws: ``MetalogError``. In particular ``MetalogError/infeasible`` when the
	///   triplet implies a quantile function that turns back — which a sufficiently
	///   lopsided triplet does, and which is a statement about the elicitation rather
	///   than about the arithmetic.
	///
	/// - Note: Frontline's signature carries a `prop_fcns` argument whose encoding its
	///   documentation does not settle. It most plausibly selects the boundedness, so
	///   that choice is an explicit parameter here and the decoding belongs at the
	///   binding boundary, where the argument as written is still available.
	public init(symmetricPercentileTriplet triplet: (low: T, median: T, high: T),
				at probability: T,
				boundedness: MetalogBoundedness<T> = .unbounded) throws {
		let half: T = T(1) / T(2)
		guard probability > 0, probability < half else {
			throw MetalogError.invalidProbability
		}
		let upper: T = 1 - probability
		try self.init(fittingProbabilities: [probability, half, upper],
					  values: [triplet.low, triplet.median, triplet.high],
					  terms: 3,
					  boundedness: boundedness)
	}

	// MARK: - The distribution

	/// The value below which a draw falls with probability `p`.
	///
	/// - Parameter p: A probability in the open interval (0, 1).
	/// - Returns: The quantile, inside the declared bounds; `nan` for a `nan` `p`.
	public func quantile(_ p: T) -> T {
		guard !p.isNaN else { return T.nan } // NaN in, NaN out — no probability, so no value. ``ContinuousDistribution/quantile(_:)``
		guard p > 0, p < 1 else {
			return p <= 0 ? Self.lowerLimit(boundedness) : Self.upperLimit(boundedness)
		}
		let unbounded = Self.evaluate(coefficients: coefficients, at: p)
		return Self.fromUnbounded(unbounded, boundedness)
	}

	/// The density: `1 / q′(p)` at `p = cdf(x)`.
	///
	/// A metalog is defined by its *quantile*, and the density of a quantile-defined
	/// distribution is the reciprocal of that quantile's slope. The slope is closed form
	/// (``quantileSlope(at:)``: the derivative of the basis through the boundedness
	/// transform), so this is the exact `1 / q′` at the probability ``cdf(_:)`` finds, with
	/// no differencing step. It was a central difference with a fixed `1e-6` step in
	/// probability, whose error is about `1e-10` relative in `Double` and could not be made
	/// smaller for a type with more digits.
	///
	/// - Parameter x: Any finite value.
	/// - Returns: The density, zero outside the support.
	public func pdf(_ x: T) -> T {
		guard x.isFinite else { return 0 }
		if x <= Self.lowerLimit(boundedness) { return 0 }
		if x >= Self.upperLimit(boundedness) { return 0 }

		let p: T = cdf(x)
		guard p > 0, p < 1 else { return 0 }
		guard let slope = quantileSlope(at: p), slope > 0 else { return 0 }
		return 1 / slope
	}

	/// The probability that a draw falls at or below `x`.
	///
	/// No closed form exists, so this bisects on the quantile function, which the
	/// initialiser has already established is increasing. The bracket is
	/// `[tail, 1 − tail]` with ``tailProbability`` a few thousand units in the last place
	/// of the type, and the bisection runs until the interval closes to adjacent
	/// representable values (it was a fixed `1e-15` width, which is above the resolution of
	/// a 34-digit type).
	///
	/// - Parameter x: Any value. An infinity is answered with its limit, 0 or 1; a `nan`
	///   is answered with `nan`, not with the 0 the `isFinite` guard below used to give it.
	/// - Returns: A probability in [0, 1]; 0 or 1 outside the support, and `nan` for a
	///   `nan` `x` — see ``ContinuousDistribution/cdf(_:)``.
	public func cdf(_ x: T) -> T {
		guard !x.isNaN else { return T.nan } // NaN in, NaN out — no point on the line, so no probability. ``ContinuousDistribution/cdf(_:)``
		guard x.isFinite else { return x > 0 ? 1 : 0 }
		if x <= Self.lowerLimit(boundedness) { return 0 }
		if x >= Self.upperLimit(boundedness) { return 1 }

		let tail: T = Self.tailProbability
		var low: T = tail
		var high: T = 1 - tail
		if x <= quantile(low) { return 0 }
		if x >= quantile(high) { return 1 }

		// Enough halvings to close the bracket to adjacent values, derived from the type;
		// the loop leaves on adjacency, so the bound is a backstop and not the mechanism.
		let steps: Int = bisectionStepsToFullPrecision(of: T.self)
		for _ in 0..<steps {
			let middle: T = (low + high) / 2
			if middle <= low || middle >= high { break }
			if quantile(middle) < x { low = middle } else { high = middle }
		}
		return (low + high) / 2
	}

	/// The probability within which the quantile function is sampled, and the cut-off for ``cdf(_:)``.
	///
	/// The basis carries `ln(y/(1−y))`, which is unbounded at both ends, so a bracket has
	/// to stop short of them; `4,096` units in the last place of the type is `9e-13` for
	/// `Double` (it was the literal `1e-12`) and `4e-30` for a 34-digit decimal, far enough
	/// from 0 and 1 that `1 − tail` is not rounded to 1.
	static var tailProbability: T { T.ulpOfOne * T(4_096) }

	// MARK: - The basis and the transforms

	/// The basis functions evaluated at one probability.
	///
	/// `[1, L, c·L, c, c², c²·L, c³, c³·L, …]` with `L = ln(y/(1−y))` and `c = y − 0.5`.
	static func basis(at y: T, terms: Int) -> [T] {
		let ratio: T = y / (1 - y)
		let logit: T = T.log(ratio)
		let half: T = T(1) / T(2)
		let centred: T = y - half
		var out = [T](repeating: 0, count: terms)
		for index in 0..<terms {
			let k = index + 1
			switch k {
			case 1: out[index] = 1
			case 2: out[index] = logit
			case 3: out[index] = centred * logit
			case 4: out[index] = centred
			default:
				if k % 2 == 1 {
					let power = (k - 1) / 2
					out[index] = T.pow(centred, power)
				} else {
					let power = k / 2 - 1
					let raised: T = T.pow(centred, power)
					out[index] = raised * logit
				}
			}
		}
		return out
	}

	/// `M(y)`, the unbounded quantile before any boundedness transform.
	static func evaluate(coefficients: [T], at y: T) -> T {
		let functions = basis(at: y, terms: coefficients.count)
		var total: T = 0
		for index in 0..<coefficients.count {
			total += coefficients[index] * functions[index]
		}
		return total
	}

	/// The probabilities a quantile function is checked at: a uniform grid of `gridSteps` cells, and a decade-by-decade
	/// refinement at both ends from `1e-4` down to ``tailProbability``, in increasing order.
	static func probabilityGrid(gridSteps: Int) -> [T] {
		guard gridSteps > 1 else { return [] }
		let stepCount: T = T(gridSteps)
		guard stepCount > 0 else { return [] }
		let stride: T = 1 / stepCount
		var probabilities: [T] = []
		probabilities.reserveCapacity(gridSteps + 64)
		for step in 1..<gridSteps {
			probabilities.append(T(step) * stride)
		}
		let floor: T = tailProbability
		let ten: T = 10
		var epsilon: T = T(1) / T(10_000)
		// At most one pass per bit of precision, which is more than the decades between 1e-4 and the floor.
		let passes: Int = -Int(T.ulpOfOne.exponent) * bitsPerDigit(of: T.self)
		for _ in 0..<passes {
			guard epsilon >= floor else { break }
			probabilities.append(epsilon)
			let upper: T = 1 - epsilon
			probabilities.append(upper)
			epsilon = epsilon / ten
		}
		probabilities.sort()
		return probabilities
	}

	/// Whether the quantile function increases across the whole open interval.
	///
	/// Sampled on a grid that is dense near the ends, where a metalog turns back if it
	/// is going to: the basis functions carry `ln(y/(1−y))`, which is where all the
	/// curvature lives.
	/// - Parameters:
	///   - coefficients: The fitted coefficients.
	///   - boundedness: Ignored — every boundedness transform is strictly increasing,
	///     so monotonicity of the unbounded quantile settles it for all of them.
	///   - gridSteps: How finely to sample the interval. A parameter rather than a
	///     literal so the resolution is stateable, and so the guard below is a real
	///     runtime check rather than one the optimiser folds away.
	public static func isFeasible(coefficients: [T],
						   boundedness: MetalogBoundedness<T>,
						   gridSteps: Int = 1_000) -> Bool {
		// The boundedness transforms are all strictly increasing, so they preserve
		// monotonicity exactly: checking the unbounded quantile settles it for every
		// variant, and the argument is here rather than a parameter this ignores.
		_ = boundedness

		// A uniform grid plus a geometric refinement at each end. The refinement is
		// the part that matters: the basis carries `ln(y/(1−y))`, so all the curvature
		// lives within a whisker of 0 and 1, and a uniform grid alone would miss a
		// quantile that turns back only in the last 1e-4 of the interval. The
		// refinement runs by decades down to ``tailProbability``, the probability the
		// type can resolve (it stopped at the literal `1e-9`, which left a 34-digit
		// type's last twenty decades unchecked).
		// A grid too coarse to resolve anything cannot establish feasibility, and
		// saying so is better than sampling three points and returning true.
		guard gridSteps > 1 else { return false }
		// `gridSteps` is a parameter, so this guard is a real runtime check rather
		// than one the optimiser folds away — which is what made the previous version
		// of it dead code.
		let probabilities: [T] = probabilityGrid(gridSteps: gridSteps)

		var previous: T = -T.infinity
		for y in probabilities {
			let value: T = evaluate(coefficients: coefficients, at: y)
			guard value.isFinite else { return false }
			guard value >= previous else { return false }
			previous = value
		}
		return true
	}

	static func validateBounds(_ boundedness: MetalogBoundedness<T>) throws {
		switch boundedness {
		case .unbounded:
			return
		case .boundedBelow(let lower):
			guard lower.isFinite else { throw MetalogError.valueOutsideBounds }
		case .boundedAbove(let upper):
			guard upper.isFinite else { throw MetalogError.valueOutsideBounds }
		case .bounded(let lower, let upper):
			guard lower.isFinite, upper.isFinite, upper > lower else {
				throw MetalogError.valueOutsideBounds
			}
		}
	}

	/// Maps a value onto the whole real line, where the basis is fitted.
	static func toUnbounded(_ x: T, _ boundedness: MetalogBoundedness<T>) throws -> T {
		switch boundedness {
		case .unbounded:
			return x
		case .boundedBelow(let lower):
			guard x > lower else { throw MetalogError.valueOutsideBounds }
			return T.log(x - lower)
		case .boundedAbove(let upper):
			guard x < upper else { throw MetalogError.valueOutsideBounds }
			return -T.log(upper - x)
		case .bounded(let lower, let upper):
			guard x > lower, x < upper else { throw MetalogError.valueOutsideBounds }
			let numerator: T = x - lower
			let denominator: T = upper - x
			return T.log(numerator / denominator)
		}
	}

	/// The inverse of ``toUnbounded(_:_:)``.
	static func fromUnbounded(_ z: T, _ boundedness: MetalogBoundedness<T>) -> T {
		switch boundedness {
		case .unbounded:
			return z
		case .boundedBelow(let lower):
			return lower + T.exp(z)
		case .boundedAbove(let upper):
			return upper - T.exp(-z)
		case .bounded(let lower, let upper):
			// Written with `expit` rather than `(l + u·e^z)/(1 + e^z)` so a large
			// positive `z` saturates at `upper` instead of overflowing to a NaN.
			let weight: T = 1 / (1 + T.exp(-z))
			let range: T = upper - lower
			return lower + range * weight
		}
	}

	/// The lowest value the support reaches.
	static func lowerLimit(_ boundedness: MetalogBoundedness<T>) -> T {
		switch boundedness {
		case .unbounded, .boundedAbove: return -T.infinity
		case .boundedBelow(let lower): return lower
		case .bounded(let lower, _): return lower
		}
	}

	/// The highest value the support reaches.
	static func upperLimit(_ boundedness: MetalogBoundedness<T>) -> T {
		switch boundedness {
		case .unbounded, .boundedBelow: return T.infinity
		case .boundedAbove(let upper): return upper
		case .bounded(_, let upper): return upper
		}
	}
}
