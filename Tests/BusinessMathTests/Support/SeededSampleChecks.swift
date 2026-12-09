//
//  SeededSampleChecks.swift
//  BusinessMath
//
//  Created by Justin Purnell on 2026-12-09.
//

import Testing

/// Half-width of every derived sampling tolerance, in standard errors.
///
/// Four standard errors: a correct model lands outside it about 6 times in 100,000 for a
/// normal statistic. Tests that use it run on a seeded generator, so the seed fixes which
/// run that is; the width is what lets a changed model parameter turn the test red.
let standardErrorSigmas = 4.0

/// Whether a sample mean is within ``standardErrorSigmas`` standard errors of the value the
/// model's parameters imply.
///
/// Returns a `Bool` for the caller to put inside its own `#expect`, so the assertion sits in
/// the test and Swift Testing prints the arguments when it fails.
///
/// - Parameters:
///   - observed: The sample mean.
///   - expected: The mean implied by the model's parameters, derived by the caller.
///   - perDrawSD: The standard deviation of one draw, derived by the caller.
///   - draws: The number of independent draws averaged.
func meanIsNear(_ observed: Double, _ expected: Double, perDrawSD: Double, draws: Int) -> Bool {
	guard draws > 0 else { return false }
	let standardError: Double = perDrawSD / Double(draws).squareRoot()
	let tolerance: Double = standardErrorSigmas * standardError
	let miss: Double = abs(observed - expected)
	return miss < tolerance
}

/// Standard error of `mean2 / mean1`, each a mean of `draws` independent draws with
/// coefficient of variation `cv` (delta method: relative variances add).
func ratioStandardError(ratio: Double, cv: Double, draws: Int) -> Double {
	guard draws > 0 else { return .infinity }
	let relativeEach: Double = cv / Double(draws).squareRoot()
	let relativeBoth: Double = relativeEach * 2.0.squareRoot()
	return ratio * relativeBoth
}

/// Whether an observed statistic is within ``standardErrorSigmas`` standard errors of its
/// expected value, where the caller has already derived the standard error.
func statisticIsNear(_ observed: Double, _ expected: Double, standardError: Double) -> Bool {
	let tolerance: Double = standardErrorSigmas * standardError
	let miss: Double = abs(observed - expected)
	return miss < tolerance
}
