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
/// - A total the type can hold is returned even when a partial sum overflows: `[1e308, 1e308, −1e308]` sums to
///   `1e308`. Only then are the terms scaled by `ulpOfOne` (an exact power of the radix) and summed again, and the
///   result scaled back; with no overflow the result is the plain compensated sum, bit for bit.
/// - A total the type cannot hold is `±∞`.
/// - A NaN term, or infinities of both signs, give NaN; an infinite term gives that infinity.
///
/// The error is Kahan's, at most `2u·Σ|xᵢ|` to first order, on either path; on the scaled path terms smaller than
/// `leastNormalMagnitude/ulpOfOne` (about 1e-292 in `Double`) are rounded to the subnormal grid when scaled, an added
/// absolute error below `N·leastNonzeroMagnitude/ulpOfOne`, far inside that bound for any sum that overflowed.
/// (Until 2026-12-31 the documentation claimed the function prevents overflow, and an overflowing sum returned NaN,
/// the compensation having become `∞ − ∞`.)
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
    let plain: T = compensatedSum(values)
    // An infinite result from finite terms is an overflow of some partial sum; the total may still be
    // representable, so sum again a scaled copy, where no partial sum can overflow (N·max·ulpOfOne < max).
    guard plain.isInfinite, values.allSatisfy({ $0.isFinite }) else { return plain }
    let scaled: T = scaledCompensatedSum(values)
    return scaled / T.ulpOfOne
}

/// The compensated sum of `values·ulpOfOne`: exact scaling by a power of the radix (but for terms that land on the
/// subnormal grid), so a sum of finite terms cannot overflow here. Shared by ``kahanSum(_:)`` and `mean`.
internal func scaledCompensatedSum<T: Real>(_ values: [T]) -> T {
    scaledCompensatedParts(values).sum
}

/// As `scaledCompensatedSum`, with Kahan's final compensation: the scaled total is `sum − compensation` to second
/// order, which `mean` uses to divide by the count without a second rounding error of the sum's size.
internal func scaledCompensatedParts<T: Real>(_ values: [T]) -> (sum: T, compensation: T) {
    let scale: T = T.ulpOfOne
    let scaledValues: [T] = values.map { $0 * scale }
    return compensatedParts(scaledValues)
}

/// Kahan's compensated sum, left to right; once a partial sum is not finite, the rest is added plainly.
internal func compensatedSum<T: Real>(_ values: [T]) -> T {
    compensatedParts(values).sum
}

/// Kahan's compensated sum and its final compensation (the negated low part of the last addition); once a partial
/// sum is not finite, the rest is added plainly and the compensation is zero.
internal func compensatedParts<T: Real>(_ values: [T]) -> (sum: T, compensation: T) {
    guard !values.isEmpty else { return (T(0), T(0)) }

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
            return (rest, T(0))
        }

        // Calculate what was lost in the addition
        // (temp - sum) recovers the high-order part of y
        // Subtracting that from y gives the low-order part that was lost
        compensation = (temp - sum) - y

        sum = temp
    }

    return (sum, compensation)
}
