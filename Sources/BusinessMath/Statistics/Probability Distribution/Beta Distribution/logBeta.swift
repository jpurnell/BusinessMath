import Foundation
import Numerics

/// Natural logarithm of the Beta function.
///
/// Computed as `ln(B(a, b)) = ln(Γ(a)) + ln(Γ(b)) - ln(Γ(a+b))`,
/// using the log-gamma function for numerical stability with large parameters.
///
/// - Parameters:
///   - a: First shape parameter (a > 0).
///   - b: Second shape parameter (b > 0).
///
/// When one shape is large (above `saddlePointShapeThreshold()`, 32 in `Double`) and the other small, `lnΓ(big)` and `lnΓ(big + small)` are numbers of
/// size `big ln big` whose difference is of order `small ln big`, so the three-term sum loses `big ln big · ε`: 8.8e-11 at `big` =
/// 50,000 in `Double`, which Student's *t* cdf (`a = ν/2`, `b = 1/2`) carried into its answer. The difference is then taken from Stirling's
/// series, `lnΓ(big + small) - lnΓ(big) = small ln big + (big + small - 1/2) ln(1 + small/big) - small + S(big + small) - S(big)`,
/// every term of order `small`.
///
/// - Returns: ln(B(a, b))
@_specialize(where T == Double)
public func logBeta<T: Real>(_ a: T, _ b: T) -> T {
	let big: T = Swift.max(a, b)
	let small: T = Swift.min(a, b)
	let threshold: T = saddlePointShapeThreshold()
	guard big > threshold, small <= threshold, small > T.zero else {
		return T.logGamma(a) + T.logGamma(b) - T.logGamma(a + b)
	}
	let half: T = T(1) / T(2)
	let ratio: T = small / big
	let logBig: T = T.log(big)
	let leading: T = small * logBig
	let stepped: T = (big + small - half) * T.log(onePlus: ratio)
	let remainderGap: T = stirlingRemainder(big + small) - stirlingRemainder(big)
	let afterLeading: T = leading + stepped - small
	let gammaDifference: T = afterLeading + remainderGap
	return T.logGamma(small) - gammaDifference
}
