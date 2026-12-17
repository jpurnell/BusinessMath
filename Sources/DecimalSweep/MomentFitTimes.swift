//
//  MomentFitTimes.swift
//  DecimalSweep
//
//  What the moment fit costs per moment set, in both types, and the draws of the margin fixture.
//
//  `MomentFitTerminationTests` draws 72 moment sets (six bands) and the band fixture holds eight; each is timed here per type
//  (`time_moment_fit_unit_sets.py`, one process per fit), and `moment-fit-work` and `moment-fit-trace` count the Newton
//  iterations of the shape solve, the cost that does not depend on the machine's load. The draws below are the test's
//  (`MomentFitDrawsAgreementTests` asserts they agree); `moment-fit-margins` draws the 40 sets of `momentFitMargins.json`.
//

import BusinessMath
import BusinessMathDecimal
import Foundation
import Numerics
import SwiftDeterminism

/// One moment set of the termination test and the band it was drawn from.
struct MomentFitDrawnSet: Equatable {
	let band: String
	let skewness: Double
	let kurtosis: Double
	/// Whether the set is far enough above the boundary that a fit is required, not just a refusal that terminates.
	let mustFit: Bool
}

/// The termination test's draws, and the command that times a fit.
@available(anyAppleOS 26.0, *)
enum MomentFitTimes {

	/// The master seed of the termination test.
	static let seed: UInt64 = 20_261_212

	/// A draw in `[low, high)`.
	static func drawBetween(_ generator: inout Xoshiro256StarStar, _ low: Double, _ high: Double) -> Double {
		let unit: Double = openUnitUniform(Double.self, using: &generator)
		let width: Double = high - low
		let offset: Double = unit * width
		return low + offset
	}

	/// Twelve sets in each of six bands, in the termination test's order.
	static func draws() -> [MomentFitDrawnSet] {
		var generator = Xoshiro256StarStar(seed: seed)
		var out: [MomentFitDrawnSet] = []
		for _ in 0..<12 {
			let skewness: Double = drawBetween(&generator, -0.05, 0.05)
			let kurtosis: Double = drawBetween(&generator, 2.95, 3.05)
			out.append(MomentFitDrawnSet(band: "near normal", skewness: skewness, kurtosis: kurtosis, mustFit: true))
		}
		for _ in 0..<12 {
			let skewness: Double = drawBetween(&generator, 0.005, 0.8)
			let line: Double = DistributionMomentFit<Double>.lognormalLineKurtosis(skewness: skewness)
			let offset: Double = drawBetween(&generator, -1e-3, 1e-3)
			out.append(MomentFitDrawnSet(band: "around the lognormal line", skewness: skewness, kurtosis: line + offset, mustFit: true))
		}
		for _ in 0..<12 {
			let skewness: Double = drawBetween(&generator, 0.005, 0.8)
			let line: Double = DistributionMomentFit<Double>.lognormalLineKurtosis(skewness: skewness)
			let magnitude: Double = drawBetween(&generator, 1e-5, 3e-5)
			let side: Double = drawBetween(&generator, -1, 1)
			let offset: Double = side < 0 ? -magnitude : magnitude
			out.append(MomentFitDrawnSet(band: "1e-5 to 3e-5 from the lognormal line", skewness: skewness, kurtosis: line + offset, mustFit: true))
		}
		for _ in 0..<12 {
			let skewness: Double = drawBetween(&generator, -2.5, 2.5)
			let excess: Double = drawBetween(&generator, 0.5, 30)
			let boundary: Double = skewness * skewness + 1
			out.append(MomentFitDrawnSet(band: "feasible region", skewness: skewness, kurtosis: boundary + excess, mustFit: true))
		}
		for _ in 0..<12 {
			let skewness: Double = drawBetween(&generator, -2, 2)
			let exponent: Double = drawBetween(&generator, -6, -1)
			let margin: Double = Foundation.pow(10, exponent)
			let boundary: Double = skewness * skewness + 1
			out.append(MomentFitDrawnSet(band: "near the impossible-moments boundary", skewness: skewness, kurtosis: boundary + margin, mustFit: true))
		}
		for _ in 0..<12 {
			let skewness: Double = drawBetween(&generator, -2, 2)
			let shortfall: Double = drawBetween(&generator, 0, 1)
			let boundary: Double = skewness * skewness + 1
			out.append(MomentFitDrawnSet(band: "at or below the boundary", skewness: skewness, kurtosis: boundary - shortfall, mustFit: false))
		}
		return out
	}

	/// The master seed of the margin draws.
	static let marginSeed: UInt64 = 20_261_216

	/// The decades of margin above `skewness^2 + 1`, as exponents: `1e-6` to `1e-1`.
	static let marginExponents: [Int] = [-6, -5, -4, -3, -2]

	/// How many sets are drawn in each decade.
	static let marginsPerBand: Int = 8

	/// A moment set drawn just above the impossible-moments boundary, and the band (decade of margin) it belongs to.
	struct MarginSet: Equatable {
		let band: String
		let skewness: Double
		let margin: Double
		let kurtosis: Double
	}

	/// Eight sets in each decade of margin from `1e-6` to `1e-1`, in a fixed order: skewness uniform in `[-2, 2]` and the
	/// margin's exponent uniform in the decade. `MomentFitMarginTests` reads these through `Fixtures/momentFitMargins.json`
	/// (`generate_moment_fit_margins.py` calls `moment-fit-margins`), and `MomentFitDrawsAgreementTests` holds the fixture's sets equal to
	/// these.
	static func marginDraws() -> [MarginSet] {
		var generator = Xoshiro256StarStar(seed: marginSeed)
		var out: [MarginSet] = []
		for exponent in marginExponents {
			for _ in 0..<marginsPerBand {
				let skewness: Double = drawBetween(&generator, -2, 2)
				let position: Double = drawBetween(&generator, Double(exponent), Double(exponent + 1))
				let margin: Double = Foundation.pow(10, position)
				let boundary: Double = skewness * skewness + 1
				out.append(MarginSet(band: "1e\(exponent) to 1e\(exponent + 1)", skewness: skewness, margin: margin,
									 kurtosis: boundary + margin))
			}
		}
		return out
	}

	/// The usage text of the commands.
	static let usage = """
		usage: decimal-sweep moment-fit-draws
		       decimal-sweep moment-fit-margins
		       decimal-sweep moment-fit-time <double|decimal> <must-fit 0|1> <skewness> <kurtosis>
		       decimal-sweep moment-fit-work <double|decimal> <skewness> <kurtosis>
		       decimal-sweep moment-fit-member <double|decimal> <gamma> <delta>
		       decimal-sweep moment-fit-trace <double|decimal> <skewness> <kurtosis> <gamma> <delta>
		"""

	/// `moment-fit-draws` prints the 72 draws, one per line, tab separated: index, band, must-fit, skewness, kurtosis.
	/// `moment-fit-time` fits one set, checks it as the termination test does, and prints `seconds<TAB>status` where the
	/// status is `fitted`, `refused impossibleMoments`, `refused didNotConverge`, or `VIOLATION ...`.
	static func run(_ command: String, _ arguments: [String], output: (String) -> Void) -> Int32 {
		if command == "moment-fit-draws" {
			for (index, set) in draws().enumerated() {
				output("\(index)\t\(set.band)\t\(set.mustFit ? 1 : 0)\t\(set.skewness)\t\(set.kurtosis)")
			}
			return 0
		}
		if command == "moment-fit-margins" {
			for set in marginDraws() {
				output("\(set.band)\t\(set.skewness)\t\(set.margin)\t\(set.kurtosis)")
			}
			return 0
		}
		if command == "moment-fit-work" {
			return work(arguments, output: output)
		}
		if command == "moment-fit-member" {
			return member(arguments, output: output)
		}
		if command == "moment-fit-trace" {
			return trace(arguments, output: output)
		}
		guard arguments.count == 4, arguments[0] == "double" || arguments[0] == "decimal",
			  arguments[1] == "0" || arguments[1] == "1" else {
			output(usage)
			return 2
		}
		let mustFit: Bool = arguments[1] == "1"
		let status: String
		let clock = ContinuousClock()
		let start = clock.now
		if arguments[0] == "double" {
			guard let skewness = Double(arguments[2]), let kurtosis = Double(arguments[3]) else { output(usage); return 2 }
			status = check(Double.self, skewness: skewness, kurtosis: kurtosis, mustFit: mustFit)
		} else {
			guard let skewness = RealDecimal128(arguments[2]), let kurtosis = RealDecimal128(arguments[3]) else { output(usage); return 2 }
			status = check(RealDecimal128.self, skewness: skewness, kurtosis: kurtosis, mustFit: mustFit)
		}
		let elapsed = start.duration(to: clock.now)
		let seconds: Double = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
		output("\(seconds)\t\(status)")
		return status.hasPrefix("VIOLATION") ? 1 : 0
	}

	/// `moment-fit-work <double|decimal> <skewness> <kurtosis>` prints `family<TAB>iterations<TAB>found<TAB>per-start counts<TAB>gamma<TAB>delta`: which member the set
	/// selects, the Newton iterations the shape solve spent over every start it tried, and whether any start converged. A count
	/// of iterations is the cost that does not depend on the machine's load.
	static func work(_ arguments: [String], output: (String) -> Void) -> Int32 {
		guard arguments.count == 3, arguments[0] == "double" || arguments[0] == "decimal" else { output(usage); return 2 }
		if arguments[0] == "double" {
			guard let skewness = Double(arguments[1]), let kurtosis = Double(arguments[2]) else { output(usage); return 2 }
			output(workLine(Double.self, skewness: skewness, kurtosis: kurtosis))
		} else {
			guard let skewness = RealDecimal128(arguments[1]), let kurtosis = RealDecimal128(arguments[2]) else { output(usage); return 2 }
			output(workLine(RealDecimal128.self, skewness: skewness, kurtosis: kurtosis))
		}
		return 0
	}

	/// `moment-fit-member <double|decimal> <gamma> <delta>` prints `skewness<TAB>kurtosis` of the bounded member at that shape, to full
	/// precision of the type: what `check_moment_fit_quadrature.py` compares with mpmath.
	static func member(_ arguments: [String], output: (String) -> Void) -> Int32 {
		guard arguments.count == 3, arguments[0] == "double" || arguments[0] == "decimal" else { output(usage); return 2 }
		if arguments[0] == "double" {
			guard let gamma = Double(arguments[1]), let delta = Double(arguments[2]) else { output(usage); return 2 }
			let moments = DistributionMomentFit<Double>.standardisedMoments(family: .bounded, gamma: gamma, delta: delta)
			output("\(moments.skewness)\t\(moments.kurtosis)")
		} else {
			guard let gamma = RealDecimal128(arguments[1]), let delta = RealDecimal128(arguments[2]) else { output(usage); return 2 }
			let moments = DistributionMomentFit<RealDecimal128>.standardisedMoments(family: .bounded, gamma: gamma, delta: delta)
			output("\(moments.skewness)\t\(moments.kurtosis)")
		}
		return 0
	}

	/// `moment-fit-trace <double|decimal> <skewness> <kurtosis> <gamma> <delta>` prints one Newton run from one start of the shape
	/// solve: per iteration the position, both residuals and the damping the step was accepted at.
	static func trace(_ arguments: [String], output: (String) -> Void) -> Int32 {
		guard arguments.count == 5, arguments[0] == "double" || arguments[0] == "decimal" else { output(usage); return 2 }
		if arguments[0] == "double" {
			guard let skewness = Double(arguments[1]), let kurtosis = Double(arguments[2]),
				  let gamma = Double(arguments[3]), let delta = Double(arguments[4]) else { output(usage); return 2 }
			traceRun(Double.self, skewness: skewness, kurtosis: kurtosis, gamma: gamma, delta: delta, output: output)
		} else {
			guard let skewness = RealDecimal128(arguments[1]), let kurtosis = RealDecimal128(arguments[2]),
				  let gamma = RealDecimal128(arguments[3]), let delta = RealDecimal128(arguments[4]) else { output(usage); return 2 }
			traceRun(RealDecimal128.self, skewness: skewness, kurtosis: kurtosis, gamma: gamma, delta: delta, output: output)
		}
		return 0
	}

	static func traceRun<T: Real & Sendable>(_ type: T.Type, skewness: T, kurtosis: T, gamma: T, delta: T, output: (String) -> Void) {
		let target: T = skewness < 0 ? -skewness : skewness
		let family = DistributionMomentFit<T>.selectFamily(skewness: target, kurtosis: kurtosis)
		var lines: [String] = []
		let outcome = DistributionMomentFit<T>.newtonShapeSolve(
			family: family, skewness: target, kurtosis: kurtosis, gammaStart: gamma, deltaStart: delta,
			trace: { iteration, g, logDelta, residual, damping in
				lines.append("\(iteration)\tgamma \(g)\tlogDelta \(logDelta)\tf \(residual.0) \(residual.1)\tdamping \(damping)")
			})
		for line in lines { output(line) }
		output("\(family)\titerations \(outcome.iterations)\tconverged \(outcome.shape != nil)")
	}

	static func workLine<T: Real & Sendable>(_ type: T.Type, skewness: T, kurtosis: T) -> String {
		let mirrored: Bool = skewness < 0
		let target: T = mirrored ? -skewness : skewness
		let family = DistributionMomentFit<T>.selectFamily(skewness: target, kurtosis: kurtosis)
		let solved = DistributionMomentFit<T>.solveShapeCounting(family: family, skewness: target, kurtosis: kurtosis)
		let each: String = solved.perStart.map { String($0) }.joined(separator: ",")
		let shape: String = solved.shape.map { "\($0.gamma)\t\($0.delta)" } ?? "nan\tnan"
		return "\(family)\t\(solved.iterations)\t\(solved.shape != nil)\t\(each)\t\(shape)"
	}

	/// Fits one set and applies the termination test's assertions; returns the status line.
	static func check<T: Real & Sendable>(_ type: T.Type, skewness: T, kurtosis: T, mustFit: Bool) -> String {
		let outcome = Result { try DistributionMomentFit<T>(mean: 1, standardDeviation: 2, skewness: skewness, kurtosis: kurtosis) }
		switch outcome {
		case .success(let fit):
			return verify(fit, skewness: skewness, kurtosis: kurtosis)
		case .failure(let error):
			return classify(error, skewness: skewness, kurtosis: kurtosis, mustFit: mustFit)
		}
	}

	/// `fitted`, or a violation if the fit's member does not reproduce the requested skewness and kurtosis to 1e-8.
	static func verify<T: Real & Sendable>(_ fit: DistributionMomentFit<T>, skewness: T, kurtosis: T) -> String {
		guard fit.family != .normal else { return "fitted" }
		let member = DistributionMomentFit<T>.standardisedMoments(family: fit.family, gamma: fit.shape.gamma, delta: fit.shape.delta)
		let wantedSkewness: T = skewness < 0 ? -skewness : skewness
		let skewDifference: T = member.skewness - wantedSkewness
		let skewGap: T = skewDifference < 0 ? -skewDifference : skewDifference
		let kurtDifference: T = member.kurtosis - kurtosis
		let kurtGap: T = kurtDifference < 0 ? -kurtDifference : kurtDifference
		let tolerance: T = T(1) / T(100_000_000)
		guard skewGap < tolerance else { return "VIOLATION the fit's skewness is \(member.skewness)" }
		guard kurtGap < tolerance else { return "VIOLATION the fit's kurtosis is \(member.kurtosis)" }
		return "fitted"
	}

	/// The status of a refusal: allowed only as `impossibleMoments` at or below `skewness^2 + 1`, or as `didNotConverge` where
	/// a fit is not required; any other error is a violation and is named in the status line.
	static func classify<T: Real & Sendable>(_ error: any Error, skewness: T, kurtosis: T, mustFit: Bool) -> String {
		guard let known = error as? MomentFitError else { return "VIOLATION unexpected error \(error)" }
		let boundary: T = skewness * skewness + 1
		switch known {
		case .impossibleMoments:
			return kurtosis <= boundary ? "refused impossibleMoments" : "VIOLATION refused as impossible above the boundary"
		case .didNotConverge:
			return mustFit ? "VIOLATION the shape solve did not converge" : "refused didNotConverge"
		default:
			return "VIOLATION unexpected error \(known)"
		}
	}
}
