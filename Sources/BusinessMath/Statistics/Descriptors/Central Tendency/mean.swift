//
//  mean.swift
//  
//
//  Created by Justin Purnell on 3/21/22.
//

import Foundation
import Numerics

/// Equivalent of Excel AVERAGE(xx:xx), provides the mean of a set of numbers.
///
/// Uses Kahan summation for numerical stability with large datasets. When the sum of finite values overflows,
/// the mean is taken from a sum scaled by an exact power of the radix, so the mean of values the type can hold is
/// itself finite; with no overflow the result is unchanged, bit for bit.
///
/// - Returns: Provides the mean of a set of numbers.
/// - Parameter x: An array of values of a single type
public func mean<T: Real>(_ x: [T]) -> T {
    // Empty array returns NaN
    guard x.count > 0 else {
        return T.nan
    }

    // NaN propagates - if any value is NaN, result is NaN
    if x.contains(where: { $0.isNaN }) {
        return T.nan
    }

    // If array contains infinity, use simple sum (Kahan summation breaks with infinity)
    if x.contains(where: { $0.isInfinite }) {
        let simpleSum = x.reduce(T(0), +)
        return simpleSum / T(x.count)
    }

    // Use Kahan summation for numerical stability with large finite datasets
    let total: T = kahanSum(x)
    guard total.isInfinite else { return total / T(x.count) }
    // The sum of finite values overflowed, but their mean lies between their extremes and is representable:
    // divide the scaled sum (exact scaling by a power of the radix) by the count, then scale back. Before
    // 2026-12-31 the mean of [1e308, 1e308] was infinite.
    // The quotient is corrected by its exact remainder and Kahan's compensation, so the scaled mean carries one
    // rounding rather than the sum's and the division's: the mean of n copies of a value is that value.
    let parts = scaledCompensatedParts(x)
    let count: T = T(x.count)
    let quotient: T = parts.sum / count
    let remainder: T = parts.sum.addingProduct(-quotient, count)
    let low: T = remainder - parts.compensation
    let correction: T = low / count
    let scaledMean: T = quotient + correction
    return scaledMean / T.ulpOfOne
}

/// Equivalent of Excel AVERAGE(xx:xx)
/// - Parameter x: An array of values of a single type.
/// - Returns: Provides the mean of a set of numbers.
public func average<T: Real>(_ x: [T]) -> T {
    return mean(x)
}
