import Numerics

/// The Poisson probability `h^m e^(-h) / m!`, to a few units in the last place at any `m`.
///
/// The direct form `exp(m ln h - h - lnΓ(m + 1))` is three numbers of size `h ln h` whose sum is of order `-ln √(2π m)`, so the
/// exponent carries an absolute rounding error of about `h ln h · ε` (the rounding of each operand and of each sum, and whatever the
/// platform's `log` and `lgamma` contribute), which `exp` turns into a relative error of the same size: about 1e-12 in `Double` at
/// `h` = 1,500. Its last bits also follow the C library's `lgamma`, so two platforms disagree there: the non-central F at a
/// non-centrality of 3,000 measured 7.0e-13 on macOS and 2.5e-12 on Linux (glibc), against a ceiling of 1e-12.
///
/// For `m >= 3` Loader's saddle-point form is used instead (Loader 2000, "Fast and accurate computation of binomial
/// probabilities"): `h^m e^(-h) / m! = exp(-stirlerr(m) - bd0(m, h)) / √(2π m)`, where `stirlerr(m)` (about `1/(12m)`) and the
/// deviance `bd0(m, h) = m ln(m/h) + h - m` (summed as a series near `m = h`, where it is of order `(h - m)²/(2m)`) are both small
/// at the mode, so the exponent is of order `ln √(2π m)` and its error a few `ε`. Below 3 the exponent is itself small and the
/// direct form is returned.
///
/// - Parameters:
///   - m: The count, at least zero.
///   - h: The mean, positive and finite.
/// - Returns: `h^m e^(-h) / m!`.
func poissonProbability<T: Real>(count m: Int, mean h: T) -> T {
	let count: T = T(m)
	// `h^0 e^(-h) / 0!`: the exponential alone. The expression below is the same number for a positive `h`, but `0 · ln h` is not a
	// number when a mean has underflowed to zero.
	guard m > 0 else { return T.exp(-h) }
	guard m >= 3 else {
		let logH: T = T.log(h)
		let scaledLog: T = count * logH
		let logFactorial: T = T.logGamma(count + 1)
		let exponent: T = scaledLog - h - logFactorial
		return T.exp(exponent)
	}
	let exponent: T = logPoissonDensity(shape: count, mean: h)
	return T.exp(exponent)
}

/// `ln(h^a e^(-h) / Γ(a + 1))` for a real shape `a >= 3`, by Loader's form: `-stirlerr(a) - bd0(a, h) - ln √(2π a)`.
///
/// The Poisson probability of ``poissonProbability(count:mean:)`` at a real count; it is also the step of the incomplete gamma's
/// recurrence `P(a, y) = P(a + 1, y) + y^a e^(-y) / Γ(a + 1)`, which the non-central chi-squared's mixture forms directly at the top
/// of its window. The direct form `a ln h - h - lnΓ(a + 1)` is three numbers of size `a ln a` whose sum is of order one near `a = h`,
/// so its absolute error is about `a ln a · ε`; here every term is of order one or smaller where the value is not negligible
/// (`stirlerr` is about `1/(12a)`, the deviance `(h - a)²/(2a)` near `a = h`), and ``stirlingRemainderAnywhere(_:)`` is exact to
/// `ε` from 3 in every type. Callers below 3 keep the direct form, whose terms are then small.
///
/// - Parameters:
///   - a: The shape, at least 3.
///   - h: The mean, positive and finite.
/// - Returns: The logarithm of `h^a e^(-h) / Γ(a + 1)`.
func logPoissonDensity<T: Real>(shape a: T, mean h: T) -> T {
	let stirling: T = stirlingRemainderAnywhere(a)
	let deviance: T = binomialDeviance(a: a, x: h)
	let twoPiA: T = 2 * T.pi * a
	let halfLog: T = T.log(twoPiA) / 2
	let saddle: T = stirling + deviance
	return -saddle - halfLog
}

/// `h^a e^(-h) / Γ(a + 1)` for a real shape `a >= 3`, by Loader's form with the square root outside the exponential:
/// `exp(-stirlerr(a) - bd0(a, h)) / sqrt(2π a)`.
///
/// ``logPoissonDensity(shape:mean:)`` subtracts `ln sqrt(2π a)` inside the exponent. That logarithm is of size 5 at a shape of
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

/// The Poisson probability `h^m e^(-h) / m!` as the non-central chi-squared and t take it at the mode of their weights:
/// ``poissonDensity(shape:mean:)`` from a count of 3, and ``poissonProbability(count:mean:)`` below it.
func poissonWeight<T: Real>(count m: Int, mean h: T) -> T {
	guard m >= 3 else { return poissonProbability(count: m, mean: h) }
	return poissonDensity(shape: T(m), mean: h)
}
