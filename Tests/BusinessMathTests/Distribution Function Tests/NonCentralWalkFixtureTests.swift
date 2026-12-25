#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// Six fixtures of 2026-12-24 for the non-central cdfs, scored by `NonCentralChi2TFixture`:
///
/// - `nonCentralFWalk.json` (`generate_noncentral_f_walk.py`): the non-central F at non-centralities from 1/2 to 5,000, degrees of
///   freedom from 1 to 600 on either side, `f` from a thirty-second of where the distribution sits to 32 times it, and five cases
///   with 34-digit arguments. The F walked in one word until this date.
/// - `nonCentralTLeftTail.json` (`generate_noncentral_t_left_tail.py`): the non-central t for `t < 0 < delta`, where the series
///   alternates, held to **relative** error. Two oracles that share nothing, the series with extra working digits and the integral
///   over the chi-squared density, agree to 40 digits on every case. Until this date the region was held to absolute error only.
/// - `nonCentralNearUnderflow.json` (`generate_noncentral_near_underflow.py`): all three cdfs where the result is within a few
///   hundred binades of the type's smallest normal number or below it, scored in units in the last place of the expected value
///   (its `ulp`), which below the smallest normal number is the spacing of the subnormals.
/// - `nonCentralTLeftTailOrdinary.json` (`generate_noncentral_t_left_tail_ordinary.py`): `t < 0 < delta` at ordinary arguments,
///   statistics from -3 to -1/512 against non-centralities from 1/32 to 3 at 1 to 1,000 degrees of freedom, by the left-tail
///   fixture's two oracles. It holds both of the function's methods there: in `Double` the alternating series where it cancels by
///   1.5 or less (114 of the 600 cases) and the integral elsewhere; in `RealDecimal128` the integral alone.
/// - `nonCentralTSeriesOrdinary.json` (`generate_noncentral_t_series_ordinary.py`): the same grid with the non-centrality negated,
///   where the series has terms of one sign and nothing cancels. The series is less accurate here than the two older fixtures
///   showed: 3.0 units in the last place in `Double` (at `(-1.5, 100, -0.25)`) and 8.7 in `RealDecimal128` (at
///   `(-1.5, 1000, -0.03125)`), against 1.3 and 2.2 on `nonCentralChi2TLarge.json` and `nonCentralChi2TResiduals.json`, which do
///   not reach a small non-centrality at 100 or more degrees of freedom.
/// - `nonCentralHugeDF.json` (`generate_noncentral_huge_df.py`): the t and the F at 2^42 to 10^15 degrees of freedom, past what
///   the step terms' whole-number powers took until this date (the t answered 1 where the probability is 0.1587).
@Suite("Non-central F walk, t left tail and results near underflow against 40-digit references", .timeLimit(testHangGuard))
struct NonCentralWalkFixtureTests {

	/// One fixture's ceiling for one function in each type.
	struct Entry: Sendable, CustomTestStringConvertible {
		let fixture: String
		let function: String
		/// The largest error allowed in `Double`: relative, or in units in the last place where `inUnits`.
		let double: Double
		/// The same in `RealDecimal128`, as a numeral.
		let decimal: String
		let inUnits: Bool
		/// The fewest cases the fixture must hold for the function in `Double` and in decimal.
		let doubleCases: Int
		let decimalCases: Int

		var testDescription: String { "\(fixture) \(function)" }
	}

	/// About twice what was measured on 2026-12-24, macOS (arm64) and Linux (Starscream, x86_64). In `Double` the two platforms
	/// agree bit for bit except in the left tail, whose integrand takes the platform's `erfc`.
	///
	/// - F walk: 2.69e-16 at `(225.75, 1, 1, 300)` (1.9 units in the last place at worst) and 5.26e-34 at `(5001, 1, 1, 5000)` (1.7
	///   units). On the one-word walk of the day before: see `project/plans/DECIMAL_READINESS.md`.
	/// - Left tail: 2.84e-16 at `(-0.5, 4000, 2)` on macOS (2.0 units; the earlier integrand measured 3.87e-16 there and 1.88e-16
	///   on Linux, which has not been re-measured since the integrand changed); 6.49e-34 at `(-30, 4000, 5)` (1.9 units at worst).
	/// - Near underflow, in units in the last place of the expected value: 0.7, 1.4 and 0.8 in `Double` (chi-squared, t, F) and
	///   0.4, 1.1 and 0.5 in `RealDecimal128`. A result that is correctly rounded is within half a unit; these are within one and
	///   a half (the t was 0.7 in both types with the earlier integrand, at eight times the cost).
	static let entries: [Entry] = [
		Entry(fixture: "nonCentralFWalk", function: "nonCentralF", double: 6e-16, decimal: "1.1e-33", inUnits: false,
			doubleCases: 200, decimalCases: 280),
		Entry(fixture: "nonCentralTLeftTail", function: "nonCentralT", double: 8e-16, decimal: "1.3e-33", inUnits: false,
			doubleCases: 100, decimalCases: 170),
		// Ordinary left tail: 5.71e-16 at `(-1.5, 100, 0.03125)` (2.6 units, the series) and 5.81e-34 at `(-0.5, 1000, 0.75)` (2.2
		// units at worst, the integral). Measured on macOS (arm64) only: the Linux host was down.
		Entry(fixture: "nonCentralTLeftTailOrdinary", function: "nonCentralT", double: 1.2e-15, decimal: "1.2e-33", inUnits: false,
			doubleCases: 600, decimalCases: 600),
		// The series where nothing cancels: 4.56e-16 and 1.22e-33, both at `(-1.5, 1000, -0.03125)` (3.0 and 8.7 units at worst).
		Entry(fixture: "nonCentralTSeriesOrdinary", function: "nonCentralT", double: 9e-16, decimal: "2.5e-33", inUnits: false,
			doubleCases: 600, decimalCases: 600),
		// Huge degrees of freedom: t 2.06e-16 at `(-1, 1e15, 1)` and 3.75e-34 at `(-2, 5e12, 4)` (3.7 units, the integral); F 2.06e-16 at
		// `(0.25, 9, 1e15, 3)` and 3.10e-34 at `(1.5, 4, 1e15, 10)`.
		Entry(fixture: "nonCentralHugeDF", function: "nonCentralT", double: 4.5e-16, decimal: "6e-34", inUnits: false,
			doubleCases: 28, decimalCases: 28),
		Entry(fixture: "nonCentralHugeDF", function: "nonCentralF", double: 4.5e-16, decimal: "6.5e-34", inUnits: false,
			doubleCases: 20, decimalCases: 20),
		Entry(fixture: "nonCentralNearUnderflow", function: "nonCentralChi2", double: 2, decimal: "2", inUnits: true,
			doubleCases: 13, decimalCases: 16),
		Entry(fixture: "nonCentralNearUnderflow", function: "nonCentralT", double: 2, decimal: "2", inUnits: true,
			doubleCases: 14, decimalCases: 14),
		Entry(fixture: "nonCentralNearUnderflow", function: "nonCentralF", double: 2, decimal: "2", inUnits: true,
			doubleCases: 8, decimalCases: 8)
	]

	@Test("Double: every case within its ceiling of mpmath, on every platform", arguments: entries)
	func doubleCases(entry: Entry) throws {
		let fixture = try NonCentralChi2TFixture.load(entry.fixture)
		let measured = NonCentralChi2TFixture.measure(
			entry.function, in: fixture, ceiling: entry.double, useDoubleHalf: true, inUnits: entry.inUnits, parse: { Double($0) })
		#expect(measured.cases >= entry.doubleCases, "\(entry.testDescription) has \(measured.cases) Double cases")
		#expect(measured.failures.isEmpty, "\(entry.testDescription): \(measured.failures)")
		// In units the error is taken against the expected value as the type holds it, so a correctly rounded result measures
		// zero: there is nothing a ceiling of two units could be loose against.
		guard !entry.inUnits else { return }
		#expect(measured.worst >= entry.double / 10, "\(entry.testDescription): worst \(measured.worst) at \(measured.worstArguments) is far below its ceiling \(entry.double)")
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: every case within its ceiling of mpmath", arguments: entries)
	@available(anyAppleOS 26.0, *)
	func decimalCases(entry: Entry) throws {
		let ceiling: RealDecimal128 = try #require(RealDecimal128(entry.decimal))
		let fixture = try NonCentralChi2TFixture.load(entry.fixture)
		let measured = NonCentralChi2TFixture.measure(
			entry.function, in: fixture, ceiling: ceiling, useDoubleHalf: false, inUnits: entry.inUnits, parse: { RealDecimal128($0) })
		#expect(measured.cases >= entry.decimalCases, "\(entry.testDescription) has \(measured.cases) decimal cases")
		#expect(measured.failures.isEmpty, "\(entry.testDescription): \(measured.failures)")
		guard !entry.inUnits else { return }
		let floor: RealDecimal128 = ceiling / 10
		#expect(measured.worst >= floor, "\(entry.testDescription): worst \(measured.worst) at \(measured.worstArguments) is far below its ceiling \(ceiling)")
	}
	#endif

	/// The left-tail fixture is the alternating region and nothing else, and reaches results `Double` cannot hold.
	@Test("The left-tail fixture is all t < 0 < delta, down to results below Double's range")
	func leftTailIsTheAlternatingRegion() throws {
		let fixture = try NonCentralChi2TFixture.load("nonCentralTLeftTail")
		let outside = fixture.cases.filter { !$0.arguments[0].hasPrefix("-") || $0.arguments[2].hasPrefix("-") }.count
		#expect(outside == 0, "\(outside) cases outside t < 0 < delta")
		let scaled = fixture.cases.filter { $0.scale != nil }.count
		#expect(scaled == 0, "\(scaled) cases held to absolute error")
		let belowDouble = fixture.cases.filter { $0.doubleArguments == nil }.count
		#expect(belowDouble >= 6, "\(belowDouble) cases below Double's range")
	}

	/// For `t < 0 < delta` the function returns the alternating series' sum where the series measured its own cancellation at
	/// ``nonCentralTLeftTailCancellationLimit(_:)`` or less, and the integral's value everywhere else: on the ordinary grid, which
	/// holds both kinds, each case's answer is exactly the one or the other.
	@Test("t < 0 < delta: the series answers at a cancellation of 1.5 or less and the integral everywhere else")
	func leftTailChoosesByMeasuredCancellation() throws {
		let limit: Double = nonCentralTLeftTailCancellationLimit(Double.self)
		#expect(limit.bitPattern == (1.5).bitPattern)
		let fixture = try NonCentralChi2TFixture.load("nonCentralTLeftTailOrdinary")
		var bySeries = 0
		var byIntegral = 0
		for item in fixture.cases {
			let t: Double = try #require(Double(item.arguments[0]))
			let df: Int = try #require(Int(item.arguments[1]))
			let delta: Double = try #require(Double(item.arguments[2]))
			#expect(t < 0 && delta > 0, "\(item.arguments) is outside t < 0 < delta")
			let nu: Double = Double(df)
			let size: Double = -t
			let square: Double = size * size
			let whole: Double = square + nu
			let words = nonCentralTBetaArgument(absoluteT: size, nu: nu, x: square / whole, y: nu / whole)
			let series = try nonCentralTLeftTailSeries(nu: nu, delta: delta, x: words.x, y: words.y)
			let got: Double = try nonCentralTCDF(t: t, df: df, delta: delta)
			if series.cancellation <= limit {
				bySeries += 1
				#expect(got.bitPattern == series.value.bitPattern, "\(item.arguments): cancellation \(series.cancellation), \(got) is not the series' \(series.value)")
			} else {
				byIntegral += 1
				let integral = try nonCentralTLeftTailIntegral(absoluteT: size, nu: nu, delta: delta)
				#expect(got.bitPattern == integral.value.bitPattern, "\(item.arguments): cancellation \(series.cancellation), \(got) is not the integral's \(integral.value)")
			}
		}
		#expect(bySeries >= 100, "\(bySeries) cases answered by the series")
		#expect(byIntegral >= 400, "\(byIntegral) cases answered by the integral")
	}

	#if canImport(BusinessMathDecimal)
	/// In `RealDecimal128` the series is not used for `t < 0 < delta` at any cancellation: over the 114 cases of the ordinary grid
	/// where it cancels by 1.5 or less it measured 9.0 units in the last place against the integral's 1.1 (2026-12-24).
	@Test("RealDecimal128: t < 0 < delta is always the integral")
	@available(anyAppleOS 26.0, *)
	func decimalLeftTailIsTheIntegral() throws {
		let limit: RealDecimal128 = nonCentralTLeftTailCancellationLimit(RealDecimal128.self)
		#expect(limit == 0)
		let t: RealDecimal128 = try #require(RealDecimal128("-1.5"))
		let delta: RealDecimal128 = try #require(RealDecimal128("0.03125"))
		let got: RealDecimal128 = try nonCentralTCDF(t: t, df: 1000, delta: delta)
		let integral = try nonCentralTLeftTailIntegral(absoluteT: -t, nu: 1000, delta: delta)
		#expect(got == integral.value, "\(got) is not the integral's \(integral.value)")
	}
	#endif

	#if canImport(BusinessMathDecimal)
	/// The continued fraction the decimal integrand takes the normal tail from, against the type's own `erfc` (computed in 100
	/// digits) times its own `exp`, from where the fraction starts to an argument of 36: within two units in the last place. A
	/// fraction cut too short is the failure this guards: at eight terms over the estimate it was 1e-29 off at 25.
	@Test("RealDecimal128: erfc's continued fraction is within two units in the last place of erfc from 3 to 36")
	@available(anyAppleOS 26.0, *)
	func erfcContinuedFractionAgreesWithErfc() throws {
		for text in ["3", "3.25", "4.5", "6", "9.25", "13", "20", "25", "30", "36"] {
			let x: RealDecimal128 = try #require(RealDecimal128(text))
			let scaled: RealDecimal128 = try #require(erfcScaledByContinuedFraction(x))
			let square: RealDecimal128 = x * x
			let got: RealDecimal128 = scaled * RealDecimal128.exp(-square)
			let expected: RealDecimal128 = RealDecimal128.erfc(x)
			let gap: RealDecimal128 = got - expected
			let units: RealDecimal128 = abs(gap) / expected.ulp
			#expect(units <= 2, "x = \(text): \(got) against \(expected), \(units) units")
		}
		let below: RealDecimal128? = erfcScaledByContinuedFraction(try #require(RealDecimal128("2.5")))
		#expect(below == nil)
	}
	#endif

	/// The integral's cost at ordinary arguments: the nodes of a call, which were 258 on average over this grid, and 733 at one
	/// degree of freedom, before the integrand was taken relative to the grid's origin and its left side summed in closed form.
	@Test("The left-tail integral takes at most 150 nodes at ordinary arguments, at any degrees of freedom from 1 to 1,000")
	func leftTailIntegralNodeCount() throws {
		let fixture = try NonCentralChi2TFixture.load("nonCentralTLeftTailOrdinary")
		var most = 0
		var total = 0
		for item in fixture.cases {
			let t: Double = try #require(Double(item.arguments[0]))
			let df: Int = try #require(Int(item.arguments[1]))
			let delta: Double = try #require(Double(item.arguments[2]))
			let integral = try nonCentralTLeftTailIntegral(absoluteT: -t, nu: Double(df), delta: delta)
			most = max(most, integral.nodes)
			total += integral.nodes
		}
		#expect(most <= 150, "\(most) nodes at most")
		#expect(total <= 100 * fixture.cases.count, "\(total) nodes over \(fixture.cases.count) cases")
		#expect(total >= 40 * fixture.cases.count, "\(total) nodes over \(fixture.cases.count) cases is fewer than the rule can need")
	}

	/// Which refusal: the left-tail integral's, for degrees of freedom whose half is 2^52 or more.
	@Test("t < 0 < delta at 2^53 degrees of freedom is refused by the left-tail integral")
	func leftTailRefusesAShapePastTwoWords() throws {
		let degrees: Int = 1 << 53
		do {
			let value: Double = try nonCentralTCDF(t: -1, df: degrees, delta: 1)
			Issue.record("answered \(value)")
		} catch let BusinessMathError.calculationFailed(operation, reason, _) {
			#expect(operation == "nonCentralTCDF")
			#expect(reason.contains("too many for the left-tail integral"), "\(reason)")
		}
	}

	/// Which refusal: the beta step term's, for a shape of 2^52 beside one of 4 or less, where no form of the term has its digits.
	@Test("The incomplete beta's step term refuses a shape of 2^52 beside a shape of 4 or less")
	func betaStepTermRefusesAShapePastTwoWords() throws {
		let arithmetic = DoubleWordArithmetic<Double>()
		let large: Double = 4_503_599_627_370_496
		let x = DoubleWord<Double>(high: 0.25, low: 0)
		let y = DoubleWord<Double>(high: 0.75, low: 0)
		do {
			let term = try walkBetaStepTerm(a: 1.5, b: large, x: x, y: y, arithmetic: arithmetic)
			Issue.record("answered \(arithmetic.collapsed(term))")
		} catch let BusinessMathError.calculationFailed(operation, reason, _) {
			#expect(operation == "regularizedIncompleteBeta")
			#expect(reason.contains("past what the function's prefactor can be formed at"), "\(reason)")
		}
	}

	/// The near-underflow fixture has results on both sides of the smallest normal `Double` (2.2e-308).
	@Test("The near-underflow fixture straddles the smallest normal Double")
	func nearUnderflowStraddlesTheFloor() throws {
		let fixture = try NonCentralChi2TFixture.load("nonCentralNearUnderflow")
		let floor: Double = Double.leastNormalMagnitude
		let values = fixture.cases.compactMap { $0.doubleValue.flatMap { Double($0) } }
		let subnormal = values.filter { $0 < floor }.count
		let normal = values.filter { $0 >= floor && $0 < 1e-290 }.count
		#expect(subnormal >= 12, "\(subnormal) subnormal results")
		#expect(normal >= 12, "\(normal) results between the smallest normal Double and 1e-290")
	}
}
