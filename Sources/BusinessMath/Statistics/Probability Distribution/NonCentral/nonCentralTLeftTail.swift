//
//  nonCentralTLeftTail.swift
//  BusinessMath
//
//  Created 2026-12-24. The non-central t's left tail against a positive non-centrality, as an integral of positive numbers.
//

import Foundation
import Numerics

/// `Φ(-z)` for a positive `z` held as two words, with the relative accuracy of the type's `erfc`.
///
/// `Φ(-z) = erfc(z / √2) / 2` falls like `e^(-z²/2)`, so a relative rounding of `ε` in `z / √2` is a relative `z² ε` in the value:
/// 50 units in the last place at `z` = 10. The quotient is formed in two words (`√2` by one Newton step from the type's square
/// root), `erfc` is taken at its leading word, and the second word enters through the derivative,
/// `erfc(a + e) = erfc(a) - (2 / √π) e^(-a²) e`.
func normalLowerTail<T: Real>(minus z: DoubleWord<T>, arithmetic: DoubleWordArithmetic<T>) -> T {
	let two: T = 2
	let root: T = T.sqrt(two)
	let square = arithmetic.exactProduct(root, root)
	let residual: T = (two - square.high) - square.low
	let rootWord = DoubleWord<T>(high: root, low: residual / (two * root))
	let scaled = arithmetic.divide(z, rootWord)
	let leading: T = T.erfc(scaled.high)
	guard leading > T.zero else { return T.zero }
	let decay: T = T.exp(-scaled.high * scaled.high)
	let slope: T = two * decay / T.sqrt(T.pi)
	let corrected: T = leading - slope * scaled.low
	return corrected / two
}

/// `Φ(-z)` for a positive two-word `z`, with its exponent carried apart, so that a tail below the type's smallest normal number is
/// still a number with all its digits.
///
/// Up to `z` = 30 (a tail of 5e-198) it is ``normalLowerTail(minus:arithmetic:)``. Beyond, where `erfc` runs into the type's floor
/// (`z` of 37.5 in `Double`), it is the asymptotic series `Φ(-z) = φ(z) / z · (1 - 1/z² + 3/z⁴ - 15/z⁶ + …)`, whose terms fall
/// below `ε` within twenty at `z` = 30 and do not grow again before the four-hundredth, with `φ(z) = e^(-z²/2) / sqrt(2π)` as a
/// power of `1/e` to the whole part of `z²/2` in scaled two-word arithmetic and the type's `exp` of the rest.
func normalLowerTailScaled<T: Real>(minus z: DoubleWord<T>, arithmetic: DoubleWordArithmetic<T>) -> ScaledWord<T> {
	let one: T = 1
	let thirty: T = 30
	guard z.high >= thirty, arithmetic.canSplitWithReciprocal(z.high) else {
		return arithmetic.scaled(normalLowerTail(minus: z, arithmetic: arithmetic))
	}
	let halfSquare = arithmetic.multiply(arithmetic.multiply(z, z), one / 2)
	guard let count = wholeNumberFloor(halfSquare.high) else { return arithmetic.scaled(T.zero) }
	let rest: T = (halfSquare.high - T(count)) + halfSquare.low
	let inverseEuler = arithmetic.reciprocal(arithmetic.eulerWord())
	let decay = arithmetic.power(arithmetic.scaled(inverseEuler), count)
	// 1 - 1/z² + 3/z⁴ - …: the terms alternate and fall by (2k - 1) / z² a step.
	let square: T = z.high * z.high
	var term: T = one
	var series: T = one
	for k in 1...200 {
		term = -term * T(2 * k - 1) / square
		series += term
		if abs(term) < T.ulpOfOne / 16 { break }
	}
	let width: T = T.sqrt(2 * T.pi)
	let scale: T = T.exp(-rest) * series / width
	return arithmetic.divide(arithmetic.multiply(decay, scale), arithmetic.scaled(z))
}

/// `P(T <= t)` of the non-central t for `t < 0` and `delta > 0`, where the series of AS 243 alternates.
///
/// There the reflected series is a difference of two sums that nearly cancel, and no arithmetic on rounded weights can give its
/// small result a relative accuracy: with every recurrence of the walk in two words, the two weights at the mode, each right to a
/// unit in the last place, left 23 units in `RealDecimal128` at `(-0.00001, 3, 2)`, where the terms cancel by a factor of 22, and
/// a relative error of any size where they cancel further (measured 2026-12-23 and 2026-12-24). The same probability is an
/// integral of positive numbers. With `T = (Z + delta) / sqrt(V / nu)`,
///
/// `P(T <= t) = P(Z <= -delta - |t| sqrt(V / nu)) = ∫ Φ(-delta - |t| sqrt(v / nu)) f_nu(v) dv`,
///
/// and in `w = ln(v / 2)`, with `a = nu / 2` and `x = v / 2`, the integrand is `Φ(-z(x)) · a · x^a e^(-x) / Γ(a + 1)`,
/// `z(x) = delta + sqrt(2 x t² / nu)`: the normal tail times `a` times the incomplete gamma's step term
/// (``incompleteGammaStepTermScaled(shape:argument:arithmetic:)``), both formed to a few units in the last place at any argument. It is
/// log-concave in `w` (a concave `ln` of the step term plus a decreasing concave `ln Φ(-z)` of a convex `z`), so it has one peak
/// and the terms of a sum over a grid fall at least geometrically on each side of it.
///
/// The integral is the trapezoid rule on the geometric grid `x_k = x_0 ρ^k`, carried in two words so that the nodes are the
/// grid's own (a node rounded to one word moves the integrand by `(a - x) ε`), with step `ln ρ`. For an analytic integrand that
/// decays on both sides the rule converges faster than any power of the step. The first grid has `ρ = 1 + 2^-m` with a step no
/// more than the peak's width; each later one has the square root of the last `ρ`, so it keeps every node already summed and
/// adds the ones midway between them; and the sums are compared until two in a row agree to eight units in the last place. If
/// seven halvings do not agree the function throws: it does not return the last sum.
///
/// - Parameters:
///   - absoluteT: `|t|`, positive.
///   - nu: The degrees of freedom.
///   - delta: The non-centrality, positive.
func nonCentralTLeftTailIntegral<T: Real>(absoluteT: T, nu: T, delta: T) throws -> T {
	let arithmetic = DoubleWordArithmetic<T>()
	let one: T = 1
	let two: T = 2
	let a: T = nu / two
	// t² / nu in two words where the square can be split, and in one otherwise.
	let ratioWord: DoubleWord<T>
	if arithmetic.canSplitWithReciprocal(absoluteT), arithmetic.canSplitWithReciprocal(absoluteT * absoluteT) {
		ratioWord = arithmetic.divide(arithmetic.exactProduct(absoluteT, absoluteT), nu)
	} else {
		ratioWord = DoubleWord(high: absoluteT * absoluteT / nu, low: 0)
	}
	let slope: T = absoluteT / T.sqrt(nu)

	/// The derivative of the integrand's logarithm in `w`, in one word: `a - x - λ(z) (z - delta) / 2`, `λ = φ / Φ(-z)`.
	func logSlope(_ w: T) -> T {
		let x: T = T.exp(w)
		let reach: T = slope * T.sqrt(two * x)
		let z: T = delta + reach
		let tail: T = T.erfc(z / T.sqrt(two))
		let hazard: T
		if tail > T.zero {
			let density: T = T.sqrt(two / T.pi) * T.exp(-z * z / two)
			hazard = density / tail
		} else {
			hazard = z + one / z
		}
		let pull: T = hazard * reach / two
		return a - x - pull
	}

	// The peak: `logSlope` falls from `a` at the far left to below zero at `x = a`.
	var high: T = T.log(a)
	var low: T = high - one
	var widen = 0
	while logSlope(low) <= T.zero {
		low -= T(1 << Swift.min(widen, 20))
		widen += 1
		guard widen < 64, low.isFinite else {
			throw BusinessMathError.calculationFailed(
				operation: "nonCentralTCDF", reason: "The integrand's peak was not bracketed for t = -\(absoluteT), delta = \(delta)",
				suggestions: [])
		}
	}
	// Bisection to the type's resolution: each pass halves the bracket.
	for _ in 0..<200 {
		let middle: T = (low + high) / two
		guard middle > low, middle < high else { break }
		if logSlope(middle) > T.zero { low = middle } else { high = middle }
	}
	let peak: T = (low + high) / two
	let probe: T = one / T(1024)
	let curvature: T = (logSlope(peak - probe) - logSlope(peak + probe)) / (two * probe)
	guard curvature > T.zero, curvature.isFinite else {
		throw BusinessMathError.calculationFailed(
			operation: "nonCentralTCDF", reason: "The integrand's width was not found for t = -\(absoluteT), delta = \(delta)",
			suggestions: [])
	}
	let width: T = one / T.sqrt(curvature)
	// The coarsest grid: a step of `ln(1 + 2^-m)` that is at most the peak's width.
	var level = 2
	var step: T = one / T(4)
	while step > width, level < 48 {
		level += 1
		step /= two
	}
	let growth: T = one + step
	// `growth - 1` is exact, and is `step` itself unless `1 + step` was rounded (a step under the type's resolution at one).
	var spacing: T = T.log(onePlus: growth - one)
	let integrand = try LeftTailIntegrand(a: a, ratio: ratioWord, delta: delta, arithmetic: arithmetic)
	let origin = DoubleWord<T>(high: T.exp(peak), low: 0)
	var factor = DoubleWord<T>(high: growth, low: 0)
	// Every node `origin · factor^k`.
	var sum = integrand.value(at: origin)
	sum = try integrand.sweep(from: arithmetic.multiply(origin, factor), by: factor, upward: true, onto: sum)
	sum = try integrand.sweep(from: arithmetic.divide(origin, factor), by: factor, upward: false, onto: sum)
	var previous = arithmetic.multiply(sum, spacing)
	for _ in 0..<7 {
		// The grid of half the step holds this one's nodes and the ones midway in `ln x`, `origin · root^(2j + 1)`: only those
		// are new.
		let root = arithmetic.squareRoot(factor)
		sum = try integrand.sweep(from: arithmetic.multiply(origin, root), by: factor, upward: true, onto: sum)
		sum = try integrand.sweep(from: arithmetic.divide(origin, root), by: factor, upward: false, onto: sum)
		spacing /= two
		let current = arithmetic.multiply(sum, spacing)
		guard current.word.high > T.zero else {
			// Every node is below any number the scaled arithmetic was given.
			return T.zero
		}
		let agreement: T = arithmetic.ratio(previous, to: current)
		let gap: T = abs(agreement - one)
		if gap <= 8 * T.ulpOfOne { return arithmetic.collapsed(current) }
		previous = current
		factor = root
	}
	throw BusinessMathError.calculationFailed(
		operation: "nonCentralTCDF",
		reason: "The left-tail integral did not settle for t = -\(absoluteT), nu = \(nu), delta = \(delta)",
		suggestions: ["The integrand is narrower than the finest grid tried"])
}

/// The left-tail integrand `Φ(-z(x)) · a · t(a; x)` and its sums over geometric runs of nodes.
private struct LeftTailIntegrand<T: Real> {
	let a: T
	/// `t² / nu`.
	let ratio: DoubleWord<T>
	let delta: T
	let arithmetic: DoubleWordArithmetic<T>
	/// The parts of the gamma term that are the same at every node.
	let prepared: GammaStepTermShape<T>

	/// Throws for a shape of 2^52 or more, where the gamma term has only a one-word form: a node there is known to one word, which
	/// moves the integrand by `(a - x) ε`, far more than the sum is asked to be right to.
	init(a: T, ratio: DoubleWord<T>, delta: T, arithmetic: DoubleWordArithmetic<T>) throws {
		guard let shape = GammaStepTermShape(a, arithmetic: arithmetic) else {
			throw BusinessMathError.calculationFailed(
				operation: "nonCentralTCDF", reason: "The degrees of freedom \(2 * a) are too many for the left-tail integral",
				suggestions: ["Degrees of freedom of 2^53 (9e15) or more are not supported for t < 0 < delta"])
		}
		self.a = a
		self.ratio = ratio
		self.delta = delta
		self.arithmetic = arithmetic
		prepared = shape
	}

	/// The integrand at a two-word `x`, with its exponent carried apart.
	func value(at x: DoubleWord<T>) -> ScaledWord<T> {
		let zero = arithmetic.scaled(T.zero)
		let two: T = 2
		guard let term = incompleteGammaStepTermScaled(prepared: prepared, argument: x, arithmetic: arithmetic),
			term.word.high > T.zero else { return zero }
		// z = delta + sqrt(2 x t² / nu), the square root to two words.
		let inside = arithmetic.multiply(arithmetic.multiply(x, ratio), two)
		let z = arithmetic.add(arithmetic.squareRoot(inside), delta)
		let tail = normalLowerTailScaled(minus: z, arithmetic: arithmetic)
		guard tail.word.high > T.zero else { return zero }
		return arithmetic.multiply(arithmetic.multiply(term, a), tail)
	}

	/// `total` plus the integrand at `start`, `start · factor`, `start · factor²`, … (or the same divided, going down), until the
	/// terms still to come are under `ulpOfOne / 16` of the total. The integrand is log-concave in `ln x`, so along any run of
	/// equally spaced nodes its terms, once they fall, fall at least as fast again at every later step, and what is left is at
	/// most a geometric tail from the last one.
	func sweep(
		from start: DoubleWord<T>, by factor: DoubleWord<T>, upward: Bool, onto total: ScaledWord<T>
	) throws -> ScaledWord<T> {
		let one: T = 1
		let cutoff: T = T.ulpOfOne / T(16)
		var sum = total
		var x = start
		var last: ScaledWord<T>? = nil
		for _ in 0..<2_000_000 {
			guard x.high.isFinite, x.high > T.zero else { return sum }
			let value = value(at: x)
			sum = arithmetic.add(sum, value)
			// The run starts beside the peak, so a zero is the end of it.
			guard value.word.high > T.zero else { return sum }
			if let before = last, sum.word.high > T.zero {
				let fall: T = arithmetic.ratio(value, to: before)
				if fall < one {
					let share: T = arithmetic.ratio(value, to: sum)
					let remaining: T = share * fall / (one - fall)
					if remaining < cutoff { return sum }
				}
			}
			last = value
			x = upward ? arithmetic.multiply(x, factor) : arithmetic.divide(x, factor)
		}
		throw BusinessMathError.calculationFailed(
			operation: "nonCentralTCDF", reason: "The left-tail integral's grid did not reach the integrand's tail", suggestions: [])
	}
}
