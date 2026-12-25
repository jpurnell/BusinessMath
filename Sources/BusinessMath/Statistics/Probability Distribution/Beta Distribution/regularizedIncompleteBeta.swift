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
@_specialize(exported: true, where T == Double)
public func regularizedIncompleteBeta<T: Real>(x: T, a: T, b: T) throws -> T {
	try regularizedIncompleteBeta(x: x, a: a, b: b, iterationLimit: nil)
}

/// The incomplete beta with the continued fraction's iteration cap supplied, so that the
/// failure path can be reached by a test without a shape too large to compute.
///
/// - Parameter iterationLimit: The cap on continued-fraction terms, or `nil` for the one derived
///   from the type and the shape (`incompleteFunctionIterationBudget(shape:)`).
@_specialize(where T == Double)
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
@_specialize(where T == Double)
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
@_specialize(where T == Double)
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

	// The argument is held to two words (its complement is exact beside it), the continued fraction is evaluated in two words, and
	// the prefactor is the step term of the function's recurrence (``incompleteBetaStepTermScaled(a:b:x:y:arithmetic:)``), at every shape.
	// Until 2026-12-24 that was so only above ``twoWordShapeFloor()``; below it the prefactor was `exp(a ln x + b ln(1 - x) - lnB(a, b))`
	// in one word, which measured up to 741 units in the last place in `Double` and 61,877 in `RealDecimal128` on
	// `centralIncomplete.json`.
	return try regularizedIncompleteBetaTwoWord(x: x, complement: complement, a: a, b: b, iterationLimit: iterationLimit, logBetaOfShapes: logBetaOfShapes)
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
