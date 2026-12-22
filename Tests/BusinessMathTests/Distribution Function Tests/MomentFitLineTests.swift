//
//  MomentFitLineTests.swift
//  BusinessMath
//
//  Moments next to the lognormal line, on both sides of it. Before 2026-12-21 `Double` refused (`didNotConverge`) 20 of the 50 sets
//  below, with a gap of 3e-9 to 1e-6 above the line (unbounded: the Newton Jacobian was a forward difference whose entries, of the
//  size of the gap, are below the rounding of a residual of 3) and skewness 5 below it (bounded: the quadrature ended at the density's
//  reach, 9.6, while the member's fourth power peaks at `4/delta` and `gamma` is 26 to 30, so the truncated moments no longer depended
//  on `gamma` and the lognormal line could not be told from the member). `RealDecimal128` fitted all of them.
//
//  The sets are `Fixtures/momentFitLine.json` from `generate_moment_fit_line.py`: skewness 0.037, 0.2, 0.75, 2 and 5 by gaps of
//  1e-5, 1e-6, 1e-7, 1e-8 and 3e-9, each above the line (Johnson SU) and below it (Johnson SB), the member an mpmath solve at 100 digits
//  certified to 1e-40.
//

import Foundation
import Numerics
import Testing
import TestSupport  // testHangGuard
#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
@testable import BusinessMath

/// The fixture of ``MomentFitLineTests``.
enum MomentFitLine {

	struct Row: Decodable {
		let skewness: String
		let gap: String
		let family: String
		let kurtosis: String
		let gamma: String
		let delta: String
	}

	struct Fixture: Decodable {
		let reference: String
		let sets: [Row]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "momentFitLine", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "momentFitLine", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	static func label(_ row: Row) -> String { "skewness \(row.skewness), \(row.gap) \(row.family == "unbounded" ? "above" : "below") the line" }
}

@Suite("Moment fit next to the lognormal line")
struct MomentFitLineTests {

	@Test("The fixture has the 50 sets, half on each side", .timeLimit(testHangGuard))
	func fixtureShape() throws {
		let fixture = try MomentFitLine.fixture()
		#expect(fixture.sets.count == 50)
		#expect(fixture.sets.filter { $0.family == "unbounded" }.count == 25)
		#expect(fixture.sets.filter { $0.family == "bounded" }.count == 25)
	}

	@Test("Double fits every set next to the line to the member the independent solve found", .timeLimit(testHangGuard))
	func doubleFitsEverySet() throws {
		let fixture = try MomentFitLine.fixture()
		var refused: [String] = []
		for row in fixture.sets {
			guard let skewness = Double(row.skewness), let kurtosis = Double(row.kurtosis),
				  let gamma = Double(row.gamma), let delta = Double(row.delta) else {
				Issue.record("unparsable set \(MomentFitLine.label(row))")
				continue
			}
			let label = MomentFitLine.label(row)
			let fit: DistributionMomentFit<Double>
			do {
				fit = try DistributionMomentFit<Double>(mean: 0, standardDeviation: 1, skewness: skewness, kurtosis: kurtosis)
			} catch {
				refused.append("\(label): \(error)")
				continue
			}
			#expect("\(fit.family)" == row.family, "\(label): family \(fit.family)")
			let gammaGap: Double = abs(fit.shape.gamma - gamma) / abs(gamma)
			let deltaGap: Double = abs(fit.shape.delta - delta) / delta
			// Measured over the 50 sets (release): the worst `gamma` is 3.9e-6 off (skewness 0.037, 3e-9 below the line: the moments'
			// own tolerance, 3.6e-12, over a slope of 1e-6 per unit of `gamma`) and the worst `delta` 2.5e-10; the bounds are 25 to 40
			// times those.
			#expect(gammaGap < 1e-4, "\(label): gamma \(fit.shape.gamma) against \(gamma)")
			#expect(deltaGap < 1e-8, "\(label): delta \(fit.shape.delta) against \(delta)")
		}
		#expect(refused.isEmpty, "\(refused.joined(separator: "\n"))")
	}

	@Test("The bounded member's Double moments at the oracle's own shape are the requested ones", .timeLimit(testHangGuard))
	func boundedMomentsAtTheOraclesShape() throws {
		let fixture = try MomentFitLine.fixture()
		var checked = 0
		for row in fixture.sets where row.family == "bounded" {
			guard let skewness = Double(row.skewness), let kurtosis = Double(row.kurtosis),
				  let gamma = Double(row.gamma), let delta = Double(row.delta) else { continue }
			let moments = DistributionMomentFit<Double>.boundedMoments(gamma: gamma, delta: delta)
			let skewGap: Double = abs(moments.skewness - skewness)
			let kurtGap: Double = abs(moments.kurtosis - kurtosis) / kurtosis
			let label = MomentFitLine.label(row)
			// The truncation of the quadrature at the density's reach was 2e-9 relative in the kurtosis at skewness 5; the rounding of the
			// moments near the line is of the order of 1e-12 (see the tolerance of the shape solve, 3.6e-12).
			#expect(skewGap < 1e-9, "\(label): skewness \(moments.skewness)")
			#expect(kurtGap < 1e-10, "\(label): kurtosis \(moments.kurtosis) against \(kurtosis)")
			checked += 1
		}
		#expect(checked == 25)
	}

	@Test("A set within the line tolerance is the lognormal, and the lognormal it returns is the one on the line", .timeLimit(testHangGuard))
	func withinTheToleranceTheLognormalIsReturned() throws {
		// Skewness 0.2, 1e-10 above the line (mpmath: the line's kurtosis there is 3.07119657172901734386902577968). `Double`'s
		// tolerance for "on the line" is 9.3e-10 in the kurtosis, so this is the lognormal, whose kurtosis is the line's: 1e-10 from the
		// request, inside the documented tolerance and no further.
		let line: Double = 3.07119657172901734386902577968
		let fit = try DistributionMomentFit<Double>(mean: 0, standardDeviation: 1, skewness: 0.2, kurtosis: 3.07119657182901734386902577968)
		#expect(fit.family == .lognormal)
		let member: Double = DistributionMomentFit<Double>.lognormalLineKurtosis(skewness: 0.2)
		#expect(abs(member - line) < 1e-14, "the line at skewness 0.2: \(member) against \(line)")
		// Twice the tolerance away is a member of the system, not the lognormal.
		let apart = try DistributionMomentFit<Double>(mean: 0, standardDeviation: 1, skewness: 0.2, kurtosis: line + 2e-9)
		#expect(apart.family == .unbounded)
	}

	@Test("The unbounded member's analytic Jacobian is the derivative of its moments", .timeLimit(testHangGuard))
	func unboundedJacobianIsTheDerivative() throws {
		let fixture = try MomentFitLine.fixture()
		// Skewness 0.2, 1e-5 above the line: far enough from it that a fourth-order central difference has the digits to compare.
		guard let row = fixture.sets.first(where: { $0.family == "unbounded" && $0.skewness == "0.2" && $0.gap == "1e-5" }),
			  let gamma = Double(row.gamma), let delta = Double(row.delta) else {
			Issue.record("no set")
			return
		}
		guard let analytic = DistributionMomentFit<Double>.unboundedJacobian(gamma: gamma, delta: delta) else {
			Issue.record("no Jacobian")
			return
		}
		func moments(_ g: Double, _ l: Double) -> (skewness: Double, kurtosis: Double) {
			let m = DistributionMomentFit<Double>.exponentialCentralMoments(family: .unbounded, gamma: g, delta: Foundation.exp(l))
			return (m.skewness, m.kurtosis)
		}
		func fourthOrder(_ at: (Double) -> (skewness: Double, kurtosis: Double), step: Double) -> (Double, Double) {
			let far0 = at(-2 * step), near0 = at(-step), near1 = at(step), far1 = at(2 * step)
			let skew: Double = (8 * (near1.skewness - near0.skewness) - (far1.skewness - far0.skewness)) / (12 * step)
			let kurt: Double = (8 * (near1.kurtosis - near0.kurtosis) - (far1.kurtosis - far0.kurtosis)) / (12 * step)
			return (skew, kurt)
		}
		let logDelta: Double = Foundation.log(delta)
		let wrtGamma = fourthOrder({ moments(gamma + $0, logDelta) }, step: Swift.max(1, abs(gamma)) / 1_000)
		let wrtLog = fourthOrder({ moments(gamma, logDelta + $0) }, step: 1e-3)
		let reference: [Double] = [wrtGamma.0, wrtLog.0, wrtGamma.1, wrtLog.1]
		let given: [Double] = [analytic.0, analytic.1, analytic.2, analytic.3]
		for index in 0..<4 {
			let size: Double = Swift.max(abs(reference[index]), 1e-12)
			#expect(abs(given[index] - reference[index]) <= 1e-6 * size, "entry \(index): \(given[index]) against \(reference[index])")
		}
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128 fits the sets next to the line to the member the independent solve found",
		  .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func decimalFitsSetsOnBothSides() throws {
		let fixture = try MomentFitLine.fixture()
		// Five sets, the cost of which is the bounded member's: in a debug build an unbounded fit is 0.1 s of CPU and a bounded one 7 to 15 s (a
		// decimal `sinh`, `cosh` and `exp` at each of 300 nodes, in 6 to 18 Newton iterations), so the other 45 sets are fitted in both
		// types by `time_moment_fit_unit_sets.py`, which now includes all 50 (any build).
		let chosen: [MomentFitLine.Row] = fixture.sets.filter {
			["0.2", "5"].contains($0.skewness) && ["1e-5", "3e-9"].contains($0.gap)
				&& ($0.family == "unbounded" || ($0.skewness == "5" && $0.gap == "1e-5"))
		}
		#expect(chosen.count == 5)
		for row in chosen {
			guard let skewness = RealDecimal128(row.skewness), let kurtosis = RealDecimal128(row.kurtosis),
				  let gamma = Double(row.gamma), let delta = Double(row.delta) else {
				Issue.record("unparsable set \(MomentFitLine.label(row))")
				continue
			}
			let label = MomentFitLine.label(row)
			let fit = try DistributionMomentFit<RealDecimal128>(mean: 0, standardDeviation: 1, skewness: skewness, kurtosis: kurtosis)
			#expect("\(fit.family)" == row.family, "\(label): family \(fit.family)")
			let foundGamma: Double = approximateDouble(of: fit.shape.gamma)
			let foundDelta: Double = approximateDouble(of: fit.shape.delta)
			#expect(abs(foundGamma - gamma) / abs(gamma) < 1e-12, "\(label): gamma \(foundGamma) against \(gamma)")
			#expect(abs(foundDelta - delta) / delta < 1e-12, "\(label): delta \(foundDelta) against \(delta)")
		}
	}
	#endif
}
