import Foundation
import Numerics

/// The largest `Int` not exceeding `value`, for a finite `value >= 0` below 2^41; `nil` otherwise.
///
/// Found by binary descent on `T` itself, so no conversion from `T` to an integer type is needed
/// (a decimal type has none that is free of rounding questions).
func wholeNumberFloor<T: Real>(_ value: T) -> Int? {
	guard value.isFinite, value >= T.zero else { return nil }
	let limit: Int = 1 << 41
	let beyond: T = T(limit)
	guard value < beyond else { return nil }
	var bit: Int = 1 << 40
	var count: Int = 0
	while bit > 0 {
		let candidate: T = T(count + bit)
		if candidate <= value { count += bit }
		bit >>= 1
	}
	return count
}
