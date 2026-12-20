import Foundation
import Numerics
import Testing
import TestSupport  // testHangGuard — turns a would-be hang into a failure
@testable import BusinessMath

/// A quantile of a bounded distribution is inside the support: `min + width * unit` rounds above `max` when `unit` is one.
///
/// The seeded `Double` sweep of the families (`sweep_decimal_families.py --double`, seed 20261212) ended with cases where the
/// oracle could not evaluate the density at the library's own quantile: the quantile was one unit in the last place above
/// the largest value of the support, where the density is not defined. `triage_sweep_anomalies.py` computes the exact quantile
/// of each case at 2,000 digits (the closed form for the Johnson SB and the Kumaraswamy distributions, a root found in the
/// logarithm of the distance from the bound for the beta distributions) and, in every case below, the exact quantile is within
/// half a unit in the last place of `max` (the distance is printed beside each case), so the correct `Double` is `max` itself.
///
/// Every number below is the bit pattern of the `Double` the sweep drew, so the parameters are the exact ones.
@Suite("A quantile stays inside the support")
struct QuantileStaysInSupportTests {

	/// One reproducing input: parameters and probability as bit patterns of `Double`s.
	struct Reproducer: Sendable, CustomTestStringConvertible {
		let family: String
		let sweepCase: Int
		let probability: UInt64
		let parameters: [UInt64]
		var testDescription: String { "\(family) sweep case \(sweepCase)" }
	}

	static let johnsonSBCases: [Reproducer] = [
		// shape1, shape2, min, max
		Reproducer(family: "JohnsonSB", sweepCase: 321, probability: 0x3FEFFFFFFFFFFFEE,
				   parameters: [0xBFEB2A2B48F6EDCD, 0x3FC163D225B0BA2C, 0x401144409FA2B01B, 0x40293D15F0FC1D4F]),
		Reproducer(family: "JohnsonSB", sweepCase: 335, probability: 0x3FEFFFFFFFFF5014,
				   parameters: [0x3FE0907D390AE66B, 0x3FC4ADC08D01B358, 0x4000833A35DECFE6, 0x40256B1CF8184777]),
	]

	static let kumaraswamyCases: [Reproducer] = [
		// shape1, shape2, min, max
		Reproducer(family: "Kumaraswamy", sweepCase: 343, probability: 0x3FEFFFFFFFFFF8F7,
				   parameters: [0x3FC1D253792249E4, 0x3FCA284F42322BD4, 0xC004ACD6366DA3D8, 0x3FF6BF0477C44F6F]),
		Reproducer(family: "Kumaraswamy", sweepCase: 383, probability: 0x3FEFFFFFFFFFFFC1,
				   parameters: [0x3FC4C26CF9964DD0, 0x3FAC34585CDFF0E9, 0xC0082316BC1E0F1A, 0x402DA74FBD6860AD]),
	]

	static let betaGeneralisedCases: [Reproducer] = [
		// shape1, shape2, min, max
		Reproducer(family: "BetaGeneralised", sweepCase: 337, probability: 0x3FEFFFFFFFFFFD89,
				   parameters: [0x3FAF639BF3B1E465, 0x3FB1D69D3110A2F4, 0xBFE0EA422BDD3693, 0x401EBE680376ADE3]),
	]

	static let reciprocalCases: [Reproducer] = [
		// min, max (the exact quantile is 2.5e-5 of a unit in the last place below max)
		Reproducer(family: "Reciprocal", sweepCase: 332, probability: 0x3FEFFFFFFFFFFFFF,
				   parameters: [0x401DEDBFFDAB4268, 0x401DEDF443477F1B]),
	]

	static let metalogCases: [Reproducer] = [
		// two coefficients, then the lower and upper bound (the exact quantile is within 1e-129 of a unit in the last place of max)
		Reproducer(family: "Metalog", sweepCase: 478, probability: 0x3FEFFFFFFCC75DC4,
				   parameters: [0xC02075FB01B85A5A, 0x40321BFC990030A3, 0xC0207E7EE5222412, 0x3FF4C6615BB0F99C]),
	]

	@Test("JohnsonSB.quantile is max where the exact quantile rounds to max", arguments: johnsonSBCases)
	func johnsonSB(_ r: Reproducer) throws {
		let shape1: Double = Double(bitPattern: r.parameters[0])
		let shape2: Double = Double(bitPattern: r.parameters[1])
		let lower: Double = Double(bitPattern: r.parameters[2])
		let upper: Double = Double(bitPattern: r.parameters[3])
		let p: Double = Double(bitPattern: r.probability)
		let distribution = try #require(DistributionJohnsonSB(shape1: shape1, shape2: shape2, min: lower, max: upper))
		let q: Double = distribution.quantile(p)
		#expect(q <= upper, "the quantile is above the support's maximum")
		#expect(q.bitPattern == upper.bitPattern, "the exact quantile is within half a unit in the last place of max, so max is the correct answer")
	}

	@Test("Kumaraswamy.quantile is max where the exact quantile rounds to max", arguments: kumaraswamyCases)
	func kumaraswamy(_ r: Reproducer) throws {
		let shape1: Double = Double(bitPattern: r.parameters[0])
		let shape2: Double = Double(bitPattern: r.parameters[1])
		let lower: Double = Double(bitPattern: r.parameters[2])
		let upper: Double = Double(bitPattern: r.parameters[3])
		let p: Double = Double(bitPattern: r.probability)
		let distribution = try #require(DistributionKumaraswamy(shape1: shape1, shape2: shape2, min: lower, max: upper))
		let q: Double = distribution.quantile(p)
		#expect(q <= upper, "the quantile is above the support's maximum")
		#expect(q.bitPattern == upper.bitPattern, "the exact quantile is within half a unit in the last place of max, so max is the correct answer")
	}

	@Test("BetaGeneralised.quantile is max where the exact quantile rounds to max", arguments: betaGeneralisedCases)
	func betaGeneralised(_ r: Reproducer) throws {
		let shape1: Double = Double(bitPattern: r.parameters[0])
		let shape2: Double = Double(bitPattern: r.parameters[1])
		let lower: Double = Double(bitPattern: r.parameters[2])
		let upper: Double = Double(bitPattern: r.parameters[3])
		let p: Double = Double(bitPattern: r.probability)
		let distribution = try #require(DistributionBetaGeneralised(shape1: shape1, shape2: shape2, min: lower, max: upper))
		let q: Double = distribution.quantile(p)
		#expect(q <= upper, "the quantile is above the support's maximum")
		#expect(q.bitPattern == upper.bitPattern, "the exact quantile is within half a unit in the last place of max, so max is the correct answer")
	}

	@Test("Reciprocal.quantile is max where the exact quantile rounds to max", arguments: reciprocalCases)
	func reciprocal(_ r: Reproducer) throws {
		let lower: Double = Double(bitPattern: r.parameters[0])
		let upper: Double = Double(bitPattern: r.parameters[1])
		let p: Double = Double(bitPattern: r.probability)
		let distribution = try #require(DistributionReciprocal(min: lower, max: upper))
		let q: Double = distribution.quantile(p)
		#expect(q <= upper, "the quantile is above the support's maximum")
		#expect(q.bitPattern == upper.bitPattern, "the exact quantile is within half a unit in the last place of max, so max is the correct answer")
	}

	@Test("A bounded Metalog's quantile is max where the exact quantile rounds to max", arguments: metalogCases)
	func boundedMetalog(_ r: Reproducer) throws {
		let first: Double = Double(bitPattern: r.parameters[0])
		let second: Double = Double(bitPattern: r.parameters[1])
		let lower: Double = Double(bitPattern: r.parameters[2])
		let upper: Double = Double(bitPattern: r.parameters[3])
		let p: Double = Double(bitPattern: r.probability)
		let distribution = try DistributionMetalog(coefficients: [first, second], boundedness: .bounded(lower: lower, upper: upper))
		let q: Double = distribution.quantile(p)
		#expect(q <= upper, "the quantile is above the support's maximum")
		#expect(q.bitPattern == upper.bitPattern, "the exact quantile is within half a unit in the last place of max, so max is the correct answer")
	}
}
