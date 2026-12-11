//
//  tailArithmetic.swift
//  BusinessMath
//

import Foundation
import Numerics

/// `log(1 - exp(t))` for `t < 0`, without forming the `1 - exp(t)` that cancels.
///
/// For `t` close to zero `exp(t)` is within an ulp of one and the subtraction keeps almost nothing, so the logarithm is
/// taken of `-expm1(t)`, which has full relative precision there. For `t` below `-ln 2` the exponential is small and
/// `log1p(-exp(t))` is the accurate form. The switch is the one Mächler's note on `log1mexp` derives.
///
/// - Parameter t: A negative number. Zero gives `-infinity` and a positive number gives `nan`, as the logarithm of a
///   non-positive number does.
@usableFromInline
func logOneMinusExp<T: Real>(_ t: T) -> T {
	let two: T = 2
	let cutoff: T = -T.log(two)
	if t > cutoff {
		let difference: T = -T.expMinusOne(t)
		return T.log(difference)
	}
	let exponential: T = T.exp(t)
	return T.log(onePlus: -exponential)
}
