import Foundation
import Numerics
import Testing
import TestSupport  // testHangGuard — turns a would-be hang into a failure
@testable import BusinessMath
#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif

/// Every distribution with a finite support keeps to it, at the probabilities where rounding is most likely to put a quantile
/// outside it, and at the edges of the support where the density and distribution function are most likely to misbehave.
///
/// `QuantileStaysInSupportTests` pins the seven cases the seeded sweep (and a scan of it) found. This suite does not rely on
/// what a sweep happened to draw: for several parameter sets of each family it evaluates the quantile at `p = 0`, at `k` times
/// the least positive number and at `k` units in the last place of one (for `k` from 1 to 8), at one half, and at `1 - k/2`
/// units in the last place of one for `k` from 8 down to 0 (so the last is `p = 1`), and asserts that every quantile is finite,
/// inside `[min, max]`, and not smaller than the one before it. It then evaluates the distribution function and the density at
/// `min`, at `max` and one unit in the last place outside each, and asserts that nothing is `nan`, that the distribution function
/// is 0 at and below `min` and 1 at and above `max`, and that the density is 0 outside the support.
///
/// Run in `Double` and in `RealDecimal128`. A failing case names the family, the parameter set and the probability.
@Suite("A bounded distribution keeps to its support")
struct BoundedSupportPropertyTests {

	/// One family at one parameter set, as closures so every family is probed the same way.
	struct Probe<T: Real & Sendable> {
		let name: String
		let lower: T
		let upper: T
		let quantile: @Sendable (T) -> T
		let cdf: @Sendable (T) -> T
		let pdf: @Sendable (T) -> T
	}

	/// The fraction `n / d`.
	static func fraction<T: Real & Sendable>(_ n: Int, _ d: Int, as: T.Type) -> T {
		let numerator: T = T(n)
		let denominator: T = T(d)
		return numerator / denominator
	}

	/// The probabilities, ascending: 0, the least positive numbers and the one-ulp steps above 0, one half, and one-ulp steps below 1
	/// up to 1. `tiny` is the unit of the least positive numbers: `leastNonzeroMagnitude` (a subnormal), for `Double` and
	/// `RealDecimal128` alike. (`RealDecimal128` used `ulpOfOne` squared, 1e-66, until 2026-12-20, because `Beta(2, 3).quantile(1e-6176)`
	/// bisected from the mean to a root of 1e-3089 and took about a minute and a half; the root is now read off the leading term.)
	static func probabilities<T: Real & Sendable>(as: T.Type, tiny: T) -> [T] {
		var list: [T] = [T(0)]
		for k in 1...3 {
			let multiple: T = T(k)
			list.append(multiple * tiny)
		}
		for k in 1...8 {
			let multiple: T = T(k)
			list.append(multiple * T.ulpOfOne)
		}
		list.append(fraction(1, 2, as: T.self))
		let half: T = T.ulpOfOne / T(2)
		for k in stride(from: 8, through: 0, by: -1) {
			let step: T = T(k) * half
			list.append(T(1) - step)
		}
		return list
	}

	/// Every family at several parameter sets.
	static func probes<T: Real & Sendable>(as type: T.Type) -> [Probe<T>] {
		func f(_ n: Int, _ d: Int = 1) -> T { fraction(n, d, as: T.self) }
		var out: [Probe<T>] = []
		for (a, b) in [(f(2), f(3)), (f(1, 2), f(1, 2)), (f(1, 5), f(1, 5)), (f(30), f(1, 2))] {
			let d = DistributionBeta(alpha: a, beta: b)
			out.append(Probe(name: "Beta(\(a), \(b))", lower: T(0), upper: T(1), quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
		}
		for (a, b, lo, hi) in [(f(2), f(3), f(-1), f(9)), (f(1, 2), f(1, 2), f(0), f(1)), (f(1, 5), f(3), f(-7, 3), f(11, 3))] {
			if let d = DistributionBetaGeneralised(shape1: a, shape2: b, min: lo, max: hi) {
				out.append(Probe(name: "BetaGeneralised(\(a), \(b), \(lo), \(hi))", lower: lo, upper: hi, quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
			}
		}
		for (lo, likely, mean, hi) in [(f(-1), f(3), f(7, 2), f(9)), (f(0), f(2), f(13, 5), f(10))] {
			if let d = DistributionBetaSubjective(min: lo, likely: likely, mean: mean, max: hi) {
				out.append(Probe(name: "BetaSubjective(\(lo), \(likely), \(mean), \(hi))", lower: lo, upper: hi, quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
			}
		}
		for (lo, likely, hi, lambda) in [(f(4), f(6), f(16), f(4)), (f(-3), f(0), f(5), f(4)), (f(1), f(2), f(100), f(1, 10))] {
			if let d = DistributionPert(min: lo, likely: likely, max: hi, lambda: lambda) {
				out.append(Probe(name: "Pert(\(lo), \(likely), \(hi), \(lambda))", lower: lo, upper: hi, quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
			}
		}
		for (lo, hi, base) in [(f(0), f(10), f(3)), (f(-2), f(5), f(5)), (f(1), f(2), f(1))] {
			let d = DistributionTriangular(low: lo, high: hi, base: base)
			out.append(Probe(name: "Triangular(\(lo), \(hi), \(base))", lower: lo, upper: hi, quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
		}
		for (lo, likely, hi, p) in [(f(0), f(3), f(10), f(3, 10)), (f(-1), f(0), f(1), f(1, 2))] {
			if let d = DistributionDoubleTriangular(min: lo, likely: likely, max: hi, p: p) {
				out.append(Probe(name: "DoubleTriangular(\(lo), \(likely), \(hi), \(p))", lower: lo, upper: hi, quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
			}
		}
		for (lo, hi) in [(f(-1), f(9)), (f(0), f(1)), (f(1, 3), f(2, 3))] {
			let d = DistributionUniform(lo, hi)
			out.append(Probe(name: "Uniform(\(lo), \(hi))", lower: lo, upper: hi, quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
		}
		for (a, b, lo, hi) in [(f(2), f(3), f(-1), f(9)), (f(1, 5), f(1, 5), f(0), f(1)), (f(1, 7), f(1, 5), f(-3), f(14))] {
			if let d = DistributionKumaraswamy(shape1: a, shape2: b, min: lo, max: hi) {
				out.append(Probe(name: "Kumaraswamy(\(a), \(b), \(lo), \(hi))", lower: lo, upper: hi, quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
			}
		}
		for (g, s, lo, hi) in [(f(1, 2), f(6, 5), f(-1), f(10)), (f(-7, 10), f(4, 5), f(2), f(3)), (f(-4, 5), f(1, 10), f(-4), f(13))] {
			if let d = DistributionJohnsonSB(shape1: g, shape2: s, min: lo, max: hi) {
				out.append(Probe(name: "JohnsonSB(\(g), \(s), \(lo), \(hi))", lower: lo, upper: hi, quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
			}
		}
		for (lo, hi) in [(f(1), f(10)), (f(3), f(3000)), (f(7, 3), f(7, 3) + f(1, 1000))] {
			if let d = DistributionReciprocal(min: lo, max: hi) {
				out.append(Probe(name: "Reciprocal(\(lo), \(hi))", lower: lo, upper: hi, quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
			}
		}
		if let d = DistributionCumul(lower: f(0), upper: f(6), values: [f(1), f(3), f(5)], probabilities: [f(1, 5), f(1, 2), f(4, 5)]) {
			out.append(Probe(name: "Cumul(0, 6)", lower: f(0), upper: f(6), quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
		}
		if let d = DistributionGeneral(lower: f(0), upper: f(6), values: [f(1), f(3), f(5)], weights: [f(1), f(2), f(1)]) {
			out.append(Probe(name: "General(0, 6)", lower: f(0), upper: f(6), quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
		}
		if let d = DistributionGeneral(lower: f(-3), upper: f(7, 3), values: [f(-2), f(0), f(2)], weights: [f(3), f(1), f(2)]) {
			out.append(Probe(name: "General(-3, 7/3)", lower: f(-3), upper: f(7, 3), quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
		}
		if let d = DistributionHistogram(min: f(0), max: f(6), weights: [f(1), f(2), f(3)]) {
			out.append(Probe(name: "Histogram(0, 6)", lower: f(0), upper: f(6), quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
		}
		for (coefficients, lo, hi) in [([f(0), f(1)], f(0), f(10)), ([f(1, 2), f(1), f(1, 5)], f(-3), f(3)), ([f(-2), f(3, 2)], f(1, 3), f(2, 3))] {
			if let d = try? DistributionMetalog(coefficients: coefficients, boundedness: .bounded(lower: lo, upper: hi)) {
				out.append(Probe(name: "Metalog(\(coefficients), \(lo), \(hi))", lower: lo, upper: hi, quantile: { d.quantile($0) }, cdf: { d.cdf($0) }, pdf: { d.pdf($0) }))
			}
		}
		return out
	}

	/// Checks one probe; returns the number of probes' individual assertions run (so a suite cannot pass by probing nothing).
	@discardableResult
	static func check<T: Real & Sendable>(_ probe: Probe<T>, as type: T.Type, tiny: T) -> Int {
		var ran = 0
		var previous: T? = nil
		for p in probabilities(as: T.self, tiny: tiny) {
			let q: T = probe.quantile(p)
			let finite: Bool = q.isFinite
			let aboveLower: Bool = probe.lower <= q
			let belowUpper: Bool = q <= probe.upper
			let monotone: Bool = previous.map { $0 <= q } ?? true
			#expect(finite, "\(probe.name): quantile(\(p)) = \(q) is not finite")
			#expect(aboveLower, "\(probe.name): quantile(\(p)) = \(q) is below min")
			#expect(belowUpper, "\(probe.name): quantile(\(p)) = \(q) is above max")
			#expect(monotone, "\(probe.name): quantile(\(p)) = \(q) is smaller than the quantile before it")
			previous = q
			ran += 4
		}
		let outsideBelow: T = probe.lower.nextDown
		let outsideAbove: T = probe.upper.nextUp
		let zero: T = T(0)
		let one: T = T(1)
		for x in [outsideBelow, probe.lower, probe.upper, outsideAbove] {
			let density: T = probe.pdf(x)
			let probability: T = probe.cdf(x)
			#expect(!density.isNaN, "\(probe.name): pdf(\(x)) is nan")
			#expect(!probability.isNaN, "\(probe.name): cdf(\(x)) is nan")
			ran += 2
		}
		let cdfBelow: T = probe.cdf(outsideBelow)
		let cdfAtLower: T = probe.cdf(probe.lower)
		let cdfAtUpper: T = probe.cdf(probe.upper)
		let cdfAbove: T = probe.cdf(outsideAbove)
		#expect(cdfBelow.isEqual(to: zero), "\(probe.name): cdf one ulp below min is \(cdfBelow), not 0")
		#expect(cdfAtLower.isEqual(to: zero), "\(probe.name): cdf(min) is \(cdfAtLower), not 0")
		#expect(cdfAtUpper.isEqual(to: one), "\(probe.name): cdf(max) is \(cdfAtUpper), not 1")
		#expect(cdfAbove.isEqual(to: one), "\(probe.name): cdf one ulp above max is \(cdfAbove), not 1")
		let pdfBelow: T = probe.pdf(outsideBelow)
		let pdfAbove: T = probe.pdf(outsideAbove)
		#expect(pdfBelow.isEqual(to: zero), "\(probe.name): pdf one ulp below min is \(pdfBelow), not 0")
		#expect(pdfAbove.isEqual(to: zero), "\(probe.name): pdf one ulp above max is \(pdfAbove), not 0")
		return ran + 6
	}

	@Test("Double: quantiles stay in [min, max] and are monotone; cdf and pdf are right at and outside the edges", .timeLimit(testHangGuard))
	func doubleSupport() {
		let probes: [Probe<Double>] = Self.probes(as: Double.self)
		#expect(probes.count >= 30, "the families and parameter sets were not all built")
		for probe in probes { Self.check(probe, as: Double.self, tiny: Double.leastNonzeroMagnitude) }
	}

	#if canImport(BusinessMathDecimal)
	@available(anyAppleOS 26.0, *)
	@Test("RealDecimal128: quantiles stay in [min, max] and are monotone; cdf and pdf are right at and outside the edges", .timeLimit(testHangGuard))
	func decimalSupport() {
		let probes: [Probe<RealDecimal128>] = Self.probes(as: RealDecimal128.self)
		#expect(probes.count >= 30, "the families and parameter sets were not all built")
		let tiny: RealDecimal128 = RealDecimal128.leastNonzeroMagnitude
		for probe in probes { Self.check(probe, as: RealDecimal128.self, tiny: tiny) }
	}
	#endif

	// MARK: - Extreme widths: where `lower + p * width` rounds past the bound

	/// Uniform and Triangular at a seeded grid of lower bounds, widths and modes, widths from subnormal to the whole range of the type
	/// (so `high - low` itself overflows), at the probabilities of `probabilities(as:tiny:)` and at `count` more drawn from SplitMix64.
	/// A quantile of an interior probability may not be outside `[low, high]`, and may not be an infinity or `nan`: where the true
	/// value is representable the answer is a number in the support.
	static func extremeGridFailures<T: Real & Sendable>(as type: T.Type, tiny: T, count: Int) -> [String] {
		var rng = SplitMix64(seed: 20261221)
		let huge: T = T.greatestFiniteMagnitude
		let least: T = T.leastNormalMagnitude
		let scales: [T] = [tiny, least, T(1), huge / T(4), huge / T(2), huge]
		var failed: [String] = []
		var drawn: [T] = []
		let two53: T = T(1 << 53)
		for _ in 0..<count {
			let bits: UInt64 = rng.next() >> 11
			let draw: T = T(Int(bits)) / two53
			drawn.append(draw)
		}
		let grid: [T] = (Self.probabilities(as: T.self, tiny: tiny) + drawn).sorted()
		for scale in scales {
			for (lowFraction, widthFraction, modeFraction) in [(0, 1, 1), (-1, 2, 1), (-1, 1, 3), (1, 3, 2), (0, 7, 5), (-1, 1, 1)] as [(Int, Int, Int)] {
				let widthNumerator: T = T(widthFraction) / T(3)
				let lowUnit: T = T(lowFraction) / T(2)
				let low: T = lowUnit * scale / T(widthFraction + 1)
				var high: T = low + widthNumerator * scale
				if !high.isFinite { high = huge }
				guard low.isFinite, high > low else { continue }
				let uniform = DistributionUniform(low, high)
				let mode: T = low + (high - low) * T(modeFraction) / T(modeFraction + 2)
				let triangular = DistributionTriangular(low: low, high: high, base: Swift.min(Swift.max(mode, low), high))
				var priorUniform: T? = nil
				var priorTriangular: T? = nil
				for p in grid where p < T(1) {
					let u: T = uniform.quantile(p)
					let t: T = triangular.quantile(p)
					let label = "[\(low), \(high)] p = \(p)"
					if !(u.isFinite && low <= u && u <= high) { failed.append("Uniform \(label): \(u)") }
					if !(t.isFinite && low <= t && t <= high) { failed.append("Triangular(mode \(triangular.base)) \(label): \(t)") }
					if let before = priorUniform, !(before <= u) { failed.append("Uniform \(label): \(u) is below the quantile before it") }
					if let before = priorTriangular, !(before <= t) { failed.append("Triangular \(label): \(t) is below the quantile before it") }
					priorUniform = u
					priorTriangular = t
				}
			}
		}
		return failed
	}

	@Test("Double: Uniform and Triangular quantiles stay in the support at extreme widths", .timeLimit(testHangGuard))
	func doubleExtremeWidths() {
		let failed = Self.extremeGridFailures(as: Double.self, tiny: Double.leastNonzeroMagnitude, count: 200)
		#expect(failed.isEmpty, "\(failed.count) quantiles left the support:\n\(failed.prefix(20).joined(separator: "\n"))")
	}

	#if canImport(BusinessMathDecimal)
	@available(anyAppleOS 26.0, *)
	@Test("RealDecimal128: Uniform and Triangular quantiles stay in the support at extreme widths", .timeLimit(testHangGuard))
	func decimalExtremeWidths() {
		let failed = Self.extremeGridFailures(as: RealDecimal128.self, tiny: RealDecimal128.leastNonzeroMagnitude, count: 60)
		#expect(failed.isEmpty, "\(failed.count) quantiles left the support:\n\(failed.prefix(20).joined(separator: "\n"))")
	}
	#endif

	@Test("Uniform and Triangular over the whole range of Double: the middle, the top and the bottom are numbers in the support")
	func wholeRangeDouble() {
		let huge: Double = Double.greatestFiniteMagnitude
		let uniform = DistributionUniform(-huge, huge)
		#expect(uniform.quantile(0.5).bitPattern == Double(0).bitPattern)
		let top: Double = uniform.quantile(1 - Double.ulpOfOne / 2)
		#expect(top.isFinite && top <= huge && top > 0)
		let bottom: Double = uniform.quantile(Double.ulpOfOne)
		#expect(bottom.isFinite && bottom >= -huge && bottom < 0)
		let triangular = DistributionTriangular(low: -huge, high: huge, base: 0)
		let median: Double = triangular.quantile(0.5)
		#expect(median.isFinite && median.bitPattern == Double(0).bitPattern)
		let upper: Double = triangular.quantile(1 - Double.ulpOfOne / 2)
		#expect(upper.isFinite && upper <= huge && upper > 0)
		// A subnormal width: the product `p * width * (c - a)` of the old form underflowed to zero and returned the lower bound.
		let tiny: Double = Double.leastNonzeroMagnitude
		let narrow = DistributionTriangular(low: 0, high: 8 * tiny, base: 4 * tiny)
		let quarter: Double = narrow.quantile(0.5)
		#expect(quarter.bitPattern == (4 * tiny).bitPattern)
	}
}
