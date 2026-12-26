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
/// the last place, the correctly rounded value at all but 23, and about ten nanoseconds; binary powering in one word is up to 194
/// units off there, and in two words is correctly rounded at every one but costs several times the platform's power.
///
/// **In any other radix** (`RealDecimal128`) it is binary powering in two words of the type, rounded once at the end, for a base
/// from 1/16 to 16 and an exponent of magnitude up to 1,024 (a result between `16^-1024` and `16^1024`, far inside the type); the
/// type's own power everywhere else. On the same 18,720 powers the type's power, `exp(n ln x)`, is up to 1.37 units in the last
/// place from exact and not the correctly rounded value at 2,964; this is the correctly rounded value at every one (measured,
/// not proved: the published bounds for two-word arithmetic are for radix 2), and takes a fraction of the time. A negative
/// exponent is the two-word reciprocal of the two-word power, so it is rounded once as well.
///
/// - Parameters:
///   - base: The number raised.
///   - exponent: The whole power, of either sign.
@inline(__always)
func wholePower<T: Real>(_ base: T, _ exponent: Int) -> T {
	guard T.radix != 2 else { return T.pow(base, T(exponent)) }
	return wholePowerInTwoWords(base, exponent)
}

/// The two-word half of ``wholePower(_:_:)``, kept out of line: a generic function that names the two-word types fetches their
/// metadata on entry, and that cost a binary type's call 50 nanoseconds for a branch it never takes (measured 2026-12-26:
/// `payment` in `Double`, 56 to 108 ns with this body inline, release, quiet).
@inline(never)
func wholePowerInTwoWords<T: Real>(_ base: T, _ exponent: Int) -> T {
	let lowest: T = T(1) / T(16)
	let highest: T = T(16)
	let magnitude: UInt = exponent.magnitude
	guard base >= lowest, base <= highest, magnitude <= 1024 else { return T.pow(base, T(exponent)) }
	let arithmetic = DoubleWordArithmetic<T>()
	var result = DoubleWord<T>(high: 1, low: 0)
	var power = DoubleWord<T>(high: base, low: 0)
	var remaining: UInt = magnitude
	while remaining > 0 {
		if remaining & 1 == 1 { result = arithmetic.multiply(result, power) }
		remaining >>= 1
		if remaining > 0 { power = arithmetic.multiply(power, power) }
	}
	guard exponent < 0 else { return result.high }
	return arithmetic.reciprocal(result).high
}
