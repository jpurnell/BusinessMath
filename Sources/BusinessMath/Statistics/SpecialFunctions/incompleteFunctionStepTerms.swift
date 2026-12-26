//
//  incompleteFunctionStepTerms.swift
//  BusinessMath
//
//  Created 2026-12-24. The prefactors of the incomplete gamma and beta as step terms of their recurrences, formed without the
//  exponential of a large number at any real shape and carried with their exponent apart.
//

import Foundation
import Numerics

/// `t(a) = x^a e^(-x) / Γ(a + 1)`, the step of the incomplete gamma's recurrence `P(a, x) = P(a + 1, x) + t(a)` and, times `a`, the
/// prefactor of both of its expansions, as a scaled number right to a few units in the last place at any positive shape below 2^52
/// and any positive argument; `nil` outside that (a shape of 2^52 or more, or an argument more than 2^52 from the shape, where the
/// term is far below any number the type holds).
///
/// The prefactor used to be `exp(a ln x - x - lnΓ(a))` below the saddle-point threshold of the type, three numbers of size
/// `a ln a`, and `exp` of a one-word deviance above it: 3,111 units in the last place of `RealDecimal128` at `P(692.5, 692.01…)`,
/// and the deviance's size times `ε` in either tail at any shape (6,891 units in `Double` at `Q(5000, 7828.4375)`).
///
/// At the argument equal to the shape the term is Stirling's `t(a; a) = e^(-S(a)) / sqrt(2π a)`, whose exponent is under 1/36 for a
/// shape of 3 or more, and everywhere else it is that times
///
/// `(x / a)^a · e^(a - x)`,
///
/// two powers: the first of a two-word quotient to the shape, the second of Euler's `e` in two words to the whole part of `a - x`
/// (times `exp` of the part under one half). Both are taken by multiplications in scaled two-word arithmetic
/// (``DoubleWordArithmetic/power(_:whole:fraction:)``), which neither underflow nor overflow, so nothing in the term is the
/// exponential of a large number, however far `x` is from `a` and however small the term. A shape under 3 is lifted to the first shape of 3 or
/// more and carried down the recurrence `t(s - 1) = t(s) s / x`, at most three steps.
///
/// Every factor is two words: the shape itself (a shape that is not a whole number of halves plus a whole lift is not a number of
/// the type, and `|ln(x / a)|` times its rounding is an error in the term), `π` (``DoubleWordArithmetic/piWord()``), the square
/// root, the exponential of the remainder, a fractional power at any fraction (``DoubleWordArithmetic/power(_:whole:fraction:)``)
/// and the leading parts of Stirling's remainder (``stirlingRemainderWord(_:arithmetic:)``). Until 2026-12-25 the remainder and
/// any fraction but one half were one word, which this comment recorded as harmless; it was, in the term, and was not where the
/// answer is the term's complement (see ``DoubleWordArithmetic/power(_:whole:fraction:)``).
func incompleteGammaStepTermScaled<T: Real>(
	shape a: T, argument x: DoubleWord<T>, arithmetic: DoubleWordArithmetic<T>
) -> ScaledWord<T>? {
	// In `Double` at a whole or half-integer shape up to 1,024 (every gamma, Erlang and chi-squared of whole degrees of freedom):
	// a tabulated constant, a whole power and a short exponential, right to 2^-67 (``DoubleDiscrete``), for a few dozen
	// operations where what follows takes thousands.
	if let shape = a as? Double, let argument = x as? DoubleWord<Double>,
	   let fast = DoubleDiscrete.gammaStepTerm(shape: shape, argument: argument), let term = fast as? ScaledWord<T> {
		return term
	}
	guard let prepared = GammaStepTermShape(a, arithmetic: arithmetic) else { return nil }
	return incompleteGammaStepTermScaled(prepared: prepared, argument: x, arithmetic: arithmetic)
}

/// The parts of the incomplete gamma's step term that depend on the shape alone, for a caller that takes the term at one shape
/// and many arguments (a quadrature over the argument): the lifted shape as two words, the constant `e^(-S(s)) / sqrt(2π s)` and
/// Euler's `e`. `π`, `e` and Stirling's remainder below a shape of 40 are each a series of dozens of terms.
struct GammaStepTermShape<T: Real> {
	/// The lifted shape `s`, the first of `a`, `a + 1`, … that is 3 or more, exactly.
	let shape: DoubleWord<T>
	/// The whole part of `s`.
	let whole: Int
	/// The fraction of `s`, which is that of `a`, exact.
	let fraction: T
	/// The number of steps from `a` up to `s`.
	let lifts: Int
	/// `e^(-S(s)) / sqrt(2π s)`, the term at the argument `s`.
	let atShape: DoubleWord<T>
	/// Euler's `e`.
	let euler: DoubleWord<T>
	/// `1 / e`.
	let inverseEuler: DoubleWord<T>

	/// `nil` for a shape that is not positive and finite, or is 2^52 or more.
	init?(_ a: T, arithmetic: DoubleWordArithmetic<T>) {
		guard a > T.zero, a.isFinite, let wholeA = wholeNumberFloor(a, bits: 52) else { return nil }
		// The shape as a whole number and a fraction, both exact, and lifted to 3 or more.
		fraction = a - T(wholeA)
		lifts = Swift.max(0, 3 - wholeA)
		whole = wholeA + lifts
		shape = arithmetic.add(DoubleWord<T>(high: T(whole), low: 0), fraction)
		let stirling = stirlingRemainderWord(shape, arithmetic: arithmetic)
		let width = arithmetic.multiply(arithmetic.multiply(arithmetic.piWord(), T(2)), shape)
		let decay = arithmetic.exponential(arithmetic.negate(stirling))
		atShape = arithmetic.divide(decay, arithmetic.squareRoot(width))
		euler = arithmetic.eulerWord()
		inverseEuler = arithmetic.reciprocal(euler)
	}
}

/// Stirling's remainder `stirlerr(s)` for `s >= 3` with its leading parts in two words: the recurrence and the series of
/// ``stirlingRemainderShifted(_:)``, `stirlerr(z) = stirlerr(z + 1) + u²/3 + u⁴/5 + …` (`u = 1 / (2z + 1)`) up to 40 and
/// `1 / (12 z) - 1 / (360 z³) + …` there, with every `u²/3` and the `1 / (12 z)` two words and the rest one.
///
/// In one word the remainder is right to about its own size times `ε`, 0.02 `ε` at a shape of 3, and that is the step term's
/// relative error. Where the answer is the term's complement it is multiplied: `Q(0.116, 0.98) = 1 - P` at `P` = 0.97 was 4.7
/// units in the last place in `Double` with everything else in two words (measured 2026-12-25). What is left in one word here
/// is under 1.5e-4 in all (the `u⁴/5` terms over at most 37 shifts, and the series from its second term), so its rounding is
/// under a hundredth of that of the whole remainder.
func stirlingRemainderWord<T: Real>(_ s: DoubleWord<T>, arithmetic: DoubleWordArithmetic<T>) -> DoubleWord<T> {
	let one: T = 1
	let target: T = 40
	var z = s
	var leading = DoubleWord<T>(high: 0, low: 0)
	var rest: T = 0
	// At most 37 shifts from a shape of 3.
	for _ in 0..<64 {
		guard z.high < target else { break }
		let reciprocal = arithmetic.reciprocal(arithmetic.add(arithmetic.multiply(z, T(2)), one))
		let squared = arithmetic.multiply(reciprocal, reciprocal)
		leading = arithmetic.add(leading, arithmetic.divide(squared, T(3)))
		let small: T = squared.high
		var term: T = small * small
		var sum: T = 0
		for k in 2...60 {
			let piece: T = term / T(2 * k + 1)
			let next: T = sum + piece
			if next == sum { break }
			sum = next
			term *= small
		}
		rest += sum
		z = arithmetic.add(z, one)
	}
	leading = arithmetic.add(leading, arithmetic.reciprocal(arithmetic.multiply(z, T(12))))
	// The series from its second term, `B₂ⱼ/(2j(2j - 1))` for `j` = 2 to 13, by Horner in `1/z²`.
	let numerators: [Int] = [-1, 1, -1, 1, -691, 1, -3617, 43867, -174611, 77683, -236364091, 657931]
	let denominators: [Int] = [360, 1260, 1680, 1188, 360360, 156, 122400, 244188, 125400, 5796, 1506960, 300]
	let inverseSquare: T = one / (z.high * z.high)
	var accumulated: T = 0
	for index in stride(from: numerators.count - 1, through: 0, by: -1) {
		let coefficient: T = T(numerators[index]) / T(denominators[index])
		accumulated = coefficient + accumulated * inverseSquare
	}
	rest += accumulated * inverseSquare / z.high
	return arithmetic.add(leading, rest)
}

/// ``incompleteGammaStepTermScaled(shape:argument:arithmetic:)`` at a prepared shape.
func incompleteGammaStepTermScaled<T: Real>(
	prepared: GammaStepTermShape<T>, argument x: DoubleWord<T>, arithmetic: DoubleWordArithmetic<T>
) -> ScaledWord<T>? {
	let one: T = 1
	guard x.high > T.zero, x.high.isFinite else { return nil }
	let scaledX = arithmetic.scaled(x)
	// (x / s)^s.
	let quotient = arithmetic.divide(scaledX, arithmetic.scaled(prepared.shape))
	guard let power = arithmetic.power(quotient, whole: prepared.whole, fraction: prepared.fraction) else { return nil }
	// e^(s - x): the whole part of `s - x` as a power of `e` or of `1 / e`, and the rest, at most one half, by the series.
	let gap = arithmetic.subtract(prepared.shape, x)
	let half: T = one / 2
	guard let count = wholeNumberFloor(abs(gap.high) + half, bits: 52) else { return nil }
	let signedCount: T = gap.high < T.zero ? -T(count) : T(count)
	let rest = arithmetic.add(gap, -signedCount)
	let base = gap.high < T.zero ? prepared.inverseEuler : prepared.euler
	let growth = arithmetic.power(arithmetic.scaled(base), count)
	let local = arithmetic.multiply(arithmetic.exponential(rest), prepared.atShape)
	var term = arithmetic.multiply(arithmetic.multiply(power, growth), local)
	// Down from the lifted shape: t(s - 1) = t(s) s / x.
	var shape = prepared.shape
	for _ in 0..<prepared.lifts {
		term = arithmetic.divide(arithmetic.multiply(term, shape), scaledX)
		shape = arithmetic.add(shape, -one)
	}
	return term
}

/// `t(a; b) = x^a y^b Γ(a + b) / (Γ(a + 1) Γ(b))`, the step of the incomplete beta's recurrence
/// `I_x(a, b) = I_x(a + 1, b) + t(a; b)` and the prefactor `x^a y^b / (a B(a, b))` of its continued fraction, as a scaled number
/// right to a few units in the last place at any positive shapes below 2^52; `nil` above that.
///
/// The prefactor used to be `exp(a ln x + b ln y - lnB(a, b))` wherever a shape was under the type's threshold for Loader's form
/// (numbers of size `a ln a`: 8,972 units in the last place of `RealDecimal128` at `I_x(420.5, 1.5)`, `x` = 529/532), and `exp` of
/// a one-word deviance above it.
///
/// At the argument `x0 = (a - 1) / (a + b - 2)`, the mode of the beta density, both deviances of Loader's binomial form vanish and
/// the term is `t0 = (n + 1) e^(S(n) - S(k) - S(n - k)) x0 y0 / (a sqrt(2π k (n - k) / n))` for `k = a - 1`, `n = a + b - 2` and
/// Stirling's remainder `S`, an exponent under 1/12. Everywhere else it is that times
///
/// `(x / x0)^a · (y / y0)^b`,
///
/// two powers of two-word quotients, taken by multiplications in scaled two-word arithmetic
/// (``DoubleWordArithmetic/power(_:whole:fraction:)``). Each power alone may be `e^(±100000)`; carried with its exponent apart it is a
/// number like any other. A shape under 5 is first lifted by whole steps to 5 or more and the lift is undone by the exact
/// recurrences `t(s - 1; b) = t(s; b) s / (x (s + b - 1))` and `t(a; s - 1) = t(a; s) (s - 1) / (y (a + s - 1))`, at most five steps
/// each.
func incompleteBetaStepTermScaled<T: Real>(
	a: T, b: T, x: DoubleWord<T>, y: DoubleWord<T>, arithmetic: DoubleWordArithmetic<T>
) -> ScaledWord<T>? {
	let one: T = 1
	guard a > T.zero, b > T.zero, a.isFinite, b.isFinite, x.high > T.zero, y.high > T.zero else { return nil }
	guard let wholeA = wholeNumberFloor(a, bits: 52), let wholeB = wholeNumberFloor(b, bits: 52) else { return nil }
	// Each shape as a whole number and a fraction, both exact, and lifted to 5 or more; every factor below is two words, as in
	// ``incompleteGammaStepTermScaled(shape:argument:arithmetic:remainder:)``.
	let fractionA: T = a - T(wholeA)
	let fractionB: T = b - T(wholeB)
	let liftA: Int = Swift.max(0, 5 - wholeA)
	let liftB: Int = Swift.max(0, 5 - wholeB)
	let highA = arithmetic.add(DoubleWord<T>(high: T(wholeA + liftA), low: 0), fractionA)
	let highB = arithmetic.add(DoubleWord<T>(high: T(wholeB + liftB), low: 0), fractionB)
	let successes = arithmetic.add(highA, -one)
	let failures = arithmetic.add(highB, -one)
	let trials = arithmetic.add(successes, failures)
	let scaledX = arithmetic.scaled(x)
	let scaledY = arithmetic.scaled(y)
	// x / x0 = x n / k and y / y0 = y n / (n - k).
	let ratioX = arithmetic.divide(arithmetic.multiply(scaledX, trials), arithmetic.scaled(successes))
	let ratioY = arithmetic.divide(arithmetic.multiply(scaledY, trials), arithmetic.scaled(failures))
	guard let powerX = arithmetic.power(ratioX, whole: wholeA + liftA, fraction: fractionA),
		let powerY = arithmetic.power(ratioY, whole: wholeB + liftB, fraction: fractionB) else {
		return nil
	}
	// The term at the mode: e^(S(n) - S(k) - S(n - k)) (n + 1) k (n - k) / (n² a sqrt(2π k (n - k) / n)). The remainders are
	// each under 1/36 and one word.
	let remainderOfParts: T = stirlingRemainderAnywhere(successes.high) + stirlingRemainderAnywhere(failures.high)
	let remainders: T = stirlingRemainderAnywhere(trials.high) - remainderOfParts
	let product = arithmetic.multiply(successes, failures)
	let twoPi = arithmetic.multiply(arithmetic.piWord(), T(2))
	let width = arithmetic.divide(arithmetic.multiply(twoPi, product), trials)
	let growth = arithmetic.exponential(DoubleWord(high: remainders, low: 0))
	let numerator = arithmetic.multiply(arithmetic.multiply(growth, arithmetic.add(trials, one)), product)
	let squares = arithmetic.multiply(arithmetic.multiply(trials, trials), highA)
	let atMode = arithmetic.divide(numerator, arithmetic.multiply(squares, arithmetic.squareRoot(width)))
	var term = arithmetic.multiply(arithmetic.multiply(powerX, powerY), atMode)
	// Down the first shape at the lifted second: t(s - 1; b) = t(s; b) s / (x (s + b - 1)).
	var shape = highA
	for _ in 0..<liftA {
		let span = arithmetic.add(arithmetic.add(shape, highB), -one)
		let scaledUp = arithmetic.multiply(term, shape)
		term = arithmetic.divide(arithmetic.divide(scaledUp, arithmetic.scaled(span)), scaledX)
		shape = arithmetic.add(shape, -one)
	}
	// Down the second shape at the first: t(a; s - 1) = t(a; s) (s - 1) / (y (a + s - 1)).
	var second = highB
	for _ in 0..<liftB {
		let lower = arithmetic.add(second, -one)
		let scaledUp = arithmetic.multiply(term, lower)
		term = arithmetic.divide(arithmetic.divide(scaledUp, arithmetic.scaled(arithmetic.add(lower, a))), scaledY)
		second = lower
	}
	return term
}

/// `x^a e^(-x) / Γ(a + 1)` in one word from its logarithm: the form of last resort, for a shape of 2^52 or more. Its error is the
/// size of its logarithm times `ε`.
func gammaStepTermEstimate<T: Real>(shape a: T, argument x: T) -> T {
	guard a >= T(3) else {
		let scaled: T = a * T.log(x)
		let logTerm: T = scaled - x - T.logGamma(a + 1)
		return T.exp(logTerm)
	}
	return poissonDensity(shape: a, mean: x)
}

/// The incomplete gamma's step term for a walk or an expansion: ``incompleteGammaStepTermScaled(shape:argument:arithmetic:)``, or the
/// one-word estimate where that has no answer.
func walkGammaStepTerm<T: Real>(shape a: T, argument x: DoubleWord<T>, arithmetic: DoubleWordArithmetic<T>) -> ScaledWord<T> {
	if let term = incompleteGammaStepTermScaled(shape: a, argument: x, arithmetic: arithmetic) { return term }
	let estimate: T = gammaStepTermEstimate(shape: a, argument: x.high)
	return arithmetic.scaled(estimate.isNaN ? T.zero : estimate)
}

/// The incomplete beta's step term for a walk or a continued fraction: ``incompleteBetaStepTermScaled(a:b:x:y:arithmetic:)``; for a
/// shape of 2^52 or more, Loader's form in one word (``logBetaDensityLargeShapeWords(a:b:upper:lower:minimumShape:)``, whose error
/// is the deviance's size times `ε`) where both shapes are above 4; and a refusal otherwise.
///
/// The form of last resort was `exp` of `a ln x + b ln y + lnΓ(a + b) - lnΓ(a + 1) - lnΓ(b)`. At a second shape of 5e14 the two
/// log gammas are 1.7e16 and their difference is a number of size 30 with nothing right in it: the non-central t at 1e15 degrees
/// of freedom answered 1 where the probability is 0.1587, and at 5e12 was wrong in its third digit (measured 2026-12-24).
func walkBetaStepTerm<T: Real>(
	a: T, b: T, x: DoubleWord<T>, y: DoubleWord<T>, arithmetic: DoubleWordArithmetic<T>
) throws -> ScaledWord<T> {
	if let term = incompleteBetaStepTermScaled(a: a, b: b, x: x, y: y, arithmetic: arithmetic) { return term }
	// The density is x^(a-1) y^(b-1) / B(a, b), and the term is that times x y / a.
	if let logDensity = logBetaDensityLargeShapeWords(a: a, b: b, upper: x, lower: y) {
		let density: T = T.exp(logDensity)
		let estimate: T = density * x.high * y.high / a
		if !estimate.isNaN { return arithmetic.scaled(estimate) }
	}
	throw BusinessMathError.calculationFailed(
		operation: "regularizedIncompleteBeta",
		reason: "The shapes a = \(a), b = \(b) are past what the function's prefactor can be formed at",
		suggestions: ["A shape of 2^52 (4.5e15) or more is supported only beside another above 4"])
}

/// The Poisson weight `h^m e^-h / m!` to two words, with its exponent carried apart: the incomplete gamma's step term at the shape
/// `m` and the argument `h`, and `e^-h` by its series at a count of zero (where the mean is under one, the count being its floor).
///
/// The one-word weight (`poissonWeight(count:mean:)`, removed 2026-12-25 when nothing called it) carried the rounding of an exponential, a square root and `π`. Every
/// weight of a Poisson mixture is a product of the one at the mode, so that rounding was a relative error in the whole sum: 14
/// units in the last place of `RealDecimal128` at a chi-squared CDF next to one (`(5708.125, 1, 5000)`).
func poissonWeightScaled<T: Real>(count m: Int, mean h: DoubleWord<T>, arithmetic: DoubleWordArithmetic<T>) -> ScaledWord<T> {
	guard m > 0 else {
		guard abs(h.high) <= T(1) else { return arithmetic.scaled(T.exp(-h.high)) }
		return arithmetic.scaled(arithmetic.exponential(arithmetic.negate(h)))
	}
	return walkGammaStepTerm(shape: T(m), argument: h, arithmetic: arithmetic)
}
