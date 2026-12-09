#if canImport(BusinessMathDecimal)
@testable import BusinessMathDecimal
import DecimalCore
import Foundation
import Numerics
import Testing

/// The seven trigonometric functions of `RealDecimal128`: the values that have to be exact, the
/// special values of IEEE 754 and C99, and arguments that stress the reduction.
///
/// Every expected value here comes from mpmath (1.4.1) at a precision that grows with the argument
/// (130 digits plus its exponent), rounded half to even to 34 digits, never from the code under test.
/// The bulk of the accuracy evidence is `RealDecimal128FunctionTests`' fixture and the committed
/// sweep; these are the cases a table can say in a line.
@Suite("RealDecimal128 trigonometry")
struct RealDecimal128TrigonometryTests {

	/// A value from its numeral.
	@available(anyAppleOS 26.0, *)
	static func number(_ text: String) throws -> RealDecimal128 {
		try #require(RealDecimal128(text), "could not read \(text)")
	}

	// MARK: - Values that have to be exact

	@Test("sin, cos and tan of zero, and the inverses at their exact points")
	@available(anyAppleOS 26.0, *)
	func exactResults() {
		#expect(RealDecimal128.sin(0) == 0)
		#expect(RealDecimal128.cos(0) == 1)
		#expect(RealDecimal128.tan(0) == 0)
		#expect(RealDecimal128.asin(0) == 0)
		#expect(RealDecimal128.acos(1) == 0)
		#expect(RealDecimal128.atan(0) == 0)
		let negativeZero: RealDecimal128 = -RealDecimal128.zero
		#expect(RealDecimal128.sin(negativeZero).sign == .minus)
		#expect(RealDecimal128.tan(negativeZero).sign == .minus)
		#expect(RealDecimal128.atan(negativeZero).sign == .minus)
		#expect(RealDecimal128.asin(negativeZero).sign == .minus)
		#expect(RealDecimal128.cos(negativeZero) == 1)
		#expect(RealDecimal128.acos(1).sign == .plus)
	}

	@Test("Values known to 34 digits from mpmath")
	@available(anyAppleOS 26.0, *)
	func knownValues() throws {
		// (function, argument, mpmath's value rounded to 34 digits)
		let table: [(String, String, String)] = [
			("sin", "1", "0.8414709848078965066525023216302990"),
			("cos", "1", "0.5403023058681397174009366074429766"),
			("tan", "1", "1.557407724654902230506974807458360"),
			("sin", "-3", "-0.1411200080598672221007448028081103"),
			("cos", "-3", "-0.9899924966004454572715727947312613"),
			("tan", "-3", "0.1425465430742778052956354105339135"),
			("asin", "0.5", "0.5235987755982988730771072305465838"),
			("acos", "0.5", "1.047197551196597746154214461093168"),
			("atan", "1", "0.7853981633974483096156608458198757"),
			("atan", "0.5", "0.4636476090008061162142562314612144"),
			("asin", "1", "1.570796326794896619231321691639751"),
			("acos", "-1", "3.141592653589793238462643383279503"),
			("asin", "-1", "-1.570796326794896619231321691639751"),
			("acos", "0", "1.570796326794896619231321691639751"),
			("atan", "1e30", "1.570796326794896619231321691638751"),
			("atan", "1e6144", "1.570796326794896619231321691639751"),
			("atan", "-1e6144", "-1.570796326794896619231321691639751")
		]
		for (name, argument, expectedText) in table {
			let x: RealDecimal128 = try Self.number(argument)
			let expected: RealDecimal128 = try Self.number(expectedText)
			let got: RealDecimal128
			switch name {
			case "sin": got = RealDecimal128.sin(x)
			case "cos": got = RealDecimal128.cos(x)
			case "tan": got = RealDecimal128.tan(x)
			case "asin": got = RealDecimal128.asin(x)
			case "acos": got = RealDecimal128.acos(x)
			default: got = RealDecimal128.atan(x)
			}
			#expect(got == expected, "\(name)(\(argument)) = \(got), expected \(expected)")
		}
	}

	@Test("A tiny argument keeps every digit")
	@available(anyAppleOS 26.0, *)
	func tinyArguments() throws {
		let tiny: RealDecimal128 = try Self.number("1e-6000")
		#expect(RealDecimal128.sin(tiny) == tiny)
		#expect(RealDecimal128.tan(tiny) == tiny)
		#expect(RealDecimal128.atan(tiny) == tiny)
		#expect(RealDecimal128.asin(tiny) == tiny)
		#expect(RealDecimal128.cos(tiny) == 1)
		let smallest: RealDecimal128 = try Self.number("1e-6176")
		#expect(RealDecimal128.sin(smallest) == smallest)
		#expect(RealDecimal128.atan(smallest) == smallest)
		// atan(1e-30) = 1e-30 - 3.3e-91, which is 1e-30 to 34 digits.
		let thirty: RealDecimal128 = try Self.number("1e-30")
		#expect(RealDecimal128.atan(thirty) == thirty)
		#expect(RealDecimal128.asin(thirty) == thirty)
	}

	// MARK: - Reduction

	@Test("Arguments of every size reduce correctly, up to the largest the type holds")
	@available(anyAppleOS 26.0, *)
	func hugeArguments() throws {
		// (function, argument, mpmath's value) with the argument read exactly (130 digits beyond its size).
		let table: [(String, String, String)] = [
			("sin", "1e22", "-0.8522008497671888017727058937530294"),
			("cos", "1e22", "0.5232147853951389454975944733847095"),
			("tan", "1e22", "-1.628778225606898878549375936939549"),
			("sin", "1e6000", "-0.7249266534376325863453460198136025"),
			("cos", "1e6000", "-0.6888260645008393834757008024508130"),
			("tan", "1e6000", "1.052408860229401513505574301283600"),
			("sin", "9.999999999999999999999999999999999e6144", "0.5582907749092521238056875912416942"),
			("cos", "9.999999999999999999999999999999999e6144", "-0.8296453523350967216289114223081673"),
			("tan", "9.999999999999999999999999999999999e6144", "-0.6729270203682844056779140311680751")
		]
		for (name, argument, expectedText) in table {
			let x: RealDecimal128 = try Self.number(argument)
			let expected: RealDecimal128 = try Self.number(expectedText)
			let got: RealDecimal128 = name == "sin" ? RealDecimal128.sin(x) : (name == "cos" ? RealDecimal128.cos(x) : RealDecimal128.tan(x))
			#expect(got == expected, "\(name)(\(argument)) = \(got), expected \(expected)")
		}
	}

	@Test("An argument next to a multiple of pi/2 keeps its digits where the reduction cancels them")
	@available(anyAppleOS 26.0, *)
	func nearMultiples() throws {
		// pi, pi/2 to 34 digits are 1.16e-34 and 4.42e-34 from the true values (mpmath), so the sine
		// of the first and cosine of the second are those distances, and the tangent of pi/2 is
		// about 1/4.42e-34. A reduction that carries 34 digits would return zero or garbage.
		let pi: RealDecimal128 = try Self.number("3.141592653589793238462643383279503")
		let halfPi: RealDecimal128 = try Self.number("1.570796326794896619231321691639751")
		let sinePi: RealDecimal128 = try Self.number("-1.158028306006248941790250554076922e-34")
		let cosineHalfPi: RealDecimal128 = try Self.number("4.420985846996875529104874722961539e-34")
		let tangentHalfPi: RealDecimal128 = try Self.number("2.261938930836633226244288822199802e33")
		#expect(RealDecimal128.sin(pi) == sinePi)
		#expect(RealDecimal128.cos(halfPi) == cosineHalfPi)
		#expect(RealDecimal128.tan(halfPi) == tangentHalfPi)
		#expect(RealDecimal128.tan(halfPi).isFinite)
	}

	@Test("The fixture holds arguments that make the reduction retry with more digits, and none needs more than three attempts")
	@available(anyAppleOS 26.0, *)
	func fixtureExercisesTheRetry() throws {
		let fixture: RealDecimal128FunctionTests.Fixture = try RealDecimal128FunctionTests.fixture()
		var mostAttempts: Int = 0
		var retried: Int = 0
		var reduced: Int = 0
		for item in fixture.cases where item.function == "sin" {
			let x: RealDecimal128 = try Self.number(item.x)
			guard let wide = Wide(x.raw), Wide.compare(wide.absolute, Wide(5, exponent: -1)) >= 0 else { continue }
			let reduction = try #require(DecimalMath.reduceModuloHalfPi(wide.absolute), "no reduction of \(item.x)")
			reduced += 1
			mostAttempts = Swift.max(mostAttempts, reduction.attempts)
			if reduction.attempts > 1 { retried += 1 }
		}
		#expect(reduced > 200, "only \(reduced) arguments were reduced")
		#expect(retried >= 4, "only \(retried) arguments needed a second attempt")
		#expect(mostAttempts >= 2)
		#expect(mostAttempts <= 3)
	}

	@Test("The stored digits of 2/pi are enough for the largest argument and a fifth attempt")
	@available(anyAppleOS 26.0, *)
	func storedDigitsAreEnough() {
		// 6,145 digits before the point, the first attempt's 140, and four more of 128: 6,797.
		let needed: Int = 6_145 + DecimalMath.reductionGuard + 128 * (DecimalMath.reductionAttempts - 1)
		#expect(WideTrigConstants.digitCount >= needed)
		#expect(WideTrigConstants.twoOverPi.count == WideTrigConstants.digitCount)
		#expect(WideTrigConstants.twoOverPi.hasPrefix("636619772367581343075535053490057448"))
	}

	// MARK: - Special values

	@Test("NaN, infinities and arguments outside the domain")
	@available(anyAppleOS 26.0, *)
	func specialValues() throws {
		let inf: RealDecimal128 = RealDecimal128.infinity
		let nan: RealDecimal128 = RealDecimal128.nan
		for value in [nan, inf, -inf] {
			#expect(RealDecimal128.sin(value).isNaN)
			#expect(RealDecimal128.cos(value).isNaN)
			#expect(RealDecimal128.tan(value).isNaN)
			#expect(RealDecimal128.asin(value).isNaN)
			#expect(RealDecimal128.acos(value).isNaN)
		}
		#expect(RealDecimal128.atan(nan).isNaN)
		let halfPi: RealDecimal128 = try Self.number("1.570796326794896619231321691639751")
		#expect(RealDecimal128.atan(inf) == halfPi)
		#expect(RealDecimal128.atan(-inf) == -halfPi)
		let outside: [RealDecimal128] = [try Self.number("1.000000000000000000000000000000001"), 2, -2,
										  try Self.number("-1.000000000000000000000000000000001"), try Self.number("1e6000")]
		for value in outside {
			#expect(RealDecimal128.asin(value).isNaN, "asin(\(value))")
			#expect(RealDecimal128.acos(value).isNaN, "acos(\(value))")
		}
	}

	@Test("asin and acos keep their digits next to one")
	@available(anyAppleOS 26.0, *)
	func nextToOne() throws {
		let below: RealDecimal128 = try Self.number("0.9999999999999999999999999999999999")
		// mpmath: asin(1 - 1e-34), acos(1 - 1e-34) and acos(-(1 - 1e-34)).
		#expect(RealDecimal128.asin(below) == (try Self.number("1.570796326794896605089186067908801")))
		#expect(RealDecimal128.acos(below) == (try Self.number("1.414213562373095048801688724209698e-17")))
		#expect(RealDecimal128.acos(-below) == (try Self.number("3.141592653589793224320507759548552")))
	}

	// MARK: - atan2

	@Test("atan2 follows IEEE 754 and C99 for every signed zero and infinity")
	@available(anyAppleOS 26.0, *)
	func atan2Table() throws {
		let zero: RealDecimal128 = RealDecimal128.zero
		let negativeZero: RealDecimal128 = -RealDecimal128.zero
		let inf: RealDecimal128 = RealDecimal128.infinity
		let pi: RealDecimal128 = try Self.number("3.141592653589793238462643383279503")
		let halfPi: RealDecimal128 = try Self.number("1.570796326794896619231321691639751")
		let quarterPi: RealDecimal128 = try Self.number("0.7853981633974483096156608458198757")
		let threeQuarterPi: RealDecimal128 = try Self.number("2.356194490192344928846982537459627")
		// (y, x, expected)
		let table: [(RealDecimal128, RealDecimal128, RealDecimal128)] = [
			(zero, zero, zero), (negativeZero, zero, negativeZero),
			(zero, negativeZero, pi), (negativeZero, negativeZero, -pi),
			(zero, 3, zero), (negativeZero, 3, negativeZero), (zero, -3, pi), (negativeZero, -3, -pi),
			(3, zero, halfPi), (3, negativeZero, halfPi), (-3, zero, -halfPi), (-3, negativeZero, -halfPi),
			(inf, inf, quarterPi), (inf, -inf, threeQuarterPi), (-inf, inf, -quarterPi), (-inf, -inf, -threeQuarterPi),
			(inf, 3, halfPi), (inf, -3, halfPi), (-inf, 3, -halfPi), (-inf, -3, -halfPi),
			(inf, zero, halfPi), (-inf, negativeZero, -halfPi),
			(3, inf, zero), (-3, inf, negativeZero), (3, -inf, pi), (-3, -inf, -pi),
			(zero, inf, zero), (negativeZero, inf, negativeZero), (zero, -inf, pi), (negativeZero, -inf, -pi)
		]
		for (y, x, expected) in table {
			let got: RealDecimal128 = RealDecimal128.atan2(y: y, x: x)
			#expect(got == expected, "atan2(\(y), \(x)) = \(got), expected \(expected)")
			#expect(got.sign == expected.sign, "sign of atan2(\(y), \(x))")
		}
		#expect(RealDecimal128.atan2(y: RealDecimal128.nan, x: 1).isNaN)
		#expect(RealDecimal128.atan2(y: 1, x: RealDecimal128.nan).isNaN)
		#expect(RealDecimal128.atan2(y: RealDecimal128.nan, x: RealDecimal128.nan).isNaN)
		#expect(RealDecimal128.atan2(y: inf, x: RealDecimal128.nan).isNaN)
	}

	@Test("atan2 puts each quadrant in its own range")
	@available(anyAppleOS 26.0, *)
	func atan2Quadrants() throws {
		// mpmath: atan2(1, 2), atan2(-1, -2), atan2(3, -4), atan2(-3, 4)
		#expect(RealDecimal128.atan2(y: 1, x: 2) == (try Self.number("0.4636476090008061162142562314612144")))
		#expect(RealDecimal128.atan2(y: -1, x: -2) == (try Self.number("-2.677945044588987122248387151818288")))
		#expect(RealDecimal128.atan2(y: 3, x: -4) == (try Self.number("2.498091544796508851659834154562180")))
		#expect(RealDecimal128.atan2(y: -3, x: 4) == (try Self.number("-0.6435011087932843868028092287173226")))
	}

	@Test("atan2 does not form y/x, so an extreme ratio neither overflows nor underflows on the way")
	@available(anyAppleOS 26.0, *)
	func atan2ExtremeRatios() throws {
		let largest: RealDecimal128 = try Self.number("9.999999999999999999999999999999999e6144")
		let smallest: RealDecimal128 = try Self.number("1e-6176")
		let halfPi: RealDecimal128 = try Self.number("1.570796326794896619231321691639751")
		let pi: RealDecimal128 = try Self.number("3.141592653589793238462643383279503")
		// y/x would be 1e12320 or 1e-12320, outside decimal128. The angle is pi/2, or underflows.
		#expect(RealDecimal128.atan2(y: largest, x: smallest) == halfPi)
		#expect(RealDecimal128.atan2(y: largest, x: -smallest) == halfPi)
		#expect(RealDecimal128.atan2(y: smallest, x: largest) == 0)
		#expect(RealDecimal128.atan2(y: -smallest, x: largest).sign == .minus)
		// A negative x with a tiny y is pi less a hair, and with y of either sign is +-pi.
		#expect(RealDecimal128.atan2(y: smallest, x: -largest) == pi)
		#expect(RealDecimal128.atan2(y: -smallest, x: -largest) == -pi)
	}
}
#endif
