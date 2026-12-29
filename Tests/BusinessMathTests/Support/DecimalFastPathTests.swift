#if canImport(BusinessMathDecimal)
@testable import BusinessMathDecimal
import DecimalCore
import Foundation
import Numerics
import Testing
import TestSupport

/// The fast paths of `exp`, `log`, `logGamma`, `erf` and `erfc` against mpmath: every result the fast
/// path returns, and every result the public function returns, is the correctly rounded 34-digit value.
///
/// `Fixtures/decimalFastPath.json` is written by `Scripts/reference-fixtures/check_fast_path.py --fixture`
/// from mpmath 1.4.1 at 120 digits: each function's structured points (the exact cases' neighbours, the
/// ends of each range, the arguments where the method changes) and the first 1,200 draws of the
/// committed sweep (`decimal-sweep ziv`, seed 20261221). No expected value comes from the library.
///
/// The fixture is a sample. The evidence at scale is the committed sweep: 200,000 draws per function,
/// each checked against mpmath, including that every raw estimate lies within the error bound it claims
/// (`DECIMAL_READINESS.md`, "The fast paths").
@Suite("RealDecimal128 fast paths against mpmath")
struct DecimalFastPathTests {

	struct Case: Decodable {
		let function: String
		let x: String
		let value: String
	}

	struct Fixture: Decodable {
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "decimalFastPath", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "decimalFastPath", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The public function, by the fixture's name for it.
	@available(anyAppleOS 26.0, *)
	static func publicValue(_ function: DecimalFastPath.Function, _ x: RealDecimal128) -> RealDecimal128 {
		switch function {
		case .exp: return RealDecimal128.exp(x)
		case .log: return RealDecimal128.log(x)
		case .logGamma: return RealDecimal128.logGamma(x)
		case .erf: return RealDecimal128.erf(x)
		case .erfc: return RealDecimal128.erfc(x)
		case .sin: return RealDecimal128.sin(x)
		case .cos: return RealDecimal128.cos(x)
		case .tan: return RealDecimal128.tan(x)
		case .atan: return RealDecimal128.atan(x)
		case .gamma: return RealDecimal128.gamma(x)
		}
	}

	/// The fewest fixture cases each function's fast path must decide: about nine tenths of the number
	/// it decided when the fixture was written (exp 1,204, log 1,229, logGamma 743, erf 800, erfc 654).
	/// The rest of a function's cases lie outside the fast path's range or are the deliberately hard
	/// ones, and the reference path answers them.
	///
	/// The trigonometric functions were added on 2026-12-29 with the same rule, counted by
	/// ``DecimalFastPath/value(_:_:)``, which leaves a sine or cosine that rounds to ±1 to the reference: cos decided
	/// 773 (921 by the estimate's rounding alone); sin (at most 916), tan (833) and atan (1,024) take about nine tenths.
	static let decidedFloor: [String: Int] = [
		"exp": 1_100, "log": 1_100, "logGamma": 670, "erf": 720, "erfc": 590,
		"sin": 820, "cos": 690, "tan": 750, "atan": 920,
		// gamma, 2026-12-29: 791 decided by rounding, less about a tenth that the encoding rule leaves to the reference.
		"gamma": 620
	]

	@Test("Every fast result and every public result is mpmath's correctly rounded value", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func correctlyRounded() throws {
		let fixture: Fixture = try Self.fixture()
		var decided: [String: Int] = [:]
		var fastWrong: [String] = []
		var publicWrong: [String] = []
		var unread: Int = 0
		for item in fixture.cases {
			guard let function = DecimalFastPath.Function(rawValue: item.function),
				  let x = RealDecimal128(item.x), let expected = RealDecimal128(item.value) else {
				unread += 1
				continue
			}
			if let fast = DecimalFastPath.value(function, x.raw) {
				decided[item.function, default: 0] += 1
				if fast != expected.raw { fastWrong.append("\(item.function)(\(item.x)) = \(fast), expected \(item.value)") }
			}
			let got: RealDecimal128 = Self.publicValue(function, x)
			if got != expected { publicWrong.append("\(item.function)(\(item.x)) = \(got), expected \(item.value)") }
		}
		#expect(unread == 0, "fixture cases that could not be read")
		#expect(fixture.cases.count >= 5_000, "the fixture holds \(fixture.cases.count) cases")
		#expect(fastWrong.isEmpty, "\(fastWrong.count) fast results are not correctly rounded: \(fastWrong.prefix(5))")
		#expect(publicWrong.isEmpty, "\(publicWrong.count) public results are not correctly rounded: \(publicWrong.prefix(5))")
		// The fixture has to reach the fast path, or it proves nothing about it.
		for (name, floor) in Self.decidedFloor.sorted(by: { $0.key < $1.key }) {
			let count: Int = decided[name, default: 0]
			#expect(count >= floor, "\(name): the fast path decided \(count) fixture cases, expected at least \(floor)")
		}
	}

	@Test("With every bound weakened, what is still decided is still right, and the rest falls back", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func weakenedBounds() throws {
		// The true bounds leave about one random argument in 10^17 undecided, so the undecided branch
		// would never run here. Weakening each bound by 60 bits widens the window to about 2^-4 of a last
		// place on the tightest function and far past it on the loosest: a real share of the fixture is
		// then undecided, and none of the decided results may change, because a weaker bound is still true.
		let fixture: Fixture = try Self.fixture()
		var decided: Int = 0
		var undecided: Int = 0
		var wrong: [String] = []
		for item in fixture.cases {
			guard let function = DecimalFastPath.Function(rawValue: item.function),
				  let x = RealDecimal128(item.x), let expected = RealDecimal128(item.value),
				  let estimate = DecimalFastPath.estimate(function, x.raw) else { continue }
			let sharp: Decimal128? = DecimalFastPath.rounded(estimate).value
			let weak: Decimal128? = DecimalFastPath.rounded(estimate, widenedBy: 60).value
			guard sharp != nil else { continue }
			if let value = weak {
				decided += 1
				if value != expected.raw { wrong.append("\(item.function)(\(item.x)) = \(value), expected \(item.value)") }
			} else {
				undecided += 1
			}
		}
		#expect(wrong.isEmpty, "\(wrong.count) results decided under a weakened bound are wrong: \(wrong.prefix(5))")
		#expect(decided >= 2_000, "only \(decided) cases were decided under the weakened bound")
		#expect(undecided >= 200, "only \(undecided) cases fell back under the weakened bound")
	}

	@Test("The exact cases are exact, and the special values are the function's own")
	@available(anyAppleOS 26.0, *)
	func exactAndSpecialValues() {
		#expect(RealDecimal128.exp(0) == 1)
		#expect(RealDecimal128.log(1) == 0)
		#expect(RealDecimal128.logGamma(1) == 0)
		#expect(RealDecimal128.logGamma(2) == 0)
		#expect(RealDecimal128.erf(0) == 0)
		#expect(RealDecimal128.erfc(0) == 1)
		#expect(RealDecimal128.exp(RealDecimal128.infinity) == RealDecimal128.infinity)
		#expect(RealDecimal128.exp(-RealDecimal128.infinity) == 0)
		#expect(RealDecimal128.exp(RealDecimal128.nan).isNaN)
		#expect(RealDecimal128.log(0) == -RealDecimal128.infinity)
		#expect(RealDecimal128.log(-1).isNaN)
		#expect(RealDecimal128.log(RealDecimal128.infinity) == RealDecimal128.infinity)
		#expect(RealDecimal128.logGamma(0) == RealDecimal128.infinity)
		#expect(RealDecimal128.logGamma(-3) == RealDecimal128.infinity)
		#expect(RealDecimal128.erf(RealDecimal128.infinity) == 1)
		#expect(RealDecimal128.erfc(RealDecimal128.infinity) == 0)
		#expect(RealDecimal128.exp(20_000) == RealDecimal128.infinity)
		#expect(RealDecimal128.exp(-20_000) == 0)
	}

	@Test("The fast path declines what it may not estimate")
	@available(anyAppleOS 26.0, *)
	func declined() throws {
		var answered: [String] = []
		for function in DecimalFastPath.Function.allCases {
			for x in [Decimal128.nan, Decimal128.zero, Decimal128.infinity, -Decimal128.infinity] {
				let value: Decimal128? = DecimalFastPath.value(function, x)
				if value != nil { answered.append("\(function.rawValue)(\(x))") }
			}
		}
		// (function, argument): the exact cases, the arguments with no real value, the ends of a range.
		let table: [(DecimalFastPath.Function, String)] = [
			(.log, "1"), (.log, "-2"), (.logGamma, "1"), (.logGamma, "2"), (.logGamma, "-2.5"), (.erf, "6"),
			(.erfc, "-6"), (.exp, "1e-41"), (.exp, "20000"), (.logGamma, "1e30"), (.logGamma, "1e-200")
		]
		for (function, text) in table {
			let x: Decimal128 = try #require(Decimal128(text))
			let value: Decimal128? = DecimalFastPath.value(function, x)
			if value != nil { answered.append("\(function.rawValue)(\(text))") }
		}
		#expect(answered.isEmpty, "the fast path answered \(answered)")
	}

	@Test("Results whose rounding is settled far below the 34th digit are right, and the ties come from the reference path")
	@available(anyAppleOS 26.0, *)
	func hardRoundings() throws {
		// (function, argument, mpmath's value at 120 digits rounded to 34, whether the exact value is
		// within 10^-30 of a last place of a tie). A tie that close cannot be decided by a 57-digit
		// estimate, so the fast path must decline it; a value that close to a 34-digit number can be,
		// because both sides of it round to that number.
		//
		// exp(5e-34) = 1 + 5e-34 + 1.25e-67: a tie but for the third term, which lifts it.
		// exp(-5e-35) = 1 − 5e-35 + 1.25e-69: the tie between 1 − 1e-34 and 1, lifted to 1.
		// exp(1.5e-33) = 1 + 1.5e-33 + 1.125e-66: a tie, lifted.
		// log(1 − 1e-33) = −(1e-33 + 5e-67 + 3.3e-100): a tie but for the third term.
		// log(1 + 3e-33) = 3e-33 − 4.5e-66 + 9e-99: a tie, lifted.
		// log(1 + 1e-33) = 1e-33 − 5e-67 + 3.3e-100: 9.99…995e-34 exactly, plus 3e-67 of it. Not a tie.
		let table: [(DecimalFastPath.Function, String, String, Bool)] = [
			(.exp, "5e-34", "1.000000000000000000000000000000001", true),
			(.exp, "-5e-35", "1.000000000000000000000000000000000", true),
			(.exp, "1.5e-33", "1.000000000000000000000000000000002", true),
			(.log, "0.999999999999999999999999999999999", "-1.000000000000000000000000000000001e-33", true),
			(.log, "1.000000000000000000000000000000003", "2.999999999999999999999999999999996e-33", true),
			(.log, "1.000000000000000000000000000000001", "9.999999999999999999999999999999995e-34", false)
		]
		for (function, argument, expectedText, isTie) in table {
			let x: RealDecimal128 = try #require(RealDecimal128(argument))
			let expected: RealDecimal128 = try #require(RealDecimal128(expectedText))
			let got: RealDecimal128 = Self.publicValue(function, x)
			#expect(got == expected, "\(function.rawValue)(\(argument)) = \(got), expected \(expectedText)")
			let fast: Decimal128? = DecimalFastPath.value(function, x.raw)
			if isTie {
				#expect(fast == nil, "\(function.rawValue)(\(argument)) is a tie to 10^-30, yet the fast path decided it")
			} else {
				let wanted: Decimal128? = expected.raw
				#expect(fast == wanted, "\(function.rawValue)(\(argument)): the fast path gave \(String(describing: fast))")
			}
		}
	}

	@Test("A tiny argument of exp gives one, on either side")
	@available(anyAppleOS 26.0, *)
	func tinyExponent() throws {
		for text in ["1e-41", "-1e-41", "9.999999999999999999999999999999999e-41", "1e-6000", "-1e-6176"] {
			let x: RealDecimal128 = try #require(RealDecimal128(text))
			let got: RealDecimal128 = RealDecimal128.exp(x)
			#expect(got == 1, "exp(\(text))")
		}
	}
}
#endif
