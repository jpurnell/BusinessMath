import Foundation
import Numerics

/// Regularized incomplete beta function I_x(a, b).
///
/// Computes the ratio of the incomplete beta function to the complete beta function.
/// This is the CDF of the Beta(a, b) distribution evaluated at x, and serves as the
/// building block for F-distribution, t-distribution, and chi-squared CDFs.
///
/// Uses Lentz's continued fraction algorithm (DLMF 8.17.22) with the symmetry
/// relation `I_x(a,b) = 1 - I_{1-x}(b,a)` for numerical stability: the method of Numerical
/// Recipes (§6.4, `betacf` and `betai`). Boost's `ibeta` swaps the shapes the same way but uses other
/// expansions in other regions, which this does not; none was needed to reach the figures measured
/// in `project/plans/DECIMAL_READINESS.md`.
///
/// ## Precision
///
/// The continued fraction stops when a Lentz factor is within `T.ulpOfOne` of one, so a
/// 34-digit type is iterated to 34 digits and `Double` as before. The iteration cap is derived
/// from the type and the shape (`incompleteFunctionIterationBudget(shape:)`) and not the
/// literal 200 that was right only for `Double` at small shapes. A fraction that has not converged
/// by the cap throws rather than returning its last partial value. The prefactor
/// `x^a (1-x)^b / B(a,b)` is formed in log space, where an error of one unit in the last place in
/// `a log x` becomes a relative error of `a |log x| × ulp` in the result: for shapes in the hundreds
/// that costs one or two digits of a 34-digit type.
///
/// - Parameters:
///   - x: Upper limit of integration, in [0, 1].
///   - a: First shape parameter (a > 0).
///   - b: Second shape parameter (b > 0).
/// - Returns: I_x(a, b) in [0, 1].
/// - Throws: `BusinessMathError.invalidInput` if x ∉ [0,1] or a,b ≤ 0;
///   `BusinessMathError.calculationFailed` if the continued fraction has not converged within
///   its derived iteration cap.
public func regularizedIncompleteBeta<T: Real>(x: T, a: T, b: T) throws -> T {
	try regularizedIncompleteBeta(x: x, a: a, b: b, iterationLimit: nil)
}

/// The incomplete beta with the continued fraction's iteration cap supplied, so that the
/// failure path can be reached by a test without a shape too large to compute.
///
/// - Parameter iterationLimit: The cap on continued-fraction terms, or `nil` for the one derived
///   from the type and the shape (`incompleteFunctionIterationBudget(shape:)`).
func regularizedIncompleteBeta<T: Real>(x: T, a: T, b: T, iterationLimit: Int?) throws -> T {
	try regularizedIncompleteBeta(x: x, complement: nil, a: a, b: b, iterationLimit: iterationLimit)
}

/// The incomplete beta where the caller knows `1 - x` more accurately than `x` does.
///
/// An argument within an ulp of one cannot say how far from one it is: `x = 1 - 1e-30` is stored as `1` in 34
/// digits, and the factor `(1 - x)^b` and the symmetry swap both need the distance. A caller that has the distance
/// (`(max - x) / width` for a bounded variable, `1 / (1 + y)` for a ratio) passes it as `complement`, and the swap and the
/// prefactor use it where they used to form `1 - x`.
///
/// - Parameters:
///   - x: The upper limit of integration, in [0, 1].
///   - complement: `1 - x`, known to full precision, or `nil` to have it formed as `1 - x` (the bits this function has
///     always returned).
///   - a: First shape parameter (a > 0).
///   - b: Second shape parameter (b > 0).
///   - iterationLimit: The cap on continued-fraction terms, or `nil` for the one derived from the type and the shape.
func regularizedIncompleteBeta<T: Real>(x: T, complement: T?, a: T, b: T, iterationLimit: Int?) throws -> T {
	try regularizedIncompleteBeta(x: x, complement: complement, a: a, b: b, iterationLimit: iterationLimit, logBetaOfShapes: nil)
}

/// The incomplete beta where the caller already holds `logBeta(a, b)`, so an iteration that evaluates it at many `x` for one pair of
/// shapes forms it once.
///
/// The value is exactly the one the overload above returns. `logBeta(_:_:)` is symmetric bit for bit (it reads `max` and `min` of
/// the shapes, and its direct form `logΓ(a) + logΓ(b) - logΓ(a + b)` adds in a commutative order), so the one number serves
/// the swapped call as well, and the prefactor uses it in the same expression where it called `logBeta(a, b)`.
///
/// - Parameter logBetaOfShapes: `logBeta(a, b)`, or `nil` to have it computed where it is needed.
func regularizedIncompleteBeta<T: Real>(x: T, complement: T?, a: T, b: T, iterationLimit: Int?, logBetaOfShapes: T?) throws -> T {
	guard a > T.zero else {
		throw BusinessMathError.invalidInput(
			message: "Shape parameter a must be positive",
			value: "\(a)", expectedRange: "(0, ∞)")
	}
	guard b > T.zero else {
		throw BusinessMathError.invalidInput(
			message: "Shape parameter b must be positive",
			value: "\(b)", expectedRange: "(0, ∞)")
	}
	guard x >= T.zero && x <= T(1) else {
		throw BusinessMathError.invalidInput(
			message: "x must be in [0, 1]",
			value: "\(x)", expectedRange: "[0, 1]")
	}

	if x == T.zero { return T.zero }
	if x == T(1) {
		// With the distance supplied, `x` rounded to one may still lie short of it.
		guard let given = complement, given > T.zero else { return T(1) }
	}
	if let given = complement, given <= T.zero { return T(1) }

	// Where the shape is large the answer is sensitive to the last digit of everything that forms it, by `a ε` or more: the argument
	// `x` is held to two words (its complement is exact beside it), and the continued fraction is evaluated in two words.
	if Swift.max(a, b) > twoWordShapeFloor() {
		return try regularizedIncompleteBetaTwoWord(x: x, complement: complement, a: a, b: b, iterationLimit: iterationLimit, logBetaOfShapes: logBetaOfShapes)
	}

	// Use symmetry relation for numerical stability:
	// When x > (a+1)/(a+b+2), the continued fraction converges faster for I_{1-x}(b,a)
	if x > (a + T(1)) / (a + b + T(2)) {
		let swappedX: T = complement ?? (T(1) - x)
		let swapped = try regularizedIncompleteBeta(x: swappedX, complement: complement == nil ? nil : x,
													a: b, b: a, iterationLimit: iterationLimit, logBetaOfShapes: logBetaOfShapes)
		return T(1) - swapped
	}

	// The continued fraction first, so a shape too large to converge is refused before any
	// prefactor is formed from it.
	let limit: Int = iterationLimit ?? incompleteFunctionIterationBudget(shape: Swift.max(a, b))
	guard let cf = continuedFractionBeta(x: x, a: a, b: b, maxIterations: limit) else {
		throw BusinessMathError.calculationFailed(
			operation: "regularizedIncompleteBeta",
			reason: "The continued fraction did not converge within its iteration cap for a = \(a), b = \(b), x = \(x)",
			suggestions: [
				"Shapes this large need more terms than the cap allows; approximate by the normal limit",
				"Check that the shape parameters are not an overflowed intermediate"
			]
		)
	}

	// Compute the prefactor: x^a × (1-x)^b / B(a,b)
	// Work in log space to avoid overflow
	let half: T = T(1) / T(2)
	let leftLog: T
	let rightLog: T
	if let given = complement {
		// Each logarithm is taken at the argument that is accurate for it: `x` itself when it is the small one, and
		// `log(1 - given)` through `log1p` when `x` is within rounding of one.
		leftLog = a * (x <= half ? T.log(x) : T.log(onePlus: -given))
		rightLog = b * (given <= half ? T.log(given) : T.log(onePlus: -x))
	} else {
		leftLog = a * T.log(x)
		rightLog = b * T.log(T(1) - x)
	}
	// At large shapes the three terms are of size `a ln a`; the prefactor is `x (1 - x)` times the beta density, which Loader's
	// binomial form gives from terms of order one (and `nil` below its threshold, where the sum above stands, bit for bit).
	let gap: T = complement ?? (T(1) - x)
	let prefactor: T
	if let density = logBetaDensityLargeShape(a: a, b: b, x: x, complement: gap) {
		let logX: T = leftLog / a
		let logGap: T = rightLog / b
		prefactor = T.exp(density + logX + logGap)
	} else {
		let logNormalization: T = logBetaOfShapes ?? logBeta(a, b)
		let logPrefactor: T = leftLog + rightLog - logNormalization
		prefactor = T.exp(logPrefactor)
	}

	// I_x(a,b) = prefactor · CF / a, where the prefactor carries x^a(1−x)^b/B(a,b).
	return prefactor * cf / a
}

/// Evaluates the continued fraction for the incomplete beta function
/// using the modified Lentz algorithm (Lentz 1976; Thompson and Barnett 1986) (§6.4).
///
/// The CF has the form: CF = 1/(1+) d1/(1+) d2/(1+) ...
/// where the first term d₁ = -(a+b)x/(a+1) is handled in initialization.
///
/// - Returns: The fraction, or `nil` if it has not converged within `maxIterations` terms.
func continuedFractionBeta<T: Real>(x: T, a: T, b: T, maxIterations: Int) -> T? {
	let epsilon: T = T.ulpOfOne
	let tiny: T = T.ulpOfOne * T.ulpOfOne

	let shapeSum = a + b
	let shapePlusOne = a + T(1)
	let shapeMinusOne = a - T(1)

	// Initial setup: first term is 1/(1 - (a+b)*x/(a+1))
	var c = T(1)
	var d = T(1) - shapeSum * x / shapePlusOne
	if abs(d) < tiny { d = tiny }
	d = T(1) / d
	var h = d

	for m in 1...maxIterations {
		let mT = T(m)
		let m2 = T(2) * mT

		// Even-indexed coefficient: m*(b-m)*x / ((a+2m-1)*(a+2m))
		var aa = mT * (b - mT) * x / ((shapeMinusOne + m2) * (a + m2))

		d = T(1) + aa * d
		if abs(d) < tiny { d = tiny }
		c = T(1) + aa / c
		if abs(c) < tiny { c = tiny }
		d = T(1) / d
		h *= d * c

		// Odd-indexed coefficient: -(a+m)*(a+b+m)*x / ((a+2m)*(a+2m+1))
		let numerOdd = -(a + mT) * (shapeSum + mT) * x
		let denomOdd = (a + m2) * (shapePlusOne + m2)
		aa = numerOdd / denomOdd

		d = T(1) + aa * d
		if abs(d) < tiny { d = tiny }
		c = T(1) + aa / c
		if abs(c) < tiny { c = tiny }
		d = T(1) / d

		let delta = d * c
		h *= delta

		if abs(delta - T(1)) < epsilon {
			return h
		}
	}

	return nil
}
