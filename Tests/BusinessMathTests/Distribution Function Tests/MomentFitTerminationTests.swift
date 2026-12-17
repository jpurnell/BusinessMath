//
//  MomentFitTerminationTests.swift
//  BusinessMath
//
//  `DistributionMomentFit.init` must return or throw in bounded time for every input. Moment sets are drawn from a seeded
//  `Xoshiro256StarStar` (the seed is the constant below, so a failure names a set that can be drawn again) across the
//  feasible region and its edges: near the normal, on either side of the lognormal line, and near the impossible-moments
//  boundary `kurtosis = skewness^2 + 1`. Each must fit, and the fit must reproduce the moments, or throw the documented error;
//  a set above the boundary must fit, not merely terminate (a bounded member exists for every margin above zero; see
//  `MomentFitMarginTests`).
//
//  All 72 draws run. Until 2026-12-16 the eight draws within 1e-3 of the boundary were left to `decimal-sweep moment-fit-time`
//  (22 to 57 s each in a debug build, each refused with `didNotConverge` after every start had walked to the quadrature's node
//  limit); the shape solve now starts the bounded member at its leading-order position next to the boundary and its quadrature
//  no longer costs `1/delta` nodes, so each fits in milliseconds, in both types (`time_moment_fit_unit_sets.py` runs the same
//  sets in `RealDecimal128`; `MomentFitDrawsAgreementTests` holds the tool's copy of the draws equal to these).
//

import Foundation
import Numerics
import Testing
import TestSupport  // testHangGuard
@testable import BusinessMath

@Suite("Moment fit terminates for every drawn moment set")
struct MomentFitTerminationTests {

	/// The master seed of the draws below.
	static let seed: UInt64 = 20_261_212

	/// A moment set and the band it was drawn from.
	struct Moments {
		let band: String
		let skewness: Double
		let kurtosis: Double
		/// Whether the set is far enough above the boundary that a fit is required, not just a refusal that terminates.
		let mustFit: Bool
	}

	/// A draw in `[low, high)`.
	static func drawBetween(_ generator: inout Xoshiro256StarStar, _ low: Double, _ high: Double) -> Double {
		let unit: Double = openUnitUniform(Double.self, using: &generator)
		let width: Double = high - low
		let offset: Double = unit * width
		return low + offset
	}

	/// Twelve sets in each of six bands, in a fixed order.
	static func draws() -> [Moments] {
		var generator = Xoshiro256StarStar(seed: seed)
		var out: [Moments] = []
		for _ in 0..<12 {
			let skewness: Double = drawBetween(&generator, -0.05, 0.05)
			let kurtosis: Double = drawBetween(&generator, 2.95, 3.05)
			out.append(Moments(band: "near normal", skewness: skewness, kurtosis: kurtosis, mustFit: true))
		}
		for _ in 0..<12 {
			let skewness: Double = drawBetween(&generator, 0.005, 0.8)
			let line: Double = DistributionMomentFit<Double>.lognormalLineKurtosis(skewness: skewness)
			let offset: Double = drawBetween(&generator, -1e-3, 1e-3)
			out.append(Moments(band: "around the lognormal line", skewness: skewness, kurtosis: line + offset, mustFit: true))
		}
		for _ in 0..<12 {
			let skewness: Double = drawBetween(&generator, 0.005, 0.8)
			let line: Double = DistributionMomentFit<Double>.lognormalLineKurtosis(skewness: skewness)
			// Between 1e-5 and 3e-5 on either side. Closer gaps (7e-7 and 3.5e-6, which the finite-difference Jacobian could not
			// fit) are `MomentFitMarginTests`' line sets, against an independent solve.
			let magnitude: Double = drawBetween(&generator, 1e-5, 3e-5)
			let side: Double = drawBetween(&generator, -1, 1)
			let offset: Double = side < 0 ? -magnitude : magnitude
			out.append(Moments(band: "1e-5 to 3e-5 from the lognormal line", skewness: skewness, kurtosis: line + offset, mustFit: true))
		}
		for _ in 0..<12 {
			let skewness: Double = drawBetween(&generator, -2.5, 2.5)
			let excess: Double = drawBetween(&generator, 0.5, 30)
			let boundary: Double = skewness * skewness + 1
			out.append(Moments(band: "feasible region", skewness: skewness, kurtosis: boundary + excess, mustFit: true))
		}
		for _ in 0..<12 {
			let skewness: Double = drawBetween(&generator, -2, 2)
			let exponent: Double = drawBetween(&generator, -6, -1)
			let margin: Double = Foundation.pow(10, exponent)
			let boundary: Double = skewness * skewness + 1
			out.append(Moments(band: "near the impossible-moments boundary", skewness: skewness, kurtosis: boundary + margin, mustFit: true))
		}
		for _ in 0..<12 {
			let skewness: Double = drawBetween(&generator, -2, 2)
			let shortfall: Double = drawBetween(&generator, 0, 1)
			let boundary: Double = skewness * skewness + 1
			out.append(Moments(band: "at or below the boundary", skewness: skewness, kurtosis: boundary - shortfall, mustFit: false))
		}
		return out
	}

	@Test("The draws are the same on every run", .timeLimit(testHangGuard))
	func drawsAreReproducible() {
		let first = Self.draws()
		let second = Self.draws()
		#expect(first.count == 72)
		#expect(zip(first, second).allSatisfy { $0.skewness == $1.skewness && $0.kurtosis == $1.kurtosis })
	}

	@Test("Every drawn moment set fits and reproduces its moments, or is refused with the documented error",
		  .timeLimit(testHangGuard))
	func everyDrawFitsOrIsRefused() {
		var fitted = 0
		var refused: [String: Int] = [:]
		for set in Self.draws() {
			let label = "\(set.band): skewness \(set.skewness), kurtosis \(set.kurtosis)"
			do {
				let fit = try DistributionMomentFit<Double>(mean: 1, standardDeviation: 2, skewness: set.skewness, kurtosis: set.kurtosis)
				fitted += 1
				let member = DistributionMomentFit<Double>.standardisedMoments(
					family: fit.family, gamma: fit.shape.gamma, delta: fit.shape.delta)
				let skewGap: Double = abs(member.skewness - abs(set.skewness))
				let kurtGap: Double = abs(member.kurtosis - set.kurtosis)
				if fit.family != .normal {
					#expect(skewGap < 1e-8, "\(label): the fit's skewness is \(member.skewness)")
					#expect(kurtGap < 1e-8, "\(label): the fit's kurtosis is \(member.kurtosis)")
				}
			} catch let error as MomentFitError {
				refused[String(describing: error), default: 0] += 1
				let boundary: Double = set.skewness * set.skewness + 1
				switch error {
				case .impossibleMoments:
					#expect(set.kurtosis <= boundary, "\(label): refused as impossible but kurtosis is above the boundary")
				case .didNotConverge:
					#expect(!set.mustFit, "\(label): the shape solve did not converge")
				default:
					Issue.record("\(label): unexpected error \(error)")
				}
			} catch {
				Issue.record("\(label): unexpected error \(error)")
			}
		}
		// Every set above the boundary fits (60 of 72); the 12 at or below it are refused as impossible.
		#expect(fitted == 60, "\(fitted) of 72 sets fitted; refused: \(refused)")
		#expect(refused.values.reduce(0, +) == 12, "refused: \(refused)")
	}
}
