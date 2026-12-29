#if canImport(BusinessMathDecimal)
@testable import BusinessMathDecimal
import DecimalCore
import Foundation
import Testing
import TestSupport

/// The one thing the fast paths' correctness rests on, checked directly: every raw estimate lies within
/// the error bound it declares.
///
/// `DecimalFastPathTests` compares rounded results, and a rounded result cannot show a false bound: a bound
/// that is wrong by a factor of 100,000 still rounds correctly unless the exact value happens to lie within
/// the violation of a tie, about one argument in 2^50. An independent review showed exactly that (a bound
/// overstated by 9 bits, and one bit of `ln 10` flipped at `2^-170`, each passed every rounding test). So
/// this suite compares the estimate itself with mpmath's value, and it was run against those two mutations
/// and against one in each other function's constants before it was trusted: each turns it red
/// (`DECIMAL_READINESS.md`, "Review of the fast paths").
///
/// `Fixtures/decimalFastPathBounds.json` is written by `Scripts/reference-fixtures/check_fast_path.py
/// --bound-fixture` from mpmath 1.4.1: per function the 120 arguments of 12,000 seeded draws whose estimate
/// came closest to its bound and 80 spread through the rest, each with the exact value as a 192-bit
/// significand and the bound the estimate claimed; and near ties of `exp` and `log` built by formula, whose
/// distance from the tie runs from 1e-33 to 1e-14 of a last place.
@Suite("RealDecimal128 fast paths: every estimate within its declared bound")
struct DecimalFastPathBoundTests {

	struct Case: Decodable {
		let function: String
		let x: String
		let shift: Int
		let kind: String
		let bound: Int
		let negative: Bool
		let exponent: Int
		let high: String
		let middle: String
		let low: String
	}

	struct Tie: Decodable {
		let function: String
		let x: String
		let expected: String
		let distance: Double
	}

	struct Fixture: Decodable {
		let cases: [Case]
		let ties: [Tie]
		let logOfFourEMinus324: String
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "decimalFastPathBounds", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "decimalFastPathBounds", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// What one case came to.
	enum Outcome: Equatable {
		/// The estimate is within half its declared bound.
		case wellInside
		/// The estimate is within its declared bound, but past half of it.
		case inside
		/// The case could not be judged, or the estimate is outside its bound; the text says which.
		case failed(String)
	}

	/// Judges one case: the estimate of the function at `x` against the fixture's exact value.
	@available(anyAppleOS 26.0, *)
	static func judge(_ item: Case) -> Outcome {
		let name: String = "\(item.function)(\(item.x))"
		guard let function = DecimalFastPath.Function(rawValue: item.function), let x = RealDecimal128(item.x),
			  let high = UInt64(item.high), let middle = UInt64(item.middle), let low = UInt64(item.low) else {
			return .failed("\(name): unreadable case")
		}
		guard let estimate = DecimalFastPath.estimate(function, x.raw) else {
			return .failed("\(name): no estimate, where the fixture has one")
		}
		guard estimate.decimalShift == item.shift else {
			return .failed("\(name): decimal shift \(estimate.decimalShift), fixture \(item.shift)")
		}
		// The declaration itself is pinned: a bound that was tightened without a proof fails here by name.
		let declared: ZivRounding.Bound = item.kind == "R"
			? ZivRounding.Bound.relative(bits: item.bound) : ZivRounding.Bound.absolute(exponent: item.bound)
		guard estimate.bound == declared else {
			return .failed("\(name): declares \(estimate.bound), the fixture recorded \(declared)")
		}
		let exact: Float192 = Float192(negative: item.negative, exponent: item.exponent, high: high, middle: middle, low: low)
		let distance: Float192 = estimate.value.subtracting(exact).magnitude
		let bound: Float192
		switch declared {
		case .relative(let bits): bound = exact.magnitude.scaled(byPowerOfTwo: -bits)
		case .absolute(let power): bound = Float192.one.scaled(byPowerOfTwo: power)
		}
		// The fixture's value is the exact one rounded to 192 bits: within half a unit of its last place,
		// `2^(exponent − 193)`. The subtraction above rounds toward zero, under `2^-191` of the distance.
		// Taking both from the bound, with `2^-60` of the bound to spare, keeps the test on the safe side.
		let rounding: Float192 = Float192.one.scaled(byPowerOfTwo: item.exponent - 193)
		let spare: Float192 = bound.scaled(byPowerOfTwo: -60)
		let limit: Float192 = bound.subtracting(spare).subtracting(rounding)
		guard !limit.negative, limit.magnitudeIsAtLeast(distance) else {
			return .failed("\(name): |estimate − exact| is beyond the declared \(declared)")
		}
		let halfLimit: Float192 = limit.scaled(byPowerOfTwo: -1)
		return halfLimit.magnitudeIsAtLeast(distance) ? .wellInside : .inside
	}

	@Test("Every raw estimate is within the bound it declares, by mpmath", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func estimatesWithinDeclaredBounds() throws {
		let fixture: Fixture = try Self.fixture()
		var failures: [String] = []
		var checked: [String: Int] = [:]
		var pastHalf: [String: Int] = [:]
		for item in fixture.cases {
			switch Self.judge(item) {
			case .wellInside:
				checked[item.function, default: 0] += 1
			case .inside:
				checked[item.function, default: 0] += 1
				pastHalf[item.function, default: 0] += 1
			case .failed(let reason):
				failures.append(reason)
			}
		}
		#expect(failures.isEmpty, "\(failures.count) estimates fail their bound: \(failures.prefix(5))")
		// Every function, not one: 200 cases each when the fixture was written.
		for name in ["erf", "erfc", "exp", "log", "logGamma", "sin", "cos", "tan", "atan", "gamma"] {
			let count: Int = checked[name, default: 0]
			#expect(count >= 190, "\(name): only \(count) estimates were checked against their bound")
			// The largest error measured is 0.39 of a bound (log, beside one). An estimate past half its
			// bound means a margin has been spent, and the derivation should be read again before it ships.
			let spent: Int = pastHalf[name, default: 0]
			#expect(spent == 0, "\(name): \(spent) estimates are past half their declared bound")
		}
	}

	/// The public function, by name.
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

	@Test("Near ties of exp and log are right, and the fast path declines the ones no 192-bit estimate can settle", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func nearTies() throws {
		let fixture: Fixture = try Self.fixture()
		var wrong: [String] = []
		var declinedInside: Int = 0
		var decidedOutside: Int = 0
		for tie in fixture.ties {
			guard let function = DecimalFastPath.Function(rawValue: tie.function), let x = RealDecimal128(tie.x),
				  let expected = RealDecimal128(tie.expected) else {
				wrong.append("unreadable tie \(tie.function)(\(tie.x))")
				continue
			}
			let got: RealDecimal128 = Self.publicValue(function, x)
			if got != expected { wrong.append("\(tie.function)(\(tie.x)) = \(got), expected \(tie.expected)") }
			let fast: Decimal128? = DecimalFastPath.value(function, x.raw)
			if let decided = fast, decided != expected.raw {
				wrong.append("fast \(tie.function)(\(tie.x)) = \(decided), expected \(tie.expected)")
			}
			// The undecided window is at least one unit of 2^-64 of a last place either side of the tie,
			// which is 10^-19.27. Nothing nearer than 10^-19.6 (2^-65) may be decided, whatever the bound.
			if tie.distance < -19.6 {
				if fast != nil { wrong.append("fast \(tie.function)(\(tie.x)) was decided at 10^\(tie.distance) of a last place from a tie") }
				declinedInside += 1
			} else if fast != nil {
				decidedOutside += 1
			}
		}
		#expect(wrong.isEmpty, "\(wrong.count) wrong: \(wrong.prefix(5))")
		// The ties have to lie on both sides of the window, or they do not test it.
		#expect(declinedInside >= 600, "only \(declinedInside) ties lie inside the window")
		#expect(decidedOutside >= 150, "only \(decidedOutside) near ties outside the window were decided")
	}

	@Test("log(4e-324), half a thousandth of a last place from a tie, is the correctly rounded value")
	@available(anyAppleOS 26.0, *)
	func logOfATinyArgument() throws {
		// mpmath: ln(4e-324) = −744.65127576895091100299476707481766…: 0.499 of a last place from …177 and
		// 0.501 from …176. The 38-digit fixed-point log returned …176. This is the digit that moved the
		// measured ceiling of the decimal Gamma density in `SubnormalArgumentTests` from 7.3e-31 to 7.9e-31:
		// with it right, the rounding of `(shape − 1)·log x` adds to the next rounding where it used to cancel.
		let fixture: Fixture = try Self.fixture()
		let x: RealDecimal128 = try #require(RealDecimal128("4e-324"))
		let expected: RealDecimal128 = try #require(RealDecimal128(fixture.logOfFourEMinus324))
		let written: RealDecimal128 = try #require(RealDecimal128("-744.6512757689509110029947670748177"))
		let got: RealDecimal128 = RealDecimal128.log(x)
		#expect(expected == written, "the fixture's value is \(expected)")
		#expect(got == expected, "log(4e-324) = \(got)")
	}

	@Test("logGamma beside 1 and 2, where the fast path declines and the reference relies on an absolute 1e-97")
	@available(anyAppleOS 26.0, *)
	func logGammaBesideItsZeros() throws {
		// `Wide.ln` is accurate in absolute terms only. The smallest results it is trusted with are these:
		// log Γ within one last place of 1 or 2, about 4e-34 to 6e-34 in size, where 1e-97 absolute is still
		// more than 60 digits. Expected values are mpmath's, from the committed fast-path fixture.
		let wanted: Set<String> = [
			"1.000000000000000000000000000000001", "0.9999999999999999999999999999999999",
			"2.000000000000000000000000000000001", "1.999999999999999999999999999999999"
		]
		let fixture = try DecimalFastPathTests.fixture()
		var seen: Int = 0
		var problems: [String] = []
		for item in fixture.cases where item.function == "logGamma" && wanted.contains(item.x) {
			let x: RealDecimal128 = try #require(RealDecimal128(item.x))
			let expected: RealDecimal128 = try #require(RealDecimal128(item.value))
			seen += 1
			let got: RealDecimal128 = RealDecimal128.logGamma(x)
			if got != expected { problems.append("logGamma(\(item.x)) = \(got), expected \(item.value)") }
			let fast: Decimal128? = DecimalFastPath.value(.logGamma, x.raw)
			if fast != nil { problems.append("logGamma(\(item.x)) was decided by the fast path") }
		}
		#expect(seen >= 4, "the fixture holds \(seen) of the four neighbours of 1 and 2")
		#expect(problems.isEmpty, "\(problems)")
	}
}
#endif
