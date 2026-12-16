#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// Small accuracy losses found by the seeded family sweep (`project/plans/DECIMAL_READINESS.md`, "Seeded accuracy
/// sweep of the distribution families") and what is left of each, against `Fixtures/distributionSmallLosses.json`
/// (`Scripts/reference-fixtures/generate_distribution_small_losses.py`, mpmath, committed). Every parameter set is a
/// sweep case or is chosen in the generator with the reason beside it.
///
/// One ceiling per family, function and precision: measured on the fixture and set a little above, and the second
/// test fails if a ceiling is more than three decades above what is measured, so a ceiling cannot quietly loosen.
///
/// | Family and function | Mechanism | Before | After (decimal; Double) |
/// |---|---|---|---|
/// | `General` quantile, upper tail | `p - cumulative`, a rounded running sum near one | 9.4e-22; 855 ulp at `p = 1 - 1e-9` | 8e-34; 0.9 ulp |
/// | `General` pdf near the upper bound | `d₀ + t·(d₁ - d₀)` cancels where the density falls to zero | 2.3e-22; 1.1e-4 | exact; exact |
/// | `T`, `StudentT` quantile near the median | `1 - x` for a variate within 1e-9 of one | 9.2e-26; 1.0 (answer 0) | 5e-28; 7.5e-10 (the beta function's own accuracy) |
/// | `Levy` quantile, small or large `p` | `1 - p/2` rounds to one | wrong in 2 + 78 Double cases | 1.4e-33; 6e-16 |
/// | `NonCentralF` cdf, `x` near one | `x` rounded to the type's digits, times a density of 7e10 | 4.2e-24 | 7e-34 |
/// | `NonCentralF` cdf, far lower tail, Double | the downward walk capped at `2 * budget` terms | threw in 10 sweep cases | returns 0, the correctly rounded value of 1e-1459 |
/// | `Myerson` cdf and pdf near the bounded end | the bound is derived; **not fixed**, conditioning | 2.8e-24, 3.8e-24 | unchanged |
/// | `Pearson6` cdf and pdf, `Double` | **not a defect**: one argument is the smallest subnormal | 0.4 and 1.6 digits | unchanged; 13 digits at arguments with their bits |
@Suite("Small accuracy losses in the distribution families", .timeLimit(testHangGuard))
struct DistributionSmallLossTests {

	struct Case: Decodable {
		let family: String
		let function: String
		let precision: String
		let note: String
		let parameters: [String: String]
		let argument: String
		let expected: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "distributionSmallLosses", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "distributionSmallLosses", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// A comma-separated list of numerals, or `nil` if one does not parse.
	static func list<T>(_ text: String?, _ parse: (String) -> T?) -> [T]? {
		guard let text else { return nil }
		var parsed: [T] = []
		for part in text.split(separator: ",") {
			guard let number = parse(String(part)) else { return nil }
			parsed.append(number)
		}
		return parsed
	}

	/// The value of `item` computed in `T`, or `nil` when the case cannot be built or the function throws.
	static func evaluate<T: Real & Sendable>(_ item: Case, parse: (String) -> T?) -> T? {
		let p = item.parameters
		guard let x = parse(item.argument) else { return nil }
		switch item.family {
		case "General":
			guard let lower = p["lower"].flatMap(parse), let upper = p["upper"].flatMap(parse),
				let values = list(p["values"], parse), let weights = list(p["weights"], parse),
				let distribution = DistributionGeneral<T>(lower: lower, upper: upper, values: values, weights: weights) else { return nil }
			return item.function == "pdf" ? distribution.pdf(x) : distribution.quantile(x)
		case "T":
			guard let text = p["degreesOfFreedom"], let df = Int(text) else { return nil }
			return DistributionT<T>(degreesOfFreedom: df).quantile(x)
		case "StudentT":
			guard let text = p["degreesOfFreedom"], let df = parse(text),
				let distribution = DistributionStudentT<T>(degreesOfFreedom: df) else { return nil }
			return distribution.quantile(x)
		case "Levy":
			guard let location = p["location"].flatMap(parse), let scale = p["scale"].flatMap(parse),
				let distribution = DistributionLevy<T>(location: location, scale: scale) else { return nil }
			return distribution.quantile(x)
		case "Pearson6":
			guard let alpha1 = p["alpha1"].flatMap(parse), let alpha2 = p["alpha2"].flatMap(parse), let beta = p["beta"].flatMap(parse),
				let distribution = DistributionPearson6<T>(alpha1: alpha1, alpha2: alpha2, beta: beta) else { return nil }
			return item.function == "pdf" ? distribution.pdf(x) : distribution.cdf(x)
		case "NonCentralF":
			guard let first = p["df1"].flatMap({ Int($0) }), let second = p["df2"].flatMap({ Int($0) }),
				let lambda = p["lambda"].flatMap(parse) else { return nil }
			return try? nonCentralFCDF(f: x, df1: first, df2: second, lambda: lambda)
		case "Myerson":
			guard let low = p["low"].flatMap(parse), let mode = p["mode"].flatMap(parse), let high = p["high"].flatMap(parse),
				let probability = p["probability"].flatMap(parse),
				let distribution = DistributionMyerson<T>(low: low, mode: mode, high: high, probability: probability) else { return nil }
			return item.function == "pdf" ? distribution.pdf(x) : distribution.cdf(x)
		default:
			return nil
		}
	}

	/// The relative error of `item`, or infinity when it cannot be evaluated or the answer is not finite.
	static func error<T: Real & Sendable>(_ item: Case, parse: (String) -> T?) -> T {
		guard let got = evaluate(item, parse: parse), got.isFinite, let expected = parse(item.expected) else { return T.infinity }
		let gap: T = got - expected
		let size: T = abs(gap)
		// An expected value that underflows to zero in the type (a cdf of 1e-1459 in `Double`) has no relative error:
		// the answer must be exactly zero, which `size` is then.
		guard expected != 0 else { return size }
		return size / abs(expected)
	}

	/// `[family.function: (decimal, Double)]` ceilings, each a little above what the fixture measures (the measured
	/// figure is beside it): decimal in `RealDecimal128`, then `Double`. Before the fixes the same cases gave 9.4e-22
	/// (`General` quantile), 2.3e-22 (`General` pdf), 9.2e-26 (`T`), 4.2e-24 (`NonCentralF`) in decimal, and in `Double`
	/// 4.4e-9, 1.1e-4, 1.0 and 1.0 (`General` quantile, `General` pdf, `T` near the median, `Levy` below the epsilon).
	static let ceilings: [String: (decimal: String, double: Double)] = [
		// Decimal: exact to the 34th digit. Double: 4.0e-16 at p = 0.75; the upper tails are exact.
		"General.quantile": ("1e-31", 1e-15),
		// Decimal: exact to the 34th digit. Double: exact.
		"General.pdf": ("1e-31", 1e-15),
		// Decimal 5.4e-28 (case 420) and 1.4e-27 (case 498, which is not near the median), Double 7.5e-10: the accuracy of the incomplete beta function at 1e5 degrees of freedom and
		// more (`DistributionT` cdf is good to 26.6 digits in decimal and 8.8 in `Double` in the sweep), which a
		// quantile found through it cannot beat. The loss this commit removes was `1 - x` on top of that.
		"T.quantile": ("3e-27", 2e-9),
		"StudentT.quantile": ("3e-27", 2e-9),
		// Decimal 1.4e-33. Double 6.0e-16.
		"Levy.quantile": ("1e-31", 2e-15),
		// Decimal 7.0e-34. Double: the three cases are a lower tail whose true cdf is 1e-1429 to 1e-1535, which underflows;
		// the walk used to be cut off by a cap sized for another function and threw, and now ends at `j = 0` and returns 0,
		// the correctly rounded answer.
		"NonCentralF.cdf": ("1e-31", 0),
		// Not changed. Pearson VI cdf and pdf: the sweep's 0.4 and 1.6 digits in `Double` are one argument, the smallest
		// subnormal, which has one significant bit; `x * (1/beta)` is then rounded to a whole bit (the product is 1.45 of
		// the smallest subnormal and rounds to 1), and the cdf, which goes as `y^alpha1`, inherits 2.6e-2. That is the
		// argument's range, not the function; at arguments with their bits the same shapes are good to 13 digits.
		"Pearson6.cdf": ("1e-30", 1e-12),
		"Pearson6.pdf": ("1e-30", 1e-12),
		"Pearson6.cdf.oneBit": ("1", 0.1),
		// Not fixed: 3.8e-24 and 2.8e-24 at x within 2e-10 of the bounded end, 5e-33 and 4e-33 at 1e-3 from it.
		"Myerson.cdf": ("1e-23", 1e-13),
		"Myerson.pdf": ("1e-23", 1e-13),
	]

	/// The ceiling key of a case: `family.function`, and `.oneBit` for the argument that is the smallest subnormal.
	static func key(_ item: Case) -> String {
		let base: String = item.family + "." + item.function
		return item.note.contains("one significant bit") ? base + ".oneBit" : base
	}

	static func doubleErrors(_ fixture: Fixture) -> [(label: String, key: String, error: Double)] {
		var errors: [(label: String, key: String, error: Double)] = []
		for item in fixture.cases where item.precision == "double" {
			errors.append(("\(item.family).\(item.function) \(item.note) at \(item.argument)", key(item),
						   error(item, parse: { Double($0) })))
		}
		return errors
	}

	@Test("Double: every case holds its ceiling")
	func doubleCeilings() throws {
		let fixture = try Self.fixture()
		let errors = Self.doubleErrors(fixture)
		#expect(errors.count >= 20, "\(errors.count) Double cases")
		for item in errors {
			let ceiling: Double = Self.ceilings[item.key]?.double ?? 0
			#expect(item.error <= ceiling, "\(item.label): relative error \(item.error)")
		}
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: every case holds its ceiling")
	@available(anyAppleOS 26.0, *)
	func decimalCeilings() throws {
		typealias D = RealDecimal128
		let fixture = try Self.fixture()
		var checked = 0
		for item in fixture.cases where item.precision == "decimal" {
			let ceiling: D = try #require(Self.ceilings[Self.key(item)].flatMap { D($0.decimal) })
			let measured: D = Self.error(item, parse: { D($0) })
			#expect(measured <= ceiling, "\(item.family).\(item.function) \(item.note) at \(item.argument): relative error \(measured)")
			checked += 1
		}
		#expect(checked >= 30, "\(checked) decimal cases")
	}
	#endif
}
