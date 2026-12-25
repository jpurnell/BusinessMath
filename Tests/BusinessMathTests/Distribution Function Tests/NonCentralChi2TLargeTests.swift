#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// Reading and scoring the two fixtures of the non-central chi-squared and t cdfs, `nonCentralChi2TLarge.json` and
/// `nonCentralChi2TResiduals.json`, which share a schema and their oracles.
enum NonCentralChi2TFixture {

	struct Case: Decodable {
		let function: String
		let arguments: [String]
		let value: String
		let doubleArguments: [String]?
		let doubleValue: String?
		/// 1 where only the absolute error is held (the non-central t's alternating region); absent where it is relative.
		let scale: String?
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	struct Failure: Error {
		let text: String
	}

	/// What a fixture measures for one function in one type.
	struct Measurement<T: Real> {
		var worst: T
		var worstArguments: [String]
		var failures: [String]
		var cases: Int
	}

	static func load(_ name: String) throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: name, withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The function's value at one case's arguments in `T`, or why there is none.
	static func value<T: Real>(_ function: String, _ arguments: [String], parse: (String) -> T?) -> Result<T, Failure> {
		do {
			if function == "nonCentralF" {
				guard arguments.count == 4, let f = parse(arguments[0]), let first = Int(arguments[1]), let second = Int(arguments[2]),
					let lambda = parse(arguments[3])
				else { return .failure(Failure(text: "\(function) \(arguments): the case does not parse")) }
				return .success(try nonCentralFCDF(f: f, df1: first, df2: second, lambda: lambda))
			}
			guard arguments.count == 3, let first = parse(arguments[0]), let df = Int(arguments[1]), let third = parse(arguments[2])
			else { return .failure(Failure(text: "\(function) \(arguments): the case does not parse")) }
			if function == "nonCentralChi2" {
				return .success(try nonCentralChiSquaredCDF(x: first, df: df, lambda: third))
			}
			return .success(try nonCentralTCDF(t: first, df: df, delta: third))
		} catch {
			return .failure(Failure(text: "\(function) \(arguments): threw \(error)"))
		}
	}

	/// The error of one case in `T`, relative to the value (or to `scale` where that is larger), or why there is none. With
	/// `inUnits`, the error is instead in units in the last place of the expected value (`expected.ulp`), which is the only
	/// measure that means anything for a subnormal result.
	static func error<T: Real>(
		_ function: String, _ arguments: [String], _ value: String, scale: String?, inUnits: Bool = false, parse: (String) -> T?
	) -> Result<T, Failure> {
		guard let expected = parse(value) else { return .failure(Failure(text: "\(function) \(arguments): the value does not parse")) }
		let got: T
		switch self.value(function, arguments, parse: parse) {
		case .success(let answer): got = answer
		case .failure(let failure): return .failure(failure)
		}
		let gap: T = got - expected
		// A `nan` answer compares false with every ceiling; it is reported as what it is.
		guard !gap.isNaN else { return .failure(Failure(text: "\(function) \(arguments): answered \(got)")) }
		if inUnits { return .success(abs(gap) / expected.ulp) }
		let floor: T = scale.flatMap(parse) ?? T.zero
		let size: T = Swift.max(abs(expected), floor)
		return .success(abs(gap) / size)
	}

	/// The worst error of `function` over a fixture's cases in `T`, and every case over `ceiling`. `useDoubleHalf` reads each case's
	/// `Double` arguments and value (cases without them are skipped); otherwise its decimal ones.
	static func measure<T: Real>(
		_ function: String, in fixture: Fixture, ceiling: T, useDoubleHalf: Bool, inUnits: Bool = false, parse: (String) -> T?
	) -> Measurement<T> {
		var measurement = Measurement<T>(worst: T.zero, worstArguments: [], failures: [], cases: 0)
		for item in fixture.cases where item.function == function {
			let arguments: [String]
			let value: String
			if useDoubleHalf {
				guard let doubleArguments = item.doubleArguments, let doubleValue = item.doubleValue else { continue }
				arguments = doubleArguments
				value = doubleValue
			} else {
				arguments = item.arguments
				value = item.value
			}
			measurement.cases += 1
			switch error(function, arguments, value, scale: item.scale, inUnits: inUnits, parse: parse) {
			case .success(let measured):
				if measured > measurement.worst {
					measurement.worst = measured
					measurement.worstArguments = arguments
				}
				if !(measured <= ceiling) { measurement.failures.append("\(arguments): \(measured)") }
			case .failure(let failure):
				measurement.failures.append(failure.text)
			}
		}
		return measurement
	}
}

/// The non-central chi-squared and t cdfs at large non-centralities, against `Fixtures/nonCentralChi2TLarge.json`
/// (`Scripts/reference-fixtures/generate_noncentral_chi2_t_large.py`: mpmath's defining mixtures with its own incomplete gamma and
/// beta at 120 digits, checked at 80; every grid argument chosen and exactly a `Double`, nothing drawn; the cases of
/// `decimalDistributions.json` for these two functions recomputed, at their decimal and their `Double` arguments).
///
/// Both mixtures derive every weight from the Poisson weight at the mode and every term of a recurrence from one term formed directly,
/// so an error in either is a relative error in the answer. Two rounds of work are recorded in the ceilings:
///
/// - 2026-12-22: the mode weight and the step term were exponents of numbers of size `h ln h`. Before, worst relative error on this
///   fixture: chi-squared 7.7e-12 `Double` (6.6e4 units in the last place) and 1.4e-29 decimal; t 6.6e-10 `Double` and 5.6e-28
///   decimal. After: 7.2e-15 and 1.45e-31; 6.8e-14 and 8.0e-31.
/// - 2026-12-23: what was left was the argument of the incomplete function (`x = t² / (t² + nu)`, and the halves of 34-digit
///   decimals) held in one word and raised to the length of the window, the recurrences' own rounding, the step term's logarithm
///   where a shape is too small for Loader's form, and the window-end incomplete function's prefactor. The walks are now carried in
///   two words from two-word arguments, and the window-end value is a multiple of the step term. After: 3.46e-16 and 9.68e-34;
///   4.43e-16 and 1.30e-33.
/// - 2026-12-24: what was left was one word in the weight at the mode and in the step term (an exponential, a square root, `π`),
///   and, for `t < 0 < delta`, the series' own cancellation. Both are now two words with their exponents carried apart
///   (`ScaledWord`, `poissonWeightScaled`, `incompleteGammaStepTermScaled`, `incompleteBetaStepTermScaled`), and the alternating
///   region is an integral of positive numbers (`nonCentralTLeftTailIntegral`). After: see the ceilings.
@Suite("Non-central chi-squared and t at large non-centralities against a 40-digit reference", .timeLimit(testHangGuard))
struct NonCentralChi2TLargeTests {

	static let fixtureName = "nonCentralChi2TLarge"

	/// The largest relative error allowed in `Double`, per function: about twice what was measured on 2026-12-24, macOS (arm64)
	/// and Linux (Starscream, x86_64, glibc, Swift 6.4.3). Chi-squared 1.83e-16 (`(5100, 100, 5000)`; 1.0 unit in the last place at
	/// worst) and t 1.72e-16 (`(-15, 3, -10)`; 1.3 units at worst), bit for bit the same on both. They were 3.46e-16 (3 units) and
	/// 4.43e-16 (3.4 units) on 2026-12-23 with ceilings of 1e-15, and 7.2e-15 (36 units) and 5.2e-14 (456 units) on 2026-12-22 with
	/// ceilings of 1e-14 and 1e-13. The test fails if the worst case falls under a tenth of its ceiling.
	static let doubleCeilings: [String: Double] = ["nonCentralChi2": 4e-16, "nonCentralT": 4e-16]

	/// The largest relative error allowed in `RealDecimal128`, per function, measured the same day on Linux. Chi-squared 3.83e-34
	/// (`(3586.6875, 1, 5000)`; 1.0 unit at worst), t 4.43e-34 (`(-69, 300, -60)`; 2.0 units at worst). They were 9.68e-34 (10 units)
	/// and 1.30e-33 (11 units) on 2026-12-23 with ceilings of 3e-33, and 1.45e-31 (1,447 units) and 8.03e-31 (4,169 units) on
	/// 2026-12-22 with ceilings of 1e-30.
	static let decimalCeilings: [String: String] = ["nonCentralChi2": "8e-34", "nonCentralT": "9e-34"]

	@Test("Double: every case within its ceiling of mpmath, on every platform", arguments: ["nonCentralChi2", "nonCentralT"])
	func doubleCases(function: String) throws {
		let ceiling: Double = try #require(Self.doubleCeilings[function])
		let fixture = try NonCentralChi2TFixture.load(Self.fixtureName)
		let measured = NonCentralChi2TFixture.measure(function, in: fixture, ceiling: ceiling, useDoubleHalf: true, parse: { Double($0) })
		#expect(measured.cases >= 100, "\(function) has \(measured.cases) Double cases")
		#expect(measured.failures.isEmpty, "\(function): \(measured.failures)")
		#expect(measured.worst > 0, "every case exact: the fixture cannot tell a weight that moved")
		#expect(measured.worst >= ceiling / 10, "\(function): worst \(measured.worst) at \(measured.worstArguments) is far below its ceiling \(ceiling)")
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: every case within its ceiling of mpmath", arguments: ["nonCentralChi2", "nonCentralT"])
	@available(anyAppleOS 26.0, *)
	func decimalCases(function: String) throws {
		let ceiling: RealDecimal128 = try #require(Self.decimalCeilings[function].flatMap { RealDecimal128($0) })
		let fixture = try NonCentralChi2TFixture.load(Self.fixtureName)
		let measured = NonCentralChi2TFixture.measure(
			function, in: fixture, ceiling: ceiling, useDoubleHalf: false, parse: { RealDecimal128($0) })
		#expect(measured.cases >= 100, "\(function) has \(measured.cases) decimal cases")
		#expect(measured.failures.isEmpty, "\(function): \(measured.failures)")
		#expect(measured.worst > 0, "every case exact: the fixture cannot tell a weight that moved")
		let floor: RealDecimal128 = ceiling / 10
		#expect(measured.worst >= floor, "\(function): worst \(measured.worst) at \(measured.worstArguments) is far below its ceiling \(ceiling)")
	}
	#endif
}

/// The same two cdfs where the large-non-centrality grid does not reach, against `Fixtures/nonCentralChi2TResiduals.json`
/// (`Scripts/reference-fixtures/generate_noncentral_chi2_t_residuals.py`, the same oracles): chi-squared at small non-centralities
/// (down to ones whose half is subnormal or zero in `Double`), small `x`, 1,157 and 20,000 degrees of freedom, the far lower tail
/// and 34-digit arguments whose halves need a 35th digit; t at 1, 2, 4, 8 and 9 degrees of freedom, `|t|` of 1,000, 2^20 and 1e150,
/// non-centralities down to 1e-200, `|t|` down to 1e-160, and the far lower tail.
///
/// On the code of 2026-12-22 (`c60e2285`), on macOS and Linux alike: in `Double` the chi-squared threw at a non-centrality
/// of 5e-324 (its half is zero) and was otherwise within 6.2e-15 (29 units in the last place); the t threw at all nine cases with a
/// non-centrality of 1e-200 (`delta² / 2` underflows to zero) and was otherwise within 5.4e-14 (405 units, `(18, 9, 45)`). In
/// `RealDecimal128` the chi-squared reached 3.2e-30 (23,286 units, `(3000, 20000, 50)`, a result of 7e-4560) and the t 1.8e-30
/// (5,595 units, `(20, 1, 20)`).
@Suite("Non-central chi-squared and t beyond the large-non-centrality grid against a 40-digit reference", .timeLimit(testHangGuard))
struct NonCentralChi2TResidualsTests {

	static let fixtureName = "nonCentralChi2TResiduals"

	/// The largest relative error allowed in `Double`, per function: about twice what was measured on 2026-12-24, macOS and Linux.
	/// Chi-squared 1.57e-16 (`(21000, 20000, 1000)`; 0.9 units in the last place at worst), t 1.85e-16 (`(12.5, 1, 5)`; 1.2 units at
	/// worst), bit for bit the same on both. They were 2.93e-16 and 3.87e-16 (2.5 units each) on 2026-12-23, with ceilings of 1e-15.
	static let doubleCeilings: [String: Double] = ["nonCentralChi2": 4e-16, "nonCentralT": 4e-16]

	/// The largest relative error allowed in `RealDecimal128`, per function. Chi-squared 3.56e-34 (`(0.0625, 1, 1)`; 0.9 units at
	/// worst), t 6.98e-34 (`(45, 1, 45)`, 2.2 units). They were 6.97e-34 (7 units) and 1.01e-33 (5 units) on 2026-12-23, with
	/// ceilings of 3e-33.
	static let decimalCeilings: [String: String] = ["nonCentralChi2": "8e-34", "nonCentralT": "1.4e-33"]

	@Test("Double: every case within its ceiling of mpmath, on every platform", arguments: ["nonCentralChi2", "nonCentralT"])
	func doubleCases(function: String) throws {
		let ceiling: Double = try #require(Self.doubleCeilings[function])
		let fixture = try NonCentralChi2TFixture.load(Self.fixtureName)
		let measured = NonCentralChi2TFixture.measure(function, in: fixture, ceiling: ceiling, useDoubleHalf: true, parse: { Double($0) })
		#expect(measured.cases >= 80, "\(function) has \(measured.cases) Double cases")
		#expect(measured.failures.isEmpty, "\(function): \(measured.failures)")
		#expect(measured.worst > 0, "every case exact: the fixture cannot tell a weight that moved")
		#expect(measured.worst >= ceiling / 10, "\(function): worst \(measured.worst) at \(measured.worstArguments) is far below its ceiling \(ceiling)")
	}

	/// The fixture reaches what it says it reaches: each region named in the suite's description has a case, so a ceiling that holds
	/// is a statement about that region.
	@Test("The fixture holds the regions it is for")
	func fixtureReachesItsRegions() throws {
		let fixture = try NonCentralChi2TFixture.load(Self.fixtureName)
		let t = fixture.cases.filter { $0.function == "nonCentralT" }
		let chi2 = fixture.cases.filter { $0.function == "nonCentralChi2" }
		for nu in ["1", "2", "4", "8", "9"] {
			let count = t.filter { $0.arguments[1] == nu }.count
			#expect(count >= 20, "\(count) t cases at \(nu) degrees of freedom")
		}
		let tinyDelta = t.filter { $0.arguments[2] == "1e-200" }.count
		#expect(tinyDelta == 9, "\(tinyDelta) t cases at a non-centrality of 1e-200")
		let hugeT = t.filter { ["1048576", "-1048576", "1e150", "-1e150"].contains($0.arguments[0]) }.count
		#expect(hugeT == 14, "\(hugeT) t cases at |t| of 2^20 or 1e150")
		let alternating = t.filter { $0.scale == "1" }.count
		#expect(alternating == 3, "\(alternating) t cases held to absolute error")
		let withoutDouble = fixture.cases.filter { $0.doubleArguments == nil }.count
		#expect(withoutDouble >= 10, "\(withoutDouble) cases below Double's range")
		let longArguments = chi2.filter { $0.arguments[0].count >= 34 && $0.arguments[2].count >= 34 }.count
		#expect(longArguments == 5, "\(longArguments) chi-squared cases with 34-digit arguments")
		let largeDegrees = chi2.filter { $0.arguments[1] == "20000" }.count
		#expect(largeDegrees >= 9, "\(largeDegrees) chi-squared cases at 20,000 degrees of freedom")
		let subnormal = chi2.filter { ["1e-300", "5e-324", "1e-323"].contains($0.arguments[2]) }.count
		#expect(subnormal == 3, "\(subnormal) chi-squared cases at a subnormal half non-centrality")
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: every case within its ceiling of mpmath", arguments: ["nonCentralChi2", "nonCentralT"])
	@available(anyAppleOS 26.0, *)
	func decimalCases(function: String) throws {
		let ceiling: RealDecimal128 = try #require(Self.decimalCeilings[function].flatMap { RealDecimal128($0) })
		let fixture = try NonCentralChi2TFixture.load(Self.fixtureName)
		let measured = NonCentralChi2TFixture.measure(
			function, in: fixture, ceiling: ceiling, useDoubleHalf: false, parse: { RealDecimal128($0) })
		#expect(measured.cases >= 100, "\(function) has \(measured.cases) decimal cases")
		#expect(measured.failures.isEmpty, "\(function): \(measured.failures)")
		#expect(measured.worst > 0, "every case exact: the fixture cannot tell a weight that moved")
		let floor: RealDecimal128 = ceiling / 10
		#expect(measured.worst >= floor, "\(function): worst \(measured.worst) at \(measured.worstArguments) is far below its ceiling \(ceiling)")
	}
	#endif
}
