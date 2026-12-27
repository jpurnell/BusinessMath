import Foundation
import Numerics

/// Quantile function (inverse CDF) of Student's t-distribution.
///
/// Finds t such that P(T ≤ t | df) = p using bisection search.
///
/// - Parameters:
///   - p: Probability in (0, 1) exclusive.
///   - df: Degrees of freedom (> 0).
/// - Returns: The t value at the given quantile.
/// - Throws: `BusinessMathError.invalidInput` if p ∉ (0,1) or df ≤ 0.
@_specialize(where T == Double)
public func tQuantile<T: Real>(p: T, df: Int) throws -> T {
	guard p > T.zero && p < T(1) else {
		throw BusinessMathError.invalidInput(
			message: "Probability must be in (0, 1) exclusive",
			value: "\(p)", expectedRange: "(0, 1)")
	}
	guard df > 0 else {
		throw BusinessMathError.invalidInput(
			message: "Degrees of freedom must be positive",
			value: "\(df)", expectedRange: "(0, ∞)")
	}

	let half: T = T(1) / T(2)
	if p == half { return T.zero }

	return try studentTQuantile(nu: T(df), p: p)
}

/// The Student t quantile for real degrees of freedom `nu > 0` and `p` in (0, 1) other than one half.
///
/// Both ``tQuantile(p:df:)`` and `DistributionStudentT.quantile` come here. The quantile is `±√(ν · odds)` for the odds of a
/// beta root, and the odds are taken from the root and its complement together (`BetaRoot`), never as `x / (1 - x)` of a
/// rounded `x`:
///
/// * within a quarter of the median, `y = t²/(ν + t²)` is the root of `I_y(1/2, ν/2) = |2p - 1|` and `t² = ν y/(1 - y)`; at
///   small `ν` that root is within rounding of one (`ν = 0.064`: `1 - y` of 1e-9 lost 9 digits), and its complement is held
///   directly;
/// * in the tails, `x = ν/(ν + t²)` is the root of `I_x(ν/2, 1/2) = 2 min(p, 1 - p)` and `t² = ν (1 - x)/x`; for a `ν` below one
///   `x` is 1e-470 where `t` is 1e235, so a root below the smallest normal number is returned as the logarithm of its odds
///   and the quantile is `exp((log ν - log odds)/2)`, the correctly rounded `t`, where `x` itself would be zero and `t`
///   infinite.
@usableFromInline
@_specialize(where T == Double)
internal func studentTQuantile<T: Real>(nu: T, p: T) throws -> T {
	let half: T = T(1) / T(2)
	let lower: Bool = p < half
	let shape: T = nu / T(2)

	// Within a quarter of the median, `x = ν/(ν + t²)` is near one and `1 - x` keeps none of its digits; hold `y = 1 - x`
	// (exact for `p` in [1/4, 3/4]): the root of `I_y(1/2, ν/2) = |2p - 1|`.
	let central: T = lower ? T(1) - T(2) * p : T(2) * p - T(1)
	if central < half {
		let root: BetaRoot<T> = try inverseIncompleteBetaRoot(p: central, a: half, b: shape)
		let magnitude: T = try studentTMagnitude(nu: nu, root: root, inverted: false)
		return lower ? -magnitude : magnitude
	}

	// The two-sided tail probability, P(|T| > |t|), from whichever side is small, keeps the argument away from one.
	let tail: T = lower ? p : T(1) - p
	let twoSidedTail: T = T(2) * tail
	let root: BetaRoot<T> = try inverseIncompleteBetaRoot(p: twoSidedTail, a: shape, b: half)
	let magnitude: T = try studentTMagnitude(nu: nu, root: root, inverted: true)
	return lower ? -magnitude : magnitude
}

/// `√(ν · x/(1 - x))` (central) or `√(ν · (1 - x)/x)` (`inverted`, the tails) from a beta root.
private func studentTMagnitude<T: Real>(nu: T, root: BetaRoot<T>, inverted: Bool) throws -> T {
	if let logOdds = root.logOdds {
		// A root too small to hold: its logarithm is exact, and so is the quantile's.
		let logNu: T = T.log(nu)
		let logSquare: T = inverted ? logNu - logOdds : logNu + logOdds
		let logMagnitude: T = logSquare / T(2)
		return T.exp(logMagnitude)
	}
	let numerator: T = inverted ? root.complement : root.value
	let denominator: T = inverted ? root.value : root.complement
	guard numerator >= T.zero, denominator > T.zero else {
		throw BusinessMathError.calculationFailed(
			operation: "studentTQuantile",
			reason: "The beta root \(root.value) and its complement \(root.complement) are not a valid pair",
			suggestions: ["Check that the degrees of freedom are finite and not extreme"])
	}
	let ratio: T = numerator / denominator
	let square: T = nu * ratio
	// `ν · ratio` overflows before its root does only when the answer is within a factor of 1e154 of the largest number.
	guard square.isFinite else {
		let rootNu: T = T.sqrt(nu)
		let rootRatio: T = T.sqrt(ratio)
		return rootNu * rootRatio
	}
	return T.sqrt(square)
}
