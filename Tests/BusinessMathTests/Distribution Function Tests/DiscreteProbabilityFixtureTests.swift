#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// The discrete distributions' probabilities against `Fixtures/discrete<Family>.json`
/// (`Scripts/reference-fixtures/generate_discrete_probabilities.py`: the definitions in mpmath at 100 digits, checked at 70; every
/// probability and mean exactly a `Double`, so one value serves both types).
@Suite("Discrete probabilities against 40-digit references", .timeLimit(testHangGuard))
struct DiscreteProbabilityFixtureTests {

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

	static func fixture(_ family: String) throws -> Fixture {
		let name = "discrete" + family
		let nested: URL? = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: name, withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The function's value at a case's arguments, or `nil` where it throws, refuses its parameters or the case does not parse.
	static func value<T: Real & Sendable>(_ item: Case, parse: (String) -> T?) -> T? {
		let a = item.arguments
		func whole(_ index: Int) -> Int? { index < a.count ? Int(a[index]) : nil }
		func real(_ index: Int) -> T? { index < a.count ? parse(a[index]) : nil }
		switch item.function {
		case "binomialPMF":
			guard let n = whole(0), let k = whole(1), let p = real(2) else { return nil }
			return binomialPMF(n: n, k: k, p: p)
		case "poissonPMF":
			guard let k = whole(0), let mean = real(1) else { return nil }
			return poisson(k, µ: mean)
		case "poissonCDF":
			guard let k = whole(0), let mean = real(1) else { return nil }
			return poissonCDF(T(k), µ: mean)
		case "poissonSurvival":
			guard let k = whole(0), let mean = real(1) else { return nil }
			return try? poissonSurvival(k: k, lambda: mean)
		case "hypergeometricPMF":
			guard let total = whole(0), let successes = whole(1), let draws = whole(2), let k = whole(3) else { return nil }
			return hypergeometric(total: total, r: successes, n: draws, x: k)
		case "hypergeometricCDF":
			guard let total = whole(0), let successes = whole(1), let draws = whole(2), let k = whole(3) else { return nil }
			return DistributionHyperGeometric<T>(draws: draws, successes: successes, population: total)?.cdf(k)
		case "logarithmicPMF":
			guard let p = real(0), let k = whole(1) else { return nil }
			return DistributionLogarithmic<T>(p: p)?.pmf(k)
		case "logarithmicCDF":
			guard let p = real(0), let k = whole(1) else { return nil }
			return DistributionLogarithmic<T>(p: p)?.cdf(k)
		case "geometricPMF":
			guard let p = real(0), let k = whole(1) else { return nil }
			return DistributionGeometric<T>(p)?.pmf(k)
		case "geometricCDF":
			guard let p = real(0), let k = whole(1) else { return nil }
			return DistributionGeometric<T>(p)?.cdf(k)
		case "negativeBinomialCDF":
			guard let successes = whole(0), let p = real(1), let k = whole(2) else { return nil }
			return DistributionNegativeBinomial<T>(successes: successes, p: p)?.cdf(k)
		default:
			return nil
		}
	}

	static func measure<T: Real & Sendable>(
		family: String, function: String, ceiling: T, skipBelowDouble: Bool, parse: (String) -> T?
	) throws -> Measurement<T> {
		var measurement = Measurement<T>(worst: T.zero, worstArguments: [], failures: [], cases: 0)
		for item in try fixture(family).cases where item.function == function {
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

	/// Every function measured, with its family (the fixture's name).
	static let functions: [(family: String, function: String)] = [
		("Binomial", "binomialPMF"),
		("Poisson", "poissonPMF"), ("Poisson", "poissonCDF"), ("Poisson", "poissonSurvival"),
		("HyperGeometric", "hypergeometricPMF"), ("HyperGeometric", "hypergeometricCDF"),
		("Logarithmic", "logarithmicPMF"), ("Logarithmic", "logarithmicCDF"),
		("Geometric", "geometricPMF"), ("Geometric", "geometricCDF"),
		("NegativeBinomialCDF", "negativeBinomialCDF")
	]

	/// The largest relative error allowed, per function, in `Double` and in `RealDecimal128`: twice what was measured on arm64
	/// macOS on 2026-12-25 (the measurement is beside each). A function is listed once it is within two units in the last place.
	static let ceilings: [String: (double: Double, decimal: String)] = [
		// Every case of the three Poisson functions is the reference's own value in both types (a measured zero): one unit.
		"poissonPMF": (2.3e-16, "1e-33"),
		"poissonCDF": (2.3e-16, "1e-33"),
		"poissonSurvival": (2.3e-16, "1e-33"),
		// Double: the reference's own value at every case since `DoubleDiscrete` (it was 1.70e-16 at (150, 1, 0.25) by the step
		// term), so one unit. Decimal: 2.61e-34 at (1000, 1, 0.25).
		"binomialPMF": (2.3e-16, "5.3e-34"),
		"hypergeometricPMF": (2.3e-16, "1e-33"), // the reference's own value at every case, in both types
		"hypergeometricCDF": (4.2e-16, "5.8e-34"), // 2.07e-16 at (60, 30, 30, 1); 2.86e-34 at (60, 30, 30, 11)
		"geometricPMF": (2.3e-16, "1e-33"), // the reference's own value at every case, in both types
		"logarithmicCDF": (3.8e-16, "6.1e-34"), // 1.86e-16 at (0.9375, 3); 3.00e-34 at (0.25, 10)
		"logarithmicPMF": (4.6e-16, "1.5e-33"), // 2.27e-16 at (0.998046875, 5000); 7.10e-34 at (0.0625, 10)
		"geometricCDF": (2.6e-16, "3.1e-34"), // 1.27e-16 at (0.25, 2); 1.54e-34 at (0.40625, 2)
		"negativeBinomialCDF": (2.3e-16, "8.1e-34") // 1.13e-16 at (17, 0.40625, 3); 4.03e-34 at (17, 0.40625, 1)
	]

	/// The functions that have a ceiling, in the order of ``functions``.
	static var listed: [String] { functions.map(\.function).filter { ceilings[$0] != nil } }

	static func family(of function: String) throws -> String {
		guard let entry = functions.first(where: { $0.function == function }) else { throw FixtureMissing() }
		return entry.family
	}

	@Test("Double: every case within its ceiling of mpmath", arguments: listed)
	func doubleCases(function: String) throws {
		let ceiling: Double = try #require(Self.ceilings[function]).double
		let measured = try Self.measure(family: Self.family(of: function), function: function, ceiling: ceiling, skipBelowDouble: true, parse: { Double($0) })
		#expect(measured.cases >= 40, "\(function) has \(measured.cases) Double cases")
		#expect(measured.failures.isEmpty, "\(function): \(measured.failures.count) over \(ceiling), worst \(measured.worst) at \(measured.worstArguments)")
		guard measured.worst > 0 else { return }
		let floor: Double = ceiling / 10
		#expect(measured.worst >= floor, "\(function): worst \(measured.worst) at \(measured.worstArguments) is far below its ceiling \(ceiling)")
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: every case within its ceiling of mpmath", arguments: listed)
	@available(anyAppleOS 26.0, *)
	func decimalCases(function: String) throws {
		let text: String = try #require(Self.ceilings[function]).decimal
		let ceiling: RealDecimal128 = try #require(RealDecimal128(text))
		let measured = try Self.measure(family: Self.family(of: function), function: function, ceiling: ceiling, skipBelowDouble: false, parse: { RealDecimal128($0) })
		#expect(measured.cases >= 40, "\(function) has \(measured.cases) decimal cases")
		#expect(measured.failures.isEmpty, "\(function): \(measured.failures.count) over \(ceiling), worst \(measured.worst) at \(measured.worstArguments)")
		guard measured.worst > 0 else { return }
		let floor: RealDecimal128 = ceiling / 10
		#expect(measured.worst >= floor, "\(function): worst \(measured.worst) at \(measured.worstArguments) is far below its ceiling \(ceiling)")
	}
	#endif

	@Test("Every function of the fixtures is listed with a ceiling")
	func everyFunctionIsListed() {
		let missing = Self.functions.map(\.function).filter { Self.ceilings[$0] == nil }
		#expect(missing == [], "no ceiling yet for \(missing)")
	}
}
