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

@_specialize(exported: true, where T == Double)
public func hypergeometric<T: Real>(total: Int, r: Int, n: Int, x: Int) -> T {
    // Validate inputs
    guard total >= 0, r >= 0, n >= 0, x >= 0 else { return T.zero }
    guard r <= total else { return T.zero }
    guard n <= total else { return T.zero }
    guard x <= r else { return T.zero }
    guard x <= n else { return T.zero }
    guard (n - x) <= (total - r) else { return T.zero }

    // No draws, or every member drawn: one outcome, and the guards above have established that `x` is it.
    if n == 0 || n == total { return T(1) }
    // P = b(x; r, θ) b(n - x; N - r, θ) / b(n; N, θ) for the binomial probability `b` at any `θ` (Loader's identity: the
    // powers of `θ` and of `1 - θ` cancel exactly), taken at `θ = n / N` where all three are near their modes, each in two
    // words with its exponent apart. Until 2026-12-25 this was the exponential of the nine log factorials below: 2.2e-10 of
    // the answer in `Double` at `(100000, 5000, 1000, 14)` (`DiscreteProbabilityFixtureTests`). They remain past 2^52.
    // In `Double`, up to a population of 1,024: two binomial terms and tabulated constants (``DoubleDiscrete``).
    if T.self == Double.self, let fast = DoubleDiscrete.hypergeometric(total: total, marked: r, draws: n, count: x), let value = fast as? T {
        return value
    }
    let arithmetic = DoubleWordArithmetic<T>()
    let size: T = T(total)
    let drawn = arithmetic.divide(DoubleWord<T>(high: T(n), low: 0), size)
    let left = arithmetic.divide(DoubleWord<T>(high: T(total - n), low: 0), size)
    if let marked = binomialProbabilityScaled(trials: r, successes: x, success: drawn, failure: left, arithmetic: arithmetic),
       let unmarked = binomialProbabilityScaled(trials: total - r, successes: n - x, success: drawn, failure: left, arithmetic: arithmetic),
       let all = binomialProbabilityScaled(trials: total, successes: n, success: drawn, failure: left, arithmetic: arithmetic) {
        let ratio: T = arithmetic.collapsed(arithmetic.divide(arithmetic.multiply(marked, unmarked), all))
        return Swift.min(ratio, T(1))
    }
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
@_specialize(where T == Double)
func logBinomialCoefficient<T: Real>(_ n: Int, _ k: Int) -> T {
    guard k > 0, k < n else { return T.zero }
    let one: T = 1
    let top: T = T.logGamma(T(n) + one)
    let chosen: T = T.logGamma(T(k) + one)
    let rest: T = T.logGamma(T(n - k) + one)
    let difference: T = top - chosen
    return difference - rest
}
