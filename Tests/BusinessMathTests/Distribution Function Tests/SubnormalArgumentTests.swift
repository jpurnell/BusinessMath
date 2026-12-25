#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// Distribution `pdf` and `cdf` at arguments in and just above the subnormal range, against `Fixtures/subnormalArguments.json`
/// (`Scripts/reference-fixtures/generate_subnormal_arguments.py`, mpmath at 800 digits, committed).
///
/// `DistributionChiSquared.cdf` computed `regularizedLowerIncompleteGamma(a: shape, x: x / 2)`. Below twice the smallest
/// normal number `x / 2` is rounded (ties to even) to a subnormal that has lost bits, so the cdf was wrong by about `shape`
/// times the relative rounding of the half: 3.9e-4 at the seeded sweep's case 301 of region 3 (degrees of freedom 0.0592,
/// x = 77 units of 2^-1074). The other families that halve, scale, square or invert their argument are measured at the same
/// points; a family that holds its accuracy has a row here that says so.
@Suite("Distribution functions at subnormal and near-subnormal arguments", .timeLimit(testHangGuard))
struct SubnormalArgumentTests {

	struct Case: Decodable {
		let family: String
		let precision: String
		let parameters: [String: String]
		let function: String
		let argument: String
		let kind: String
		let value: String
	}

	struct Fixture: Decodable {
		let reference: String
		let cases: [Case]
	}

	struct FixtureMissing: Error {}

	static func fixture() throws -> Fixture {
		let nested: URL? = Bundle.module.url(forResource: "subnormalArguments", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "subnormalArguments", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureMissing() }
		return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
	}

	/// The family named `name` at the numerals `p`, read in `T`; `nil` when a parameter is missing or the type refuses it.
	static func build<T: Real & Sendable>(_ name: String, _ p: [String: String], _ read: (String) -> T?) -> (any ContinuousDistribution<T>)? {
		func n(_ key: String) -> T? { p[key].flatMap(read) }
		func i(_ key: String) -> Int? { p[key].flatMap { Int($0) } }
		switch name {
		case "ChiSquared":
			guard let df = n("degreesOfFreedom") else { return nil }
			return DistributionChiSquared(realDegreesOfFreedom: df)
		case "Gamma":
			guard let shape = n("shape"), let scale = n("scale") else { return nil }
			return DistributionGamma(shape: shape, scale: scale)
		case "Erlang":
			guard let stages = i("stages"), let scale = n("scale") else { return nil }
			return DistributionErlang(stages: stages, scale: scale)
		case "Exponential":
			guard let lambda = n("lambda") else { return nil }
			return DistributionExponential(lambda)
		case "Weibull":
			guard let shape = n("shape"), let scale = n("scale") else { return nil }
			return DistributionWeibull(shape: shape, scale: scale)
		case "Rayleigh":
			guard let scale = n("scale") else { return nil }
			return DistributionRayleigh(scale: scale)
		case "LogNormal":
			guard let mean = n("logMean"), let deviation = n("logStdDev") else { return nil }
			return DistributionLogNormal(logMean: mean, logStdDev: deviation)
		case "Pareto2":
			guard let scale = n("scale"), let shape = n("shape") else { return nil }
			return DistributionPareto2(scale: scale, shape: shape)
		case "Levy":
			guard let location = n("location"), let scale = n("scale") else { return nil }
			return DistributionLevy(location: location, scale: scale)
		case "Pearson5":
			guard let alpha = n("alpha"), let beta = n("beta") else { return nil }
			return DistributionPearson5(alpha: alpha, beta: beta)
		case "Pearson6":
			guard let alpha1 = n("alpha1"), let alpha2 = n("alpha2"), let beta = n("beta") else { return nil }
			return DistributionPearson6(alpha1: alpha1, alpha2: alpha2, beta: beta)
		case "F":
			guard let first = i("df1"), let second = i("df2") else { return nil }
			return DistributionF<T>(df1: first, df2: second)
		case "StudentT":
			guard let df = n("degreesOfFreedom") else { return nil }
			return DistributionStudentT(degreesOfFreedom: df)
		case "Burr12":
			guard let location = n("location"), let scale = n("scale"), let shape1 = n("shape1"), let shape2 = n("shape2") else { return nil }
			return DistributionBurr12(location: location, scale: scale, shape1: shape1, shape2: shape2)
		case "Dagum":
			guard let location = n("location"), let scale = n("scale"), let shape1 = n("shape1"), let shape2 = n("shape2") else { return nil }
			return DistributionDagum(location: location, scale: scale, shape1: shape1, shape2: shape2)
		case "LogLogistic":
			guard let location = n("location"), let scale = n("scale"), let shape = n("shape") else { return nil }
			return DistributionLogLogistic(location: location, scale: scale, shape: shape)
		case "Frechet":
			guard let location = n("location"), let scale = n("scale"), let shape = n("shape") else { return nil }
			return DistributionFrechet(location: location, scale: scale, shape: shape)
		case "FatigueLife":
			guard let location = n("location"), let scale = n("scale"), let shape = n("shape") else { return nil }
			return DistributionFatigueLife(location: location, scale: scale, shape: shape)
		case "InverseGaussian":
			guard let mu = n("mu"), let lambda = n("lambda") else { return nil }
			return DistributionInverseGaussian(mu: mu, lambda: lambda)
		case "Beta":
			guard let alpha = n("alpha"), let beta = n("beta") else { return nil }
			return DistributionBeta(alpha: alpha, beta: beta)
		case "Kumaraswamy":
			guard let shape1 = n("shape1"), let shape2 = n("shape2"), let low = n("min"), let high = n("max") else { return nil }
			return DistributionKumaraswamy(shape1: shape1, shape2: shape2, min: low, max: high)
		default:
			return nil
		}
	}

	/// The worst relative error per `family function` over the `exact` cases, with the case that produced it. The key says
	/// `subnormal` when the argument is below the smallest normal number and `large` when it is above the fourth root of the
	/// largest finite number (1e77 in `Double`), so that each region the fixes are about is a figure of its own. Every `underflow` case is checked here too: the true value is below the type's normal range, so the answer must
	/// be finite, non-negative and below that range (zero or a subnormal), never `nan` and never a plausible number.
	static func worst<T: Real & Sendable>(precision: String, floor: T, _ read: (String) -> T?) throws -> [String: (error: T, note: String)] {
		let fixture = try fixture()
		var worst: [String: (error: T, note: String)] = [:]
		for item in fixture.cases where item.precision == precision {
			guard let distribution = build(item.family, item.parameters, read), let x = read(item.argument),
				let exact = read(item.value) else {
				Issue.record("\(item.family) \(item.parameters): the case did not build")
				continue
			}
			let got: T = item.function == "pdf" ? distribution.pdf(x) : distribution.cdf(x)
			if item.kind == "underflow" {
				let small: Bool = got.isFinite && got >= 0 && got < floor
				#expect(small, "\(item.family) \(item.function) \(item.parameters) x = \(item.argument): \(got) where the true value is \(item.value)")
				continue
			}
			let gap: T = got - exact
			let size: T = abs(gap)
			let error: T = got.isFinite ? size / abs(exact) : T.infinity
			let largeFloor: T = T.greatestFiniteMagnitude.squareRoot().squareRoot()
			let region: String = x < T.leastNormalMagnitude ? " subnormal" : (x > largeFloor ? " large" : "")
			let key = "\(item.family) \(item.function)\(region)"
			if worst[key] == nil || error > (worst[key]?.error ?? 0) {
				worst[key] = (error, "\(item.parameters) x = \(item.argument): \(got) against \(item.value)")
			}
		}
		return worst
	}

	/// The worst relative error per `family function` measured on 2026-12-19 (fixture of 2,219 cases: 792 `exact` and 947 `underflow` in `Double`, 480 in `RealDecimal128`),
	/// rounded up to two digits. A key that is absent measured 0 against the oracle rounded to `Double` and is held to 1e-15.
	///
	/// Two scales appear, and they are different things. The `subnormal` cdf of the gamma family (`ChiSquared`, `Gamma`) is
	/// 2.0e-16 and 2.1e-16, one unit in the last place: that is the path this commit added (a power and a factor, no series).
	/// The other figures, 1e-14 to 2e-13, are the conditioning of `exp(a · log x - …)` for a logarithm of about -700 (700 times
	/// 1.1e-16 is 7.7e-14) and were there before: the pdfs assemble a log density, and the cdfs above the normal range go
	/// through the series prefix `exp(a · log x - x - lgamma(a))`. Nothing here is within an ulp except where said.
	static let doubleCeilings: [String: Double] = [
		"Beta cdf": 3e-14,
		"Beta cdf subnormal": 2.5e-14,
		"Beta pdf": 2.2e-14,
		"Beta pdf subnormal": 3.5e-14,
		"Burr12 cdf subnormal": 3.3e-14,
		"Burr12 pdf": 6.5e-14,
		"Burr12 pdf large": 4.5e-14,
		"Burr12 pdf subnormal": 3.6e-14,
		"ChiSquared cdf": 2.8e-14,
		"ChiSquared cdf subnormal": 2.5e-16,
		"ChiSquared pdf": 7.8e-14,
		"ChiSquared pdf subnormal": 1.3e-13,
		"Dagum cdf": 2.3e-16,
		"Dagum cdf subnormal": 4.3e-14,
		"Dagum pdf": 1.4e-13,
		"Dagum pdf large": 8.2e-14,
		"Dagum pdf subnormal": 1.4e-13,
		"Erlang cdf": 2.6e-14,
		"Erlang pdf": 4.8e-14,
		"F cdf": 4.5e-14,
		"F cdf subnormal": 6e-14,
		"F pdf": 5.2e-14,
		"F pdf large": 8.7e-14,
		"F pdf subnormal": 4.7e-14,
		"Frechet pdf large": 6.3e-14,
		"Gamma cdf": 2.6e-14,
		"Gamma cdf subnormal": 2.5e-16,
		"Gamma pdf": 1.6e-13,
		"Gamma pdf subnormal": 1.6e-13,
		"Kumaraswamy cdf": 2.3e-14,
		"Kumaraswamy cdf subnormal": 3e-14,
		"Kumaraswamy pdf": 2.4e-14,
		"Kumaraswamy pdf subnormal": 3e-14,
		"Levy pdf large": 5.8e-14,
		"LogLogistic cdf": 4.7e-15,
		"LogLogistic cdf subnormal": 2.7e-14,
		"LogLogistic pdf": 7.5e-14,
		"LogLogistic pdf large": 1.2e-14,
		"LogLogistic pdf subnormal": 1.8e-13,
		"Pareto2 pdf large": 6.7e-14,
		"Pearson5 pdf large": 2.1e-14,
		"Pearson6 cdf": 6.5e-14,
		"Pearson6 cdf subnormal": 1.9e-13,
		"Pearson6 pdf": 9e-14,
		"Pearson6 pdf large": 9.9e-14,
		"Pearson6 pdf subnormal": 9e-14,
		"StudentT pdf": 4.3e-16,
		"StudentT pdf large": 1.1e-13,
		"StudentT pdf subnormal": 4.3e-16,
		"Weibull cdf subnormal": 3e-14,
		"Weibull pdf": 1.2e-13,
		"Weibull pdf subnormal": 8.7e-14
	]

	/// Where a platform's C library measures differently from arm64 macOS's, its own measured ceiling for that key
	/// (``CMathLibrary``). Measured 2026-12-24 on all three platforms over every key of ``doubleCeilings``: every key but these
	/// two came out identical to the last digit on arm64 macOS, x86_64 macOS and x86_64 Linux.
	///
	/// `StudentT pdf` and `StudentT pdf subnormal` are one case, `ν = 0.05` at an argument whose `log1p(t²/ν)` is 0, so the
	/// density is `exp(lgamma(0.525) - lgamma(0.025) - log(0.05π)/2)`. The two log gammas are near 0.52 and 3.68 and their
	/// difference is formed in `Double`, so the density carries about one unit in the last place of 3.68 (4.4e-16, relative)
	/// whatever the library: 3.0 units in the last place of the exact density on arm64 macOS and Linux (3.85e-16), 4.0 on x86_64
	/// macOS (5.135e-16). The one input that differs is `lgamma(0.525)`: `0x3fe0caf92c5102e6` on arm64 macOS and glibc (0.25
	/// units in the last place from the exact value, correctly rounded), `...02e5` on x86_64 macOS (0.75 units, not). That is
	/// the platform's last bit, not an inaccuracy of this library, so the ceiling there is that platform's measurement, rounded
	/// up to two digits as above.
	static let doubleCeilingsByPlatform: [CMathLibrary: [String: Double]] = [
		.darwinX86_64: ["StudentT pdf": 5.2e-16, "StudentT pdf subnormal": 5.2e-16],
	]

	/// The ceiling for `key` on this platform: its own measurement where it has one, otherwise arm64 macOS's.
	static func doubleCeiling(_ key: String) -> Double {
		doubleCeilingsByPlatform[CMathLibrary.current]?[key] ?? doubleCeilings[key] ?? 1e-15
	}

	@Test("Double: the reproducing case of the seeded sweep, the cdf at 77 subnormal units")
	func reproducer() throws {
		let df = Double(bitPattern: 0x3fae553d5cfc04f2)
		let x = Double(bitPattern: 77)
		let distribution = try #require(DistributionChiSquared<Double>(realDegreesOfFreedom: df))
		let exact: Double = try #require(Double("2.999798486900650610171e-10"))
		let got: Double = distribution.cdf(x)
		let gap: Double = got - exact
		let error: Double = abs(gap) / exact
		// Before the fix 3.87e-4 (the library returned 2.998637124681431354072e-10). After it the answer is the correctly
		// rounded oracle value on Darwin (error 0, measured with a ceiling of 1e-30); one ulp, 2.2e-16, is allowed for another
		// platform's `pow` and `exp`.
		let ceiling: Double = 2.3e-16
		#expect(error <= ceiling, "cdf \(got) against \(exact): relative error \(error)")
	}

	@Test("Double: every family's pdf and cdf at subnormal and near-subnormal arguments hold their measured ceiling")
	func doubleFamilies() throws {
		let worst = try Self.worst(precision: "double", floor: 1e-300) { Double($0) }
		#expect(worst.count >= 50, "\(worst.count) family functions")
		for (key, entry) in worst.sorted(by: { $0.key < $1.key }) {
			let ceiling: Double = Self.doubleCeiling(key)
			#expect(entry.error <= ceiling, "\(key): worst \(entry.error); \(entry.note)")
		}
	}

	#if canImport(BusinessMathDecimal)
	/// The measured worst relative error per `family function` in `RealDecimal128`.
	///
	/// `Gamma pdf` went from 7.3e-31 to 7.9e-31 on 2026-12-21 (measured 7.84e-31, at shape 2.5, scale 0.7,
	/// x = 4e-324), when `exp` and `log` became correctly rounded and the last digit of `log x` changed.
	/// The density there is the exponential of a sum near 1117 formed in 34-digit arithmetic, whose last
	/// place is 1e-30 of the result, so an error of that size is the arithmetic's own, not the functions'.
	static let decimalCeilings: [String: String] = [
		"Burr12 cdf": "6e-34",
		"Burr12 pdf": "8.5e-31",
		"ChiSquared cdf": "9.5e-31",
		"ChiSquared pdf": "7e-31",
		"Erlang cdf": "4.7e-31",
		"Erlang pdf": "9e-32",
		"Gamma cdf": "6e-31",
		"Gamma pdf": "7.9e-31",
		"Pareto2 cdf": "5e-34",
		"Pareto2 pdf": "2e-34",
		"Rayleigh cdf": "8e-34",
		"Rayleigh pdf": "2.5e-34",
		"StudentT pdf": "3e-34",
		"Weibull cdf": "9e-34",
		"Weibull pdf": "1.1e-31"
	]

	@Test("RealDecimal128: the same families at the same magnitudes hold their measured ceiling")
	@available(anyAppleOS 26.0, *)
	func decimalFamilies() throws {
		typealias D = RealDecimal128
		let worst = try Self.worst(precision: "decimal", floor: try #require(D("1e-6000"))) { D($0) }
		#expect(worst.count >= 14, "\(worst.count) family functions")
		for (key, entry) in worst.sorted(by: { $0.key < $1.key }) {
			// A key with no entry measured 0 against the oracle and is held to 1e-33, three digits under the type's epsilon.
			let text: String = Self.decimalCeilings[key] ?? "1e-33"
			let ceiling: D = try #require(D(text))
			#expect(entry.error <= ceiling, "\(key): worst \(entry.error); \(entry.note)")
		}
	}
	#endif
}
