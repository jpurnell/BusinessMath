#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// The incomplete beta and gamma and their inverses, and both yield-to-maturity solvers, run on
/// `RealDecimal128`.
///
/// Their stopping rules and iteration caps were written for `Double` and stopped at about 16
/// digits whatever the type. `Fixtures/decimalSolvers.json` (from
/// `Scripts/reference-fixtures/generate_decimal_solvers.py`) holds mpmath's value at 40 digits
/// for arguments drawn by `decimal-sweep` from a fixed seed. An error here is a relative
/// error, `|got - expected| / |expected|`. The full accuracy tables are in
/// `project/plans/DECIMAL_READINESS.md`; this is the part that runs in CI.
@Suite("Solvers and special functions in RealDecimal128")
struct RealDecimal128SolverTests {

	struct Case: Decodable {
		let function: String
		let arguments: [String]
		let value: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "decimalSolvers", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "decimalSolvers", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The largest relative error each function may show on the fixture.
	///
	/// Each ceiling is a power of ten above the error measured on the fixture, and
	/// ``ceilingsAreNotLoose()`` fails if one is more than two decades above it. The incomplete
	/// beta's was the loosest (1e-27) because the fixture holds two shapes of 100,000, where the log-space
	/// prefactor `x^a (1-x)^b / B(a, b)` is a quantity of 1e5 formed to 34 digits; it is now Loader's binomial
	/// form above a shape of about 1,200 (`logBetaDensityLargeShape`), measured at 1.6e-31, so its ceiling is 1e-30.
	///
	/// Tightened on 2026-12-25 to twice what is measured on arm64 macOS (the incomplete functions, their inverses and the
	/// non-central F walk in two words), and to one unit in the last place where the measurement is zero:
	/// `incompleteBeta` from 1e-30 (measured 3.97e-34), `incompleteGamma` from 1e-29 (0), `inverseBeta` from 1e-31 (1.72e-34) and
	/// `inverseGamma` from 1e-30 (2.43e-33).
	static let ceilings: [(function: String, relative: String)] = [
		("incompleteBeta", "8e-34"), ("incompleteGamma", "1e-33"),
		("inverseBeta", "3.5e-34"), ("inverseGamma", "5e-33")
	]

	/// The value of `body`, or NaN if it threw.
	@available(anyAppleOS 26.0, *)
	static func number(_ body: () throws -> RealDecimal128) -> RealDecimal128 {
		switch Result(catching: body) {
		case .success(let value): return value
		case .failure: return RealDecimal128.nan
		}
	}

	@available(anyAppleOS 26.0, *)
	static func evaluate(_ item: Case) -> RealDecimal128? {
		let values: [RealDecimal128] = item.arguments.compactMap { RealDecimal128($0) }
		guard values.count == item.arguments.count else { return nil }
		switch item.function {
		case "incompleteBeta":
			guard values.count == 3 else { return nil }
			return Self.number { try regularizedIncompleteBeta(x: values[0], a: values[1], b: values[2]) }
		case "incompleteGamma":
			guard values.count == 2 else { return nil }
			return regularizedLowerIncompleteGamma(a: values[0], x: values[1])
		case "inverseBeta":
			guard values.count == 3 else { return nil }
			return Self.number { try inverseRegularizedIncompleteBeta(p: values[0], a: values[1], b: values[2]) }
		case "inverseGamma":
			guard values.count == 2 else { return nil }
			return Self.number { try inverseRegularizedLowerIncompleteGamma(p: values[0], a: values[1]) }
		default:
			return nil
		}
	}

	/// The relative error of the case, or `nil` when the function did not return a number.
	@available(anyAppleOS 26.0, *)
	static func relativeError(_ item: Case) -> RealDecimal128? {
		guard let got = evaluate(item), !got.isNaN, let expected = RealDecimal128(item.value),
			expected != 0 else { return nil }
		let gap: RealDecimal128 = got - expected
		let size: RealDecimal128 = gap < 0 ? -gap : gap
		let scale: RealDecimal128 = expected < 0 ? -expected : expected
		return size / scale
	}

	@available(anyAppleOS 26.0, *)
	static func worst(_ function: String, in fixture: Fixture) -> (error: RealDecimal128, failed: Int, cases: Int) {
		var worst: RealDecimal128 = 0
		var failed = 0
		var cases = 0
		for item in fixture.cases where item.function == function {
			cases += 1
			guard let error = relativeError(item) else {
				failed += 1
				continue
			}
			if error > worst { worst = error }
		}
		return (worst, failed, cases)
	}

	@Test("Every function holds its ceiling on every fixture case, and none fails to return")
	@available(anyAppleOS 26.0, *)
	func functionsHoldTheirCeilings() throws {
		let fixture = try Self.fixture()
		for ceiling in Self.ceilings {
			let limit: RealDecimal128 = try #require(RealDecimal128(ceiling.relative))
			let measured = Self.worst(ceiling.function, in: fixture)
			#expect(measured.cases >= 30, "\(ceiling.function) has \(measured.cases) cases")
			#expect(measured.failed == 0, "\(ceiling.function): \(measured.failed) cases threw or returned NaN")
			#expect(measured.error <= limit, "\(ceiling.function): worst relative error \(measured.error) exceeds \(limit)")
		}
	}

	@Test("A ceiling is within two decades of what is measured")
	@available(anyAppleOS 26.0, *)
	func ceilingsAreNotLoose() throws {
		let fixture = try Self.fixture()
		for ceiling in Self.ceilings {
			let limit: RealDecimal128 = try #require(RealDecimal128(ceiling.relative))
			let measured = Self.worst(ceiling.function, in: fixture)
			guard measured.error > 0 else { continue }
			let floor: RealDecimal128 = limit / 100
			#expect(measured.error >= floor, "\(ceiling.function): worst \(measured.error) is far below its ceiling \(limit)")
		}
	}

	/// A bond priced at a known yield, and the yield asked back, in `RealDecimal128`.
	///
	/// The yield is the expected value, to within the price's own rounding (a unit in the 34th
	/// digit of the price over the duration). The bound is a power of ten above the largest
	/// relative error measured over these bonds on 2026-12-09, 4.7e-32; the old rule (a price
	/// within 1/10,000) gave about 1e-7 and, at a face value of 1e12, did not return at all.
	@Test("A bond priced at a yield returns that yield to 30 digits, whatever the face value")
	@available(anyAppleOS 26.0, *)
	func yieldRoundTrip() throws {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone.current
		let issue: Date = calendar.date(from: DateComponents(year: 2026, month: 1, day: 15)) ?? Date(timeIntervalSince1970: 0)
		let ceiling: RealDecimal128 = try #require(RealDecimal128("1e-30"))
		let cases: [(face: Int, coupon: String, yield: String, years: Int, frequency: PaymentFrequency)] = [
			(1000, "0.05", "0.0537", 10, .semiAnnual), (1_000_000_000_000, "0.05", "0.0537", 10, .semiAnnual),
			(1000, "0.031", "0.0125", 30, .quarterly), (500, "0.07", "0.21", 5, .monthly),
			(1000, "0.02", "0.0041", 2, .annual)
		]
		for item in cases {
			let maturity: Date = calendar.date(byAdding: .year, value: item.years, to: issue) ?? issue
			let coupon: RealDecimal128 = try #require(RealDecimal128(item.coupon))
			let known: RealDecimal128 = try #require(RealDecimal128(item.yield))
			let bond = Bond<RealDecimal128>(
				faceValue: RealDecimal128(item.face), couponRate: coupon, maturityDate: maturity,
				paymentFrequency: item.frequency, issueDate: issue)
			let price: RealDecimal128 = bond.price(yield: known, asOf: issue)
			let solved: RealDecimal128 = try bond.yieldToMaturity(price: price, asOf: issue)
			let gap: RealDecimal128 = solved - known
			let size: RealDecimal128 = gap < 0 ? -gap : gap
			let relative: RealDecimal128 = size / known
			#expect(relative < ceiling, "yield \(known) came back as \(solved), relative error \(relative)")
		}
	}
}
#endif
