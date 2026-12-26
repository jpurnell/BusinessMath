//
//  binomialPMF.swift
//  BusinessMath
//
//  Binomial probability mass function
//

import Foundation
import Numerics

/// Calculates the binomial probability mass function (PMF).
///
/// The binomial PMF gives the probability of getting exactly k successes in n independent Bernoulli trials,
/// where each trial has success probability p.
///
/// - Parameters:
///   - n: The number of trials (must be non-negative).
///   - k: The number of successes (must be between 0 and n inclusive).
///   - p: The probability of success on each trial (must be between 0 and 1).
///
/// - Returns: The probability of getting exactly k successes in n trials.
///
/// - Note: **No `n` overflows.** The coefficient is an exact `Int` when it fits and is otherwise formed in the logarithm of `T` (`logGamma`), so `n` of a million
///   returns a probability. The old unchecked `Int` product trapped from `n = 67` (the process died). The same precision limit as
///   ``hypergeometric(total:r:n:x:)`` applies in the logarithmic branch.
///
/// - Note: The function follows the formula:
///   \[ P(X = k) = \binom{n}{k} p^k (1-p)^{n-k} \]
///   where \(\binom{n}{k}\) is the binomial coefficient "n choose k".
///
/// - Example:
///   ```swift
///   let prob = binomialPMF(n: 10, k: 3, p: 0.5)
///   // Probability of getting exactly 3 heads in 10 coin flips
///   ```
///
@_specialize(exported: true, where T == Double)
public func binomialPMF<T: Real>(n: Int, k: Int, p: T) -> T {
    guard k >= 0, k <= n else { return T(0) }
    // `nan >= 0` and `nan <= 1` are both false, so a contaminated success probability fell
    // into the out-of-range branch and the function reported a probability of **exactly
    // zero** — "this outcome cannot occur" — for a `p` it could not read at all. That is the
    // definite end of the scale, and it is the value a likelihood sums and a decision
    // thresholds. Separate the unreadable parameter from the invalid one.
    guard !p.isNaN else { return T.nan }
    guard p >= 0, p <= 1 else { return T(0) }

    // Strictly inside (0, 1): the incomplete beta's step term, a product of two-word powers with its exponent carried apart
    // (``binomialProbabilityScaled(trials:successes:success:failure:arithmetic:)``). What follows this was all there was until
    // 2026-12-25, and past where the coefficient fits an `Int` it is the exponential of three logarithms: 4.6e-11 of the answer
    // in `Double` at `(20000, 5001, 0.25)` (`DiscreteProbabilityFixtureTests`). It remains for `p` of 0 or 1 and past 2^52 trials.
    if p > 0, p < 1 {
        // In `Double`, up to 1,024 trials: tabulated constants and two whole powers (``DoubleDiscrete``).
        if let chance = p as? Double, let fast = DoubleDiscrete.binomial(trials: n, successes: k, p: chance), let value = fast as? T {
            return value
        }
        let arithmetic = DoubleWordArithmetic<T>()
        let success = DoubleWord<T>(high: p, low: 0)
        let failure = DoubleWord<T>.exactDifference(T(1), p)
        if let scaled = binomialProbabilityScaled(trials: n, successes: k, success: success, failure: failure, arithmetic: arithmetic) {
            return arithmetic.collapsed(scaled)
        }
    }
    // Use the integer-exponent `pow` overload: with a real exponent, the boundary term
    // `pow(0, 0)` evaluates as `exp(0 · log 0) = NaN`, whereas the integer overload
    // correctly yields 1 (an empty product) — so p = 0 / p = 1 stay well-defined.
    let powerOfP: T = T.pow(p, k)
    let complement: T = T(1) - p
    let powerOfComplement: T = T.pow(complement, n - k)

    // The coefficient as an exact integer, when it fits. It used to be computed with an unchecked
    // `Int` product that overflowed from about n = 67 (a trap in a debug build, a wrong number in a
    // release one), and was converted to `T` before it multiplied two powers that can be
    // arbitrarily small: for n in the thousands the coefficient alone is beyond `Double`.
    let floor: T = T.leastNormalMagnitude
    if let exact = exactBinomialCoefficient(n, k), powerOfP >= floor || p == 0 || p == 1,
       powerOfComplement >= floor || complement == 0 {
        let coefficient: T = T(exact)
        let partial: T = coefficient * powerOfP
        return partial * powerOfComplement
    }

    // Otherwise in the log of `T`: ln C(n, k) + k ln p + (n - k) ln (1 - p). `p` is strictly inside
    // (0, 1) here or a power was below the normal range, which a boundary `p` cannot produce.
    guard p > 0, p < 1 else {
        // p = 0 or 1 with a coefficient too large for `Int`: the powers are exactly 0 or 1.
        let coefficientIsOne = k == 0 || k == n
        return coefficientIsOne ? powerOfP * powerOfComplement : T(0)
    }
    let logCoefficient: T = logBinomialCoefficient(n, k)
    let logP: T = T.log(p)
    let logComplement: T = T.log(onePlus: -p)
    let successTerm: T = T(k) * logP
    let failureTerm: T = T(n - k) * logComplement
    let logPowers: T = successTerm + failureTerm
    let logResult: T = logCoefficient + logPowers
    return T.exp(logResult)
}

/// `C(n, k)` as an `Int`, or `nil` if it does not fit in one.
///
/// The product `C(n - k + i, i) = C(n - k + i - 1, i - 1) (n - k + i) / i` is exact at every step
/// (the running value is itself a binomial coefficient), so the only failure is overflow of the
/// multiplication, which is detected, not wrapped.
/// `C(n, k) s^k f^(n - k)` in two words with its exponent carried apart, for any positive two-word `s` and `f` (they need not sum
/// to one); `nil` past 2^52 trials.
///
/// For `0 < k < n` it is the step term of the incomplete beta's recurrence at the shapes `(n - k, k + 1)` and the argument `f`,
/// `f^(n-k) s^(k+1) Γ(n + 1) / (Γ(n - k + 1) Γ(k + 1))` (``incompleteBetaStepTermScaled(a:b:x:y:arithmetic:)``), over `s`; at
/// either end it is a whole power.
func binomialProbabilityScaled<T: Real>(
    trials n: Int, successes k: Int, success: DoubleWord<T>, failure: DoubleWord<T>, arithmetic: DoubleWordArithmetic<T>
) -> ScaledWord<T>? {
    guard n >= 0, k >= 0, k <= n, success.high > T.zero, failure.high > T.zero else { return nil }
    guard wholeNumberFloor(T(n), bits: 52) != nil else { return nil }
    if k == 0 { return arithmetic.power(arithmetic.scaled(failure), n) }
    if k == n { return arithmetic.power(arithmetic.scaled(success), n) }
    guard let term = incompleteBetaStepTermScaled(a: T(n - k), b: T(k + 1), x: failure, y: success, arithmetic: arithmetic) else {
        return nil
    }
    return arithmetic.divide(term, arithmetic.scaled(success))
}

func exactBinomialCoefficient(_ n: Int, _ k: Int) -> Int? {
    guard n >= 0, k >= 0, k <= n else { return nil }
    let chosen = Swift.min(k, n - k)
    var result = 1
    var i = 1
    while i <= chosen {
        let factor = n - chosen + i
        let product = result.multipliedReportingOverflow(by: factor)
        guard !product.overflow else { return nil }
        result = product.partialValue / i
        i += 1
    }
    return result
}
