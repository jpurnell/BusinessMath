//
//  File.swift
//  
//
//  Created by Justin Purnell on 3/26/22.
//

import Testing
import TestSupport  // Cross-platform math functions
import Numerics
#if canImport(OSLog)
import OSLog
#endif
@testable import BusinessMath
import Foundation

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif


@Suite("SimulationTests") struct SimulationTests {
	let logger = Logger(subsystem: "com.justinpurnell.businessMath.SimulationTests", category: #function)
	
	// RETIRED: Legacy test with rounding hacks and arbitrary tolerances.
	// Superseded by standardNormalMoments() in NormalDistributionTests_SwiftTesting
	// which uses proper 3σ bounds and larger sample size (5000 vs 1000).

	@Test("TriangularZero") func LTriangularZero() {
		let a = 0.6
		let b = 1.0
		let c = 0.7
		
		var rng = SplitMix64(seed: 0xA1)
		var testBed: [Double] = []
		for _ in stride(from: 0.0, to: 1.0, by: 0.0001) {
			testBed.append(triangularDistribution(low: a, high: b, base: c, Double.random(in: 0...1, using: &rng)))
		}
		let countUnderC = testBed.filter({$0 <= c}).count
		let roundedCount = (Double(countUnderC) / 10.0).rounded() * 10.0
		let roundedLow = Int(roundedCount * 0.975)
		let roundedHigh = Int(roundedCount * 1.025)
//		let expectedObservations = Int(((c - a) * (2 / (b - a)) * (1 / 2) * 10000).rounded())
//		logger.info("\t\t\tExpected: \(expectedObservations)\nApprox Count Under C: \(countUnderC)\n\t  Expected Range: \(Int(roundedLow)) - \(Int(roundedHigh)) \(countUnderC >= Int(roundedLow) && countUnderC <= Int(roundedHigh) ? "✅" : "❌")")
		
		//TODO: Should be sliced, with the highest count as base
		
		#expect(countUnderC > roundedLow)
		#expect(countUnderC < roundedHigh)
    }
    
    @Test("UniformDistribution") func LUniformDistribution() {
        let resultZero = distributionUniform(min: 0, max: 0)
        #expect(resultZero == 0)
        let resultOne = distributionUniform(min: 1, max: 1)
        #expect(resultOne == 1)
        let min = 2.0
        let max = 40.0
        let result = distributionUniform(min: min, max: max)
        #expect(result <= max, "Value must be below \(max)")
        #expect(result >= min)
    }

	@Test("DistributionRayleighFunction") func LDistributionRayleighFunction() {
		// Test the function variant
		// The parameter is the scale parameter σ, not the distribution mean
		// The actual mean of a Rayleigh(σ) distribution is σ × sqrt(π/2) ≈ 1.253σ
		let sigma = 5.0
		// Seeded. `distributionRayleigh`'s `seed:` is the uniform that sets the radius,
		// not an RNG seed, so a constant would return one repeated variate; the draws come
		// from a locally seeded stream. `result >= 0` holds for every draw — this is
		// reproducibility hygiene. The empirical-mean bound below is the statistical one:
		// Rayleigh(5) has mean 6.2666 and stdDev 3.2757, so over 1,000 draws the standard
		// error is 0.1036 and the ±20% tolerance (±1.253) is 12.1 standard errors.
		var rng = SplitMix64(seed: 0xAA_1E_16_04)
		let result: Double = distributionRayleigh(scale: sigma, quantileAt: Double.random(in: 0.0..<1.0, using: &rng))

		// Rayleigh distribution should produce non-negative values
		#expect(result >= 0.0, "Rayleigh values must be non-negative")

		// Test multiple samples to ensure reasonable distribution
		var samples: [Double] = []
		for _ in 0..<1000 {
			let sample: Double = distributionRayleigh(scale: sigma, quantileAt: Double.random(in: 0.0..<1.0, using: &rng))
			samples.append(sample)
			#expect(sample >= 0.0)
		}

		// Verify all samples are non-negative and within a reasonable range
		let empiricalMean = samples.reduce(0, +) / Double(samples.count)
		// For Rayleigh, mean ≈ 1.253σ, so for σ=5, expect mean ≈ 6.265
		let expectedMean = sigma * 1.253
		let tolerance = expectedMean * 0.20  // Allow 20% deviation due to sampling variance
		#expect(empiricalMean > expectedMean - tolerance)
		#expect(empiricalMean < expectedMean + tolerance)
	}

	@Test("DistributionRayleighStruct") func LDistributionRayleighStruct() {
		// Test the struct variant using seeded function for determinism
		let sigma = 10.0

		// Test with seeded function variant
		let result1: Double = distributionRayleigh(scale: sigma, quantileAt: 0.42)
		#expect(result1 >= 0.0)

		// Test with different seed
		let result2: Double = distributionRayleigh(scale: sigma, quantileAt: 0.73)
		#expect(result2 >= 0.0)

		// Verify multiple samples have reasonable distribution using seeded function
		var samples: [Double] = []
		for i in 0..<1000 {
			let seed = Double(i + 1) / 1001.0
			samples.append(distributionRayleigh(scale: sigma, quantileAt: seed))
		}

		let empiricalMean = samples.reduce(0, +) / Double(samples.count)
		// For Rayleigh, mean ≈ 1.253σ
		let expectedMean = sigma * 1.253
		let tolerance = expectedMean * 0.20
		#expect(empiricalMean > expectedMean - tolerance)
		#expect(empiricalMean < expectedMean + tolerance)
	}

	@Test("DistributionRayleighSmallScale") func LDistributionRayleighSmallScale() {
		// Test with small scale value
		let scale = 0.5
		let distribution = DistributionRayleigh(scale: scale)
		var generator = SplitMix64(seed: 0x7A11_0005)

		var samples: [Double] = []
		for _ in 0..<500 {
			let sample = distribution.next(using: &generator)
			samples.append(sample)
			#expect(sample >= 0.0)
		}

		// All samples should be non-negative
		#expect(samples.filter({ $0 >= 0 }).count == 500)
	}
}

// Helpers
private func mean(_ xs: [Double]) -> Double {
	guard !xs.isEmpty else { return .nan }
	return xs.reduce(0, +) / Double(xs.count)
}

private func stdDev(_ xs: [Double]) -> Double {
	let m = mean(xs)
	let v = xs.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(xs.count - 1)
	return sqrt(v)
}

@Suite("Normal distribution")
struct NormalDistributionTests_SwiftTesting {

	@Test("Standard normal moments within reasonable tolerance")
	func standardNormalMoments() {
		// Seeded. The bound below is 3 sigma, which fails by chance about one run in 370
		// — arithmetic, not bad luck, and it duly failed after enough runs today. The free
		// `distributionNormal(mean:stdDev:)` takes no seed; `DistributionNormal` conforms
		// to `SeedableDistribution`, so the same law is available reproducibly.
		let n = 5_000
		var rng = SplitMix64(seed: 0x51A1_0001)
		let normal = DistributionNormal(0, 1)
		var xs = [Double]()
		xs.reserveCapacity(n)
		for _ in 0..<n {
			xs.append(normal.next(using: &rng))
		}
		let m = mean(xs)
		let s = stdDev(xs)

		// For mean: 3σ bound ≈ 3 / sqrt(n)
		let meanTol = 3.0 / sqrt(Double(n)) // ~0.042
		#expect(abs(m - 0.0) <= meanTol)

		// For std dev: accept ±10% to avoid flakiness without a seed
		#expect(abs(s - 1.0) <= 0.10)
	}

	@Test("Non-standard normal parameters honored")
	func shiftedScaledNormal() {
		let n = 5_000
		let mu = 2.5
		let sd = 3.0
		// Seeded, for the same reason as `standardNormalMoments` above.
		var rng = SplitMix64(seed: 0x51A1_0002)
		let normal = DistributionNormal(mu, sd)
		var xs = [Double]()
		for _ in 0..<n {
			xs.append(normal.next(using: &rng))
		}
		let m = mean(xs)
		let s = stdDev(xs)

		let meanTol = 3.0 * sd / sqrt(Double(n)) // 3σ bound on mean
		#expect(abs(m - mu) <= meanTol)

		// sd estimate tolerance (10%)
		#expect(abs(s - sd) <= 0.10 * sd)
	}

	@Test("Degenerate normal with stdDev = 0 returns the mean")
	func degenerateNormal() {
		for mu in [-10.0, 0.0, 1.2345] {
			let x = distributionNormal(mean: mu, stdDev: 0)
			#expect(identical(x, mu))
		}
	}
}

@Suite("Uniform distribution")
struct UniformDistributionTests {

	@Test("Uniform(min==max) returns that bound")
	func degenerateUniform() {
		#expect(distributionUniform(min: 0, max: 0) == 0)
		#expect(distributionUniform(min: 1, max: 1) == 1)
	}

	@Test("Uniform(min,max) stays within bounds and moments are reasonable")
	func boundedUniformBasic() {
		let minVal = 2.0, maxVal = 40.0
		let n = 10_000
		var xs = [Double]()
		xs.reserveCapacity(n)

		// Seeded. The moment checks below are a 3-sigma bound on an unseeded draw, which
		// fails about one run in 370 by construction — a red suite for reasons that have
		// nothing to do with the code under test. `distributionUniform` takes its uniform
		// as an argument precisely so this can be pinned.
		var generator = DeterministicRNG(seed: 20260813)
		for _ in 0..<n {
			let u = Double.random(in: 0...1, using: &generator)
			let x = distributionUniform(min: minVal, max: maxVal, u)
			#expect(x >= minVal && x <= maxVal)
			xs.append(x)
		}

		// Moment checks
		let expectedMean = (minVal + maxVal) / 2.0
		let expectedStd = (maxVal - minVal) / sqrt(12.0)

		let m = mean(xs)
		let s = stdDev(xs)

		// 3σ bound on mean: 3*σ/sqrt(n)
		let meanTol = 3.0 * expectedStd / sqrt(Double(n))
		#expect(abs(m - expectedMean) <= meanTol)

		// Accept ±10% on sd without a seed
		#expect(abs(s - expectedStd) <= 0.10 * expectedStd)
	}

	@Test("Default uniform() produces values in [0,1]")
	func defaultUniformRange() {
		let n = 5_000
		var rng = SplitMix64(seed: 0xB2)
		for _ in 0..<n {
			let x: Double = Double.random(in: 0...1, using: &rng)
			#expect(x >= 0.0 && x <= 1.0)
		}
	}
}

@Suite("Triangular distribution")
struct TriangularDistributionTests_Additional {

	@Test("Probability of X ≤ c equals (c − a) / (b − a)")
	func cdfAtModeMatchesTheory() {
		let a = 0.6, b = 1.0, c = 0.7
		let n = 20_000
		var rng = SplitMix64(seed: 0xC3)
		var countUnderC = 0

		for _ in 0..<n {
			let x = triangularDistribution(low: a, high: b, base: c, Double.random(in: 0...1, using: &rng))
			if x <= c { countUnderC += 1 }
		}

		let p = (c - a) / (b - a)
		let observed = Double(countUnderC) / Double(n)

		// Seeded (deterministic): binomial normal approximation ±3 sqrt(p(1-p)/n)
		let tol = 3.0 * sqrt(p * (1 - p) / Double(n))
		#expect(abs(observed - p) <= tol)
	}

	@Test("Mean equals (a + b + c) / 3")
	func meanMatchesTheory() {
		let a = 0.6, b = 1.0, c = 0.7
		let n = 20_000
		var rng = SplitMix64(seed: 0xD4)
		var xs = [Double]()
		xs.reserveCapacity(n)
		for _ in 0..<n {
			xs.append(triangularDistribution(low: a, high: b, base: c, Double.random(in: 0...1, using: &rng)))
		}

		let expectedMean = (a + b + c) / 3.0
		let m = mean(xs)

		// Seeded (deterministic): 1% of range comfortably covers the fixed-seed sampling error
		let tol = 0.01 * (b - a)
		#expect(abs(m - expectedMean) <= tol)
	}

	@Test("Edge modes c == a and c == b produce valid samples in [a,b]")
	func edgeModesProduceValidSamples() {
		let a = 0.0, b = 1.0

		var rng = SplitMix64(seed: 0xE5)
		for c in [a, b] {
			for _ in 0..<5_000 {
				let x = triangularDistribution(low: a, high: b, base: c, Double.random(in: 0...1, using: &rng))
				#expect(x >= a && x <= b)
			}
		}
	}
}
