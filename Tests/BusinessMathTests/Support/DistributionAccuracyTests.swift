#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// The inverse normal CDF, the non-central chi-squared and t CDFs, `hypergeometric` and `binomialPMF`
/// in `RealDecimal128` and in `Double`, against `Fixtures/decimalDistributions.json`.
///
/// The fixture (from `Scripts/reference-fixtures/generate_decimal_distributions.py`) holds mpmath's
/// value, or an exact-integer value, at 40 digits for arguments drawn by `decimal-sweep` from a fixed
/// seed and for named hard arguments. For `Double` each case carries the arguments rounded to the nearest
/// `Double` and the exact value *at those arguments*. An error here is a relative error,
/// `|got - expected| / |expected|`. The full tables are in `project/plans/DECIMAL_READINESS.md`; this is
/// the part that runs in CI.
@Suite("Distributions in RealDecimal128 and Double against a 40-digit reference")
struct DistributionAccuracyTests {

	struct Case: Decodable {
		let function: String
		let arguments: [String]
		let value: String
		/// 1 where only the absolute error is held (the non-central t's alternating region); absent where it is relative.
		let scale: String?
		let doubleArguments: [String]?
		let doubleValue: String?
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "decimalDistributions", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "decimalDistributions", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The value of `body`, or `nil` if it threw.
	static func number<T: Real>(_ body: () throws -> T) -> T? {
		switch Result(catching: body) {
		case .success(let value): return value
		case .failure: return nil
		}
	}

	/// One case evaluated in `T`; `parse` reads a numeral. `nil` when the function threw or the arguments do not parse.
	static func evaluate<T: Real>(_ function: String, _ arguments: [String], parse: (String) -> T?) -> T? {
		switch function {
		case "inverseNormal":
			guard arguments.count == 1, let p = parse(arguments[0]) else { return nil }
			return inverseNormalCDF(p: p)
		case "nonCentralChi2":
			guard arguments.count == 3, let x = parse(arguments[0]), let df = Int(arguments[1]), let lambda = parse(arguments[2])
			else { return nil }
			return number { try nonCentralChiSquaredCDF(x: x, df: df, lambda: lambda) }
		case "nonCentralT":
			guard arguments.count == 3, let t = parse(arguments[0]), let df = Int(arguments[1]), let delta = parse(arguments[2])
			else { return nil }
			return number { try nonCentralTCDF(t: t, df: df, delta: delta) }
		case "nonCentralF":
			guard arguments.count == 4, let f = parse(arguments[0]), let df1 = Int(arguments[1]), let df2 = Int(arguments[2]),
				let lambda = parse(arguments[3]) else { return nil }
			return number { try nonCentralFCDF(f: f, df1: df1, df2: df2, lambda: lambda) }
		case "hypergeometric":
			guard arguments.count == 4, let total = Int(arguments[0]), let r = Int(arguments[1]), let n = Int(arguments[2]),
				let x = Int(arguments[3]) else { return nil }
			let probability: T = hypergeometric(total: total, r: r, n: n, x: x)
			return probability
		case "binomial":
			guard arguments.count == 3, let n = Int(arguments[0]), let k = Int(arguments[1]), let p = parse(arguments[2])
			else { return nil }
			return binomialPMF(n: n, k: k, p: p)
		case "inverseBeta":
			guard arguments.count == 3, let p = parse(arguments[0]), let a = parse(arguments[1]), let b = parse(arguments[2])
			else { return nil }
			return number { try inverseRegularizedIncompleteBeta(p: p, a: a, b: b) }
		default:
			return nil
		}
	}

	// MARK: Decimal

	/// The largest relative error each function may show on the fixture, in `RealDecimal128`.
	///
	/// Each is a power of ten above the error measured on the fixture, and ``ceilingsAreNotLoose()`` fails if
	/// one is more than two decades above it. `nonCentralF` was 1e-28 (measured 1.0e-29) until 2026-12-22, when the mixture's
	/// fresh terms stopped forming `lnB(a, b)` from two log gammas of size `a ln a` at a large first shape
	/// (`logGammaDifferenceAtLargeShape(a:b:)`) and its mode weight became Loader's form: measured 3.5e-31 after. `nonCentralChi2` was
	/// 1e-28 (measured 1.4e-29) and `nonCentralT` 1e-27 (measured 5.6e-28) until 2026-12-22, when their mode weights and directly formed
	/// terms stopped being exponents of numbers of size `h ln h` (see `NonCentralChi2TLargeTests`): measured 1.45e-31 and 2.65e-32 after,
	/// identical on macOS and Linux. They were 1e-30 and 1e-31 until 2026-12-23, when both walks went to two words from two-word
	/// arguments and their window-end values became multiples of the step term: measured 6.35e-34 and 9.64e-34 after, identical on
	/// both platforms.
	///
	/// Tightened on 2026-12-25 to twice what is measured on arm64 macOS (the incomplete functions, their inverses and the
	/// non-central F walk in two words), and to one unit in the last place where the measurement is zero: `nonCentralF` from 1e-30, measured 0.
	///
	/// `hypergeometric` from 1e-26 (measured 6.35e-34, twice that) and `binomial` from 1e-27 (measured 0, one unit) on 2026-12-25,
	/// when both stopped being the exponential of log factorials; in `Double` both measure 0, from 1e-8 and 1e-9.
	static let decimalCeilings: [(function: String, relative: String)] = [
		("inverseNormal", "1e-33"), ("nonCentralChi2", "1e-32"), ("nonCentralT", "1e-32"), ("nonCentralF", "1e-33"), ("hypergeometric", "1.3e-33"), ("binomial", "1e-33")
	]

	@available(anyAppleOS 26.0, *)
	static func decimalError(_ item: Case) -> RealDecimal128? {
		let got: RealDecimal128? = evaluate(item.function, item.arguments, parse: { RealDecimal128($0) })
		guard let got, !got.isNaN, let expected = RealDecimal128(item.value), expected != 0 else { return nil }
		let gap: RealDecimal128 = got - expected
		let size: RealDecimal128 = gap < 0 ? -gap : gap
		let magnitude: RealDecimal128 = expected < 0 ? -expected : expected
		let floor: RealDecimal128 = item.scale.flatMap { RealDecimal128($0) } ?? 0
		let scale: RealDecimal128 = magnitude > floor ? magnitude : floor
		return size / scale
	}

	@available(anyAppleOS 26.0, *)
	static func decimalWorst(_ function: String, in fixture: Fixture) -> (error: RealDecimal128, failed: Int, cases: Int) {
		var worst: RealDecimal128 = 0
		var failed = 0
		var cases = 0
		for item in fixture.cases where item.function == function {
			cases += 1
			guard let error = decimalError(item) else {
				failed += 1
				continue
			}
			if error > worst { worst = error }
		}
		return (worst, failed, cases)
	}

	@Test("Every function holds its decimal ceiling on every fixture case, and none fails to return")
	@available(anyAppleOS 26.0, *)
	func decimalFunctionsHoldTheirCeilings() throws {
		let fixture = try Self.fixture()
		for ceiling in Self.decimalCeilings {
			let limit: RealDecimal128 = try #require(RealDecimal128(ceiling.relative))
			let measured = Self.decimalWorst(ceiling.function, in: fixture)
			#expect(measured.cases >= 10, "\(ceiling.function) has \(measured.cases) cases")
			#expect(measured.failed == 0, "\(ceiling.function): \(measured.failed) cases threw or returned NaN")
			#expect(measured.error <= limit, "\(ceiling.function): worst relative error \(measured.error) exceeds \(limit)")
		}
	}

	@Test("A decimal ceiling is within two decades of what is measured")
	@available(anyAppleOS 26.0, *)
	func decimalCeilingsAreNotLoose() throws {
		let fixture = try Self.fixture()
		for ceiling in Self.decimalCeilings {
			let limit: RealDecimal128 = try #require(RealDecimal128(ceiling.relative))
			let measured = Self.decimalWorst(ceiling.function, in: fixture)
			// A measured zero has no decade to be within; its ceiling is one unit in the last place.
			guard measured.error > 0 else { continue }
			let floor: RealDecimal128 = limit / 100
			#expect(measured.error >= floor, "\(ceiling.function): worst \(measured.error) is far below its ceiling \(limit)")
		}
	}

	// MARK: Double

	/// The largest relative error each function may show on the fixture, in `Double`. `nonCentralChi2` was 1e-10 (measured 7.7e-12)
	/// and `nonCentralT` 1e-9 (measured 2.7e-10 on macOS, 6.6e-10 on Linux) until 2026-12-22: measured 3.8e-15 and 2.2e-14 after, on
	/// macOS and Linux (Starscream, Swift 6.4.3) alike. They were 1e-14 and 1e-13 until 2026-12-23 (the two-word walks):
	/// measured 3.2e-16 and 3.75e-16 after, on both platforms.
	///
	/// Tightened on 2026-12-25 to twice what is measured on arm64 macOS (the incomplete functions, their inverses and the
	/// non-central F walk in two words), and to one unit in the last place where the measurement is zero: `nonCentralF` from 1e-12, measured 0; and
	/// `inverseBeta` from 1e-13, measured 1.81e-16, to four times that and not two, because the solver's density goes through
	/// the platform's `log` and `exp` and only arm64 macOS has been measured.
	static let doubleCeilings: [(function: String, relative: Double)] = [
		("inverseBeta", 8e-16), ("inverseNormal", 1e-15), ("nonCentralChi2", 1e-15), ("nonCentralT", 1e-15), ("nonCentralF", 2.3e-16), ("hypergeometric", 2.3e-16), ("binomial", 2.3e-16)
	]

	static func doubleError(_ item: Case) -> Double? {
		guard let arguments = item.doubleArguments, let text = item.doubleValue, let expected = Double(text), expected != 0
		else { return nil }
		let got: Double? = evaluate(item.function, arguments, parse: { Double($0) })
		guard let got, !got.isNaN else { return nil }
		let gap: Double = got - expected
		let floor: Double = item.scale.flatMap { Double($0) } ?? 0
		return abs(gap) / Swift.max(abs(expected), floor)
	}

	@Test("Every function holds its Double ceiling on every fixture case, and none fails to return")
	func doubleFunctionsHoldTheirCeilings() throws {
		let fixture = try Self.fixture()
		for ceiling in Self.doubleCeilings {
			var worst: Double = 0
			var failed = 0
			var cases = 0
			for item in fixture.cases where item.function == ceiling.function && item.doubleArguments != nil {
				cases += 1
				guard let error = Self.doubleError(item) else {
					failed += 1
					continue
				}
				worst = Swift.max(worst, error)
			}
			#expect(cases >= 10, "\(ceiling.function) has \(cases) Double cases")
			#expect(failed == 0, "\(ceiling.function): \(failed) cases threw or returned NaN")
			#expect(worst <= ceiling.relative, "\(ceiling.function): worst relative error \(worst) exceeds \(ceiling.relative)")
		}
	}

	@Test("A Double ceiling is within two decades of what is measured")
	func doubleCeilingsAreNotLoose() throws {
		let fixture = try Self.fixture()
		for ceiling in Self.doubleCeilings {
			var worst: Double = 0
			for item in fixture.cases where item.function == ceiling.function && item.doubleArguments != nil {
				if let error = Self.doubleError(item) { worst = Swift.max(worst, error) }
			}
			guard worst > 0 else { continue }
			let floor: Double = ceiling.relative / 100
			#expect(worst >= floor, "\(ceiling.function): worst \(worst) is far below its ceiling \(ceiling.relative)")
		}
	}
}
#endif
