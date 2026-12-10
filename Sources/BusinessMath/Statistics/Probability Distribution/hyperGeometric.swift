//
//  hyperGeometric.swift
//  
//
//  Created by Justin Purnell on 3/21/22.
//

import Foundation
import Numerics

// MARK: - Hypergeometric Distribution: If a sample is selected without replacement from a known finite population and contains a relatively large proportion of the population, such that the probability of a success is measurably altered from one selection to the next, the hypergeometric distribution should be used.
// Assume a stable has total = 10 horses, and r = 4 of them have a contagious disesase, what is the probability of selecting a sample of n = 3 in which there are x = 2 diseased horses?

/// Calculates the probability mass function for a hypergeometric distribution.
///
/// The function computes the probability of getting exactly x successes (in statistical trials), given the population size (`total`), population success state size (`r`), and number of trials (`n`).
///
/// - Parameters:
///   - total: Total population size (N)
///   - r: Number of success states in population (K)
///   - n: Number of draws/sample size
///   - x: Number of observed successes
/// - Returns: The probability of getting exactly x successes, or 0 if parameters are invalid
///
/// - Note: Returns 0 for invalid parameter combinations (negative values, x > r, n > total, etc.)
///
/// ## Method
///
/// `P = C(r, x) C(N - r, n - x) / C(N, n)`, formed in the logarithm of `T` from `logGamma` (`ln k! =
/// logGamma(k + 1)`) so that nothing overflows, and exponentiated once. The previous version took the
/// logarithms in `Double` whatever `T` was (`logCombination` returns a `Double`), so `RealDecimal128` agreed with the exact value to 13 digits
/// at best and 8 for populations of a million, and any probability under 1e-308 was exactly zero. The error now is
/// the rounding of the log-factorials, a quantity of size `N ln N` formed to the precision of `T`: one unit in
/// the last place of `N ln N`, so about 28 digits in decimal for a population of a hundred thousand, and
/// 9 to 13 in `Double` for populations of 1e5 to 1e6 (measured in `project/plans/DECIMAL_READINESS.md`).

public func hypergeometric<T: Real>(total: Int, r: Int, n: Int, x: Int) -> T {
    // Validate inputs
    guard total >= 0, r >= 0, n >= 0, x >= 0 else { return T.zero }
    guard r <= total else { return T.zero }
    guard n <= total else { return T.zero }
    guard x <= r else { return T.zero }
    guard x <= n else { return T.zero }
    guard (n - x) <= (total - r) else { return T.zero }

    // P = C(r, x) C(N - r, n - x) / C(N, n), in the log of T so that nothing overflows, and every
    // factorial is T's own: `ln k! = logGamma(k + 1)`. Each binomial coefficient is bound to a name
    // so the sum is three terms, not nine.
    let logSuccesses: T = logBinomialCoefficient(r, x)
    let logFailures: T = logBinomialCoefficient(total - r, n - x)
    let logAll: T = logBinomialCoefficient(total, n)
    let logNumerator: T = logSuccesses + logFailures
    let logResult: T = logNumerator - logAll
    let probability: T = T.exp(logResult)
    return Swift.min(probability, T(1))
}

/// `ln C(n, k)` in `T`, for `0 <= k <= n`: `ln n! - ln k! - ln (n - k)!`, each factorial from `logGamma`.
///
/// Zero when `k` is 0 or `n`, exactly, so a certain outcome has probability exactly one.
@usableFromInline
func logBinomialCoefficient<T: Real>(_ n: Int, _ k: Int) -> T {
    guard k > 0, k < n else { return T.zero }
    let one: T = 1
    let top: T = T.logGamma(T(n) + one)
    let chosen: T = T.logGamma(T(k) + one)
    let rest: T = T.logGamma(T(n - k) + one)
    let difference: T = top - chosen
    return difference - rest
}
