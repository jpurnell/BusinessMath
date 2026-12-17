#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// The quantiles that go through the shared inverse incomplete gamma and beta, against
/// `Fixtures/sharedInverseTails.json` (`Scripts/reference-fixtures/generate_shared_inverse_tails.py`, mpmath at 150
/// digits, each root found by bisection on its own logarithm, committed; the `Double` cases are the failing cases of the
/// seeded family sweep and cases chosen by a stated rule).
///
/// Three mechanisms, one file:
/// * Pearson V asked the gamma inverse for `1 - p`, which is exactly one for `p` below 1.1e-16 (NaN) and keeps
///   `epsilon / p` of the answer above it;
/// * Student t took `1 - x` of a root `x` near one (small real degrees of freedom) and let a root below 1e-308 underflow to
///   zero (an infinite quantile where the answer is 1e161 to 1e235);
/// * the chi-squared and the gamma quantile were NaN where the true root is below the smallest `Double`; the correctly
///   rounded answer there is zero, or a subnormal, as `exp(-800)` is.
@Suite("Quantiles through the shared inverse incomplete gamma and beta", .timeLimit(testHangGuard))
struct SharedInverseTailTests {

	struct GammaCase: Decodable {
		let note: String
		let family: String
		let precision: String
		let degreesOfFreedom: String?
		let shape: String?
		let scale: String?
		let p: String
		let quantile: String
	}

	struct Pearson5Case: Decodable {
		let note: String
		let precision: String
		let alpha: String
		let beta: String
		let p: String
		let quantile: String
	}

	struct StudentCase: Decodable {
		let note: String
		let precision: String
		let degreesOfFreedom: String
		let p: String
		let quantile: String
	}

	struct Fixture: Decodable {
		let reference: String
		let gamma: [GammaCase]
		let pearson5: [Pearson5Case]
		let studentT: [StudentCase]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "sharedInverseTails", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "sharedInverseTails", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The relative error of `got` against `expected`, or infinity when `got` is not a finite number.
	static func relativeError<T: Real>(got: T, expected: T) -> T {
		guard got.isFinite else { return T.infinity }
		let gap: T = got - expected
		let size: T = abs(gap)
		return size / abs(expected)
	}

	/// The error of a `Double` answer: relative where the expected value is a normal number; in units of the smallest
	/// subnormal where it is not (a number below the smallest normal has fewer than 53 bits, so its correctly rounded
	/// value is what is compared, and the expected value may be zero).
	static func doubleError(got: Double, expected: Double) -> Double {
		// An answer beyond the largest `Double` is infinity, correctly rounded; it is right only if the answer is.
		if expected.isInfinite { return got == expected ? 0 : Double.infinity }
		guard got.isFinite else { return Double.infinity }
		if abs(expected) < Double.leastNormalMagnitude {
			let gap: Double = abs(got - expected)
			return gap / Double.leastNonzeroMagnitude
		}
		return relativeError(got: got, expected: expected)
	}

	// MARK: - Chi-squared and gamma, below the smallest Double

	static func gammaGot(_ item: GammaCase) -> (got: Double, expected: Double)? {
		guard let p = Double(item.p), let expected = Double(item.quantile) else { return nil }
		if item.family == "chiSquared" {
			guard let text = item.degreesOfFreedom, let df = Double(text),
				let distribution = DistributionChiSquared<Double>(realDegreesOfFreedom: df) else { return nil }
			return (distribution.quantile(p), expected)
		}
		guard let shapeText = item.shape, let shape = Double(shapeText), let scaleText = item.scale,
			let scale = Double(scaleText), let distribution = DistributionGamma<Double>(shape: shape, scale: scale) else {
			return nil
		}
		return (distribution.quantile(p), expected)
	}

	@Test("Double: a chi-squared or gamma quantile below the smallest Double is the correctly rounded value, not NaN")
	func tinyRootsAreRoundedNotNaN() throws {
		let fixture = try Self.fixture()
		var checked = 0
		var underflowed = 0
		var worst: Double = 0
		var worstNote = ""
		// Measured after the fix: worst 1 unit of the smallest subnormal where the answer is subnormal or zero, 1.1e-13 relative where it is a normal number (tiny shape 0.01 at p = 1e-3, a root near 1e-300 found by the iteration). Before it every case below the smallest normal was NaN.
		let ceiling: Double = 2e-13
		for item in fixture.gamma where item.precision == "double" {
			guard let pair = Self.gammaGot(item) else {
				Issue.record("\(item.note): the case did not build a distribution")
				continue
			}
			#expect(!pair.got.isNaN, "\(item.note): NaN where the true value is \(pair.expected)")
			if abs(pair.expected) < Double.leastNormalMagnitude {
				underflowed += 1
				let units: Double = Self.doubleError(got: pair.got, expected: pair.expected)
				#expect(units <= 1, "\(item.note): \(pair.got) against \(pair.expected), \(units) units of the smallest subnormal")
			} else {
				let error: Double = Self.doubleError(got: pair.got, expected: pair.expected)
				if error > worst { worst = error; worstNote = item.note }
			}
			checked += 1
		}
		#expect(worst <= ceiling, "worst relative error \(worst) at \(worstNote)")
		#expect(checked >= 20, "\(checked) Double gamma cases")
		#expect(underflowed >= 10, "\(underflowed) cases below the smallest normal Double")
	}

	// MARK: - Pearson V

	@Test("Double: the Pearson V quantile at a small probability keeps its digits (it was NaN below 1.1e-16)")
	func pearson5DoubleLowerTail() throws {
		let fixture = try Self.fixture()
		var checked = 0
		var worst: Double = 0
		var worstNote = ""
		// Measured after the fix: worst 1.1e-15 (the median case; the tail rungs are 1e-15 or better). Before it, 12 of the 12 sweep cases were NaN and the ladder lost
		// `epsilon / p` between 1e-16 and 1e-3 (2.3e-12 at p = 1e-6, 3.9e-9 at 1e-10, 2.6e-5 at 1e-14).
		let ceiling: Double = 3e-15
				for item in fixture.pearson5 where item.precision == "double" {
			guard let alpha = Double(item.alpha), let beta = Double(item.beta), let p = Double(item.p),
				let expected = Double(item.quantile), let distribution = DistributionPearson5<Double>(alpha: alpha, beta: beta) else {
				Issue.record("\(item.note): the case did not build a distribution")
				continue
			}
			let got: Double = distribution.quantile(p)
			let error: Double = Self.doubleError(got: got, expected: expected)
			if error > worst { worst = error; worstNote = "\(item.note) p = \(item.p): \(got) against \(expected)" }
			checked += 1
		}
		#expect(worst <= ceiling, "worst relative error \(worst) at \(worstNote)")
		#expect(checked >= 40, "\(checked) Double Pearson V cases")
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: the Pearson V quantile at a small probability keeps its digits")
	@available(anyAppleOS 26.0, *)
	func pearson5DecimalLowerTail() throws {
		typealias D = RealDecimal128
		let fixture = try Self.fixture()
		var checked = 0
		var worst: D = 0
		var worstNote = ""
		// Measured after the fix: worst 9.3e-31 (alpha = 0.001, p = 0.9). Before it the ladder lost `epsilon / p`: 6 of the 27 cases were
		// above 1e-30, the worst at p = 1e-33 and below.
		let ceiling: D = try #require(D("2e-30"))
		for item in fixture.pearson5 where item.precision == "decimal" {
			let alpha = try #require(D(item.alpha)), beta = try #require(D(item.beta)), p = try #require(D(item.p))
			let expected = try #require(D(item.quantile))
			let distribution = try #require(DistributionPearson5<D>(alpha: alpha, beta: beta))
			let got: D = distribution.quantile(p)
			let error: D = Self.relativeError(got: got, expected: expected)
			if error > worst { worst = error; worstNote = "\(item.note) p = \(item.p)" }
			checked += 1
		}
		#expect(worst <= ceiling, "worst relative error \(worst) at \(worstNote)")
		#expect(checked >= 25, "\(checked) decimal Pearson V cases")
	}
	#endif

	// MARK: - Student t

	@Test("Double: the Student t quantile at small real degrees of freedom is finite where the answer is, and accurate")
	func studentTDouble() throws {
		let fixture = try Self.fixture()
		var checked = 0
		var huge = 0
		var worst: Double = 0
		var worstNote = ""
		// Measured after the fix: worst 6.9e-14 (sweep case 392, an answer of 2.6e194 from a logarithm of size 900). Before it five cases were infinite where the answer is 1e161 to 1e235
		// and the worst finite one was 1.9e-10 (nu = 0.064, p = 0.3).
		let ceiling: Double = 2e-13
		for item in fixture.studentT where item.precision == "double" {
			guard let nu = Double(item.degreesOfFreedom), let p = Double(item.p), let expected = Double(item.quantile),
				let distribution = DistributionStudentT<Double>(degreesOfFreedom: nu) else {
				Issue.record("\(item.note): the case did not build a distribution")
				continue
			}
			let got: Double = distribution.quantile(p)
			let error: Double = Self.doubleError(got: got, expected: expected)
			if abs(expected) > 1e150 { huge += 1 }
			if error > worst { worst = error; worstNote = "\(item.note) p = \(item.p): \(got) against \(expected)" }
			checked += 1
		}
		#expect(worst <= ceiling, "worst relative error \(worst) at \(worstNote)")
		#expect(checked >= 30, "\(checked) Double Student t cases")
		#expect(huge >= 5, "\(huge) cases with an answer beyond 1e150 (the five infinities of the sweep)")
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: the Student t quantile at small real degrees of freedom keeps its digits")
	@available(anyAppleOS 26.0, *)
	func studentTDecimal() throws {
		typealias D = RealDecimal128
		let fixture = try Self.fixture()
		var checked = 0
		var worst: D = 0
		var worstNote = ""
		// Measured after the fix: worst 6.5e-32 (nu = 0.064, p = 1e-6). Before it the worst was 1.1e-25 (sweep case 317, nu = 0.064).
		let ceiling: D = try #require(D("2e-31"))
		for item in fixture.studentT where item.precision == "decimal" {
			let nu = try #require(D(item.degreesOfFreedom)), p = try #require(D(item.p)), expected = try #require(D(item.quantile))
			let distribution = try #require(DistributionStudentT<D>(degreesOfFreedom: nu))
			let got: D = distribution.quantile(p)
			let error: D = Self.relativeError(got: got, expected: expected)
			if error > worst { worst = error; worstNote = "\(item.note) p = \(item.p)" }
			checked += 1
		}
		#expect(worst <= ceiling, "worst relative error \(worst) at \(worstNote)")
		#expect(checked >= 30, "\(checked) decimal Student t cases")
	}
	#endif
}
