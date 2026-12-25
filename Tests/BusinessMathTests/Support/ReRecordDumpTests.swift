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

	/// A row's 200 draws and 27 function values, as `DoubleSamplingPinTests.continuous` takes them.
	static func probe<D: ContinuousDistribution>(_ distribution: D) -> (draws: [Double], functions: [Double]) where D.T == Double {
		var values: [Double] = []
		for x in DoubleSamplingPinTests.points { values.append(distribution.pdf(x)) }
		for x in DoubleSamplingPinTests.points { values.append(distribution.cdf(x)) }
		for p in DoubleSamplingPinTests.probabilities { values.append(distribution.quantile(p)) }
		return (DoubleSamplingPinTests.draws(distribution), values)
	}

	/// The rows of `DoubleSamplingPinTests` that go through the incomplete gamma or beta, built as that test builds them.
	static func familyRows() throws -> [(String, (draws: [Double], functions: [Double]))] {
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
		try Self.write(lines, to: "pinned_rows.tsv")
		// The uniforms a row draws from where it draws by `ContinuousDistribution`'s default, `quantile(openUnitRandom)`: the
		// checker reads them to form each draw's exact value, and decides per row whether the row draws that way.
		var generator = DeterministicRNG(seed: DoubleSamplingPinTests.seed)
		var uniforms: [String] = []
		for index in 0..<DoubleSamplingPinTests.drawCount {
			let uniform: Double = Double.openUnitRandom(using: &generator)
			uniforms.append("\(index)\t\(Self.hex(uniform))")
		}
		try Self.write(uniforms, to: "pinned_uniforms.tsv")
	}
}
