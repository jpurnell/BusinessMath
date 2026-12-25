#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// The values behind two kinds of recording, written out one to a line, so that a recording which has to change can be checked
/// value by value against an exact one before it is changed (`Scripts/reference-fixtures/check_rerecorded_values.py`):
///
/// - the folds of `HoistedConstantBitIdentityTests` (a fold is a hash, and says nothing of the values in it), and
/// - the rows of `DoubleSamplingPinTests` that go through the incomplete gamma or beta.
///
/// Every list written here is also folded or digested the way the recording test does it and compared with that test's own
/// result, so what is written is exactly what is recorded. The files are written only where `RERECORD_DUMP_DIR` names a
/// directory; the comparisons that cost nothing run always.
@Suite("The values behind the recorded folds and pins, for checking a re-recording", .timeLimit(testHangGuard))
struct ReRecordDumpTests {

	static let directory: String? = ProcessInfo.processInfo.environment["RERECORD_DUMP_DIR"]

	static func write(_ lines: [String], to name: String) throws {
		guard let directory else { return }
		let text = lines.joined(separator: "\n") + "\n"
		try text.write(toFile: directory + "/" + name, atomically: true, encoding: .utf8)
	}

	static func hex(_ value: Double) -> String { String(value.bitPattern, radix: 16) }

	typealias Draw = HoistedConstantBitIdentityTests.Draw

	/// The six `Double` functions of the fold test, in its order and under its names.
	static let doubleFunctions: [(String, @Sendable (Draw) throws -> Double)] = [
		("invGammaLower", { try inverseRegularizedLowerIncompleteGamma(p: $0.p, a: $0.a) }),
		("invGammaUpper", { try inverseRegularizedUpperIncompleteGamma(q: $0.p, a: $0.a) }),
		("invBeta", { try inverseRegularizedIncompleteBeta(p: $0.p, a: $0.a, b: $0.b) }),
		("gammaLower", { regularizedLowerIncompleteGamma(a: $0.a, x: $0.b) }),
		("gammaUpper", { regularizedUpperIncompleteGamma(a: $0.a, x: $0.b) }),
		("beta", { try regularizedIncompleteBeta(x: $0.p, a: $0.a, b: $0.b) })
	]

	@Test("Double: the values written fold to what HoistedConstantBitIdentityTests folds")
	func doubleFoldValues() throws {
		let grids = try HoistedConstantBitIdentityTests.fixtureGrids()
		let folds = try HoistedConstantBitIdentityTests.doubleFolds()
		var lines: [String] = []
		for (label, gridName) in [("main", "main"), ("large", "largeDouble")] {
			let rows = try HoistedConstantBitIdentityTests.grid(gridName, in: grids)
			for (name, function) in Self.doubleFunctions {
				var fold = HoistedConstantBitIdentityTests.Fold()
				for (index, row) in rows.enumerated() {
					do {
						let value: Double = try function(row)
						fold.add(value.bitPattern)
						lines.append("double.\(label).\(name)\t\(index)\t\(Self.hex(row.p))\t\(Self.hex(row.a))\t\(Self.hex(row.b))\t\(Self.hex(value))")
					} catch {
						fold.addMarker()
						lines.append("double.\(label).\(name)\t\(index)\t\(Self.hex(row.p))\t\(Self.hex(row.a))\t\(Self.hex(row.b))\tTHREW")
					}
				}
				let key = "double.\(label).\(name)"
				#expect(fold.text == folds[key], "\(key): the values written fold to \(fold.text)")
			}
		}
		#expect(lines.count == 6 * 2300, "\(lines.count) values")
		try Self.write(lines, to: "hoisted_double.tsv")
	}

	#if canImport(BusinessMathDecimal)
	/// Only where a directory is named: the decimal folds are thousands of solves.
	@Test("RealDecimal128: the values written fold to what HoistedConstantBitIdentityTests folds", .enabled(if: directory != nil, "needs RERECORD_DUMP_DIR"))
	@available(anyAppleOS 26.0, *)
	func decimalFoldValues() throws {
		let grids = try HoistedConstantBitIdentityTests.fixtureGrids()
		let functions: [(String, @Sendable (RealDecimal128, RealDecimal128, RealDecimal128) throws -> RealDecimal128)] = [
			("invGammaLower", { p, a, _ in try inverseRegularizedLowerIncompleteGamma(p: p, a: a) }),
			("invGammaUpper", { p, a, _ in try inverseRegularizedUpperIncompleteGamma(q: p, a: a) }),
			("invBeta", { p, a, b in try inverseRegularizedIncompleteBeta(p: p, a: a, b: b) })
		]
		var lines: [String] = []
		var written: [String: String] = [:]
		for (label, gridName) in [("main", "main"), ("large", "largeDecimal")] {
			let rows = try HoistedConstantBitIdentityTests.grid(gridName, in: grids)
			for (name, function) in functions {
				var fold = HoistedConstantBitIdentityTests.Fold()
				for (index, row) in rows.enumerated() {
					let p = RealDecimal128(shortest: row.p)
					let a = RealDecimal128(shortest: row.a)
					let b = RealDecimal128(shortest: row.b)
					do {
						let value: RealDecimal128 = try function(p, a, b)
						let bits: UInt128 = value.raw.bitPattern
						fold.add(UInt64(truncatingIfNeeded: bits))
						fold.add(UInt64(truncatingIfNeeded: bits >> 64))
						lines.append("decimal.\(label).\(name)\t\(index)\t\(p)\t\(a)\t\(b)\t\(value)")
					} catch {
						fold.addMarker()
						lines.append("decimal.\(label).\(name)\t\(index)\t\(p)\t\(a)\t\(b)\tTHREW")
					}
				}
				written["decimal.\(label).\(name)"] = fold.text
			}
		}
		// The fold of the values written is itself written, to be set beside what the fold test prints (it is the same
		// computation; running that test as well would double twenty minutes of solves).
		for key in written.keys.sorted() { lines.append("# fold\t\(key)\t\(written[key] ?? "")") }
		#expect(written.count == 6)
		try Self.write(lines, to: "hoisted_decimal.tsv")
	}
	#endif

	/// A row's values, and the uniforms its draws are the quantiles of where it draws by inverse transform.
	struct Row {
		let draws: [Double]
		let functions: [Double]
		/// `quantile(uniforms[i]) == draws[i]`, bit for bit, for every draw; `nil` for a row that draws some other way.
		let uniforms: [Double]?
	}

	/// The two ways a row turns the generator into the uniform it takes the quantile of: `ContinuousDistribution`'s default,
	/// and `DistributionStudentT`'s (another mapping of the same bits, kept off the closed ends).
	static func uniformStreams() -> [[Double]] {
		var first = DeterministicRNG(seed: DoubleSamplingPinTests.seed)
		var second = DeterministicRNG(seed: DoubleSamplingPinTests.seed)
		var plain: [Double] = []
		var clamped: [Double] = []
		for _ in 0..<DoubleSamplingPinTests.drawCount {
			plain.append(Double.openUnitRandom(using: &first))
			let u: Double = openUnitUniform(Double.self, using: &second)
			clamped.append(Swift.min(Swift.max(u, Double.ulpOfOne), 1 - Double.ulpOfOne))
		}
		return [plain, clamped]
	}

	/// Writes a counting row's values as `DoubleSamplingPinTests.discrete` takes them, having checked they digest to its pin.
	static func counting<D: DiscreteDistribution>(_ name: String, _ distribution: D, pins: [String: DoubleSamplingPinTests.Pin], into lines: inout [String]) throws where D.T == Double {
		var values: [Double] = []
		var labels: [String] = []
		for k in DoubleSamplingPinTests.counts {
			values.append(distribution.pmf(k))
			labels.append("pmf \(k)")
		}
		for k in DoubleSamplingPinTests.counts {
			values.append(distribution.cdf(k))
			labels.append("cdf \(k)")
		}
		for p in DoubleSamplingPinTests.probabilities {
			values.append(Double(distribution.quantile(p)))
			labels.append("quantile \(Self.hex(p))")
		}
		let draws = DoubleSamplingPinTests.draws(distribution)
		let pin = DoubleSamplingPinTests.pin(draws: draws, functions: values)
		#expect(pin == pins[name], "\(name): the values written are not the pinned row's")
		for (label, value) in zip(labels, values) { lines.append("\(name)\t\(label)\t0\t\(Self.hex(value))") }
		for (index, value) in draws.enumerated() { lines.append("\(name)\tcount\t\(index)\t\(Self.hex(value))") }
	}

	/// A row's 200 draws and 27 function values, as `DoubleSamplingPinTests.continuous` takes them.
	static func probe<D: ContinuousDistribution>(_ distribution: D) -> Row where D.T == Double {
		var values: [Double] = []
		for x in DoubleSamplingPinTests.points { values.append(distribution.pdf(x)) }
		for x in DoubleSamplingPinTests.points { values.append(distribution.cdf(x)) }
		for p in DoubleSamplingPinTests.probabilities { values.append(distribution.quantile(p)) }
		let draws = DoubleSamplingPinTests.draws(distribution)
		// The stream whose quantiles are the draws themselves, if there is one: what the checker may take the exact quantile of.
		let matching = uniformStreams().first { stream in
			zip(stream, draws).allSatisfy { pair in distribution.quantile(pair.0).bitPattern == pair.1.bitPattern }
		}
		return Row(draws: draws, functions: values, uniforms: matching)
	}

	/// The rows of `DoubleSamplingPinTests` that go through the incomplete gamma or beta, built as that test builds them.
	static func familyRows() throws -> [(String, Row)] {
		[
			("Erlang", Self.probe(try #require(DistributionErlang<Double>(stages: 3, scale: 2)))),
			("Pearson5", Self.probe(try #require(DistributionPearson5<Double>(alpha: 3, beta: 2)))),
			("Pearson6", Self.probe(try #require(DistributionPearson6<Double>(alpha1: 3, alpha2: 4, beta: 2)))),
			("BetaGeneralised", Self.probe(try #require(DistributionBetaGeneralised<Double>(shape1: 2, shape2: 3, min: -1, max: 9)))),
			("BetaSubjective", Self.probe(try #require(DistributionBetaSubjective<Double>(min: -1, likely: 3, mean: 3.5, max: 9)))),
			("ChiSquaredWhole", Self.probe(DistributionChiSquared<Double>(degreesOfFreedom: 5))),
			("ChiSquaredFractional", Self.probe(try #require(DistributionChiSquared<Double>(realDegreesOfFreedom: 2.5)))),
			("F", Self.probe(DistributionF<Double>(df1: 4, df2: 7))),
			("T", Self.probe(DistributionT<Double>(degreesOfFreedom: 5))),
			("StudentT", Self.probe(try #require(DistributionStudentT<Double>(degreesOfFreedom: 5.5))))
		]
	}

	/// `DistributionStudentT`'s quantile at the two uniforms its pinned row draws from that the first version of the checker
	/// reported furthest from exact, one beside the median and one in the tail, against mpmath at 50 digits (a Newton iteration on
	/// the exact distribution function). The quantile is within one unit in the last place at both; the 10,741 units reported for
	/// the first was the checker taking another row's uniform, one unit in the last place away, for this row's.
	@Test("StudentT's quantile beside the median and in the tail is within a unit of the exact one")
	func studentQuantileAtItsDrawnUniforms() throws {
		let distribution = try #require(DistributionStudentT<Double>(degreesOfFreedom: 5.5))
		// The uniform's bits and the nearest `Double` to the exact quantile (0.0001460214718588107400459 and
		// -5.397013953962452999463).
		let cases: [(UInt64, Double)] = [
			(0x3fe0_0074_c467_056e, 0.00014602147185881074),
			(0x3f51_ff30_8a61_dd00, -5.397013953962453)
		]
		for (bits, exact) in cases {
			let got: Double = distribution.quantile(Double(bitPattern: bits))
			let distance: Double = abs(got - exact) / exact.ulp
			#expect(distance <= 1, "quantile(\(Double(bitPattern: bits))) = \(got), \(distance) units from \(exact)")
		}
	}

	@Test("Double: the pinned rows' values written digest to what DoubleSamplingPinTests pins")
	func pinnedRowValues() throws {
		var pins: [String: DoubleSamplingPinTests.Pin] = [:]
		for (name, pin) in try DoubleSamplingPinTests.closedFormRows() + DoubleSamplingPinTests.sampledAndCountingRows() { pins[name] = pin }
		var lines: [String] = []
		let rows = try Self.familyRows()
		#expect(rows.count == 10)
		for (name, values) in rows {
			let pin = DoubleSamplingPinTests.pin(draws: values.draws, functions: values.functions)
			#expect(pin == pins[name], "\(name): the values written are not the pinned row's")
			for (index, value) in values.draws.enumerated() { lines.append("\(name)\tdraw\t\(index)\t\(Self.hex(value))") }
			let labels: [String] = DoubleSamplingPinTests.points.map { "pdf \($0)" } + DoubleSamplingPinTests.points.map { "cdf \($0)" }
				+ DoubleSamplingPinTests.probabilities.map { "quantile \(Self.hex($0))" }
			#expect(labels.count == values.functions.count)
			for (label, value) in zip(labels, values.functions) { lines.append("\(name)\t\(label)\t0\t\(Self.hex(value))") }
		}
		#expect(lines.count == 10 * 227, "\(lines.count) values")
		// The four counting rows: their 23 function values, and their draws (whole numbers, which the checker can only compare
		// with the old tree's: a draw that moved is reported as unchecked).
		try Self.counting("Poisson", try #require(DistributionPoisson<Double>(lambda: 4.2)), pins: pins, into: &lines)
		try Self.counting("HyperGeometric", try #require(DistributionHyperGeometric<Double>(draws: 10, successes: 12, population: 40)), pins: pins, into: &lines)
		try Self.counting("NegativeBinomial", try #require(DistributionNegativeBinomial<Double>(successes: 3, p: 0.4)), pins: pins, into: &lines)
		try Self.counting("Logarithmic", try #require(DistributionLogarithmic<Double>(p: 0.6)), pins: pins, into: &lines)
		try Self.write(lines, to: "pinned_rows.tsv")
		// Each inverse-transform row's uniforms, which reproduce its draws through its own quantile bit for bit (found above):
		// the checker forms each draw's exact value from them. A row that draws another way has none.
		var uniforms: [String] = []
		var inverseTransformRows = 0
		for (name, values) in rows {
			guard let stream = values.uniforms else { continue }
			inverseTransformRows += 1
			for (index, uniform) in stream.enumerated() { uniforms.append("\(name)\t\(index)\t\(Self.hex(uniform))") }
		}
		#expect(inverseTransformRows >= 6, "\(inverseTransformRows) rows draw by inverse transform")
		try Self.write(uniforms, to: "pinned_uniforms.tsv")
	}
}
