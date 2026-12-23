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
