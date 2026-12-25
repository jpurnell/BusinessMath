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
	normalLowerTail(minus: z, constants: NormalTailConstants(arithmetic: arithmetic), arithmetic: arithmetic)
}

/// What ``normalLowerTail(minus:constants:arithmetic:)`` takes that is the same at every argument: `√2` as two words and
/// `2 / √π`. A quadrature takes the tail at every node.
struct NormalTailConstants<T: Real> {
	/// `√2`, by one Newton step from the type's square root.
	let rootTwo: DoubleWord<T>
	/// `2 / √π`, the size of `erfc`'s derivative at zero.
	let slopeScale: T

	init(arithmetic: DoubleWordArithmetic<T>) {
		let two: T = 2
		let root: T = T.sqrt(two)
		let square = arithmetic.exactProduct(root, root)
		let residual: T = (two - square.high) - square.low
		rootTwo = DoubleWord<T>(high: root, low: residual / (two * root))
		slopeScale = two / T.sqrt(T.pi)
	}
}

/// ``normalLowerTail(minus:arithmetic:)`` with its constants given.
func normalLowerTail<T: Real>(minus z: DoubleWord<T>, constants: NormalTailConstants<T>, arithmetic: DoubleWordArithmetic<T>) -> T {
	let two: T = 2
	let scaled = arithmetic.divide(z, constants.rootTwo)
	let leading: T = T.erfc(scaled.high)
	guard leading > T.zero else { return T.zero }
	let decay: T = T.exp(-scaled.high * scaled.high)
	let slope: T = constants.slopeScale * decay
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

/// The left-tail integral and what it cost.
struct NonCentralTLeftTailQuadrature<T: Real> {
	/// The integral.
	let value: T
	/// How many times the integrand was evaluated.
	let nodes: Int
	/// How many times the grid's step was halved.
	let halvings: Int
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
/// **Two forms of the same sum.** That grid, with every node's gamma term a scaled two-word number, is what answers the deep
/// tail and results near the type's smallest normal number. At ordinary arguments the sum is taken first in a cheaper form
/// (`LeftTailOrdinaryIntegrand`: the gamma term relative to the grid's origin, one `exp` a node, and the left side of the grid in
/// closed form), which gives way to this one wherever a node that matters would not have its digits. Both stop at the same
/// agreement test. Measured 2026-12-24 over the 968 cases with `t < 0 < delta` of the five fixtures: 2.6 units in the last place
/// at worst in `Double` and 3.0 in `RealDecimal128`, with 73 and 177 nodes a call on the ordinary grid (258 before the cheaper
/// form, and 733 at one degree of freedom).
///
/// - Parameters:
///   - absoluteT: `|t|`, positive.
///   - nu: The degrees of freedom.
///   - delta: The non-centrality, positive.
@_specialize(where T == Double)
func nonCentralTLeftTailIntegral<T: Real>(absoluteT: T, nu: T, delta: T) throws -> NonCentralTLeftTailQuadrature<T> {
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
	// Bisection in rounds of eight passes, until the bracket is a sixteenth of the peak's width: the grid's origin may be any point
	// beside the peak, and the sum over a grid does not depend on where its origin is.
	var peak: T = (low + high) / two
	var width: T = T.zero
	// At most 25 rounds: 200 passes halve the bracket to the type's resolution.
	for _ in 0..<25 {
		var narrowed = true
		for _ in 0..<8 {
			let middle: T = (low + high) / two
			guard middle > low, middle < high else {
				narrowed = false
				break
			}
			if logSlope(middle) > T.zero { low = middle } else { high = middle }
		}
		peak = (low + high) / two
		let probe: T = one / T(1024)
		let curvature: T = (logSlope(peak - probe) - logSlope(peak + probe)) / (two * probe)
		guard curvature > T.zero, curvature.isFinite else {
			throw BusinessMathError.calculationFailed(
				operation: "nonCentralTCDF", reason: "The integrand's width was not found for t = -\(absoluteT), delta = \(delta)",
				suggestions: [])
		}
		width = one / T.sqrt(curvature)
		if !narrowed || (high - low) * T(16) <= width { break }
	}
	let prepared = try leftTailGammaShape(a, arithmetic: arithmetic)
	let ordinary = LeftTailOrdinaryIntegrand(
		a: a, kappa: slope * T.sqrt(two), doubledRatio: arithmetic.multiply(ratioWord, two), delta: delta, origin: DoubleWord(high: T.exp(peak), low: 0),
		constants: NormalTailConstants(arithmetic: arithmetic), arithmetic: arithmetic)
	if let fast = ordinary.quadrature(width: width, prepared: prepared) { return fast }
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
	let integrand = LeftTailIntegrand(a: a, ratio: ratioWord, delta: delta, arithmetic: arithmetic, prepared: prepared)
	let origin = DoubleWord<T>(high: T.exp(peak), low: 0)
	var factor = DoubleWord<T>(high: growth, low: 0)
	// Every node `origin · factor^k`.
	var nodes = 1
	var sum = integrand.value(at: origin)
	sum = try integrand.sweep(from: arithmetic.multiply(origin, factor), by: factor, upward: true, onto: sum, count: &nodes)
	sum = try integrand.sweep(from: arithmetic.divide(origin, factor), by: factor, upward: false, onto: sum, count: &nodes)
	var previous = arithmetic.multiply(sum, spacing)
	for halving in 1...7 {
		// The grid of half the step holds this one's nodes and the ones midway in `ln x`, `origin · root^(2j + 1)`: only those
		// are new.
		let root = arithmetic.squareRoot(factor)
		sum = try integrand.sweep(from: arithmetic.multiply(origin, root), by: factor, upward: true, onto: sum, count: &nodes)
		sum = try integrand.sweep(from: arithmetic.divide(origin, root), by: factor, upward: false, onto: sum, count: &nodes)
		spacing /= two
		let current = arithmetic.multiply(sum, spacing)
		guard current.word.high > T.zero else {
			// Every node is below any number the scaled arithmetic was given.
			return NonCentralTLeftTailQuadrature(value: T.zero, nodes: nodes, halvings: halving)
		}
		let agreement: T = arithmetic.ratio(previous, to: current)
		let gap: T = abs(agreement - one)
		if gap <= 8 * T.ulpOfOne {
			return NonCentralTLeftTailQuadrature(value: arithmetic.collapsed(current), nodes: nodes, halvings: halving)
		}
		previous = current
		factor = root
	}
	throw BusinessMathError.calculationFailed(
		operation: "nonCentralTCDF",
		reason: "The left-tail integral did not settle for t = -\(absoluteT), nu = \(nu), delta = \(delta)",
		suggestions: ["The integrand is narrower than the finest grid tried"])
}

/// The gamma term's shape for the left-tail integral. Throws for a shape of 2^52 or more, where the gamma term has only a one-word
/// form: a node there is known to one word, which moves the integrand by `(a - x) ε`, far more than the sum is asked to be right to.
private func leftTailGammaShape<T: Real>(_ a: T, arithmetic: DoubleWordArithmetic<T>) throws -> GammaStepTermShape<T> {
	guard let shape = GammaStepTermShape(a, arithmetic: arithmetic) else {
		throw BusinessMathError.calculationFailed(
			operation: "nonCentralTCDF", reason: "The degrees of freedom \(2 * a) are too many for the left-tail integral",
			suggestions: ["Degrees of freedom of 2^53 (9e15) or more are not supported for t < 0 < delta"])
	}
	return shape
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
		from start: DoubleWord<T>, by factor: DoubleWord<T>, upward: Bool, onto total: ScaledWord<T>, count: inout Int
	) throws -> ScaledWord<T> {
		let one: T = 1
		let cutoff: T = T.ulpOfOne / T(16)
		var sum = total
		var x = start
		var last: ScaledWord<T>? = nil
		for _ in 0..<2_000_000 {
			guard x.high.isFinite, x.high > T.zero else { return sum }
			let value = value(at: x)
			count += 1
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

/// `erfc(x) e^(x²)` for `x >= 3` by its continued fraction; `nil` below 3 or where more than 4,000 terms would be needed.
///
/// `erfc(x) e^(x²) = 1 / (sqrt(π) (x + (1/2) / (x + 1 / (x + (3/2) / (x + 2 / (x + …))))))`, evaluated from its tail, where every step
/// divides by a number above `x` and so damps the rounding of the step before. Truncated after `n` terms the fraction is off by
/// about `n! / (2 x²)^n` while that still falls and by about `e^(-2 x sqrt(2 n))` after: the terms taken are twice the `n` that
/// brings the second under `ε / 16`, and forty more, which puts the first under it from `x` = 3 up (238 terms at `x` = 3 in
/// `RealDecimal128`, 60 at 9, 44 at 25). With eight more instead of forty the result was 1e-29 off at `x` = 25 (measured
/// 2026-12-24 on `nonCentralTLeftTail.json`).
func erfcScaledByContinuedFraction<T: Real>(_ x: T) -> T? {
	let two: T = 2
	guard x >= T(3), x.isFinite else { return nil }
	let digits: T = T.log(T(16) / T.ulpOfOne) + T(4)
	let reach: T = digits / (two * x)
	guard let needed = wholeNumberFloor(reach * reach / two) else { return nil }
	let terms = 2 * (needed + 1) + 40
	guard terms <= 4000 else { return nil }
	var fraction: T = x
	for k in stride(from: terms, through: 1, by: -1) {
		fraction = x + T(k) / (two * fraction)
	}
	return 1 / (T.sqrt(T.pi) * fraction)
}

/// The left-tail integrand at ordinary arguments, relative to its value's gamma term at the grid's origin, and the trapezoid rule
/// over it: for every case in which each node that matters, and the normal tail at it, is a number of the type with all its digits.
///
/// ``LeftTailIntegrand`` forms the gamma term `t(a; x)` at every node from two-word powers and a two-word exponential series, so
/// that a term far below the type's range is still a number: about 120 nodes of 1.3 microseconds each in `Double` at 20 degrees of
/// freedom (measured 2026-12-24), seventeen times the series it replaced. Away from the deep tail none of that is needed. On the
/// grid `x_j = x_0 e^(j h)`, with the step `h` a number of the type and `e^h` two words,
///
/// `t(a; x_j) = t(a; x_0) · exp(E_j)`,  `E_j = a j h - (x_j - x_0)`,
///
/// and `E_j` is a difference of two-word numbers, exact to `ε²` of the larger of them however large they are (at a shape of 10^6
/// they are in the thousands where `E_j` is of order one). One `exp` of the type then gives the factor to its own accuracy, and
/// `t(a; x_0)` is formed once, as before. The integral is `a t(a; x_0) h Σ Φ(-z_j) exp(E_j)`.
///
/// **The left side in closed form.** For a small shape the integrand falls only like `x^a` towards zero: 733 nodes at one degree
/// of freedom before this. Below a node `x_J` with `κ sqrt(x_J) (1 + delta)` and `x_J` both at most 1/8 (`κ = sqrt(2 t² / nu)`), the
/// rest of the run `x_J q^i` is summed exactly: `e^(-x) Φ(-delta - κ sqrt(x))` is its Taylor series `Σ g_m r^m` in `r = sqrt(x)`
/// (the derivatives of the normal tail are Hermite polynomials times the density), and each power of `r` over a geometric run of
/// nodes is a geometric series,
///
/// `Σ_(i>=1) F(x_J q^i) = exp(E_J) e^(x_J) Σ_m g_m r_J^m q^(a + m/2) / (1 - q^(a + m/2))`.
///
/// The sum is the same trapezoid sum, so the agreement test between two grids is what it was.
private struct LeftTailOrdinaryIntegrand<T: Real> {
	let a: T
	/// `sqrt(2 t² / nu)`: `z = delta + κ sqrt(x)`.
	let kappa: T
	/// `2 t² / nu`.
	let doubledRatio: DoubleWord<T>
	let delta: T
	/// The grid's origin `x_0`, a number of the type beside the integrand's peak.
	let origin: DoubleWord<T>
	let constants: NormalTailConstants<T>
	let arithmetic: DoubleWordArithmetic<T>

	/// One node of the sum.
	struct Node {
		/// `exp(E)`.
		let gamma: T
		/// `Φ(-z) exp(E)`.
		let value: T
		/// `nil` where `value` has all its digits. Otherwise the node is within `1 / ε²` of the type's smallest normal number
		/// (or its normal tail within `1 / ε` of it), `value` is not to be used, and the true value is at most this.
		let bound: T?
	}

	/// The node `x = x_0 e^(index · step)`, with `lift` the two words of `a · step`; `nil` where `exp(E)` is not finite.
	func value(at x: DoubleWord<T>, index: Int, lift: DoubleWord<T>) -> Node? {
		let exponent = arithmetic.subtract(arithmetic.multiply(lift, T(index)), arithmetic.subtract(x, origin))
		let leading: T = T.exp(exponent.high)
		let gamma: T = leading + leading * exponent.low
		guard gamma.isFinite else { return nil }
		guard gamma > T.zero else { return Node(gamma: T.zero, value: T.zero, bound: nil) }
		let z = arithmetic.add(arithmetic.squareRoot(arithmetic.multiply(x, doubledRatio)), delta)
		let tail: T = farNormalTail(minus: z) ?? normalLowerTail(minus: z, constants: constants, arithmetic: arithmetic)
		let tailFloor: T = T.leastNormalMagnitude / T.ulpOfOne
		guard tail >= tailFloor else { return Node(gamma: gamma, value: T.zero, bound: gamma * tailFloor) }
		let value: T = tail * gamma
		let floor: T = tailFloor / T.ulpOfOne
		return Node(gamma: gamma, value: value, bound: value >= floor ? nil : floor)
	}

	/// `Φ(-z)` for `z >= 3 sqrt(2)` by the continued fraction of `erfc` (``erfcScaledByContinuedFraction(_:)``), in a type whose own
	/// `erfc` is not the platform's; `nil` for `Double` and below that argument. `e^(-x²)` is one `exp`, of `-z² / 2` from the two
	/// words of `z`.
	///
	/// `RealDecimal128`'s `erfc` is computed in 100 digits by its own continued fraction in whole-number arithmetic, about a
	/// millisecond a call at these arguments: with it a call of the non-central t's deep left tail took 106 ms (release, measured
	/// 2026-12-24), nearly all of it there. `Double`'s is the platform's and costs less than this fraction.
	func farNormalTail(minus z: DoubleWord<T>) -> T? {
		guard T.self != Double.self else { return nil }
		let one: T = 1
		let two: T = 2
		let x: T = arithmetic.divide(z, constants.rootTwo).high
		guard let scaled = erfcScaledByContinuedFraction(x) else { return nil }
		let halfSquare = arithmetic.multiply(arithmetic.multiply(z, z), one / two)
		let leading: T = T.exp(-halfSquare.high)
		let decay: T = leading - leading * halfSquare.low
		return decay * scaled / two
	}

	/// The summand over every node below `x` of a run with the ratio `e^(-stride)`, in closed form; `nil` where `x` is not yet
	/// small enough for the Taylor series, or the series does not settle.
	func below(_ x: T, gamma: T, stride: T) -> T? {
		let one: T = 1
		let eighth: T = one / T(8)
		let root: T = T.sqrt(x)
		let reach: T = kappa * root
		guard x <= eighth, reach * (one + delta) <= eighth else { return nil }
		// p_n r^n: the Taylor terms of Φ(-delta - κ r), `(-1)^n He_(n-1)(delta) φ(delta) (κ r)^n / n!`.
		let density: T = T.exp(-delta * delta / T(2)) / T.sqrt(T(2) * T.pi)
		var normalTerms: [T] = [normalLowerTail(minus: DoubleWord(high: delta, low: 0), constants: constants, arithmetic: arithmetic)]
		guard normalTerms[0] > T.zero else { return nil }
		let floor: T = normalTerms[0] * T.ulpOfOne / T(64)
		var hermite: T = one
		var hermiteBefore: T = T.zero
		var power: T = -density * reach
		var settled = 0
		for n in 1...80 {
			let term: T = power * hermite
			normalTerms.append(term)
			settled = abs(term) < floor ? settled + 1 : 0
			if settled == 2 { break }
			// He_n = delta He_(n-1) - (n - 1) He_(n-2), and the next power carries -κ r / (n + 1).
			let next: T = delta * hermite - T(n - 1) * hermiteBefore
			hermiteBefore = hermite
			hermite = next
			power = -power * reach / T(n + 1)
		}
		guard settled == 2 else { return nil }
		// e_k r^(2k): the terms of e^(-x).
		var decayTerms: [T] = [one]
		for k in 1...40 {
			let term: T = -decayTerms[k - 1] * x / T(k)
			decayTerms.append(term)
			if abs(term) < T.ulpOfOne / T(64) { break }
		}
		// q^(a + m/2) for m = 0, 1, …, and the product series' terms against the geometric sums.
		let half: T = one / T(2)
		let rootRatio: T = T.exp(-stride * half)
		var ratioPower: T = T.exp(-stride * a)
		var total: T = T.zero
		for m in 0..<(normalTerms.count + 2 * decayTerms.count - 2) {
			var coefficient: T = T.zero
			for k in 0...(m / 2) where k < decayTerms.count && m - 2 * k < normalTerms.count {
				coefficient += normalTerms[m - 2 * k] * decayTerms[k]
			}
			let remaining: T = one - ratioPower
			guard remaining > T.zero else { return nil }
			total += coefficient * ratioPower / remaining
			ratioPower *= rootRatio
		}
		let result: T = gamma * T.exp(x) * total
		return result.isFinite && result >= T.zero ? result : nil
	}

	/// `total` plus the summand along a run of nodes from `start`, every `stride` indices; `false` where a node that matters needs
	/// the scaled form (it is too near the type's smallest normal number to have its digits) or the run does not end. The stopping rule is ``LeftTailIntegrand/sweep(from:by:upward:onto:count:)``'s, and a
	/// downward run ends in ``below(_:gamma:stride:)`` where that applies.
	func sweep(
		from start: DoubleWord<T>, index first: Int, stride: Int, factor: DoubleWord<T>, step: T, lift: DoubleWord<T>,
		onto total: inout DoubleWord<T>, count: inout Int
	) -> Bool {
		let one: T = 1
		let cutoff: T = T.ulpOfOne / T(16)
		let upward = stride > 0
		let logStride: T = T(abs(stride)) * step
		var x = start
		var index = first
		var last: T? = nil
		for _ in 0..<2_000_000 {
			guard x.high.isFinite, x.high > T.zero else { return true }
			guard let node = value(at: x, index: index, lift: lift) else { return false }
			count += 1
			// A node without its digits ends the run where it cannot matter to the sum, and the fast form where it can.
			if let bound = node.bound { return bound <= total.high * cutoff }
			total = arithmetic.add(total, node.value)
			guard node.value > T.zero else { return true }
			if let before = last, total.high > T.zero {
				let fall: T = node.value / before
				if fall < one {
					let share: T = node.value / total.high
					let remaining: T = share * fall / (one - fall)
					if remaining < cutoff { return true }
				}
			}
			if !upward, let rest = below(x.high, gamma: node.gamma, stride: logStride) {
				total = arithmetic.add(total, rest)
				return true
			}
			last = node.value
			x = upward ? arithmetic.multiply(x, factor) : arithmetic.divide(x, factor)
			index += stride
		}
		return false
	}

	/// `atan(s)` for `s >= 0` to about 1e-5, from five levels of its continued fraction `s / (1 + s² / (3 + 4 s² / (5 + 9 s² / (7 +
	/// 16 s² / 9))))` on [0, 1] and `π/2 - atan(1/s)` above: for the step model alone, which is read to two digits.
	static func roughArctangent(_ s: T) -> T {
		let one: T = 1
		guard s <= one else { return T.pi / T(2) - roughArctangent(one / s) }
		let square: T = s * s
		let fourth: T = T(7) + T(16) * square / T(9)
		let third: T = T(5) + T(9) * square / fourth
		let second: T = T(3) + T(4) * square / third
		return s / (one + square / second)
	}

	/// The first step: the largest number of a few leading digits that is at most nine tenths of the step at which the
	/// trapezoid rule's error for a gamma kernel of the peak's curvature is the agreement test's `8 ε`, and at most one half.
	///
	/// In `w = ln x` the gamma term is `exp(a w - e^w)`, whose Fourier transform is `Γ(a + iξ)`, so the trapezoid rule at a step
	/// `h` is off by about `2 |Γ(a + 2πi / h)| / Γ(a)` of the integral. The normal tail narrows the integrand, and the curvature
	/// `κ = 1 / width²` at its peak stands for `a` (it is `a` exactly without the tail). By Stirling,
	/// `ln |Γ(κ + iξ)| - ln Γ(κ) = (κ - 1/2) ln(1 + ξ²/κ²) / 2 - ξ atan(ξ / κ) + κ / (12 (κ² + ξ²)) - 1 / (12 κ)`,
	/// which falls as `ξ` grows, and the step is found by bisection on it. A Gaussian of the same curvature, which this replaces,
	/// allows a step a third longer at ten degrees of freedom than the kernel does, and the first halving then failed the test and
	/// a second doubled the nodes: 127 a call at twenty degrees of freedom (measured 2026-12-25).
	///
	/// The model and the margin cost time where they are wrong, never accuracy: the agreement test decides. For the same reason
	/// the arctangent is ``roughArctangent(_:)``: the type's own costs 100 microseconds a call in `RealDecimal128` (measured
	/// 2026-12-25), and thirteen of them were a quarter of a call of the integral.
	func firstStep(width: T) -> T {
		let one: T = 1
		let two: T = 2
		let half: T = one / two
		guard width > T.zero, width.isFinite else { return one / T(4) }
		let curvature: T = Swift.max(one / (width * width), one)
		let allowed: T = T.log(T(4) * T.ulpOfOne)
		/// `ln(|Γ(κ + iξ)| / Γ(κ))` for `ξ = 2π / h`.
		func logError(_ h: T) -> T {
			let frequency: T = two * T.pi / h
			let slant: T = frequency / curvature
			let stretch: T = T.log(one + slant * slant) / two
			let turn: T = frequency * Self.roughArctangent(slant)
			let size: T = curvature * curvature + frequency * frequency
			let correction: T = curvature / (T(12) * size) - one / (T(12) * curvature)
			return (curvature - half) * stretch - turn + correction
		}
		// The largest step in (0, 1/2] whose modelled error `2 exp(logError)` is within `8 ε`: twelve halvings of the bracket.
		var low: T = T.zero
		var high: T = half
		if logError(high) > allowed {
			for _ in 0..<12 {
				let middle: T = (low + high) / two
				if logError(middle) > allowed { high = middle } else { low = middle }
			}
		} else {
			low = half
		}
		let target: T = Swift.min(low * T(9) / T(10), half)
		guard target > T.zero, target.isFinite else { return Swift.min(width / two, one / T(4)) }
		let kept = T.radix == 2 ? 3 : 1
		let unit: T = T(sign: .plus, exponent: target.exponent - T.Exponent(kept), significand: 1)
		return (target / unit).rounded(.down) * unit
	}

	/// The integral, or `nil` where the scaled form is needed (a node that matters without its digits, or sums that seven halvings
	/// do not settle).
	@_specialize(where T == Double)
	func quadrature(width: T, prepared: GammaStepTermShape<T>) -> NonCentralTLeftTailQuadrature<T>? {
		let one: T = 1
		let two: T = 2
		var step: T = firstStep(width: width)
		guard step > T.zero, let atOrigin = value(at: origin, index: 0, lift: DoubleWord(high: 0, low: 0)), atOrigin.bound == nil,
			let termAtOrigin = incompleteGammaStepTermScaled(prepared: prepared, argument: origin, arithmetic: arithmetic)
		else { return nil }
		var factor = arithmetic.exponential(DoubleWord(high: step, low: 0))
		var nodes = 1
		var sum = DoubleWord<T>(high: atOrigin.value, low: 0)
		var lift = arithmetic.exactProduct(a, step)
		guard sweep(
				from: arithmetic.multiply(origin, factor), index: 1, stride: 1, factor: factor, step: step, lift: lift, onto: &sum,
				count: &nodes),
			sweep(
				from: arithmetic.divide(origin, factor), index: -1, stride: -1, factor: factor, step: step, lift: lift, onto: &sum,
				count: &nodes)
		else { return nil }
		var previous: T = sum.high + sum.low
		for halving in 1...7 {
			// The grid of half the step holds this one's nodes and the ones midway, `x_0 e^((2j + 1) h / 2)`: only those are new.
			let root = arithmetic.squareRoot(factor)
			step /= two
			lift = arithmetic.exactProduct(a, step)
			guard sweep(
					from: arithmetic.multiply(origin, root), index: 1, stride: 2, factor: factor, step: step, lift: lift, onto: &sum,
					count: &nodes),
				sweep(
					from: arithmetic.divide(origin, root), index: -1, stride: -2, factor: factor, step: step, lift: lift, onto: &sum,
					count: &nodes)
			else { return nil }
			let current: T = sum.high + sum.low
			guard current > T.zero else { return nil }
			// The sum over twice the nodes at half the step: `2 · previous` against `current`.
			let agreement: T = two * previous / current
			let gap: T = abs(agreement - one)
			if gap <= 8 * T.ulpOfOne {
				let weighted = arithmetic.multiply(arithmetic.multiply(sum, step), a)
				let value: T = arithmetic.collapsed(arithmetic.multiply(termAtOrigin, weighted))
				return NonCentralTLeftTailQuadrature(value: value, nodes: nodes, halvings: halving)
			}
			previous = current
			factor = root
		}
		return nil
	}
}
