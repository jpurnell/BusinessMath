//
//  wholePower.swift
//  BusinessMath
//
//  Created 2026-12-25. A base to a whole power, for the time-value functions.
//

import Foundation
import Numerics

/// `base^exponent` for a whole exponent of either sign: what every time-value function means by `(1 + r)^n`.
///
/// **In a binary type** (`Double`) this is the type's own power at the exponent as a real number, exactly as each of those
/// functions wrote it before 2026-12-25, so no `Double` result moves. Measured over 52 rates from 0.001 to 0.5 and every `n` from
/// 1 to 360 (`Scripts/reference-fixtures/measure_whole_powers.py`, 18,720 powers against exact arithmetic): within 0.503 units in
/// the last place, the correctly rounded value at all but 23, and about ten nanoseconds.
///
/// **In any other radix** (`RealDecimal128`) it is the type's power with a whole exponent, which is correctly rounded: proved
/// where its 192-bit estimate decides the rounding, and from 100 digits otherwise, with exact ties rounded half to even
/// (`POW_CORRECTLY_ROUNDED.md` in `Scripts/reference-fixtures/evidence/2026-12-29_decimal_measure/`). From 2026-12-25 to
/// 2026-12-31 it was binary powering in two words of the type for a base from 1/16 to 16 and an exponent up to 1,024, and the
/// type's real-exponent power elsewhere: correctly rounded at every one of those 18,720 powers but not proved (the published
/// bounds for two-word arithmetic are for radix 2), and not correctly rounded past 1,024 (up to 2.2 units at 1,200 and 5,000,
/// measured 2026-12-31). The two agree in value wherever the two-word power was correctly rounded.
///
/// - Parameters:
///   - base: The number raised.
///   - exponent: The whole power, of either sign.
@inline(__always)
func wholePower<T: Real>(_ base: T, _ exponent: Int) -> T {
	guard T.radix != 2 else { return T.pow(base, T(exponent)) }
	return T.pow(base, exponent)
}
