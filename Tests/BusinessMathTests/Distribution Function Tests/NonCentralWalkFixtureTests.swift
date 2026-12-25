#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// Three fixtures of 2026-12-24 for the non-central cdfs, scored by `NonCentralChi2TFixture`:
///
/// - `nonCentralFWalk.json` (`generate_noncentral_f_walk.py`): the non-central F at non-centralities from 1/2 to 5,000, degrees of
///   freedom from 1 to 600 on either side, `f` from a thirty-second of where the distribution sits to 32 times it, and five cases
///   with 34-digit arguments. The F walked in one word until this date.
/// - `nonCentralTLeftTail.json` (`generate_noncentral_t_left_tail.py`): the non-central t for `t < 0 < delta`, where the series
///   alternates, held to **relative** error. Two oracles that share nothing, the series with extra working digits and the integral
///   over the chi-squared density, agree to 40 digits on every case. Until this date the region was held to absolute error only.
/// - `nonCentralNearUnderflow.json` (`generate_noncentral_near_underflow.py`): all three cdfs where the result is within a few
///   hundred binades of the type's smallest normal number or below it, scored in units in the last place of the expected value
///   (its `ulp`), which below the smallest normal number is the spacing of the subnormals.
@Suite("Non-central F walk, t left tail and results near underflow against 40-digit references", .timeLimit(testHangGuard))
struct NonCentralWalkFixtureTests {

	/// One fixture's ceiling for one function in each type.
	struct Entry: Sendable, CustomTestStringConvertible {
		let fixture: String
		let function: String
		/// The largest error allowed in `Double`: relative, or in units in the last place where `inUnits`.
		let double: Double
		/// The same in `RealDecimal128`, as a numeral.
		let decimal: String
		let inUnits: Bool
		/// The fewest cases the fixture must hold for the function in `Double` and in decimal.
		let doubleCases: Int
		let decimalCases: Int

		var testDescription: String { "\(fixture) \(function)" }
	}

	/// About twice what was measured on 2026-12-24, macOS (arm64) and Linux (Starscream, x86_64). In `Double` the two platforms
	/// agree bit for bit except in the left tail, whose integrand takes the platform's `erfc`.
	///
	/// - F walk: 2.69e-16 at `(225.75, 1, 1, 300)` (1.9 units in the last place at worst) and 5.26e-34 at `(5001, 1, 1, 5000)` (1.7
	///   units). On the one-word walk of the day before: see `project/plans/DECIMAL_READINESS.md`.
	/// - Left tail: 3.87e-16 at `(-2, 4000, 2)` on macOS (2.0 units), 1.88e-16 on Linux (1.1 units); 6.49e-34 at `(-30, 4000, 5)`
	///   (2.5 units).
	/// - Near underflow, in units in the last place of the expected value: 0.7, 0.7 and 0.8 in `Double` (chi-squared, t, F) and
	///   0.4, 0.7 and 0.5 in `RealDecimal128`. A result that is correctly rounded is within half a unit; these are within one.
	static let entries: [Entry] = [
		Entry(fixture: "nonCentralFWalk", function: "nonCentralF", double: 6e-16, decimal: "1.1e-33", inUnits: false,
			doubleCases: 200, decimalCases: 280),
		Entry(fixture: "nonCentralTLeftTail", function: "nonCentralT", double: 8e-16, decimal: "1.3e-33", inUnits: false,
			doubleCases: 100, decimalCases: 170),
		Entry(fixture: "nonCentralNearUnderflow", function: "nonCentralChi2", double: 2, decimal: "2", inUnits: true,
			doubleCases: 13, decimalCases: 16),
		Entry(fixture: "nonCentralNearUnderflow", function: "nonCentralT", double: 2, decimal: "2", inUnits: true,
			doubleCases: 14, decimalCases: 14),
		Entry(fixture: "nonCentralNearUnderflow", function: "nonCentralF", double: 2, decimal: "2", inUnits: true,
			doubleCases: 8, decimalCases: 8)
	]

	@Test("Double: every case within its ceiling of mpmath, on every platform", arguments: entries)
	func doubleCases(entry: Entry) throws {
		let fixture = try NonCentralChi2TFixture.load(entry.fixture)
		let measured = NonCentralChi2TFixture.measure(
			entry.function, in: fixture, ceiling: entry.double, useDoubleHalf: true, inUnits: entry.inUnits, parse: { Double($0) })
		#expect(measured.cases >= entry.doubleCases, "\(entry.testDescription) has \(measured.cases) Double cases")
		#expect(measured.failures.isEmpty, "\(entry.testDescription): \(measured.failures)")
		#expect(measured.worst >= entry.double / 10, "\(entry.testDescription): worst \(measured.worst) at \(measured.worstArguments) is far below its ceiling \(entry.double)")
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: every case within its ceiling of mpmath", arguments: entries)
	@available(anyAppleOS 26.0, *)
	func decimalCases(entry: Entry) throws {
		let ceiling: RealDecimal128 = try #require(RealDecimal128(entry.decimal))
		let fixture = try NonCentralChi2TFixture.load(entry.fixture)
		let measured = NonCentralChi2TFixture.measure(
			entry.function, in: fixture, ceiling: ceiling, useDoubleHalf: false, inUnits: entry.inUnits, parse: { RealDecimal128($0) })
		#expect(measured.cases >= entry.decimalCases, "\(entry.testDescription) has \(measured.cases) decimal cases")
		#expect(measured.failures.isEmpty, "\(entry.testDescription): \(measured.failures)")
		let floor: RealDecimal128 = ceiling / 10
		#expect(measured.worst >= floor, "\(entry.testDescription): worst \(measured.worst) at \(measured.worstArguments) is far below its ceiling \(ceiling)")
	}
	#endif

	/// The left-tail fixture is the alternating region and nothing else, and reaches results `Double` cannot hold.
	@Test("The left-tail fixture is all t < 0 < delta, down to results below Double's range")
	func leftTailIsTheAlternatingRegion() throws {
		let fixture = try NonCentralChi2TFixture.load("nonCentralTLeftTail")
		let outside = fixture.cases.filter { !$0.arguments[0].hasPrefix("-") || $0.arguments[2].hasPrefix("-") }.count
		#expect(outside == 0, "\(outside) cases outside t < 0 < delta")
		let scaled = fixture.cases.filter { $0.scale != nil }.count
		#expect(scaled == 0, "\(scaled) cases held to absolute error")
		let belowDouble = fixture.cases.filter { $0.doubleArguments == nil }.count
		#expect(belowDouble >= 20, "\(belowDouble) cases below Double's range")
	}

	/// The near-underflow fixture has results on both sides of the smallest normal `Double` (2.2e-308).
	@Test("The near-underflow fixture straddles the smallest normal Double")
	func nearUnderflowStraddlesTheFloor() throws {
		let fixture = try NonCentralChi2TFixture.load("nonCentralNearUnderflow")
		let floor: Double = Double.leastNormalMagnitude
		let values = fixture.cases.compactMap { $0.doubleValue.flatMap { Double($0) } }
		let subnormal = values.filter { $0 < floor }.count
		let normal = values.filter { $0 >= floor && $0 < 1e-290 }.count
		#expect(subnormal >= 12, "\(subnormal) subnormal results")
		#expect(normal >= 12, "\(normal) results between the smallest normal Double and 1e-290")
	}
}
