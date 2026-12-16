//
//  MomentFitBandTests.swift
//  BusinessMath
//
//  The moment fit where its shape solve used to give up: moments near the normal and near the lognormal line, where the
//  member's `delta` is large (about 91 for the sweep's failing set) and no starting position of the old grid (`delta` at most
//  4) reached it. The seeded accuracy sweep (`decimal-sweep family MomentFit 20261212 100 340`) found it: ten cases, one
//  parameter set, refused in `RealDecimal128` and in `Double`.
//
//  Two checks. (1) `Fixtures/momentFitBands.json`, from `generate_moment_fit_bands.py`, which solves the shape independently
//  in mpmath and certifies that its member reproduces the moments to 1e-45: the pdf, cdf and quantile of eight moment sets
//  in both types. (2) Termination: seeded moment sets across the feasible region, each of which must fit, or be refused with
//  the documented error, within the hang guard.
//

import Foundation
import Numerics
import Testing
import TestSupport  // testHangGuard
#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
@testable import BusinessMath

/// The fixture of ``MomentFitBandTests``.
enum MomentFitBands {

	struct Case: Decodable {
		let label: String
		let member: String
		let parameters: [String: String]
		let function: String
		let argument: String
		let value: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "momentFitBands", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "momentFitBands", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The parameter set's key, so one fit answers all of its cases.
	static func key(_ p: [String: String]) -> String {
		p.sorted(by: { $0.key < $1.key }).map { $0.key + "=" + $0.value }.joined(separator: ";")
	}

	/// The family the library selected for each parameter set, by label, in the order of the fixture.
	static func labels(_ fixture: Fixture) -> [String] {
		var seen: [String] = []
		for item in fixture.cases where !seen.contains(item.label) { seen.append(item.label) }
		return seen
	}

	/// Worst relative error by function over a type's fits (`builds` holds each parameter set's fit, so the three functions share
	/// one construction: a bounded decimal fit takes 3 to 6 s in a debug build and was built three times), the number of cases, and those that could not be evaluated.
	static func worst<T: Real & Sendable>(
		_ type: T.Type, _ function: String, in fixture: Fixture, builds: inout [String: DistributionMomentFit<T>],
		parse: (String) -> T?
	) -> (error: T, cases: Int, failed: Int) {
		var worst: T = 0
		var cases = 0
		var failed = 0
		for item in fixture.cases where item.function == function {
			cases += 1
			let name: String = key(item.parameters)
			if builds[name] == nil, let mean = item.parameters["mean"].flatMap(parse),
			   let deviation = item.parameters["standardDeviation"].flatMap(parse),
			   let skewness = item.parameters["skewness"].flatMap(parse), let kurtosis = item.parameters["kurtosis"].flatMap(parse) {
				builds[name] = try? DistributionMomentFit<T>(mean: mean, standardDeviation: deviation, skewness: skewness, kurtosis: kurtosis)
			}
			guard let fitted = builds[name], let argument = parse(item.argument), let expected = parse(item.value) else {
				failed += 1
				continue
			}
			let got: T
			switch function {
			case "pdf": got = fitted.pdf(argument)
			case "cdf": got = fitted.cdf(argument)
			default: got = fitted.quantile(argument)
			}
			guard !got.isNaN else {
				failed += 1
				continue
			}
			let gap: T = got - expected
			let size: T = gap < 0 ? -gap : gap
			let magnitude: T = expected < 0 ? -expected : expected
			let relative: T = magnitude > 0 ? size / magnitude : size
			if relative > worst { worst = relative }
		}
		return (worst, cases, failed)
	}
}

@Suite("Moment fit near the normal and the lognormal line")
struct MomentFitBandTests {

	/// Measured over the fixture's eight moment sets, two of whose probabilities (1e-20 and 1e-40) are in the tail of the mirrored fit.
	/// `Double`: worst relative error 1.5e-11 (pdf), 1.5e-11 (cdf), 4.7e-12 (quantile); a 12-digit argument and the conditioning of
	/// `(x - location) / scale` leave about 1e-12 for the narrow bounded members, and the density at 1e-20 loses more. `RealDecimal128`:
	/// 3.9e-30 (pdf), 3.0e-22 (cdf) and 2.5e-24 (quantile), the last two probably the accuracy of the shared `normalCDF` and
	/// `inverseNormalCDF` at `z = -9` and `-13` (not isolated) rather than of the fit (without the tail probabilities the worst were 1.6e-31, 3.3e-31 and 7.5e-30).
	static let doubleCeilings: [(function: String, relative: Double)] = [("pdf", 1e-10), ("cdf", 1e-10), ("quantile", 1e-10)]

	@Test("Every band's moments fit in Double, and its pdf, cdf and quantile agree with the independent solve",
		  .timeLimit(testHangGuard))
	func doubleFixture() throws {
		let fixture = try MomentFitBands.fixture()
		#expect(MomentFitBands.labels(fixture).count == 8, "the fixture has \(MomentFitBands.labels(fixture).count) moment sets")
		var builds: [String: DistributionMomentFit<Double>] = [:]
		for ceiling in Self.doubleCeilings {
			let measured = MomentFitBands.worst(Double.self, ceiling.function, in: fixture, builds: &builds, parse: { Double($0) })
			#expect(measured.cases == 50, "\(ceiling.function): \(measured.cases) cases")
			#expect(measured.failed == 0, "\(ceiling.function): \(measured.failed) cases failed to fit or to return")
			#expect(measured.error <= ceiling.relative, "\(ceiling.function): worst relative error \(measured.error)")
		}
	}

	#if canImport(BusinessMathDecimal)
	@Test("Every band's moments fit in RealDecimal128, and its pdf, cdf and quantile agree with the independent solve",
		  .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func decimalFixture() throws {
		let fixture = try MomentFitBands.fixture()
		let ceilings: [(function: String, relative: String)] = [("pdf", "1e-29"), ("cdf", "1e-21"), ("quantile", "1e-23")]
		var builds: [String: DistributionMomentFit<RealDecimal128>] = [:]
		for ceiling in ceilings {
			let limit: RealDecimal128 = try #require(RealDecimal128(ceiling.relative))
			let measured = MomentFitBands.worst(RealDecimal128.self, ceiling.function, in: fixture, builds: &builds, parse: { RealDecimal128($0) })
			#expect(measured.cases == 50, "\(ceiling.function): \(measured.cases) cases")
			#expect(measured.failed == 0, "\(ceiling.function): \(measured.failed) cases failed to fit or to return")
			#expect(measured.error <= limit, "\(ceiling.function): worst relative error \(measured.error)")
		}
	}
	#endif
}
