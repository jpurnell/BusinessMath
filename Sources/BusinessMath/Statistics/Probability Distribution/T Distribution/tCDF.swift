import Foundation
import Numerics

/// Cumulative distribution function of Student's t-distribution.
///
/// Computes P(T ≤ t | ν) using the regularized incomplete beta function.
/// The relationship is: tCDF(t, ν) = 1 - ½ × I_x(ν/2, ½) where x = ν/(ν + t²),
/// adjusted for sign.
///
/// - Parameters:
///   - t: The t-statistic value (any real number).
///   - df: Degrees of freedom (> 0).
/// - Returns: Probability P(T ≤ t) in [0, 1].
/// - Throws: `BusinessMathError.invalidInput` if df ≤ 0.
@_specialize(where T == Double)
public func tCDF<T: Real>(t: T, df: Int) throws -> T {
	guard df > 0 else {
		throw BusinessMathError.invalidInput(
			message: "Degrees of freedom must be positive",
			value: "\(df)", expectedRange: "(0, ∞)")
	}

	if t == T.zero { return T(1) / T(2) }

	let nu = T(df)
	let x = nu / (nu + t * t)

	// `1 - x = t²/(ν + t²)` formed directly: at a large `ν` the subtraction in `a ln x` rounds the exponent by `ν/2 · ε`. Below the
	// saddle-point threshold the call is the one this function has always made (bit for bit).
	let squaredT: T = t * t
	let halfShape: T = nu / T(2)
	let threshold: T = saddlePointShapeThreshold()
	let ibeta: T
	if let words = studentTArgumentWords(t: t, degreesOfFreedom: nu) {
		// A shape above the two-word floor: `x` and `1 - x` from exact products and one quotient each, in two words.
		ibeta = try regularizedIncompleteBeta(upper: words.upper, lower: words.lower, a: halfShape, b: T(1) / T(2))
	} else if halfShape > threshold, squaredT.isFinite {
		let complement: T = squaredT / (nu + squaredT)
		ibeta = try regularizedIncompleteBeta(x: x, complement: complement, a: halfShape, b: T(1) / T(2), iterationLimit: nil)
	} else {
		ibeta = try regularizedIncompleteBeta(x: x, a: halfShape, b: T(1) / T(2))
	}

	if t > T.zero {
		return T(1) - ibeta / T(2)
	} else {
		return ibeta / T(2)
	}
}
