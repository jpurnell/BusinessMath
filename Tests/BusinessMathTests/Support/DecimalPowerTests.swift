#if canImport(BusinessMathDecimal)
@testable import BusinessMathDecimal
import DecimalCore
import Foundation
import Testing
import TestSupport

/// The correctly rounded `pow` of `RealDecimal128` (2026-12-31), checked where a rounded-result comparison cannot see:
/// the raw estimates against their declared bounds, the exact ties, the encodings, and the sign of a negative base.
///
/// `Fixtures/decimalPow.json` is written by `Scripts/reference-fixtures/generate_pow_fixtures.py` from mpmath (400
/// digits) and exact rationals, over inputs drawn by SwiftDeterminism or enumerated by
/// `evidence/2026-12-29_decimal_measure/scripts/pow_cases.py`. `bounds` holds, per estimate, the exact value scaled by
/// `10^-shift` as a 192-bit significand rounded to nearest, and the bound the estimate declared when it was written;
/// `exact` holds results pinned bit for bit. Each test here was run against a mutation that turns it red
/// (`POW_CORRECTLY_ROUNDED.md`, section 9).
@Suite("RealDecimal128 pow: estimates, ties, encodings and signs")
struct DecimalPowerTests {

	struct Bound: Decodable {
		let kind: String
		let x: String
		let y: String
		let shift: Int
		let bits: Int
		let exponent: Int
		let high: String
		let middle: String
		let low: String
	}

	struct Exact: Decodable {
		let group: String
		let x: String
		let y: String
		let expected: String

		enum CodingKeys: String, CodingKey {
			case group = "class"
			case x, y, expected
		}
	}

	struct Fixture: Decodable {
		let bounds: [Bound]
		let exact: [Exact]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "decimalPow", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "decimalPow", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// `sign:coefficient:exponent`, the encoding itself.
	static func parse(_ text: String) -> Decimal128? {
		let fields = text.split(separator: ":")
		guard fields.count == 3, let coefficient = UInt128(String(fields[1])), let exponent = Int(String(fields[2])) else {
			return nil
		}
		return Decimal128(sign: fields[0] == "-" ? .minus : .plus, exponentBitPattern: UInt(exponent + 6176),
						  significandBitPattern: coefficient)
	}

	/// The estimate a bound row describes, or `nil` with the reason.
	@available(anyAppleOS 26.0, *)
	static func estimate(_ row: Bound) -> (DecimalFastPath.Estimate?, String) {
		guard let x = parse(row.x), let y = parse(row.y) else { return (nil, "unreadable") }
		if row.kind == "W" {
			guard let n = Int(exactly: y) else { return (nil, "W with a fractional exponent") }
			return (DecimalFastPath.wholePowerEstimate(x, n), "")
		}
		guard let parts = DecimalFastPath.powerParts(x.magnitude, y) else { return (nil, "no parts") }
		return (parts.estimate, "")
	}

	/// What one bound row came to. The measured error is judged against the bound the estimate itself declares, so a
	/// declaration made tighter fails on the error it no longer covers, not only on the pin.
	struct Verdict {
		/// The estimate declares the bound the fixture recorded.
		var pinned: Bool = false
		/// `|estimate − exact|` is within the bound the estimate declares.
		var inside: Bool = false
		/// Past half, and past three quarters, of that bound.
		var pastHalf: Bool = false
		var pastQuarter: Bool = false
		var pastThreeQuarters: Bool = false
		var reason: String = ""
	}

	@available(anyAppleOS 26.0, *)
	static func judge(_ row: Bound) -> Verdict {
		var verdict: Verdict = Verdict()
		let name: String = "\(row.kind) pow(\(row.x), \(row.y))"
		let (found, why) = estimate(row)
		guard let estimate = found else {
			verdict.reason = "\(name): no estimate (\(why))"
			return verdict
		}
		guard estimate.decimalShift == row.shift else {
			verdict.reason = "\(name): decimal shift \(estimate.decimalShift), fixture \(row.shift)"
			return verdict
		}
		guard case .relative(let bits) = estimate.bound, let high = UInt64(row.high), let middle = UInt64(row.middle),
			  let low = UInt64(row.low) else {
			verdict.reason = "\(name): unreadable row or a bound that is not relative"
			return verdict
		}
		verdict.pinned = bits == row.bits
		let exact: Float192 = Float192(negative: false, exponent: row.exponent, high: high, middle: middle, low: low)
		let distance: Float192 = estimate.value.subtracting(exact).magnitude
		let bound: Float192 = exact.scaled(byPowerOfTwo: -bits)
		// As in DecimalFastPathBoundTests: the fixture's value is within 2^(exponent − 193) of exact, and the subtraction
		// rounds toward zero; both come off the bound, with 2^-60 of it to spare.
		let rounding: Float192 = Float192.one.scaled(byPowerOfTwo: row.exponent - 193)
		let limit: Float192 = bound.subtracting(bound.scaled(byPowerOfTwo: -60)).subtracting(rounding)
		guard !limit.negative, limit.magnitudeIsAtLeast(distance) else {
			verdict.reason = "\(name): |estimate − exact| is beyond the declared 2^-\(bits)"
			return verdict
		}
		verdict.inside = true
		let half: Float192 = limit.scaled(byPowerOfTwo: -1)
		let quarter: Float192 = limit.scaled(byPowerOfTwo: -2)
		verdict.pastHalf = !half.magnitudeIsAtLeast(distance)
		verdict.pastQuarter = !quarter.magnitudeIsAtLeast(distance)
		verdict.pastThreeQuarters = !half.adding(quarter).magnitudeIsAtLeast(distance)
		return verdict
	}

	@available(anyAppleOS 26.0, *)
	static func checkBounds(kind: String) throws -> (failures: [String], checked: Int, pastQuarter: Int, pastHalf: Int, pastThreeQuarters: Int) {
		var failures: [String] = []
		var checked: Int = 0
		var pastQuarter: Int = 0
		var pastHalf: Int = 0
		var pastThreeQuarters: Int = 0
		for row in try fixture().bounds where row.kind == kind {
			let verdict: Verdict = judge(row)
			guard verdict.inside else {
				failures.append(verdict.reason)
				continue
			}
			checked += 1
			if verdict.pastQuarter { pastQuarter += 1 }
			if verdict.pastHalf { pastHalf += 1 }
			if verdict.pastThreeQuarters { pastThreeQuarters += 1 }
		}
		return (failures, checked, pastQuarter, pastHalf, pastThreeQuarters)
	}

	@Test("Every estimate declares the bound recorded with its fixture row", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func declarationsArePinned() throws {
		var moved: [String] = []
		for row in try Self.fixture().bounds {
			let verdict: Verdict = Self.judge(row)
			if !verdict.pinned { moved.append("\(row.kind) pow(\(row.x), \(row.y)): \(verdict.reason.isEmpty ? "declaration moved" : verdict.reason)") }
		}
		#expect(moved.isEmpty, "\(moved.count) declarations differ from the fixture: \(moved.prefix(4))")
	}

	@Test("The whole-exponent powering estimate is within the bound it declares, by mpmath", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func wholePowerEstimatesWithinBound() throws {
		let result = try Self.checkBounds(kind: "W")
		#expect(result.failures.isEmpty, "\(result.failures.count) fail: \(result.failures.prefix(5))")
		#expect(result.checked >= 190, "only \(result.checked) whole-power estimates were checked")
		// The largest measured is 0.34 of the declared bound (0.72 of the derived one; the declaration carries one bit
		// more than the derivation). Past three quarters means the margin is spent: read the derivation again.
		#expect(result.pastThreeQuarters == 0, "\(result.pastThreeQuarters) whole-power estimates are past 3/4 of their bound")
		// Rows past a quarter of the bound, so that a declaration two bits tighter fails here on measured error.
		#expect(result.pastQuarter >= 1, "no whole-power estimate in the fixture is past a quarter of its bound")
	}

	@Test("The e^(y·ln x) estimate is within the bound it declares, by mpmath", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func generalEstimatesWithinBound() throws {
		let result = try Self.checkBounds(kind: "G")
		#expect(result.failures.isEmpty, "\(result.failures.count) fail: \(result.failures.prefix(5))")
		#expect(result.checked >= 190, "only \(result.checked) general estimates were checked")
		// The largest measured is 0.55 of the declared bound and 0.69 of the derived one (POW_CORRECTLY_ROUNDED.md,
		// section 4a): the declaration is the derived bound rounded up to a power of two, so its ratio lies between
		// half and all of the derived ratio. Past three quarters means the margin is spent: read the derivation again.
		#expect(result.pastThreeQuarters == 0, "\(result.pastThreeQuarters) general estimates are past 3/4 of their bound")
		// Rows past half the bound, so that a declaration one bit tighter fails here on measured error.
		#expect(result.pastHalf >= 1, "no general estimate in the fixture is past half its bound")
	}

	/// The `exact` rows of one class: each result must be the expected encoding, bit for bit.
	@available(anyAppleOS 26.0, *)
	static func checkExact(_ classes: Set<String>) throws -> (wrong: [String], count: Int) {
		var wrong: [String] = []
		var count: Int = 0
		for row in try fixture().exact where classes.contains(row.group) {
			guard let x = parse(row.x), let y = parse(row.y), let expected = parse(row.expected) else {
				wrong.append("unreadable \(row.x) \(row.y)")
				continue
			}
			count += 1
			let got: Decimal128 = RealDecimal128.pow(RealDecimal128(raw: x), RealDecimal128(raw: y)).raw
			if got.bitPattern != expected.bitPattern { wrong.append("pow(\(row.x), \(row.y)) = \(got), expected \(row.expected)") }
			if let n = Int(exactly: y) {
				let whole: Decimal128 = RealDecimal128.pow(RealDecimal128(raw: x), n).raw
				if whole.bitPattern != expected.bitPattern { wrong.append("pow(\(row.x), \(n) as Int) = \(whole), expected \(row.expected)") }
			}
		}
		return (wrong, count)
	}

	@Test("A whole power exactly halfway between two 34-digit numbers rounds to even", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func wholeTies() throws {
		let result = try Self.checkExact(["tieWhole", "exactWhole35"])
		#expect(result.count >= 30, "\(result.count) cases")
		#expect(result.wrong.isEmpty, "\(result.wrong.count) wrong: \(result.wrong.prefix(4))")
	}

	@Test("A fractional power exactly halfway between two 34-digit numbers is recognised and rounds to even", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func fractionalTies() throws {
		let result = try Self.checkExact(["tieFraction", "exactFraction"])
		#expect(result.count >= 30, "\(result.count) cases")
		#expect(result.wrong.isEmpty, "\(result.wrong.count) wrong: \(result.wrong.prefix(4))")
	}

	@Test("An exact power by squaring keeps the encoding squaring gives", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func exactSquaringEncoding() throws {
		let result = try Self.checkExact(["exactSquaring"])
		#expect(result.count >= 8, "\(result.count) cases")
		#expect(result.wrong.isEmpty, "\(result.wrong.count) wrong: \(result.wrong.prefix(4))")
	}

	@Test("At the overflow edge and through the subnormals the result is the correctly rounded one", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func edges() throws {
		let result = try Self.checkExact(["edges"])
		#expect(result.count >= 8, "\(result.count) cases")
		#expect(result.wrong.isEmpty, "\(result.wrong.count) wrong: \(result.wrong.prefix(4))")
	}

	@Test("A power exactly halfway between two subnormal results rounds to even at 10^-6176", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func subnormalTies() throws {
		let result = try Self.checkExact(["subnormalTieWhole", "subnormalTieFraction", "subnormalTieReciprocal", "subnormalExact"])
		#expect(result.count >= 60, "\(result.count) cases")
		#expect(result.wrong.isEmpty, "\(result.wrong.count) wrong: \(result.wrong.prefix(4))")
	}

	@Test("A coefficient 2^k (k up to 112) to a negative whole power is correctly rounded and does not trap", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func reciprocalPowersOfTwoDoNotTrap() throws {
		// Until 2026-12-31 these trapped (arithmetic overflow building 5^k in UInt128) for 56 ≤ k ≤ 112 and n ≤ −2, in both
		// overloads; the old pow returned 1.925929944387235853055977942584927E-34 for the first.
		let result = try Self.checkExact(["reciprocalNoTrap"])
		#expect(result.count >= 100, "\(result.count) cases")
		#expect(result.wrong.isEmpty, "\(result.wrong.count) wrong: \(result.wrong.prefix(4))")
	}

	struct Special: Decodable {
		let x: String
		let y: String
		let expected: String
	}

	struct Specials: Decodable {
		let cases: [Special]
	}

	/// `sign:coefficient:exponent`, or inf, -inf, nan.
	static func parseSpecial(_ text: String) -> Decimal128? {
		switch text {
		case "inf": return Decimal128.infinity
		case "-inf": return -Decimal128.infinity
		case "nan": return Decimal128.nan
		default: return parse(text)
		}
	}

	/// What IEEE 754's table calls the result: one, zero+, zero-, inf+, inf-, nan, or finite.
	static func kind(_ value: Decimal128) -> String {
		if value.isNaN { return "nan" }
		if value.isInfinite { return value.sign == .minus ? "inf-" : "inf+" }
		if value.isZero { return value.sign == .minus ? "zero-" : "zero+" }
		return value == 1 ? "one" : "finite"
	}

	@Test("The special cases follow IEEE 754 (as C's pow does), in both overloads, which agree bit for bit", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func specialCasesFollowIEEE() throws {
		// Fixtures/decimalPowSpecials.json: IEEE 754-2019 §9.2.1 by generate_pow_fixtures.py (specials), from the standard's
		// text. Until 2026-12-31 these went through swift-numerics' Double.pow, which returns NaN for any negative base:
		// pow(-2, 0), pow(0, 0), pow(-inf, 3) and pow(-1, inf) were NaN.
		let nested: URL? = Bundle.module.url(forResource: "decimalPowSpecials", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "decimalPowSpecials", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		let fixture: Specials = try JSONDecoder().decode(Specials.self, from: Data(contentsOf: url))
		var wrong: [String] = []
		var overloads: Int = 0
		for row in fixture.cases {
			guard let x = Self.parseSpecial(row.x), let y = Self.parseSpecial(row.y) else {
				wrong.append("unreadable \(row.x) \(row.y)")
				continue
			}
			let got: Decimal128 = RealDecimal128.pow(RealDecimal128(raw: x), RealDecimal128(raw: y)).raw
			if Self.kind(got) != row.expected { wrong.append("pow(\(row.x), \(row.y)) = \(got), IEEE \(row.expected)") }
			if y.isFinite, y == y.rounded(.towardZero), let n = Int(exactly: y) {
				overloads += 1
				let whole: Decimal128 = RealDecimal128.pow(RealDecimal128(raw: x), n).raw
				if whole.bitPattern != got.bitPattern { wrong.append("pow(\(row.x), \(n) as Int) = \(whole), pow(x, y) = \(got)") }
			}
		}
		#expect(fixture.cases.count >= 200, "\(fixture.cases.count) cases")
		#expect(overloads >= 100, "only \(overloads) cases ran both overloads")
		#expect(wrong.isEmpty, "\(wrong.count) wrong: \(wrong.prefix(6))")
	}

	@Test("A negative base to an odd whole exponent past Int is negative", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func hugeOddExponentKeepsTheSign() throws {
		let result = try Self.checkExact(["hugeWholeSign"])
		#expect(result.count == 3, "\(result.count) cases")
		#expect(result.wrong.isEmpty, "\(result.wrong.count) wrong: \(result.wrong.prefix(4))")
	}
}
#endif
