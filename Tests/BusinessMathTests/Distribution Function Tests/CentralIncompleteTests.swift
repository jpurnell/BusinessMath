#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// The central incomplete gamma (`P` and `Q`) and incomplete beta against `Fixtures/centralIncomplete.json`
/// (`Scripts/reference-fixtures/generate_central_incomplete.py`: mpmath at 100 digits, checked at 70; shapes from 5/16 to 20,000,
/// arguments from 2^-24 to forty deviations above the mean and to thirty times the shape, every one chosen and exactly a `Double`).
///
/// Until 2026-12-24 both functions took their prefactor, `x^a e^-x / Γ(a)` or `x^a (1 - x)^b / B(a, b)`, from the exponential of a
/// logarithm: a sum of numbers of size `a ln a` below the saddle-point threshold of the type, a one-word deviance above it. On this
/// fixture that measured, in units in the last place, up to 1,071 (`P`), 6,891 (`Q`) and 741 (beta) in `Double`, and 60,767, 21,922
/// and 61,877 in `RealDecimal128`, on Linux (Starscream, Swift 6.4.3). The prefactor is now the step term of the function's own
/// recurrence, a product of two-word powers with its exponent carried apart (`incompleteGammaStepTermScaled`,
/// `incompleteBetaStepTermScaled`), and the series and continued fractions are summed in two words: at worst 1.0, 1.0 and 1.9
/// units in `Double` and 1.1, 3.0 and 5.6 in `RealDecimal128` (a unit there is a tenth of `ulpOfOne` where the result's first
/// digit is 9).
@Suite("Central incomplete gamma and beta against a 40-digit reference", .timeLimit(testHangGuard))
struct CentralIncompleteTests {

	struct Case: Decodable {
		let function: String
		let arguments: [String]
		let value: String
		/// `true` where the value is under 1e-290: compared in `RealDecimal128` only.
		let belowDouble: Bool?
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	struct Measurement<T: Real> {
		var worst: T
		var worstArguments: [String]
		var failures: [String]
		var cases: Int
	}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "centralIncomplete", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "centralIncomplete", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The function's value at a case's arguments, or `nil` where it throws or the case does not parse.
	static func value<T: Real>(_ item: Case, parse: (String) -> T?) -> T? {
		let numbers = item.arguments.compactMap(parse)
		guard numbers.count == item.arguments.count else { return nil }
		switch item.function {
		case "gammaP":
			return numbers.count == 2 ? regularizedLowerIncompleteGamma(a: numbers[0], x: numbers[1]) : nil
		case "gammaQ":
			return numbers.count == 2 ? regularizedUpperIncompleteGamma(a: numbers[0], x: numbers[1]) : nil
		case "betaI":
			guard numbers.count == 3 else { return nil }
			return try? regularizedIncompleteBeta(x: numbers[2], a: numbers[0], b: numbers[1])
		default:
			return nil
		}
	}

	static func measure<T: Real>(_ function: String, ceiling: T, skipBelowDouble: Bool, parse: (String) -> T?) throws -> Measurement<T> {
		var measurement = Measurement<T>(worst: T.zero, worstArguments: [], failures: [], cases: 0)
		for item in try fixture().cases where item.function == function {
			if skipBelowDouble, item.belowDouble == true { continue }
			measurement.cases += 1
			guard let got = value(item, parse: parse), let expected = parse(item.value) else {
				measurement.failures.append("\(item.arguments): no value")
				continue
			}
			let gap: T = got - expected
			guard !gap.isNaN else {
				measurement.failures.append("\(item.arguments): answered \(got)")
				continue
			}
			let relative: T = abs(gap) / abs(expected)
			if relative > measurement.worst {
				measurement.worst = relative
				measurement.worstArguments = item.arguments
			}
			if !(relative <= ceiling) { measurement.failures.append("\(item.arguments): \(relative)") }
		}
		return measurement
	}

	/// The largest relative error allowed in `Double`, per function: about twice what was measured on 2026-12-24 on macOS (arm64)
	/// and Linux (Starscream, x86_64), bit for bit the same on both: `P` 1.58e-16 at `(5, 5)`, `Q` 1.92e-16 at `(0.3125, 0.3125)`,
	/// beta 2.92e-16 at `(37.25, 2.75, 2^-24)`. The test fails if the worst case falls under a tenth of its ceiling.
	///
	/// Since 2026-12-25 (Stirling's remainder, the series' divisors and the fractional powers in two words) every `P` and `Q` of the
	/// fixture is the reference's own `Double`, a measured error of zero, on arm64 macOS; their ceilings are one unit in the last
	/// place, from 4e-16. A measured zero has no decade to be within, and the floor check is not made for it.
	static let doubleCeilings: [String: Double] = ["gammaP": 2.3e-16, "gammaQ": 2.3e-16, "betaI": 6e-16]

	/// The largest relative error allowed in `RealDecimal128`, per function, identical on both platforms: `P` 6.44e-34 at
	/// `(1500.25, 0.25)`, `Q` 6.20e-34 at `(0.3125, 0.875)`, beta 1.06e-33 at `(37.25, 0.5, 0.98681640625)`.
	///
	/// Since 2026-12-25 every `P` and `Q` of the fixture is the reference's own 34 digits (a measured zero); their ceilings are one
	/// unit in the last place of a value near one, from 1.3e-33.
	static let decimalCeilings: [String: String] = ["gammaP": "1e-33", "gammaQ": "1e-33", "betaI": "2e-33"]

	@Test("Double: every case within its ceiling of mpmath, on every platform", arguments: ["gammaP", "gammaQ", "betaI"])
	func doubleCases(function: String) throws {
		let ceiling: Double = try #require(Self.doubleCeilings[function])
		let measured = try Self.measure(function, ceiling: ceiling, skipBelowDouble: true, parse: { Double($0) })
		#expect(measured.cases >= 150, "\(function) has \(measured.cases) Double cases")
		#expect(measured.failures.isEmpty, "\(function): \(measured.failures)")
		guard measured.worst > 0 else { return }
		#expect(measured.worst >= ceiling / 10, "\(function): worst \(measured.worst) at \(measured.worstArguments) is far below its ceiling \(ceiling)")
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: every case within its ceiling of mpmath", arguments: ["gammaP", "gammaQ", "betaI"])
	@available(anyAppleOS 26.0, *)
	func decimalCases(function: String) throws {
		let ceiling: RealDecimal128 = try #require(Self.decimalCeilings[function].flatMap { RealDecimal128($0) })
		let measured = try Self.measure(function, ceiling: ceiling, skipBelowDouble: false, parse: { RealDecimal128($0) })
		#expect(measured.cases >= 180, "\(function) has \(measured.cases) decimal cases")
		#expect(measured.failures.isEmpty, "\(function): \(measured.failures)")
		guard measured.worst > 0 else { return }
		let floor: RealDecimal128 = ceiling / 10
		#expect(measured.worst >= floor, "\(function): worst \(measured.worst) at \(measured.worstArguments) is far below its ceiling \(ceiling)")
	}
	#endif

	/// The fixture reaches both sides of every threshold the functions had: shapes under 3, under the `Double` threshold of 32, under
	/// the decimal one of about 1,200, and above it; and arguments on both sides of where Loader's deviance has a series.
	@Test("The fixture holds the shapes and arguments it is for")
	func fixtureReachesItsRegions() throws {
		let cases = try Self.fixture().cases
		for function in ["gammaP", "gammaQ"] {
			for shape in ["0.3125", "2.75", "31.5", "693.5", "1500.25", "20000"] {
				let count = cases.filter { $0.function == function && $0.arguments[0] == shape }.count
				#expect(count >= 8, "\(count) \(function) cases at a shape of \(shape)")
			}
		}
		let beta = cases.filter { $0.function == "betaI" }
		#expect(beta.count >= 600, "\(beta.count) beta cases")
		let small = beta.filter { $0.arguments[2] == "0.000000059604644775390625" }.count
		#expect(small >= 60, "\(small) beta cases at an argument of 2^-24")
		let below = cases.filter { $0.belowDouble == true }.count
		// 45 beta, 18 `P` and 12 `Q`.
		#expect(below >= 75, "\(below) cases below Double's range")
	}
}
