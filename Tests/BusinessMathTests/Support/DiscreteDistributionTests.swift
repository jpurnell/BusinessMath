#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// `binomialPMF` and `hypergeometric` beyond the sizes the old code could run, and at the edges of their support.
///
/// The accuracy over the drawn and named cases is `DistributionAccuracyTests`; these are the behaviours a ceiling
/// does not state: no trap, the right answer where the old one was exactly zero, and the boundaries.
@Suite("Binomial and hypergeometric: sizes, edges and normalisation")
struct DiscreteDistributionTests {

	@Test("binomialPMF returns for every n, where the Int coefficient used to overflow and trap")
	func binomialLargeN() {
		// C(67, 33) is the first coefficient the old unchecked product could not hold. C(n, k) / 2^n in exact
		// integers (Python's `math.comb`, `Fraction`): 0.09640265431648748 at (67, 33), 0.0252250181783608 at
		// (1000, 500), 0.01783901114585432 at (2000, 1000).
		let atSixtySeven: Double = binomialPMF(n: 67, k: 33, p: 0.5)
		#expect(atSixtySeven > 0.096402 && atSixtySeven < 0.096403, "n = 67: \(atSixtySeven)")
		// n = 1000: the coefficient is 2.7e299 and 0.5^1000 is 9.3e-302.
		let thousand: Double = binomialPMF(n: 1000, k: 500, p: 0.5)
		#expect(thousand > 0.0252250 && thousand < 0.0252251, "n = 1000: \(thousand)")
		// n = 2000: the coefficient alone is beyond Double.
		let twoThousand: Double = binomialPMF(n: 2000, k: 1000, p: 0.5)
		#expect(twoThousand > 0.017839 && twoThousand < 0.017840, "n = 2000: \(twoThousand)")
	}

	@Test("binomialPMF at p = 0 and p = 1 is exact whatever n")
	func binomialBoundaries() {
		let none: Double = binomialPMF(n: 100, k: 0, p: 0)
		let impossible: Double = binomialPMF(n: 100, k: 5, p: 0)
		let all: Double = binomialPMF(n: 100, k: 100, p: 1)
		let missing: Double = binomialPMF(n: 100, k: 99, p: 1)
		let huge: Double = binomialPMF(n: 100_000, k: 100_000, p: 1)
		#expect(none.isEqual(to: 1) && impossible.isEqual(to: 0) && all.isEqual(to: 1) && missing.isEqual(to: 0) && huge.isEqual(to: 1))
	}

	@Test("binomialPMF sums to one over its support")
	func binomialNormalises() {
		var total: Double = 0
		for k in 0...300 { total += binomialPMF(n: 300, k: k, p: 0.37) }
		let gap: Double = abs(total - 1)
		#expect(gap < 1e-12, "sum \(total)")
	}

	@Test("hypergeometric sums to one over its support")
	func hypergeometricNormalises() {
		var total: Double = 0
		for x in 0...20 { total += hypergeometric(total: 50, r: 20, n: 20, x: x) }
		let gap: Double = abs(total - 1)
		#expect(gap < 1e-13, "sum \(total)")
	}

	@Test("hypergeometric is exact where the draw is certain")
	func hypergeometricCertain() {
		let everything: Double = hypergeometric(total: 40, r: 40, n: 10, x: 10)
		let nothing: Double = hypergeometric(total: 40, r: 0, n: 10, x: 0)
		let census: Double = hypergeometric(total: 40, r: 13, n: 40, x: 13)
		#expect(everything.isEqual(to: 1) && nothing.isEqual(to: 1) && census.isEqual(to: 1))
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: a probability below 1e-308 is not flushed to zero")
	@available(anyAppleOS 26.0, *)
	func hypergeometricBeyondDoubleRange() throws {
		// C(1000, 1000) C(2000, 0) / C(3000, 1000): about 1e-800, far below Double's range, well inside decimal's.
		let probability: RealDecimal128 = hypergeometric(total: 3000, r: 1000, n: 1000, x: 1000)
		let zero: RealDecimal128 = 0
		let ceiling: RealDecimal128 = try #require(RealDecimal128("1e-300"))
		#expect(probability > zero && probability < ceiling, "\(probability)")
		let binomial: RealDecimal128 = binomialPMF(n: 5000, k: 0, p: try #require(RealDecimal128("0.2")))
		#expect(binomial > zero && binomial < ceiling, "\(binomial)")
	}

	@Test("RealDecimal128: the binomial and hypergeometric masses sum to one to 28 digits")
	@available(anyAppleOS 26.0, *)
	func decimalNormalises() throws {
		let p: RealDecimal128 = try #require(RealDecimal128("0.37"))
		var binomialTotal: RealDecimal128 = 0
		for k in 0...120 { binomialTotal += binomialPMF(n: 120, k: k, p: p) }
		var hypergeometricTotal: RealDecimal128 = 0
		for x in 0...20 { hypergeometricTotal += hypergeometric(total: 50, r: 20, n: 20, x: x) }
		let ceiling: RealDecimal128 = try #require(RealDecimal128("1e-28"))
		let binomialGap: RealDecimal128 = binomialTotal - 1
		let hypergeometricGap: RealDecimal128 = hypergeometricTotal - 1
		#expect(abs(binomialGap) < ceiling, "binomial sum \(binomialTotal)")
		#expect(abs(hypergeometricGap) < ceiling, "hypergeometric sum \(hypergeometricTotal)")
	}
	#endif
}
