import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// What BusinessMath assumes of a number type, checked against types that break each assumption.
///
/// The package is generic over `Real`, so a decimal type, ours or an official one, should drop
/// in without changes. Three things could still go wrong, and none of them is checked by the
/// type system:
///
/// - **Reading a value as `Double`.** Reports and Double analytics read a non-binary value
///   through `approximateDouble(of:)`. A type that prints `Decimal64(1.5)`, or prints six digits,
///   must still be read correctly.
/// - **Layout.** `exponent`, `significand`, `ulp` and `T(sign:exponent:significand:)` count powers
///   of the type's radix. Code that wrote a power of two that way gets a power of ten from a
///   decimal type.
/// - **Double summaries.** A projection's `Double` statistics must exist for any `Real`, so
///   switching the number type does not silently empty them.
///
/// To check a new type, add one `@Test` that calls ``check(_:)`` with it.
@Suite("Ready for an official decimal type")
struct DecimalReadinessTests {

	// MARK: - Candidates

	@Test("Double passes its own battery")
	func double() throws {
		let problems: [String] = try Self.check(Double.self)
		#expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
	}

	@Test("A radix-2 type that is not BinaryFloatingPoint passes")
	func notBinary() throws {
		let problems: [String] = try Self.check(NotBinary.self)
		#expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
	}

	@Test("A radix-10 type printing as Swift does passes")
	func decimalSwiftPrinting() throws {
		let problems: [String] = try Self.check(DecimalLayoutProbe<SwiftPrinting>.self)
		#expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
	}

	@Test("A radix-10 type printing in IEEE decimal character style passes")
	func decimalScientificPrinting() throws {
		let problems: [String] = try Self.check(DecimalLayoutProbe<ScientificPrinting>.self)
		#expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
	}

	@Test("A radix-10 type printing its type name passes")
	func decimalWrappedPrinting() throws {
		let problems: [String] = try Self.check(DecimalLayoutProbe<WrappedPrinting>.self)
		#expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
	}

	@Test("A radix-10 type printing six digits passes")
	func decimalShortPrinting() throws {
		let problems: [String] = try Self.check(DecimalLayoutProbe<ShortPrinting>.self)
		#expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
	}

	// MARK: - The battery

	/// Every assumption, for one type: the problems found, empty when the type is ready.
	///
	/// Results are read back through `approximateDouble(of:)`, which the first check
	/// establishes, and compared with `Double`'s. Every check runs, so one failure lists all
	/// the broken assumptions rather than the first.
	static func check<T: Real & Sendable & Codable>(_ type: T.Type) throws -> [String] {
		var problems: [String] = readsAsDouble(type)
		problems += powersOfTwoAreTwo(type)
		problems += try specialFunctionsAgree(type)
		problems += stepBoundsCoverTheRange(type)
		problems += try projectionSummariesExist(type)
		return problems
	}

	/// A relative difference, with both zero counting as agreement.
	static func relativeGap(_ read: Double, _ expected: Double) -> Double {
		if read.bitPattern == expected.bitPattern { return 0 }
		let scale: Double = Swift.max(abs(expected), Double.leastNormalMagnitude)
		return abs(read - expected) / scale
	}

	static func readsAsDouble<T: Real & Sendable & Codable>(_ type: T.Type) -> [String] {
		var problems: [String] = []
		let values: [Double] = [1.5, -1500, 0.001, -2.25e-7, 123_456.789, 1e300, 4.9e-300, 0.1, 1.0 / 3.0]
		for value in values {
			let converted: T = realValue(of: value)
			let read: Double = approximateDouble(of: converted)
			let gap: Double = relativeGap(read, value)
			if !(gap <= 1e-14) { problems.append("\(T.self) read \(value) as \(read)") }
		}
		let nan: T = realValue(of: .nan)
		let high: T = realValue(of: .infinity)
		let low: T = realValue(of: -.infinity)
		let zero: T = realValue(of: -0.0)
		let readNaN: Double = approximateDouble(of: nan)
		let readHigh: Double = approximateDouble(of: high)
		let readLow: Double = approximateDouble(of: low)
		let readZero: Double = approximateDouble(of: zero)
		if !(readNaN.isNaN) { problems.append("\(T.self) NaN read as \(readNaN)") }
		if !(readHigh.isInfinite && readHigh.sign == .plus) { problems.append("\(T.self) infinity read as \(readHigh)") }
		if !(readLow.isInfinite && readLow.sign == .minus) { problems.append("\(T.self) -infinity read as \(readLow)") }
		if !(readZero.isZero && readZero.sign == .minus) { problems.append("\(T.self) -0 read as \(readZero)") }
		return problems
	}

	/// Exact rank-sum probabilities scale a quotient by a power of two.
	static func powersOfTwoAreTwo<T: Real & Sendable & Codable>(_ type: T.Type) -> [String] {
		var problems: [String] = []
		let cases: [([UInt64], [UInt64])] = [([1], [3]), ([7], [1 << 40]), ([0, 1], [3]), ([5], [0, 0, 9])]
		for (numerator, denominator) in cases {
			let probability: T = MultiLimb.ratio(numerator, denominator, as: T.self)
			let expected: Double = MultiLimb.ratio(numerator, denominator, as: Double.self)
			let read: Double = approximateDouble(of: probability)
			let gap: Double = relativeGap(read, expected)
			if !(gap <= 1e-14) { problems.append("\(T.self) ratio \(numerator)/\(denominator) is \(read), not \(expected)") }
		}
		return problems
	}

	/// Functions whose tolerances or rescaling were written as powers of two.
	static func specialFunctionsAgree<T: Real & Sendable & Codable>(_ type: T.Type) throws -> [String] {
		var problems: [String] = []
		let tolerance: Double = 1e-12

		// Rescales by besselRescaleFactor and adds its logarithm.
		let bessel: T = besselK(x: T(1), order: 150)
		let besselExpected: Double = besselK(x: 1.0, order: 150)
		let besselGap: Double = relativeGap(approximateDouble(of: bessel), besselExpected)
		if !(besselExpected.isFinite) { problems.append("Double K150(1) is \(besselExpected), not finite") }
		if !(besselGap <= tolerance) { problems.append("\(T.self) K150(1) is off by \(besselGap)") }

		// Tolerances of 2^-52 and 2^-100.
		let twoFifths: T = T(2) / T(5)
		let fiveHalves: T = T(5) / T(2)
		let sevenHalves: T = T(7) / T(2)
		let beta: T = try regularizedIncompleteBeta(x: twoFifths, a: fiveHalves, b: sevenHalves)
		let betaExpected: Double = try regularizedIncompleteBeta(x: 0.4, a: 2.5, b: 3.5)
		let betaGap: Double = relativeGap(approximateDouble(of: beta), betaExpected)
		if !(betaGap <= tolerance) { problems.append("\(T.self) I(0.4; 2.5, 3.5) is off by \(betaGap)") }

		let gamma: T = regularizedLowerIncompleteGamma(a: T(3), x: T(2))
		let gammaExpected: Double = regularizedLowerIncompleteGamma(a: 3.0, x: 2.0)
		let gammaGap: Double = relativeGap(approximateDouble(of: gamma), gammaExpected)
		if !(gammaGap <= tolerance) { problems.append("\(T.self) P(3, 2) is off by \(gammaGap)") }

		let threeTenths: T = T(3) / T(10)
		let inverse: T = try inverseRegularizedLowerIncompleteGamma(p: threeTenths, a: T(3))
		let inverseExpected: Double = try inverseRegularizedLowerIncompleteGamma(p: 0.3, a: 3.0)
		let inverseGap: Double = relativeGap(approximateDouble(of: inverse), inverseExpected)
		if !(inverseGap <= tolerance) { problems.append("\(T.self) P⁻¹(0.3, 3) is off by \(inverseGap)") }

		// A tolerance of 2^-50.
		let chi: T = try nonCentralChiSquaredCDF(x: T(5), df: 3, lambda: T(2))
		let chiExpected: Double = try nonCentralChiSquaredCDF(x: 5.0, df: 3, lambda: 2.0)
		let chiGap: Double = relativeGap(approximateDouble(of: chi), chiExpected)
		if !(chiGap <= tolerance) { problems.append("\(T.self) noncentral χ² is off by \(chiGap)") }

		// Perfect agreement: the interval clamps the coefficient 2^-50 below 1.
		let series: [T] = [T(1), T(2), T(3), T(4), T(5)]
		let agreement = try concordanceCorrelationCoefficient(series, series)
		let reference = try concordanceCorrelationCoefficient([1.0, 2.0, 3.0, 4.0, 5.0], [1.0, 2.0, 3.0, 4.0, 5.0])
		let lowerGap: Double = relativeGap(approximateDouble(of: agreement.lowerBound), reference.lowerBound)
		if !(lowerGap <= tolerance) { problems.append("\(T.self) CCC lower bound \(agreement.lowerBound), not \(reference.lowerBound)") }
		return problems
	}

	/// Bisection bounds count bits, whatever unit the type's exponent counts.
	///
	/// Two steps of slack: `Double`'s bound has always been one short of this formula, which
	/// does not matter for a backstop. Counting decimal exponents as bits falls short by a
	/// factor of about 3.3, which the slack cannot hide.
	static func stepBoundsCoverTheRange<T: Real & Sendable & Codable>(_ type: T.Type) -> [String] {
		var problems: [String] = []
		// Counted from exponents in the type's own radix, not by reading the extremes as
		// `Double`: a 128-bit decimal reaches 1e6144, which `Double` reads as infinity.
		let bitsPerRadixDigit: Double = Foundation.log2(Double(T.radix))
		let topDigits: Int = Int(T.greatestFiniteMagnitude.exponent) + 1
		let bottomDigits: Int = Int(T.leastNormalMagnitude.exponent)
		let precisionDigits: Int = -Int(T.ulpOfOne.exponent)
		let spanDigits: Int = topDigits - bottomDigits + precisionDigits
		let needed: Double = Double(spanDigits) * bitsPerRadixDigit
		let steps: Int = bisectionStepsToFullPrecision(of: T.self)
		let available: Double = Double(steps)
		let floor: Double = needed.rounded(.down) - 2
		if !(available >= floor) { problems.append("\(T.self) allows \(steps) steps, needs \(needed)") }
		return problems
	}

	/// A Monte Carlo projection's Double summaries exist for any type and agree with Double's.
	static func projectionSummariesExist<T: Real & Sendable & Codable>(_ type: T.Type) throws -> [String] {
		var problems: [String] = []
		let quarters = Period.year(2025).quarters()
		let money = DriverProjection(
			driver: ProbabilisticDriver<T>.normal(name: "R", mean: T(1_000), stdDev: T(50)), periods: quarters)
		let plain = DriverProjection(
			driver: ProbabilisticDriver<Double>.normal(name: "R", mean: 1_000, stdDev: 50), periods: quarters)
		let moneyResults = try money.projectMonteCarlo(iterations: 200, seed: 11)
		let plainResults = try plain.projectMonteCarlo(iterations: 200, seed: 11)
		let summaries: Int = moneyResults.statistics.count
		if !(summaries == quarters.count) { problems.append("\(T.self) has \(summaries) Double summaries") }
		for quarter in quarters {
			let mean: Double = moneyResults.statistics[quarter]?.mean ?? .nan
			let expected: Double = plainResults.statistics[quarter]?.mean ?? .nan
			let gap: Double = relativeGap(mean, expected)
			if !(gap <= 1e-12) { problems.append("\(T.self) mean \(mean), not \(expected)") }
		}
		return problems
	}

	// MARK: - Exact counts in the type's own radix

	/// `⌊α·total/2⌋` must use α as the type holds it. 0.3 is exact in decimal, so with twenty
	/// outcomes the count is 3. In binary 0.3 is slightly less than 0.3, so it is 2.
	@Test("Critical-value counts use alpha in the type's own radix")
	func halfAlphaCounts() throws {
		let decimalThreeTenths = DecimalLayoutProbe<SwiftPrinting>(3) / DecimalLayoutProbe<SwiftPrinting>(10)
		let decimalCount = try exactHalfAlphaCount(decimalThreeTenths, total: [20])
		#expect(decimalCount == [3, 0])

		let binaryCount = try exactHalfAlphaCount(0.3, total: [20])
		#expect(binaryCount == [2, 0])

		let decimalTwentieth = DecimalLayoutProbe<SwiftPrinting>(1) / DecimalLayoutProbe<SwiftPrinting>(20)
		let atBoundary = try exactHalfAlphaCount(decimalTwentieth, total: [40])
		let belowBoundary = try exactHalfAlphaCount(decimalTwentieth, total: [39])
		#expect(atBoundary == [1, 0])
		#expect(belowBoundary == [0, 0])
	}
}
