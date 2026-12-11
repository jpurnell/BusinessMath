//
//  MomentFitTimes.swift
//  DecimalSweep
//
//  What the moment fit costs per moment set, and the coverage that is too slow for the unit tests.
//
//  `MomentFitTerminationTests` draws 72 moment sets (six bands) and the band fixture holds eight; the eight draws within
//  1e-3 of the impossible-moments boundary each take 22 to 57 s to be refused in a debug build, so the unit test runs
//  only those above it and this file runs them all, in a release build if the caller wants (`time_moment_fit_unit_sets.py`).
//  The draws below are the test's (`DecimalSweepMomentFitTests` asserts they agree).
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
			out.append(MomentFitDrawnSet(band: "near the impossible-moments boundary", skewness: skewness, kurtosis: boundary + margin, mustFit: false))
		}
		for _ in 0..<12 {
			let skewness: Double = drawBetween(&generator, -2, 2)
			let shortfall: Double = drawBetween(&generator, 0, 1)
			let boundary: Double = skewness * skewness + 1
			out.append(MomentFitDrawnSet(band: "at or below the boundary", skewness: skewness, kurtosis: boundary - shortfall, mustFit: false))
		}
		return out
	}

	/// The usage text of the two commands.
	static let usage = """
		usage: decimal-sweep moment-fit-draws
		       decimal-sweep moment-fit-time <double|decimal> <must-fit 0|1> <skewness> <kurtosis>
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
