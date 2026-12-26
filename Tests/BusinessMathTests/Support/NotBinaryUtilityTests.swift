import Foundation
import Testing
import Numerics
@testable import BusinessMath

/// Small numeric utilities over a number type other than `Double`.
///
/// `NotBinary` is a `Real` that is not `BinaryFloatingPoint` and forwards to `Double`,
/// so each answer must equal the `Double` answer bit for bit.
@Suite("Generic numeric utilities")
struct NotBinaryUtilityTests {

	@Test("Monte Carlo integration agrees with Double for the same seed")
	func integration() {
		let money: NotBinary = integrate({ (x: NotBinary) in x * x }, iterations: 2_000, seed: 42)
		let plain: Double = integrate({ (x: Double) in x * x }, iterations: 2_000, seed: 42)
		#expect(money.value.bitPattern == plain.bitPattern)
		#expect(abs(plain - 1.0 / 3.0) < 0.02)
	}

	@Test("Inverse error function agrees with Double across the domain and its edges")
	func inverseErrorFunction() {
		let inputs: [Double] = [-0.999, -0.5, -1e-9, 0, 1e-9, 0.1, 0.5, 0.9, 0.999999, 1, -1, 1.5]
		var differing: [Double] = []
		for y in inputs {
			let money: NotBinary = erfInv(y: NotBinary(y))
			let plain: Double = erfInv(y: y)
			let same = money.value.bitPattern == plain.bitPattern
				|| (money.value.isNaN && plain.isNaN)
			if !same { differing.append(y) }
		}
		#expect(differing.isEmpty, "erfInv differs at \(differing)")
	}

	/// Until 2026-12-25 this held the two types to the same bits, which was true while both ran one evaluation. They no longer
	/// do: `Double` takes its tabulated form up to a population of 1,024 (`DoubleDiscrete`) and every other type the general
	/// one, and two correct evaluations may round a value that lies near a midpoint to different neighbours. What is true of
	/// both is that each is within a stated distance of the exact probability, so that is what is held, against
	/// `Fixtures/discreteHyperGeometric.json` (mpmath, exact binomial coefficients): one unit in the last place for each, the
	/// ceiling `DiscreteProbabilityFixtureTests` gives the function. Measured 2026-12-26 on arm64 macOS: both types are the
	/// reference rounded to a `Double` at all 60 cases.
	@Test("Hypergeometric probability is within a unit of the exact value in a type that is not binary, as it is in Double")
	func hypergeometricProbability() throws {
		let ceiling: Double = try #require(DiscreteProbabilityFixtureTests.ceilings["hypergeometricPMF"]).double
		var cases = 0
		var worstMoney: Double = 0
		var worstPlain: Double = 0
		for item in try DiscreteProbabilityFixtureTests.fixture("HyperGeometric").cases
		where item.function == "hypergeometricPMF" && item.belowDouble != true {
			let numbers = item.arguments.compactMap { Int($0) }
			let expected: Double = try #require(Double(item.value))
			#expect(numbers.count == 4)
			guard numbers.count == 4 else { continue }
			let money: NotBinary = hypergeometric(total: numbers[0], r: numbers[1], n: numbers[2], x: numbers[3])
			let plain: Double = hypergeometric(total: numbers[0], r: numbers[1], n: numbers[2], x: numbers[3])
			worstMoney = Swift.max(worstMoney, abs(money.value - expected) / expected)
			worstPlain = Swift.max(worstPlain, abs(plain - expected) / expected)
			cases += 1
		}
		#expect(cases == 60, "\(cases) cases")
		#expect(worstMoney <= ceiling, "the general evaluation: worst relative error \(worstMoney)")
		#expect(worstPlain <= ceiling, "Double: worst relative error \(worstPlain)")
		// Outside the support both are exactly zero.
		let moneyOutside: NotBinary = hypergeometric(total: 10, r: 4, n: 5, x: 9)
		let plainOutside: Double = hypergeometric(total: 10, r: 4, n: 5, x: 9)
		#expect(moneyOutside.value.bitPattern == (0.0).bitPattern && plainOutside.bitPattern == (0.0).bitPattern)
	}

	@Test("Percent rank agrees with Double and with the significant-digit rule")
	func percentRankAgrees() throws {
		let sample: [Double] = [1, 2, 4, 8, 16, 32, 64]
		var differing: [Double] = []
		for value in [1.0, 3.0, 5.5, 16.0, 40.0, 64.0] {
			let money: NotBinary = try percentRank(NotBinary(value), in: sample.map { NotBinary($0) })
			let plain: Double = try percentRank(value, in: sample)
			if money.value.bitPattern != plain.bitPattern { differing.append(value) }
		}
		#expect(differing.isEmpty, "percentRank differs at \(differing)")
		// 3 sits between ranks 1 and 2: (1 + 0.5) / 6 = 0.25, kept to three digits.
		let quarter: NotBinary = try percentRank(NotBinary(3), in: sample.map { NotBinary($0) })
		#expect(quarter.value.bitPattern == Double(0.25).bitPattern)
	}

	@Test("Percent rank keeps the rounding the Double-only version applied")
	func percentRankRounding() throws {
		// The original rounded through Double with Foundation.log10 and pow; recompute that
		// here, independently of the library, for ranks that need rounding at 1, 3 and 5 digits.
		func original(_ value: Double, _ digits: Int) -> Double {
			let exponent = Foundation.floor(Foundation.log10(abs(value)))
			let scale = Foundation.pow(10.0, Double(digits) - 1 - exponent)
			return (value * scale).rounded(.toNearestOrAwayFromZero) / scale
		}
		let sample: [Double] = [1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024]
		var differing: [String] = []
		for digits in [1, 3, 5] {
			for value in [3.0, 5.7, 11.3, 99.9, 700.0] {
				let rank: Double = try percentRank(value, in: sample, significantDigits: digits)
				let unrounded: Double = try percentRank(value, in: sample, significantDigits: 17)
				if rank.bitPattern != original(unrounded, digits).bitPattern {
					differing.append("\(value)@\(digits)")
				}
			}
		}
		#expect(differing.isEmpty, "rounding differs at \(differing)")
	}

	@Test("Comprehensive risk description agrees with Double")
	func riskDescription() {
		let returns: [Double] = [0.02, -0.01, 0.015, -0.03, 0.04, 0.005, -0.02, 0.01, 0.03, -0.015]
		let money = ComprehensiveRiskMetrics<NotBinary>(valuesArray: returns.map { NotBinary($0) })
		let plain = ComprehensiveRiskMetrics<Double>(valuesArray: returns)
		#expect(money.description == plain.description)
	}

	@Test("Covenant report agrees with Double")
	func covenantReport() {
		func results<T: Real & Sendable & Codable>(_ type: T.Type) -> [CovenantComplianceResult<T>] {
			let ratio = FinancialCovenant<T>(
				name: "Current ratio",
				requirement: .minimumRatio(metric: .currentRatio, threshold: T(3) / T(2)))
			return [
				CovenantComplianceResult(covenant: ratio, isCompliant: true, actualValue: T(2), requiredValue: T(3) / T(2)),
				CovenantComplianceResult(covenant: ratio, isCompliant: false, actualValue: T(1), requiredValue: T(3) / T(2))
			]
		}
		let money: String = results(NotBinary.self).generateReport()
		let plain: String = results(Double.self).generateReport()
		#expect(money == plain)
	}
}
