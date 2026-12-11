//
//  MomentFitTerminationTests.swift
//  BusinessMath
//
//  `DistributionMomentFit.init` must return or throw in bounded time for every input. Moment sets are drawn from a seeded
//  `Xoshiro256StarStar` (the seed is the constant below, so a failure names a set that can be drawn again) across the
//  feasible region and its edges: near the normal, on either side of the lognormal line, and near the impossible-moments
//  boundary `kurtosis = skewness^2 + 1`. Each must fit, and the fit must reproduce the moments, or throw the documented error;
//  a set that is above the boundary by a fixed margin must fit, not merely terminate.
//
//  The test runs 64 of the 72 draws. The eight draws of the boundary band within 1e-3 of the boundary are refused with
//  `didNotConverge` only after every start has walked to the quadrature's node limit, which took 22 to 57 s each in a debug
//  build (measured alone: 300 s of the test's 304 s). They are drawn here, so the draws and their order do not move, and
//  fitted under the same assertions by `Scripts/reference-fixtures/time_moment_fit_unit_sets.py` (`decimal-sweep
//  moment-fit-time`, release or debug, `Double` and `RealDecimal128`); `MomentFitDrawsAgreementTests` holds the two draws equal.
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
			// Between 1e-5 and 3e-5 on either side. Closer than that the bounded member's shape solve can still return
			// `didNotConverge` (measured: gaps of 7e-7 and 3.5e-6 at skewness 0.75 and 0.037); the unbounded side was not seen to fail.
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
			out.append(Moments(band: "near the impossible-moments boundary", skewness: skewness, kurtosis: boundary + margin, mustFit: false))
		}
		for _ in 0..<12 {
			let skewness: Double = drawBetween(&generator, -2, 2)
			let shortfall: Double = drawBetween(&generator, 0, 1)
			let boundary: Double = skewness * skewness + 1
			out.append(Moments(band: "at or below the boundary", skewness: skewness, kurtosis: boundary - shortfall, mustFit: false))
		}
		return out
	}

	/// The margin above the boundary below which a draw costs tens of seconds in a debug build; those draws run in the tooling.
	static let slowMargin: Double = 1e-3

	/// Whether the unit test fits the set: every set except a boundary-band draw within `slowMargin` of the boundary.
	static func isAffordable(_ set: Moments) -> Bool {
		guard set.band == "near the impossible-moments boundary" else { return true }
		let boundary: Double = set.skewness * set.skewness + 1
		let margin: Double = set.kurtosis - boundary
		return margin >= slowMargin
	}

	@Test("The draws are the same on every run", .timeLimit(testHangGuard))
	func drawsAreReproducible() {
		let first = Self.draws()
		let second = Self.draws()
		#expect(first.count == 72)
		#expect(first.filter { !Self.isAffordable($0) }.count == 8, "eight draws are left to the tooling")
		#expect(zip(first, second).allSatisfy { $0.skewness == $1.skewness && $0.kurtosis == $1.kurtosis })
	}

	@Test("Every drawn moment set fits and reproduces its moments, or is refused with the documented error",
		  .timeLimit(testHangGuard))
	func everyDrawFitsOrIsRefused() {
		var fitted = 0
		var refused: [String: Int] = [:]
		for set in Self.draws().filter(Self.isAffordable) {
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
		#expect(fitted >= 48, "only \(fitted) of 64 sets fitted; refused: \(refused)")
	}
}
