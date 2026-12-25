import Numerics

/// `h^a e^(-h) / Γ(a + 1)` for a real shape `a >= 3`, by Loader's form with the square root outside the exponential:
/// `exp(-stirlerr(a) - bd0(a, h)) / sqrt(2π a)`.
///
/// The form this replaced (`logPoissonDensity(shape:mean:)`, removed on 2026-12-25 with the last of its callers) subtracted
/// `ln sqrt(2π a)` inside the exponent. That logarithm is of size 5 at a shape of
/// 5,000, so its rounding is an absolute error of several `ε` in the exponent and a relative one of that size in the density; in a
/// decimal type, whose unit in the last place is ten times coarser for a number just above 10 than for one just below, it is the
/// larger part of what the non-central chi-squared and t kept after their walks went to two words (27 units in the last place of
/// `RealDecimal128` at a non-centrality of 10,000, measured 2026-12-23). Near `a = h`, where both mixtures form their weights and
/// their step terms, `stirlerr + bd0` is small, and the quotient costs a unit or two.
///
/// - Parameters:
///   - a: The shape, at least 3.
///   - h: The mean, positive and finite.
func poissonDensity<T: Real>(shape a: T, mean h: T) -> T {
	let stirling: T = stirlingRemainderAnywhere(a)
	let deviance: T = binomialDeviance(a: a, x: h)
	let saddle: T = stirling + deviance
	let width: T = 2 * T.pi * a
	return T.exp(-saddle) / T.sqrt(width)
}
