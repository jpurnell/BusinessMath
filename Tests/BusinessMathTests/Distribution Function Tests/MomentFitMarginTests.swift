//
//  MomentFitMarginTests.swift
//  BusinessMath
//
//  Moments just above the impossible-moments boundary `kurtosis = skewness^2 + 1`. The last fix left these partly unfitted: the
//  termination test only asserted that a set above the boundary was fitted or refused with `didNotConverge`, and 8 of 12
//  draws within 3e-4 of it were refused. A Johnson SB member exists for every margin above zero (the boundary is its
//  `delta -> 0` limit, the two-point distribution, and its margin is about `1.06 delta` at skewness zero), so the contract
//  tested here is: **a set for which an independent solve finds a member is fitted, and that member is the one found.**
//
//  The sets are 40 draws, eight in each decade of margin from 1e-6 to 1e-1, drawn by `decimal-sweep moment-fit-margins`
//  (SwiftDeterminism's Xoshiro256StarStar) and held in `Fixtures/momentFitMargins.json`, which `generate_moment_fit_margins.py`
//  writes: for each set whether a bounded member exists, decided by an mpmath solve at 60 digits that accepts a member only if it
//  reproduces the skewness and kurtosis to 1e-40, and the member's `(gamma, delta)` to 40 digits. A set it cannot solve is
//  recorded as not feasible, and must then be refused with `didNotConverge`. `MomentFitDrawsAgreementTests` holds the fixture's
//  sets equal to the tool's draws.
//

import Foundation
import Numerics
import Testing
import TestSupport  // testHangGuard
#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
@testable import BusinessMath

/// The fixture of ``MomentFitMarginTests``.
enum MomentFitMargins {

	struct Row: Decodable {
		let band: String
		let skewness: String
		let margin: String
		let kurtosis: String
		let feasible: Bool
		let startsTried: Int
		let note: String
		let gamma: String?
		let delta: String?
	}

	/// A bounded set just below the lognormal line.
	struct LineRow: Decodable {
		let skewness: String
		let gap: String
		let kurtosis: String
		let gamma: String
		let delta: String
	}

	struct Fixture: Decodable {
		let reference: String
		let sets: [Row]
		let lineSets: [LineRow]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "momentFitMargins", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "momentFitMargins", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The bands in the order of the fixture.
	static func bands(_ fixture: Fixture) -> [String] {
		var seen: [String] = []
		for row in fixture.sets where !seen.contains(row.band) { seen.append(row.band) }
		return seen
	}

	/// How many sets of each band the independent solve found a member for, and how many the library must therefore fit.
	/// Written from the fixture on 2026-12-16; asserted as numbers so that a regenerated fixture that finds fewer members is noticed.
	static let feasibleCounts: [String: Int] = [
		"1e-6 to 1e-5": 8, "1e-5 to 1e-4": 8, "1e-4 to 1e-3": 8, "1e-3 to 1e-2": 8, "1e-2 to 1e-1": 8,
	]
}

@Suite("Moment fit just above skewness^2 + 1")
struct MomentFitMarginTests {

	@Test("The independent solve found a member for the counted sets of each band", .timeLimit(testHangGuard))
	func fixtureCounts() throws {
		let fixture = try MomentFitMargins.fixture()
		#expect(fixture.sets.count == 40)
		for band in MomentFitMargins.bands(fixture) {
			let rows = fixture.sets.filter { $0.band == band }
			#expect(rows.count == 8, "\(band): eight sets")
			let feasible: Int = rows.filter { $0.feasible }.count
			#expect(feasible == MomentFitMargins.feasibleCounts[band], "\(band): \(feasible) feasible")
		}
	}

	/// Fits one set; the fit's member must reproduce the moments and be the oracle's `(gamma, delta)`.
	static func check<T: Real & Sendable>(
		_ type: T.Type, _ row: MomentFitMargins.Row, parse: (String) -> T?, momentTolerance: T, shapeTolerance: Double
	) -> (fitted: Bool, problems: [String]) {
		var problems: [String] = []
		guard let skewness = parse(row.skewness), let kurtosis = parse(row.kurtosis) else { return (false, ["unparsable set"]) }
		let label = "\(row.band): skewness \(row.skewness), margin \(row.margin)"
		do {
			let fit = try DistributionMomentFit<T>(mean: 1, standardDeviation: 2, skewness: skewness, kurtosis: kurtosis)
			guard row.feasible else { return (true, ["\(label): fitted although no member was found"]) }
			let member = DistributionMomentFit<T>.standardisedMoments(family: fit.family, gamma: fit.shape.gamma, delta: fit.shape.delta)
			let wantedSkewness: T = skewness < 0 ? -skewness : skewness
			let skewGap: T = abs(member.skewness - wantedSkewness)
			let kurtGap: T = abs(member.kurtosis - kurtosis)
			if fit.family != .bounded { problems.append("\(label): family \(fit.family)") }
			if !(skewGap < momentTolerance) { problems.append("\(label): skewness off by \(skewGap)") }
			if !(kurtGap < momentTolerance) { problems.append("\(label): kurtosis off by \(kurtGap)") }
			if let text = row.delta, let wanted = Double(text), wanted > 0 {
				let found: Double = approximateDouble(of: fit.shape.delta)
				let relative: Double = abs(found - wanted) / wanted
				if !(relative < shapeTolerance) { problems.append("\(label): delta \(found) against \(wanted)") }
			}
			if let text = row.gamma, let wanted = Double(text) {
				let found: Double = approximateDouble(of: fit.shape.gamma)
				let gap: Double = abs(found - wanted)
				if !(gap < shapeTolerance * Swift.max(1, abs(wanted))) { problems.append("\(label): gamma \(found) against \(wanted)") }
			}
			return (true, problems)
		} catch let error as MomentFitError {
			if row.feasible { problems.append("\(label): refused with \(error) although a member exists (delta \(row.delta ?? "?"))") }
			else if error != .didNotConverge { problems.append("\(label): refused with \(error), not didNotConverge") }
			return (false, problems)
		} catch {
			return (false, ["\(label): unexpected error \(error)"])
		}
	}

	@Test("Double: every set with a member fits to it, and the fitted count of each band is the feasible count",
		  .timeLimit(testHangGuard))
	func doubleFitsEveryFeasibleSet() throws {
		let fixture = try MomentFitMargins.fixture()
		var problems: [String] = []
		var fitted: [String: Int] = [:]
		for row in fixture.sets {
			let result = Self.check(Double.self, row, parse: { Double($0) }, momentTolerance: 1e-8, shapeTolerance: 1e-5)
			if result.fitted { fitted[row.band, default: 0] += 1 }
			problems.append(contentsOf: result.problems)
		}
		#expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
		for band in MomentFitMargins.bands(fixture) {
			#expect(fitted[band, default: 0] == MomentFitMargins.feasibleCounts[band], "\(band): fitted \(fitted[band, default: 0])")
		}
	}

	#if canImport(BusinessMathDecimal)
	/// The first set of each band, which is what the unit test fits in `RealDecimal128`: a decimal fit costs about 3 s in a debug build
	/// (40 sets took 124 s), so the 40 are fitted in both types by `time_moment_fit_unit_sets.py` and the unit test takes five.
	@Test("RealDecimal128: the first set of each band fits to the member the independent solve found",
		  .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func decimalFitsEveryFeasibleSet() throws {
		let fixture = try MomentFitMargins.fixture()
		var problems: [String] = []
		var fitted: [String: Int] = [:]
		let chosen: [MomentFitMargins.Row] = MomentFitMargins.bands(fixture).compactMap { band in fixture.sets.first { $0.band == band } }
		#expect(chosen.count == 5)
		for row in chosen {
			let result = Self.check(RealDecimal128.self, row, parse: { RealDecimal128($0) }, momentTolerance: RealDecimal128("1e-20") ?? 0, shapeTolerance: 1e-5)
			if result.fitted { fitted[row.band, default: 0] += 1 }
			problems.append(contentsOf: result.problems)
		}
		#expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
		for band in MomentFitMargins.bands(fixture) {
			let wanted: Int = chosen.first { $0.band == band }?.feasible == true ? 1 : 0
			#expect(fitted[band, default: 0] == wanted, "\(band): fitted \(fitted[band, default: 0])")
		}
	}
	#endif

	// MARK: - The two bounded sets the last fix left refused, and the cause

	@Test("Bounded sets within 3.5e-6 of the lognormal line fit to the member the independent solve found", .timeLimit(testHangGuard))
	func doubleFitsSetsNextToTheLine() throws {
		let fixture = try MomentFitMargins.fixture()
		#expect(fixture.lineSets.count == 4)
		for row in fixture.lineSets {
			guard let skewness = Double(row.skewness), let kurtosis = Double(row.kurtosis),
				  let gamma = Double(row.gamma), let delta = Double(row.delta) else {
				Issue.record("unparsable line set \(row.skewness)")
				continue
			}
			let label = "skewness \(row.skewness), \(row.gap) below the line"
			let fit = try DistributionMomentFit<Double>(mean: 0, standardDeviation: 1, skewness: skewness, kurtosis: kurtosis)
			#expect(fit.family == .bounded, "\(label)")
			let gammaGap: Double = abs(fit.shape.gamma - gamma) / abs(gamma)
			let deltaGap: Double = abs(fit.shape.delta - delta) / delta
			// Measured (release and debug agree): see the comment on the ceilings in the margin test.
			#expect(gammaGap < 1e-5, "\(label): gamma \(fit.shape.gamma) against \(gamma)")
			#expect(deltaGap < 1e-5, "\(label): delta \(fit.shape.delta) against \(delta)")
		}
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: bounded sets within 3.5e-6 of the lognormal line fit to the member the independent solve found",
		  .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func decimalFitsSetsNextToTheLine() throws {
		let fixture = try MomentFitMargins.fixture()
		// The 7e-7 gap at skewness 0.75 (a decimal fit of the 0.037 set, `delta` 80, costs 25 s in a debug build; `time_moment_fit_unit_sets.py` fits all four).
		for row in fixture.lineSets.filter({ $0.skewness == "0.75" && $0.gap == "7e-7" }) {
			guard let skewness = RealDecimal128(row.skewness), let kurtosis = RealDecimal128(row.kurtosis),
				  let gamma = Double(row.gamma), let delta = Double(row.delta) else {
				Issue.record("unparsable line set \(row.skewness)")
				continue
			}
			let label = "skewness \(row.skewness), \(row.gap) below the line"
			let fit = try DistributionMomentFit<RealDecimal128>(mean: 0, standardDeviation: 1, skewness: skewness, kurtosis: kurtosis)
			#expect(fit.family == .bounded, "\(label)")
			let foundGamma: Double = approximateDouble(of: fit.shape.gamma)
			let foundDelta: Double = approximateDouble(of: fit.shape.delta)
			#expect(abs(foundGamma - gamma) / abs(gamma) < 1e-5, "\(label): gamma \(foundGamma) against \(gamma)")
			#expect(abs(foundDelta - delta) / delta < 1e-5, "\(label): delta \(foundDelta) against \(delta)")
		}
	}
	#endif

	@Test("The analytic Jacobian is the derivative of the moments, and a forward difference at the type's step is far from it next to the line",
		  .timeLimit(testHangGuard))
	func analyticJacobianIsTheDerivative() throws {
		let fixture = try MomentFitMargins.fixture()
		guard let row = fixture.lineSets.first, let gamma = Double(row.gamma), let delta = Double(row.delta) else {
			Issue.record("no line set")
			return
		}
		guard let evaluation = DistributionMomentFit<Double>.boundedEvaluation(gamma: gamma, delta: delta, derivatives: true),
			  let analytic = evaluation.jacobian else {
			Issue.record("no evaluation at the solution of the first line set")
			return
		}
		// Reference: a fourth-order central difference with a step of 1e-3 of the parameter's scale (the truncation is of order 1e-12
		// of the derivative and its rounding 1e-13), against which the analytic derivative must agree to a part in 1e6.
		func moments(_ g: Double, _ l: Double) -> (skewness: Double, kurtosis: Double) {
			let m = DistributionMomentFit<Double>.boundedMoments(gamma: g, delta: Foundation.exp(l))
			return (m.skewness, m.kurtosis)
		}
		func fourthOrder(_ at: (Double) -> (skewness: Double, kurtosis: Double), step: Double) -> (Double, Double) {
			let far0 = at(-2 * step), near0 = at(-step), near1 = at(step), far1 = at(2 * step)
			let skewness: Double = (8 * (near1.skewness - near0.skewness) - (far1.skewness - far0.skewness)) / (12 * step)
			let kurtosis: Double = (8 * (near1.kurtosis - near0.kurtosis) - (far1.kurtosis - far0.kurtosis)) / (12 * step)
			return (skewness, kurtosis)
		}
		let logDelta: Double = Foundation.log(delta)
		let gammaStep: Double = Swift.max(1, abs(gamma)) / 1_000
		let wrtGamma = fourthOrder({ moments(gamma + $0, logDelta) }, step: gammaStep)
		let wrtLog = fourthOrder({ moments(gamma, logDelta + $0) }, step: 1e-3)
		let reference: [Double] = [wrtGamma.0, wrtLog.0, wrtGamma.1, wrtLog.1]
		let given: [Double] = [analytic.0, analytic.1, analytic.2, analytic.3]
		for index in 0..<4 {
			let size: Double = Swift.max(abs(reference[index]), 1e-12)
			#expect(abs(given[index] - reference[index]) <= 1e-6 * size, "entry \(index): \(given[index]) against \(reference[index])")
		}
		// The forward difference `DistributionMomentFit` used for every member, at the step it used (the square root of epsilon):
		// its error against the same reference, relative to the derivative's size, for each entry.
		let step: Double = Double.ulpOfOne.squareRoot()
		let base = moments(gamma, logDelta)
		let forwardGamma = moments(gamma + step, logDelta)
		let forwardLog = moments(gamma, logDelta + step)
		let forward: [Double] = [(forwardGamma.skewness - base.skewness) / step, (forwardLog.skewness - base.skewness) / step,
								 (forwardGamma.kurtosis - base.kurtosis) / step, (forwardLog.kurtosis - base.kurtosis) / step]
		var forwardWorst: Double = 0
		var analyticWorst: Double = 0
		for index in 0..<4 {
			let size: Double = Swift.max(abs(reference[index]), 1e-12)
			forwardWorst = Swift.max(forwardWorst, abs(forward[index] - reference[index]) / size)
			analyticWorst = Swift.max(analyticWorst, abs(given[index] - reference[index]) / size)
		}
		// Measured at the solution of the first line set (skewness 0.037, 3.5e-6 below the line): the forward difference's worst entry is
		// off by 34 times the derivative's own size (its steps of 1.5e-8 sit in the noise of a quadrature that is exact to 1e-14), the
		// analytic one by 1.2e-7 of it, which is the reference's own error. This is why the finite-difference Newton direction could not fit these sets.
		// 2026-12-21: with the quadrature's strip and range corrected (a direct trapezoid in `z` where the substitution's strip is narrow) the
		// noise is smaller and the same forward difference is off by 0.92 of the derivative's size and not 34 times it: still no
		// derivative to steer a Newton step by.
		#expect(forwardWorst > 0.5, "forward difference error \(forwardWorst) of the derivative's size")
		#expect(analyticWorst < 1e-6, "analytic derivative error \(analyticWorst)")
	}

	@Test("The shape solve's bounds follow the type: halvings, iterations, nodes", .timeLimit(testHangGuard))
	func boundsFollowTheType() {
		// ln(1/ulpOfOne) = 36.04 for Double: ceil(log2) = 6 halvings; ceil(1.5 * 36.04) + 6 + 2 = 63 iterations.
		#expect(DistributionMomentFit<Double>.halvingLimit() == 6)
		#expect(DistributionMomentFit<Double>.iterationBound() == 63)
		// A member at the node floor `delta = ulpOfOne` is resolved with a count that does not grow like `1/delta`, and below the floor is refused.
		let floor: Double = Double.ulpOfOne
		let nodes = DistributionMomentFit<Double>.boundedQuadratureNodes(gamma: 0, delta: floor)
		let floorCount: Int = nodes?.count ?? -1
		#expect(floorCount > 1_000 && floorCount < 5_000, "nodes at the floor: \(floorCount)")
		#expect(DistributionMomentFit<Double>.boundedQuadratureNodes(gamma: 0, delta: floor / 2) == nil)
		let wide = DistributionMomentFit<Double>.boundedQuadratureNodes(gamma: 0, delta: 1)
		#expect((wide?.count ?? Int.max) < 200, "nodes at delta 1: \(wide?.count ?? -1)")
	}

	@Test("The boundary start is within a few percent of the member at margins of 1e-6 to 1e-4", .timeLimit(testHangGuard))
	func boundaryStartIsLeadingOrder() throws {
		let fixture = try MomentFitMargins.fixture()
		var worst: Double = 0
		for row in fixture.sets where ["1e-6 to 1e-5", "1e-5 to 1e-4"].contains(row.band) {
			guard let skewness = Double(row.skewness), let kurtosis = Double(row.kurtosis), let delta = Double(row.delta ?? ""),
				  let gamma = Double(row.gamma ?? "") else { continue }
			let target: Double = abs(skewness)
			guard let start = DistributionMomentFit<Double>.boundaryStart(skewness: target, kurtosis: kurtosis) else {
				Issue.record("no start for \(row.skewness)")
				continue
			}
			let deltaGap: Double = abs(start.delta - delta) / delta
			worst = Swift.max(worst, deltaGap)
			#expect(deltaGap < 0.05, "\(row.band) skewness \(row.skewness): start delta \(start.delta) against \(delta)")
			#expect(abs(start.gamma - gamma) < 0.05, "\(row.band) skewness \(row.skewness): start gamma \(start.gamma) against \(gamma)")
		}
		#expect(worst > 0, "the start should have been compared")
	}
}
