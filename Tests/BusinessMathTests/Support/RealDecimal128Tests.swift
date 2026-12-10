#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
import Foundation
import Numerics
import Testing
@testable import BusinessMath

/// `RealDecimal128`: the decimal number BusinessMath's generic APIs accept.
///
/// Expected values are from Python's `decimal` module at 34 digits (`getcontext().prec = 34`),
/// which rounds `+ − × ÷`, `sqrt` and whole-number powers correctly. None is produced by the
/// code under test.
///
/// The module exists only where the compiler is Swift 6.4 or later, so on an older toolchain
/// this file compiles to nothing.
@Suite("RealDecimal128")
struct RealDecimal128Tests {

	/// `(1 + rate)^periods`, written against `Real` as the package's own code is.
	static func growth<T: Real>(rate: T, periods: Int) -> T {
		let base: T = 1 + rate
		return T.pow(base, periods)
	}

	// MARK: - The wrapper rule

	@Test("The official type has no Real conformance of its own yet")
	@available(anyAppleOS 26.0, *)
	func officialConformanceAbsent() {
		let official: Any.Type = type(of: RealDecimal128(1).raw)
		let conforms: Bool = official is any Real.Type
		#expect(!conforms, "Upstream now conforms Decimal128 to Real: switch to it and retire the wrapper.")
	}

	@Test("RealDecimal128 passes the readiness battery")
	@available(anyAppleOS 26.0, *)
	func battery() throws {
		let problems: [String] = try DecimalReadinessTests.check(RealDecimal128.self)
		#expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
	}

	// MARK: - Decimal arithmetic

	@Test("Tenths add exactly")
	@available(anyAppleOS 26.0, *)
	func tenthsAddExactly() {
		let tenth: RealDecimal128 = 1 / 10
		let fifth: RealDecimal128 = 2 / 10
		let sum: RealDecimal128 = tenth + fifth
		let threeTenths: RealDecimal128 = 3 / 10
		#expect(sum == threeTenths)
		#expect(sum.description == "0.3")
		// The same sum in binary is not three tenths, which is what the type is for.
		let binarySum: Double = 0.1 + 0.2
		let binaryThreeTenths: Double = 0.3
		#expect(binarySum.bitPattern != binaryThreeTenths.bitPattern)
	}

	@Test("Compounding three percent for ten periods is exact")
	@available(anyAppleOS 26.0, *)
	func compoundsExactly() {
		let rate: RealDecimal128 = 3 / 100
		let grown: RealDecimal128 = Self.growth(rate: rate, periods: 10)
		// 1.03^10 has twenty decimal places, so it fits in 34 digits and no step rounds.
		#expect(grown.description == "1.34391637934412192049")
	}

	@Test("Thirty years of monthly compounding is the correctly rounded value")
	@available(anyAppleOS 26.0, *)
	func compoundsOverManyPeriods() throws {
		let rate: RealDecimal128 = 25 / 10_000
		let grown: RealDecimal128 = Self.growth(rate: rate, periods: 360)
		let expected: RealDecimal128 = try #require(RealDecimal128("2.456842211495727545375418984349966"))
		// 1.0025^360 does not fit in 34 digits, so repeated squaring would round at every
		// step past the fourth; the result comes through the logarithm instead.
		#expect(grown == expected, "1.0025^360 is \(grown)")
	}

	@Test("A whole-number power handles zero and negative exponents")
	@available(anyAppleOS 26.0, *)
	func wholePowers() throws {
		let two: RealDecimal128 = 2
		let quarter: RealDecimal128 = 1 / 4
		#expect(RealDecimal128.pow(two, -2) == quarter)
		#expect(RealDecimal128.pow(two, 0) == 1)
		// 31 digits, so exact. Compared by value: the type prints it as 1.267…e+30.
		let twoToTheHundredth: RealDecimal128 = try #require(RealDecimal128("1267650600228229401496703205376"))
		#expect(RealDecimal128.pow(two, 100) == twoToTheHundredth)
		// One more than 2^100 is a different 31-digit number, so equality above is not loose.
		#expect(RealDecimal128.pow(two, 100) + 1 != twoToTheHundredth)
	}

	@Test("The square root is correctly rounded to 34 digits")
	@available(anyAppleOS 26.0, *)
	func squareRoot() {
		let root: RealDecimal128 = RealDecimal128.sqrt(2)
		#expect(root.description == "1.414213562373095048801688724209698")
	}

	@Test("hypot is exact for a 3-4-5 triangle and does not overflow near the top of the range")
	@available(anyAppleOS 26.0, *)
	func hypotenuse() throws {
		#expect(RealDecimal128.hypot(3, 4) == 5)
		// The squares would be 1e12000, far past 9.99e6144.
		let huge: RealDecimal128 = try #require(RealDecimal128("1e6000"))
		let diagonal: RealDecimal128 = RealDecimal128.hypot(huge, huge)
		let expected: RealDecimal128 = try #require(RealDecimal128("1.414213562373095048801688724209698e6000"))
		#expect(diagonal == expected)
		#expect(RealDecimal128.hypot(.infinity, .nan) == .infinity)
		#expect(RealDecimal128.hypot(0, 0) == 0)
	}

	// MARK: - Conversions

	@Test("Text is read exactly and anything else is refused")
	@available(anyAppleOS 26.0, *)
	func parsing() throws {
		let parsed: RealDecimal128 = try #require(RealDecimal128("0.03"))
		let threeHundredths: RealDecimal128 = 3 / 100
		#expect(parsed == threeHundredths)
		#expect(RealDecimal128("three percent") == nil)
		#expect(RealDecimal128("") == nil)
	}

	@Test("Equal values with different trailing zeros are equal and hash alike")
	@available(anyAppleOS 26.0, *)
	func trailingZeros() throws {
		let short: RealDecimal128 = try #require(RealDecimal128("1.0"))
		let long: RealDecimal128 = try #require(RealDecimal128("1.00"))
		#expect(short == long)
		#expect(short.description == "1.0")
		#expect(long.description == "1.00")
		let distinct: Set<RealDecimal128> = [short, long]
		#expect(distinct.count == 1)
	}

	@Test("A value reads as the nearest Double")
	@available(anyAppleOS 26.0, *)
	func readsAsDouble() throws {
		let threeHundredths: RealDecimal128 = 3 / 100
		#expect(threeHundredths.doubleValue.bitPattern == (0.03).bitPattern)
		let third: RealDecimal128 = 1 / 3
		#expect(third.doubleValue.bitPattern == (1.0 / 3.0).bitPattern)
		let beyondDouble: RealDecimal128 = try #require(RealDecimal128("1e400"))
		#expect(beyondDouble.doubleValue == Double.infinity)
		#expect(RealDecimal128.nan.doubleValue.isNaN)
		#expect((-RealDecimal128.infinity).doubleValue == -Double.infinity)
		let negativeZero: RealDecimal128 = -RealDecimal128.zero
		#expect(negativeZero.doubleValue.sign == .minus)
	}

	@Test("The shortest conversion of a Double does not carry its binary error")
	@available(anyAppleOS 26.0, *)
	func shortestConversion() {
		let tenth: RealDecimal128 = 1 / 10
		#expect(RealDecimal128(shortest: 0.1) == tenth)
		#expect(RealDecimal128(shortest: 0.1).description == "0.1")
	}

	@Test("Coding keeps all 34 digits")
	@available(anyAppleOS 26.0, *)
	func codingRoundTrip() throws {
		let third: RealDecimal128 = 1 / 3
		let encoded: Data = try JSONEncoder().encode([third])
		let text: String = String(decoding: encoded, as: UTF8.self)
		#expect(text == "[\"0.3333333333333333333333333333333333\"]")
		let decoded: [RealDecimal128] = try JSONDecoder().decode([RealDecimal128].self, from: encoded)
		#expect(decoded == [third])
	}

	// MARK: - No function goes through Double

	@Test("sin(1) is the 34-digit value, not a Double's 16 digits")
	@available(anyAppleOS 26.0, *)
	func sineIsComputedInDecimal() throws {
		// This replaces a test that asserted the opposite. `sin` was computed in `Double`, so that
		// test required the result to be within 1e-15 of the true value, to print at most 18 digits
		// and to differ from it. Every function is computed in decimal now, so the premise is gone.
		// mpmath: sin(1) = 0.84147098480789650665250232163029899962…, rounded to 34 digits.
		let sine: RealDecimal128 = RealDecimal128.sin(1)
		let reference: RealDecimal128 = try #require(RealDecimal128("0.8414709848078965066525023216302990"))
		#expect(sine == reference)
		// A Double result converted with `init(shortest:)` prints at most 17 digits.
		let digits: Int = sine.description.filter { $0.isNumber }.count
		#expect(digits >= 33, "sin(1) printed as \(sine)")
	}
}
#endif
