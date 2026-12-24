#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// Option H of `project/plans/proposals/PROPOSAL_decimal_speed.md`: the inverse incomplete gamma and beta hold the constant
/// `logΓ(a)` and `logB(a, b)` for the whole solve instead of recomputing it in every forward evaluation. The change must not move
/// one bit of any result.
///
/// Each function's output over a seeded grid (SwiftDeterminism's `SplitMix64`, seed per function, nothing else drawn) is folded
/// by FNV-1a over the raw bit patterns (`Double.bitPattern`, `Decimal128.bitPattern`), a thrown error folding a fixed marker
/// instead. The expected folds in ``HoistedConstantExpectedFolds`` were generated **before** the change, from the code on
/// `fix/conformance-batch-4` at 37760d57, by this same suite run with `OPTION_H_PRINT=1`; the suite is the generator, so no
/// throwaway script stands between the table and the grid it came from.
///
/// The grids: 2,000 draws per function in the shape range `[0.05, 60]` (log-uniform, which reaches both the direct sums and,
/// above `twoWordShapeFloor()`, the two-word beta) and probabilities in `[1e-6, 1 - 1e-6]`; plus a large-shape grid (shapes to
/// 3,000, which reaches the saddle-point forms) of 300 draws in `Double` and 40 in `RealDecimal128`.
///
/// **The inputs are read, not drawn** (since 2026-12-22). A log-uniform shape is `exp(log(low) + u (log(high) - log(low)))`, and
/// `log` and `exp` come from the platform's C library, whose last bit differs between Darwin and glibc: on Linux (Starscream,
/// Swift 6.4.3) the main and large `Double` grids came out different, the 40-draw decimal grid happened not to, and exactly the
/// folds over the differing grids failed. That run could not say whether the library differs across platforms, only that its
/// inputs did. The grids are now `Fixtures/hoistedConstantDraws.json`, the arm64 macOS draws as bit patterns
/// (`Scripts/reference-fixtures/generate_hoisted_constant_draws.py`, which refuses to run anywhere else), and
/// ``fixtureIsTheDarwinDraws()`` draws them again on arm64 macOS and compares every bit, so the recorded table still describes
/// the grid it came from. (x86_64 macOS draws a different grid too: see ``recordedOnThisPlatform``.)
///
/// With the inputs fixed, the two halves mean different things off Darwin:
///
/// - **`RealDecimal128` runs everywhere and must match the table everywhere.** Its arithmetic is decimal and owns its own
///   elementary functions; none of it calls the C library, so a fold that differs on Linux is a cross-platform defect in
///   `RealDecimal128` and not a property of the platform. This is the test's claim that the decimal inverses are reproducible.
/// - **`Double` runs only on arm64 macOS**, like the transcendental rows of `DoubleSamplingPinTests`: the inverses and the
///   forward functions call `exp`, `log`, `log1p` and `lgamma` from the C library, so their last bits legitimately follow the
///   platform's, and the table holds arm64 macOS's (x86_64 macOS differs as well as Linux: see ``recordedOnThisPlatform``).
///   What this leaves unproven: that option H moved no `Double` bit anywhere else; no pre-change recording exists there, so
///   there is no platform-independent form of this claim. The accuracy of the same six functions against mpmath is held on
///   every platform by `DistributionAccuracyTests`.
@Suite("Option H: hoisting the loop-invariant logGamma is bit-identical", .timeLimit(testHangGuard))
struct HoistedConstantBitIdentityTests {

	static let printing: Bool = ProcessInfo.processInfo.environment["OPTION_H_PRINT"] != nil

	/// FNV-1a over 64-bit words.
	struct Fold {
		var state: UInt64 = 0xcbf29ce484222325
		var count = 0
		mutating func add(_ word: UInt64) {
			state = (state ^ word) &* 0x100000001b3
			count += 1
		}
		mutating func addMarker() { add(0xDEAD_BEEF_DEAD_BEEF) }
		var text: String { "\(String(state, radix: 16)):\(count)" }
	}

	static func unit(_ rng: inout SplitMix64) -> Double {
		Double(rng.next() >> 11) / 9007199254740992.0
	}

	static func logUniform(_ rng: inout SplitMix64, _ low: Double, _ high: Double) -> Double {
		let u: Double = unit(&rng)
		let span: Double = Double.log(high) - Double.log(low)
		let exponent: Double = Double.log(low) + u * span
		return Double.exp(exponent)
	}

	struct Draw {
		let p: Double
		let a: Double
		let b: Double
	}

	/// Whether this platform's C library is the one the `Double` folds and the draw fixture were recorded with: arm64 macOS,
	/// not Darwin in general. On x86_64 macOS (Chromedome, 2026-12-23) Apple's library gave other last bits too: 11 of the 12
	/// `Double` folds differed, and drawing the grids again there differed from the fixture at 15 of the 2,000 main draws and 3
	/// of the 300 large ones (``CMathLibrary``).
	static var recordedOnThisPlatform: Bool { CMathLibrary.current == .darwinArm64 }

	struct Grid: Decodable {
		let seed: String
		let count: Int
		let draws: [[String]]
	}

	struct DrawFixture: Decodable {
		let reference: String
		let grids: [String: Grid]
	}

	struct FixtureUnreadable: Error, CustomStringConvertible {
		let description: String
	}

	static func bitPattern(_ text: String) throws -> Double {
		guard let word = UInt64(text, radix: 16) else { throw FixtureUnreadable(description: "not a bit pattern: \(text)") }
		return Double(bitPattern: word)
	}

	/// The grids of `Fixtures/hoistedConstantDraws.json`, keyed `main`, `largeDouble` and `largeDecimal`.
	static func fixtureGrids() throws -> [String: [Draw]] {
		let nested: URL? = Bundle.module.url(forResource: "hoistedConstantDraws", withExtension: "json", subdirectory: "Fixtures")
		let flat: URL? = Bundle.module.url(forResource: "hoistedConstantDraws", withExtension: "json")
		guard let url = nested ?? flat else { throw FixtureUnreadable(description: "hoistedConstantDraws.json is missing") }
		let fixture = try JSONDecoder().decode(DrawFixture.self, from: Data(contentsOf: url))
		var out: [String: [Draw]] = [:]
		for (name, grid) in fixture.grids {
			var rows: [Draw] = []
			for words in grid.draws {
				guard words.count == 3 else { throw FixtureUnreadable(description: "\(name): a draw of \(words.count) words") }
				rows.append(Draw(p: try bitPattern(words[0]), a: try bitPattern(words[1]), b: try bitPattern(words[2])))
			}
			guard rows.count == grid.count else { throw FixtureUnreadable(description: "\(name): \(rows.count) of \(grid.count) draws") }
			out[name] = rows
		}
		return out
	}

	/// One named grid of the fixture; a missing name throws.
	static func grid(_ name: String, in grids: [String: [Draw]]) throws -> [Draw] {
		guard let rows = grids[name] else { throw FixtureUnreadable(description: "no grid named \(name)") }
		return rows
	}

	/// The draws as the test made them before the fixture, through this platform's `log` and `exp`: the generator that
	/// ``fixtureIsTheDarwinDraws()`` compares with the file on Darwin. Not the test's input anywhere.
	static func drawnHere(seed: UInt64, count: Int, shapeLow: Double, shapeHigh: Double) -> [Draw] {
		var rng = SplitMix64(seed: seed)
		var out: [Draw] = []
		for _ in 0..<count {
			let u: Double = unit(&rng)
			let p: Double = 1e-6 + u * (1 - 2e-6)
			let a: Double = logUniform(&rng, shapeLow, shapeHigh)
			let b: Double = logUniform(&rng, shapeLow, shapeHigh)
			out.append(Draw(p: p, a: a, b: b))
		}
		return out
	}

	// MARK: Folds

	static func foldDouble(_ name: String, _ rows: [Draw], _ f: (Draw) throws -> Double) -> String {
		var fold = Fold()
		for row in rows {
			do { fold.add(try f(row).bitPattern) } catch { fold.addMarker() }
		}
		return fold.text
	}

	#if canImport(BusinessMathDecimal)
	@available(anyAppleOS 26.0, *)
	static func foldDecimal(_ rows: [Draw], _ f: (RealDecimal128, RealDecimal128, RealDecimal128) throws -> RealDecimal128) -> String {
		var fold = Fold()
		for row in rows {
			let p = RealDecimal128(shortest: row.p)
			let a = RealDecimal128(shortest: row.a)
			let b = RealDecimal128(shortest: row.b)
			do {
				let bits: UInt128 = try f(p, a, b).raw.bitPattern
				fold.add(UInt64(truncatingIfNeeded: bits))
				fold.add(UInt64(truncatingIfNeeded: bits >> 64))
			} catch { fold.addMarker() }
		}
		return fold.text
	}
	#endif

	/// Every function folded in `Double`, in the table's order.
	static func doubleFolds() throws -> [String: String] {
		let grids = try fixtureGrids()
		var out: [String: String] = [:]
		for (label, rows) in [("main", try grid("main", in: grids)), ("large", try grid("largeDouble", in: grids))] {
			out["double.\(label).invGammaLower"] = foldDouble("", rows) { try inverseRegularizedLowerIncompleteGamma(p: $0.p, a: $0.a) }
			out["double.\(label).invGammaUpper"] = foldDouble("", rows) { try inverseRegularizedUpperIncompleteGamma(q: $0.p, a: $0.a) }
			out["double.\(label).invBeta"] = foldDouble("", rows) { try inverseRegularizedIncompleteBeta(p: $0.p, a: $0.a, b: $0.b) }
			out["double.\(label).gammaLower"] = foldDouble("", rows) { regularizedLowerIncompleteGamma(a: $0.a, x: $0.b) }
			out["double.\(label).gammaUpper"] = foldDouble("", rows) { regularizedUpperIncompleteGamma(a: $0.a, x: $0.b) }
			out["double.\(label).beta"] = foldDouble("", rows) { try regularizedIncompleteBeta(x: $0.p, a: $0.a, b: $0.b) }
		}
		return out
	}

	#if canImport(BusinessMathDecimal)
	@available(anyAppleOS 26.0, *)
	static func decimalFolds() throws -> [String: String] {
		let grids = try fixtureGrids()
		var out: [String: String] = [:]
		for (label, rows) in [("main", try grid("main", in: grids)), ("large", try grid("largeDecimal", in: grids))] {
			out["decimal.\(label).invGammaLower"] = foldDecimal(rows) { p, a, _ in try inverseRegularizedLowerIncompleteGamma(p: p, a: a) }
			out["decimal.\(label).invGammaUpper"] = foldDecimal(rows) { p, a, _ in try inverseRegularizedUpperIncompleteGamma(q: p, a: a) }
			out["decimal.\(label).invBeta"] = foldDecimal(rows) { p, a, b in try inverseRegularizedIncompleteBeta(p: p, a: a, b: b) }
		}
		return out
	}
	#endif

	static func report(_ folds: [String: String]) {
		for key in folds.keys.sorted() {
			print("OPTION_H_FOLD \"\(key)\": \"\(folds[key] ?? "")\",")
		}
	}

	@Test("Double: the folded bit patterns of the inverse and forward functions are those recorded before the change", .enabled(if: recordedOnThisPlatform, "recorded on arm64 macOS; these pass through the platform's exp, log and lgamma"))
	func doubleBitIdentity() throws {
		let folds = try Self.doubleFolds()
		if Self.printing { Self.report(folds) }
		for key in folds.keys.sorted() {
			#expect(folds[key] == HoistedConstantExpectedFolds.table[key], "\(key)")
		}
		#expect(folds.count == 12)
	}

	#if canImport(BusinessMathDecimal)
	@Test("RealDecimal128: the folded bit patterns of the inverses are those recorded before the change")
	@available(anyAppleOS 26.0, *)
	func decimalBitIdentity() throws {
		let folds = try Self.decimalFolds()
		if Self.printing { Self.report(folds) }
		for key in folds.keys.sorted() {
			#expect(folds[key] == HoistedConstantExpectedFolds.table[key], "\(key)")
		}
		#expect(folds.count == 6)
	}
	#endif

	@Test("The draw fixture is exactly what the generator draws on arm64 macOS, bit for bit", .enabled(if: recordedOnThisPlatform, "the recorded draws are arm64 macOS's log and exp"))
	func fixtureIsTheDarwinDraws() throws {
		let read = try Self.fixtureGrids()
		let specifications: [(String, UInt64, Int, Double, Double)] = [
			("main", 0x0A11, 2000, 0.05, 60), ("largeDouble", 0x0A12, 300, 60, 3000), ("largeDecimal", 0x0A13, 40, 60, 3000),
		]
		#expect(read.count == specifications.count)
		for (name, seed, count, low, high) in specifications {
			let drawn = Self.drawnHere(seed: seed, count: count, shapeLow: low, shapeHigh: high)
			let stored = read[name] ?? []
			#expect(stored.count == count, "\(name)")
			let differing = zip(drawn, stored).filter { pair in
				pair.0.p.bitPattern != pair.1.p.bitPattern || pair.0.a.bitPattern != pair.1.a.bitPattern
					|| pair.0.b.bitPattern != pair.1.b.bitPattern
			}.count
			#expect(differing == 0, "\(name): \(differing) draws differ from the fixture")
		}
	}

	@Test("The grids hold what they claim: 2,000 main draws, shapes spanning both sides of the large-shape floors")
	func gridsExercise() throws {
		let grids = try Self.fixtureGrids()
		let main = try Self.grid("main", in: grids)
		let largeDouble = try Self.grid("largeDouble", in: grids)
		let largeDecimal = try Self.grid("largeDecimal", in: grids)
		#expect(main.count == 2000)
		#expect(largeDouble.count == 300)
		#expect(largeDecimal.count == 40)
		let aboveFloor = main.filter { $0.a > 15 || $0.b > 15 }.count
		let belowFloor = main.filter { $0.a < 1 && $0.b < 1 }.count
		#expect(aboveFloor > 200)
		#expect(belowFloor > 100)
		#expect(largeDouble.allSatisfy { $0.a >= 60 && $0.b >= 60 })
		#expect(largeDecimal.allSatisfy { $0.a >= 60 && $0.b >= 60 })
	}
}
