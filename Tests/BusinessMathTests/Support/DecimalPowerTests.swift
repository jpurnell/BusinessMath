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

	/// Whether the estimate is within its declared bound, and within half of it.
	@available(anyAppleOS 26.0, *)
	static func judge(_ row: Bound) -> (inside: Bool, wellInside: Bool, reason: String) {
		let name: String = "\(row.kind) pow(\(row.x), \(row.y))"
		let (found, why) = estimate(row)
		guard let estimate = found else { return (false, false, "\(name): no estimate (\(why))") }
		guard estimate.decimalShift == row.shift else {
			return (false, false, "\(name): decimal shift \(estimate.decimalShift), fixture \(row.shift)")
		}
		// The declaration is pinned: a bound tightened without a proof fails here by name.
		guard estimate.bound == .relative(bits: row.bits) else {
			return (false, false, "\(name): declares \(estimate.bound), the fixture recorded \(row.bits) bits")
		}
		guard let high = UInt64(row.high), let middle = UInt64(row.middle), let low = UInt64(row.low) else {
			return (false, false, "\(name): unreadable significand")
		}
		let exact: Float192 = Float192(negative: false, exponent: row.exponent, high: high, middle: middle, low: low)
		let distance: Float192 = estimate.value.subtracting(exact).magnitude
		let bound: Float192 = exact.scaled(byPowerOfTwo: -row.bits)
		// As in DecimalFastPathBoundTests: the fixture's value is within 2^(exponent − 193) of exact, and the subtraction
		// rounds toward zero; both come off the bound, with 2^-60 of it to spare.
		let rounding: Float192 = Float192.one.scaled(byPowerOfTwo: row.exponent - 193)
		let limit: Float192 = bound.subtracting(bound.scaled(byPowerOfTwo: -60)).subtracting(rounding)
		guard !limit.negative, limit.magnitudeIsAtLeast(distance) else {
			return (false, false, "\(name): |estimate − exact| is beyond the declared 2^-\(row.bits)")
		}
		return (true, limit.scaled(byPowerOfTwo: -1).magnitudeIsAtLeast(distance), "")
	}

	@available(anyAppleOS 26.0, *)
	static func checkBounds(kind: String) throws -> (failures: [String], checked: Int, pastHalf: Int) {
		var failures: [String] = []
		var checked: Int = 0
		var pastHalf: Int = 0
		for row in try fixture().bounds where row.kind == kind {
			let verdict = judge(row)
			if verdict.inside {
				checked += 1
				if !verdict.wellInside { pastHalf += 1 }
			} else {
				failures.append(verdict.reason)
			}
		}
		return (failures, checked, pastHalf)
	}

	@Test("The whole-exponent powering estimate is within its declared bound, by mpmath", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func wholePowerEstimatesWithinBound() throws {
		let result = try Self.checkBounds(kind: "W")
		#expect(result.failures.isEmpty, "\(result.failures.count) fail: \(result.failures.prefix(5))")
		#expect(result.checked >= 190, "only \(result.checked) whole-power estimates were checked")
		// The largest measured is 0.34 of the bound. Past half means a margin has been spent: read the derivation again.
		#expect(result.pastHalf == 0, "\(result.pastHalf) whole-power estimates are past half their bound")
	}

	@Test("The e^(y·ln x) estimate is within its declared bound, by mpmath", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func generalEstimatesWithinBound() throws {
		let result = try Self.checkBounds(kind: "G")
		#expect(result.failures.isEmpty, "\(result.failures.count) fail: \(result.failures.prefix(5))")
		#expect(result.checked >= 190, "only \(result.checked) general estimates were checked")
		// The largest measured is 0.49 of the bound (POW_CORRECTLY_ROUNDED.md, section 8).
		#expect(result.pastHalf == 0, "\(result.pastHalf) general estimates are past half their bound")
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

	@Test("A negative base to an odd whole exponent past Int is negative", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func hugeOddExponentKeepsTheSign() throws {
		let result = try Self.checkExact(["hugeWholeSign"])
		#expect(result.count == 3, "\(result.count) cases")
		#expect(result.wrong.isEmpty, "\(result.wrong.count) wrong: \(result.wrong.prefix(4))")
	}
}
#endif
