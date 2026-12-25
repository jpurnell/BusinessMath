import Foundation
import Numerics

/// The largest `Int` not exceeding `value`, for a finite `value >= 0` below 2^41 (or below `2^bits`); `nil` otherwise.
///
/// Found by binary descent on `T` itself, so no conversion from `T` to an integer type is needed
/// (a decimal type has none that is free of rounding questions).
///
/// - Parameter bits: The limit's exponent, 41 unless given; at most 52, so that every whole number the descent compares with is
///   a number of `Double` (and of any wider type).
func wholeNumberFloor<T: Real>(_ value: T, bits: Int = 41) -> Int? {
	guard value.isFinite, value >= T.zero, bits >= 1, bits <= 52 else { return nil }
	let limit: Int = 1 << bits
	let beyond: T = T(limit)
	guard value < beyond else { return nil }
	var bit: Int = 1 << (bits - 1)
	var count: Int = 0
	while bit > 0 {
		let candidate: T = T(count + bit)
		if candidate <= value { count += bit }
		bit >>= 1
	}
	return count
}
