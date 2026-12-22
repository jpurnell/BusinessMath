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
	let stirling: T = stirlingRemainderAnywhere(count)
	let deviance: T = binomialDeviance(a: count, x: h)
	let twoPiM: T = 2 * T.pi * count
	let halfLog: T = T.log(twoPiM) / 2
	let saddle: T = stirling + deviance
	let exponent: T = -saddle - halfLog
	return T.exp(exponent)
}
