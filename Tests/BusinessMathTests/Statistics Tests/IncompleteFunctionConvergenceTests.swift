import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// A series or continued fraction that needs more terms than a cap written for one precision
/// allows must say so, not return what it had.
///
/// The incomplete beta and gamma capped their iteration at 200, which is enough for shapes of a
/// few dozen and not for thousands: a series for `P(a, a)` needs about `sqrt(2 a D ln 10)` terms
/// for D digits, so 466 for `a = 3000` in `Double`. The old code returned the 200-term sum, a
/// plausible probability that was wrong in the third digit. The expected values are mpmath's
/// (`Scripts/reference-fixtures/generate_decimal_solvers.py` writes them to
/// `Fixtures/decimalSolvers.json`, where the same cases are run in `RealDecimal128`); `I_{1/2}(a, a)`
/// is one half by symmetry.
@Suite("Incomplete beta and gamma: iteration caps")
struct IncompleteFunctionConvergenceTests {

	/// Relative error of `got` against `expected`.
	static func relativeError(_ got: Double, _ expected: Double) -> Double {
		let gap: Double = abs(got - expected)
		let scale: Double = abs(expected)
		return gap / scale
	}

	@Test("P(a, x) for shapes of thousands needs more than 200 terms and gets them")
	func gammaLargeShapes() {
		let cases: [(a: Double, x: Double, expected: Double)] = [
			(1000, 1000, 0.5042052441802155085037778436021187991892),
			(3000, 3000, 0.5024278898940543320092003945785276008842),
			(3000, 3300, 0.9999999453824874117129817004576074745391)
		]
		for item in cases {
			let got: Double = regularizedLowerIncompleteGamma(a: item.a, x: item.x)
			let error: Double = Self.relativeError(got, item.expected)
			#expect(error < 1e-9, "P(\(item.a), \(item.x)) = \(got), relative error \(error)")
		}
	}

	@Test("I_x(a, b) for shapes of thousands needs more than 200 terms and gets them")
	func betaLargeShapes() throws {
		let cases: [(x: Double, a: Double, b: Double, expected: Double)] = [
			(0.5, 100000, 100000, 0.5),
			(0.4, 2000, 3000, 0.5007677879455894907081214506635995725454)
		]
		for item in cases {
			let got: Double = try regularizedIncompleteBeta(x: item.x, a: item.a, b: item.b)
			let error: Double = Self.relativeError(got, item.expected)
			#expect(error < 1e-9, "I(\(item.x); \(item.a), \(item.b)) = \(got), relative error \(error)")
		}
	}

	@Test("A beta continued fraction that has not converged by its cap throws, naming the function")
	func betaThrowsWhenItCannotConverge() {
		// Three terms cannot reach 1e-16 for these shapes, so this is the cap being reached.
		var named: String?
		do {
			let value: Double = try regularizedIncompleteBeta(x: 0.3, a: 40, b: 60, iterationLimit: 3)
			Issue.record("returned \(value) instead of throwing")
		} catch BusinessMathError.calculationFailed(let operation, _, _) {
			named = operation
		} catch {
			Issue.record("threw \(error), not calculationFailed")
		}
		#expect(named == "regularizedIncompleteBeta")
	}

	@Test("With a sufficient cap the same arguments return the value the cap withheld")
	func betaConvergesWithTheDerivedCap() throws {
		let capped: Double = try regularizedIncompleteBeta(x: 0.3, a: 40, b: 60)
		let reference: Double = try regularizedIncompleteBeta(x: 0.3, a: 40, b: 60, iterationLimit: 10_000)
		#expect(capped.bitPattern == reference.bitPattern, "derived cap gave \(capped), explicit cap gave \(reference)")
	}

	@Test("A gamma series or fraction that has not converged by its cap is NaN, not a partial sum")
	func gammaIsNaNAtTheCap() {
		let series: Double = regularizedLowerIncompleteGamma(a: 50, x: 40, iterationLimit: 3)
		let fraction: Double = regularizedLowerIncompleteGamma(a: 50, x: 70, iterationLimit: 3)
		let upperSeries: Double = regularizedUpperIncompleteGamma(a: 50, x: 40, iterationLimit: 3)
		let upperFraction: Double = regularizedUpperIncompleteGamma(a: 50, x: 70, iterationLimit: 3)
		#expect(series.isNaN)
		#expect(fraction.isNaN)
		#expect(upperSeries.isNaN)
		#expect(upperFraction.isNaN)
	}

	@Test("A gamma series that cannot finish within its derived cap is NaN, not a plausible probability")
	func gammaIsNaNWhenItCannotConverge() {
		let lower: Double = regularizedLowerIncompleteGamma(a: 1e13, x: 1e13)
		let upper: Double = regularizedUpperIncompleteGamma(a: 1e13, x: 1e13)
		#expect(lower.isNaN)
		#expect(upper.isNaN)
	}
}
