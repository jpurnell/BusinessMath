//
//  drdSum.swift
//  BusinessMath
//
//  Numerically stable summation using Kahan's compensated summation algorithm.
//  Keeps the low-order bits a left-to-right sum drops. It does not prevent overflow.
//

import Foundation
import Numerics

/// Computes the sum of an array using Kahan's compensated summation algorithm.
///
/// This algorithm maintains numerical stability by tracking and compensating for
/// floating-point rounding errors that accumulate during summation. It is especially
/// important for large datasets, where a naive `reduce(0, +)` loses precision.
///
/// ## Algorithm
///
/// Kahan summation works by maintaining a running compensation value that tracks
/// the low-order bits lost to rounding. On each iteration:
/// 1. Add the compensation to the current value
/// 2. Perform the addition
/// 3. Calculate the new compensation (what was lost in rounding)
///
/// ## Performance
///
/// - Time complexity: O(n)
/// - Space complexity: O(1)
/// - Overhead: ~4× more operations than naive sum
///
/// ## Overflow
///
/// Compensation cannot make room for a sum larger than the type holds. A sum that overflows is infinite, as a
/// left-to-right sum's is; a NaN term, or infinities of both signs, give NaN. (Until 2026-12-31 this documented the
/// opposite — that it prevents overflow — and an overflowing sum returned NaN, because the compensation became
/// `∞ − ∞`.)
///
/// ## Example
///
/// ```swift
/// // A left-to-right sum drops terms below half an ulp of the running total
/// let values = [1.0] + Array(repeating: 1e-16, count: 10)
/// let naiveSum = values.reduce(0.0, +)  // 1.0
///
/// // The compensated sum keeps them
/// let stableSum = kahanSum(values)  // 1.000000000000001
/// ```
///
/// - Parameter values: Array of values to sum
/// - Returns: Numerically stable sum of all values
///
/// - Note: This function is used for statistics on large datasets (e.g., 50,000+ samples), where
///   precision would otherwise be lost. It does not prevent overflow: see "Overflow".
public func kahanSum<T: Real>(_ values: [T]) -> T {
    guard !values.isEmpty else { return T(0) }

    var sum = T(0)
    var compensation = T(0)  // Tracks low-order bits lost to rounding

    for (index, value) in values.enumerated() {
        // Compensate for previous rounding errors
        let y = value - compensation

        // Add to sum (may lose low-order bits)
        let temp = sum + y

        // Once the sum is infinite or NaN the compensation means nothing (∞ − ∞ would make it NaN): finish
        // with a plain sum, so an overflow stays infinite and a NaN or ∞ − ∞ stays NaN.
        guard temp.isFinite else {
            var rest = temp
            for later in values[(index + 1)...] { rest = rest + later }
            return rest
        }

        // Calculate what was lost in the addition
        // (temp - sum) recovers the high-order part of y
        // Subtracting that from y gives the low-order part that was lost
        compensation = (temp - sum) - y

        sum = temp
    }

    return sum
}
