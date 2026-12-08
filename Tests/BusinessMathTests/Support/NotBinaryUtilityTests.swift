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

	@Test("Hypergeometric probability agrees with Double")
	func hypergeometricProbability() {
		var differing: [String] = []
		for (total, r, n, x) in [(50, 10, 8, 2), (50, 10, 8, 0), (100, 30, 20, 7), (10, 4, 4, 4), (10, 4, 5, 9)] {
			let money: NotBinary = hypergeometric(total: total, r: r, n: n, x: x)
			let plain: Double = hypergeometric(total: total, r: r, n: n, x: x)
			if money.value.bitPattern != plain.bitPattern { differing.append("\(total),\(r),\(n),\(x)") }
		}
		#expect(differing.isEmpty, "hypergeometric differs at \(differing)")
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
