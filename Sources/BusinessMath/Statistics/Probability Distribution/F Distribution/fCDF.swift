import Foundation
import Numerics

/// Cumulative distribution function of the F-distribution.
///
/// Computes P(F ≤ f | df1, df2) using the regularized incomplete beta function.
/// The relationship is: F-CDF = 1 - I_x(df2/2, df1/2) where x = df2/(df2 + df1×f).
///
/// - Parameters:
///   - f: The F-statistic value (f ≥ 0).
///   - df1: Numerator degrees of freedom (> 0).
///   - df2: Denominator degrees of freedom (> 0).
/// - Returns: Probability P(F ≤ f) in [0, 1].
/// - Throws: `BusinessMathError.invalidInput` if f < 0 or df1/df2 ≤ 0.
@_specialize(where T == Double)
public func fCDF<T: Real>(f: T, df1: Int, df2: Int) throws -> T {
	guard f >= T.zero else {
		throw BusinessMathError.invalidInput(
			message: "F-statistic must be non-negative",
			value: "\(f)", expectedRange: "[0, ∞)")
	}
	guard df1 > 0 else {
		throw BusinessMathError.invalidInput(
			message: "Numerator degrees of freedom must be positive",
			value: "\(df1)", expectedRange: "(0, ∞)")
	}
	guard df2 > 0 else {
		throw BusinessMathError.invalidInput(
			message: "Denominator degrees of freedom must be positive",
			value: "\(df2)", expectedRange: "(0, ∞)")
	}

	if f == T.zero { return T.zero }

	let d1 = T(df1)
	let d2 = T(df2)

	// d₁F/(d₁F + d₂) ~ Beta(d₁/2, d₂/2), so the CDF is that beta evaluated directly.
	//
	// The complementary route — `1 − I_{d₂/(d₂+d₁f)}(d₂/2, d₁/2)` — is the same
	// quantity and is unusable for small `f`: the argument `d₂/(d₂+d₁f)` rounds to
	// within an ulp of 1 and carries none of the information the answer needs. At
	// f = 1.65e-16 with (1, 10) degrees of freedom it returned exactly zero where the
	// answer is 1e-8. This form subtracts nothing anywhere.
	let scaled: T = d1 * f
	// `d1 * f` overflows for `f` near the largest finite number (`inf / inf = nan` below). The same two numbers are
	// `f / (f + d2/d1)` and `(d2/d1) / (f + d2/d1)`, which are finite there.
	guard scaled.isFinite else {
		let ratio: T = d2 / d1
		let shifted: T = f + ratio
		let upper: T = f / shifted
		let gap: T = ratio / shifted
		return try regularizedIncompleteBeta(x: upper, complement: gap, a: d1 / T(2), b: d2 / T(2), iterationLimit: nil)
	}
	let total: T = scaled + d2
	let x: T = scaled / total
	// A quotient below the smallest normal number has been rounded (to zero for `f` of one unit), and `d1 * f` itself is rounded
	// when `f` is subnormal: the incomplete beta is then its one-term series, from the logarithms of `d1`, `f` and the total.
	if x < T.leastNormalMagnitude, f > T.zero {
		let logScaled: T = logOfScaledProduct(d1, f, product: scaled)
		let logTotal: T = T.log(total)
		let logX: T = logScaled - logTotal
		return regularizedIncompleteBetaBelowNormal(a: d1 / T(2), b: d2 / T(2), logArgument: logX)
	}
	// At a large shape the answer moves by `a ε` with the last digit of `x`: `d₁ f` is an exact product and `d₁ f + d₂` a sum of two
	// words, and `x` and `1 - x` are one quotient each of them (no subtraction of rounded numbers anywhere).
	if let words = fisherArgumentWords(scaledArgument: f, firstDegrees: d1, secondDegrees: d2) {
		return try regularizedIncompleteBeta(upper: words.upper, lower: words.lower, a: d1 / T(2), b: d2 / T(2))
	}
	// Above the median `x` is within rounding of one and cannot say how far: at `f = 1.4e34` with 2 and 1 degrees of
	// freedom it is exactly 1 in 34 digits and the answer came back as 1 where it is `1 - 6e-18`. The distance from one
	// is `d2 / (d1 f + d2)`, formed without a subtraction, and the incomplete beta takes it beside `x`.
	guard scaled > d2 else { return try regularizedIncompleteBeta(x: x, a: d1 / T(2), b: d2 / T(2)) }
	let distance: T = d2 / total
	return try regularizedIncompleteBeta(x: x, complement: distance, a: d1 / T(2), b: d2 / T(2), iterationLimit: nil)
}
