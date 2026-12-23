#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// The non-central chi-squared and t cdfs at large non-centralities, against `Fixtures/nonCentralChi2TLarge.json`
/// (`Scripts/reference-fixtures/generate_noncentral_chi2_t_large.py`: mpmath's defining mixtures with its own incomplete gamma and
/// beta at 120 digits, checked at 80; every grid argument chosen and exactly a `Double`, nothing drawn; the cases of
/// `decimalDistributions.json` for these two functions recomputed, at their decimal and their `Double` arguments).
///
/// Both mixtures derive every weight from the Poisson weight at the mode and every term of a recurrence from one term formed directly,
/// so an error in either is a relative error in the answer. Both were exponents of numbers of size `h ln h`: the weight
/// `exp(m ln h - h - lnΓ(m + 1))`, the chi-squared's step `exp(a ln y - y - lnΓ(a + 1))` and the t's
/// `exp(a ln x + b ln y + lnΓ(a + b) - lnΓ(a + 1) - lnΓ(b))`. A trace that replaced one component at a time with mpmath's (2026-12-22)
/// put nearly all of the error on those two; the value at the end of the window mattered in a few decimal cases only (below). Before the change,
/// worst relative error on this fixture: chi-squared 7.7e-12 `Double` (6.6e4 units in the last place, both platforms) and 1.4e-29
/// decimal; t 2.7e-10 (macOS) and 6.6e-10 (Linux) `Double` (a step term with `b ln y` at 500,000 degrees of freedom) and 5.6e-28
/// decimal. After: see the ceilings. What is left is named there.
@Suite("Non-central chi-squared and t at large non-centralities against a 40-digit reference", .timeLimit(testHangGuard))
struct NonCentralChi2TLargeTests {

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

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "nonCentralChi2TLarge", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "nonCentralChi2TLarge", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The error of one case in `T`, relative to the value (or to `scale` where that is larger), or why there is none.
	static func error<T: Real>(_ function: String, _ arguments: [String], _ value: String, scale: String?, parse: (String) -> T?) -> Result<T, Failure> {
		guard arguments.count == 3, let first = parse(arguments[0]), let df = Int(arguments[1]), let third = parse(arguments[2]),
			let expected = parse(value)
		else { return .failure(Failure(text: "\(function) \(arguments): the case does not parse")) }
		let got: T
		do {
			if function == "nonCentralChi2" {
				got = try nonCentralChiSquaredCDF(x: first, df: df, lambda: third)
			} else {
				got = try nonCentralTCDF(t: first, df: df, delta: third)
			}
		} catch {
			return .failure(Failure(text: "\(function) \(arguments): threw \(error)"))
		}
		let gap: T = got - expected
		let floor: T = scale.flatMap(parse) ?? T.zero
		let size: T = Swift.max(abs(expected), floor)
		return .success(abs(gap) / size)
	}

	/// The largest relative error allowed in `Double`, per function: a power of ten above what was measured on 2026-12-22, macOS (arm64)
	/// and Linux (Starscream, x86_64, glibc, Swift 6.4.3). Chi-squared 7.17e-15 on both (36 units, at `(2658.1875, 100, 3000)`): the
	/// recurrences' own rounding. t 6.82e-14 on both (402 units, `(24, 50, 60)`): mostly `x = t² / (t² + nu)` held in one word, which
	/// the window's recurrence raises to powers in the thousands (mpmath at the rounded `x` agrees with the answer to 7 to 57 units on
	/// four of the six worst cases; two, `(42, 50, 60)` and `(-90, 300, -60)`, keep 260 and 300 units that were not attributed).
	static let doubleCeilings: [String: Double] = ["nonCentralChi2": 1e-14, "nonCentralT": 1e-13]

	/// The largest relative error allowed in `RealDecimal128`, per function, measured the same day, identical on both platforms.
	/// Chi-squared 1.45e-31 (1,447 units, `(1384.03…, 1157, 54.56…)`): the central incomplete gamma at a shape of 693, below the
	/// threshold of its saddle-point prefix. t 8.03e-31 (4,169 units, `(23, 3, 20)`): the central incomplete beta at `b` = 1.5 and `x`
	/// near one. Neither is the mixture's; both are the window-end value, which replacing with mpmath's removes.
	static let decimalCeilings: [String: String] = ["nonCentralChi2": "1e-30", "nonCentralT": "1e-30"]

	static func doubleWorst(_ function: String, in fixture: Fixture) -> (worst: Double, failures: [String], cases: Int) {
		let ceiling: Double = doubleCeilings[function] ?? 0
		var failures: [String] = []
		var worst: Double = 0
		var cases = 0
		for item in fixture.cases where item.function == function {
			guard let arguments = item.doubleArguments, let value = item.doubleValue else { continue }
			cases += 1
			switch error(function, arguments, value, scale: item.scale, parse: { Double($0) }) {
			case .success(let measured):
				worst = Swift.max(worst, measured)
				if !(measured <= ceiling) { failures.append("\(arguments): \(measured)") }
			case .failure(let failure):
				failures.append(failure.text)
			}
		}
		return (worst, failures, cases)
	}

	@Test("Double: every case within its ceiling of mpmath, on every platform", arguments: ["nonCentralChi2", "nonCentralT"])
	func doubleCases(function: String) throws {
		let measured = Self.doubleWorst(function, in: try Self.fixture())
		#expect(measured.cases >= 100, "\(function) has \(measured.cases) Double cases")
		#expect(measured.failures.isEmpty, "\(function): \(measured.failures)")
		#expect(measured.worst > 0, "every case exact: the fixture cannot tell a weight that moved")
	}

	@Test("Double: each ceiling is within a decade of what is measured", arguments: ["nonCentralChi2", "nonCentralT"])
	func doubleCeilingsAreMeasured(function: String) throws {
		let measured = Self.doubleWorst(function, in: try Self.fixture())
		let ceiling: Double = try #require(Self.doubleCeilings[function])
		#expect(measured.worst >= ceiling / 10, "\(function): worst \(measured.worst) is far below its ceiling \(ceiling)")
	}

	#if canImport(BusinessMathDecimal)
	@available(anyAppleOS 26.0, *)
	static func decimalWorst(_ function: String, in fixture: Fixture) throws -> (worst: RealDecimal128, failures: [String], cases: Int) {
		guard let ceiling = decimalCeilings[function].flatMap({ RealDecimal128($0) }) else {
			throw Failure(text: "\(function): no decimal ceiling")
		}
		var failures: [String] = []
		var worst: RealDecimal128 = 0
		var cases = 0
		for item in fixture.cases where item.function == function {
			cases += 1
			switch error(function, item.arguments, item.value, scale: item.scale, parse: { RealDecimal128($0) }) {
			case .success(let measured):
				if measured > worst { worst = measured }
				if !(measured <= ceiling) { failures.append("\(item.arguments): \(measured)") }
			case .failure(let failure):
				failures.append(failure.text)
			}
		}
		return (worst, failures, cases)
	}

	@Test("RealDecimal128: every case within its ceiling of mpmath", arguments: ["nonCentralChi2", "nonCentralT"])
	@available(anyAppleOS 26.0, *)
	func decimalCases(function: String) throws {
		let measured = try Self.decimalWorst(function, in: try Self.fixture())
		#expect(measured.cases >= 100, "\(function) has \(measured.cases) decimal cases")
		#expect(measured.failures.isEmpty, "\(function): \(measured.failures)")
		#expect(measured.worst > 0, "every case exact: the fixture cannot tell a weight that moved")
	}

	@Test("RealDecimal128: each ceiling is within a decade of what is measured", arguments: ["nonCentralChi2", "nonCentralT"])
	@available(anyAppleOS 26.0, *)
	func decimalCeilingsAreMeasured(function: String) throws {
		let measured = try Self.decimalWorst(function, in: try Self.fixture())
		let ceiling: RealDecimal128 = try #require(Self.decimalCeilings[function].flatMap { RealDecimal128($0) })
		let floor: RealDecimal128 = ceiling / 10
		#expect(measured.worst >= floor, "\(function): worst \(measured.worst) is far below its ceiling \(ceiling)")
	}
	#endif
}
