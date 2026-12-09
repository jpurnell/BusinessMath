//
//  Benchmark.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-09.
//

import BusinessMath
import BusinessMathDecimal
import Foundation
import Numerics

/// The arguments `decimal-sweep bench` times, drawn by documented rules from a fixed seed.
///
/// Each operation's argument is a 34-digit numeral uniform on its range (see
/// ``SweepDraws/uniform(_:_:sign:)``), from the stream labelled `bench:<operation>` under the
/// literal ``seed``. The same numerals are read as `RealDecimal128` and, once, as `Double`
/// (`RealDecimal128.doubleValue`), outside any timed region, so both types are given the same values.
@available(anyAppleOS 26.0, *)
enum BenchmarkInputs {
	/// The master seed. A literal: the inputs are the same on every run and every machine.
	static let seed: UInt64 = 20_261_210

	/// How many rows of arguments each operation cycles through.
	static let rowCount: Int = 64

	/// The numerals for each row and each drawn argument of `operation`: `rowCount` rows, each
	/// with one numeral per entry of ``BenchOp/domains``.
	@available(anyAppleOS 26.0, *)
	static func numerals(for operation: BenchOp, rows: Int = rowCount) -> [[String]] {
		var draws = SweepDraws(seed: seed, label: "bench:" + operation.rawValue)
		let domains = operation.domains
		var table: [[String]] = []
		table.reserveCapacity(max(rows, 0))
		for _ in 0..<max(rows, 0) {
			var row: [String] = []
			for domain in domains {
				row.append(draws.uniform(domain.low, domain.high))
			}
			table.append(row)
		}
		return table
	}

	/// The rows of `operation` as the type `T` reads them.
	@available(anyAppleOS 26.0, *)
	static func rows<T: Sendable>(
		for operation: BenchOp,
		read: (RealDecimal128) -> T,
		numerals table: [[String]]
	) -> [BenchRow<T>] {
		let values: [[T]] = table.map { row in
			row.map { text in read(RealDecimal128(text) ?? RealDecimal128.nan) }
		}
		switch operation {
		case .npv:
			// One cash-flow list for every row, so a row varies only the rate.
			let flows: [T] = Array((values.first ?? []).dropFirst())
			return values.map { BenchRow(first: $0[0], second: $0[0], list: flows) }
		case .irr:
			return values.map { BenchRow(first: $0[0], second: $0[0], list: $0) }
		case .incompleteBeta, .inverseBeta:
			return values.map { BenchRow(first: $0[0], second: $0[1], list: [$0[2]]) }
		default:
			return values.map { BenchRow(first: $0[0], second: $0.count > 1 ? $0[1] : $0[0], list: []) }
		}
	}
}

/// How long one operation took per call.
struct BenchTiming {
	/// The fastest repetition, in nanoseconds per call, with the loop's own overhead removed.
	var minimum: Double
	/// The median repetition, in nanoseconds per call, with the overhead removed.
	var median: Double
	/// The sum of the results' representations, which the optimizer cannot compute without the work.
	var checksum: UInt64
	/// How many of the pilot pass's results were NaN or infinite, for this type.
	var nonFinite: Int
}

/// How a timing run is sized.
struct BenchSettings {
	/// The time one repetition should take, in milliseconds; the iteration count is chosen to reach it.
	var targetMilliseconds: Int = 50
	/// How many repetitions are timed.
	var repetitions: Int = 7
}

/// The `bench` command: `Double` against `RealDecimal128`.
@available(anyAppleOS 26.0, *)
enum Benchmark {

	/// Whether this build is optimized. A debug build's timings say nothing about the code.
	static var isOptimized: Bool {
		#if DEBUG
		return false
		#else
		return true
		#endif
	}

	/// Seconds in a duration.
	private static func seconds(_ duration: Duration) -> Double {
		let parts = duration.components
		return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
	}

	/// Times `operation` over `rows`, and subtracts the identity row's time.
	///
	/// A first pass over the rows sets the iteration count so a repetition takes about
	/// `settings.targetMilliseconds`; then `settings.repetitions` repetitions are timed with
	/// `ContinuousClock`. The checksum folds every result.
	@inline(__always)
	static func measure<T: Real & Sendable & BenchHashable>(
		_ operation: BenchOp,
		rows: [BenchRow<T>],
		settings: BenchSettings
	) -> (minimum: Double, median: Double, checksum: UInt64, nonFinite: Int) {
		let clock = ContinuousClock()
		var checksum: UInt64 = 0
		let calls = Double(max(rows.count, 1))
		let pilotStart = clock.now
		var nonFinite = 0
		for row in rows {
			let result = benchEvaluate(operation, row)
			checksum = checksum &+ result.benchHash
			if !result.benchIsFinite { nonFinite += 1 }
		}
		let pilot = max(seconds(pilotStart.duration(to: clock.now)), 1e-7)
		guard pilot > 0 else { return (0, 0, checksum, nonFinite) }
		let wanted: Double = (Double(settings.targetMilliseconds) / 1000 / pilot).rounded(.towardZero)
		let iterations: Int = max(1, Int(exactly: wanted) ?? 1)
		var perCall: [Double] = []
		for _ in 0..<max(settings.repetitions, 1) {
			let start = clock.now
			for _ in 0..<iterations {
				for row in rows { checksum = checksum &+ benchEvaluate(operation, row).benchHash }
			}
			let elapsed = seconds(start.duration(to: clock.now))
			let callsMade = Double(iterations) * calls
			guard callsMade > 0 else { return (0, 0, checksum, nonFinite) }
			perCall.append(elapsed * 1e9 / callsMade)
		}
		perCall.sort()
		return (perCall[0], perCall[perCall.count / 2], checksum, nonFinite)
	}

	/// The timing of `operation` for both types, overhead removed.
	static func time(_ operation: BenchOp, settings: BenchSettings) -> (double: BenchTiming, decimal: BenchTiming) {
		let numerals = BenchmarkInputs.numerals(for: operation)
		let doubleRows: [BenchRow<Double>] = BenchmarkInputs.rows(for: operation, read: { $0.doubleValue }, numerals: numerals)
		let decimalRows: [BenchRow<RealDecimal128>] = BenchmarkInputs.rows(for: operation, read: { $0 }, numerals: numerals)
		let rawDouble = measure(operation, rows: doubleRows, settings: settings)
		let rawDecimal = measure(operation, rows: decimalRows, settings: settings)
		let baseDouble = measure(.identity, rows: doubleRows, settings: settings)
		let baseDecimal = measure(.identity, rows: decimalRows, settings: settings)
		return (
			BenchTiming(minimum: max(rawDouble.minimum - baseDouble.minimum, 0),
						median: max(rawDouble.median - baseDouble.median, 0), checksum: rawDouble.checksum,
						nonFinite: rawDouble.nonFinite),
			BenchTiming(minimum: max(rawDecimal.minimum - baseDecimal.minimum, 0),
						median: max(rawDecimal.median - baseDecimal.median, 0), checksum: rawDecimal.checksum,
						nonFinite: rawDecimal.nonFinite)
		)
	}

	/// A number with `places` digits after the point and no grouping.
	private static func fixed(_ value: Double, places: Int) -> String {
		value.formatted(.number.precision(.fractionLength(places)).grouping(.never))
	}

	/// A number of nanoseconds to four significant places.
	private static func nanoseconds(_ value: Double) -> String {
		if value < 0.05 { return "<0.05" }
		if value < 10 { return fixed(value, places: 2) }
		if value < 1000 { return fixed(value, places: 1) }
		return fixed(value, places: 0)
	}

	/// The ratio of decimal to double, or a dash where the double is too fast to resolve.
	private static func ratio(_ decimal: Double, _ double: Double) -> String {
		guard double >= 0.05 else { return "-" }
		let value = decimal / double
		return (value < 10 ? fixed(value, places: 1) : fixed(value, places: 0)) + "x"
	}

	/// Runs the benchmark and writes its report.
	///
	/// - Parameters:
	///   - arguments: `--only name,name` restricts the operations; `--quick` runs three
	///     repetitions of 10 ms.
	///   - output: Where the report's lines go.
	/// - Returns: The process exit code: 2 for a debug build, whose timings are meaningless.
	static func run(arguments: [String], output: (String) -> Void) -> Int32 {
		var settings = BenchSettings()
		var only: Set<String>?
		var index = 0
		while index < arguments.count {
			switch arguments[index] {
			case "--quick":
				settings = BenchSettings(targetMilliseconds: 10, repetitions: 3)
			case "--only":
				index += 1
				guard index < arguments.count else { output("--only needs a list of operations"); return 2 }
				only = Set(arguments[index].split(separator: ",").map(String.init))
			default:
				output("unknown bench option: \(arguments[index])")
				return 2
			}
			index += 1
		}
		output("decimal-sweep bench: Double against RealDecimal128")
		output("build configuration: \(isOptimized ? "release (optimized)" : "DEBUG")")
		guard isOptimized else {
			output("REFUSING TO RUN: this is a debug build, and its timings are meaningless here (checked arithmetic,")
			output("no inlining, no specialization). Run: swift run -c release decimal-sweep bench")
			return 2
		}
		let info = ProcessInfo.processInfo
		output("OS: \(info.operatingSystemVersionString); logical cores: \(info.processorCount)")
		output("inputs: seed \(BenchmarkInputs.seed), \(BenchmarkInputs.rowCount) rows per operation, the same numerals for both types")
		output("timing: ContinuousClock; \(settings.repetitions) repetitions of about \(settings.targetMilliseconds) ms; "
			+ "ns per call, loop and checksum overhead subtracted")
		output("")
		let header = pad("operation", 34) + pad("Double min", 12) + pad("Double med", 12)
			+ pad("Decimal min", 13) + pad("Decimal med", 13) + pad("ratio min", 10) + "ratio med"
		var currentGroup = ""
		var doubleChecksum: UInt64 = 0
		var decimalChecksum: UInt64 = 0
		for operation in BenchOp.allCases where operation != .identity {
			if let only, !only.contains(operation.rawValue) { continue }
			if operation.group != currentGroup {
				currentGroup = operation.group
				output("")
				output("== " + currentGroup)
				output(header)
			}
			let timing = time(operation, settings: settings)
			if timing.double.nonFinite > 0 || timing.decimal.nonFinite > 0 {
				output("   note: \(operation.label): \(timing.double.nonFinite) Double and \(timing.decimal.nonFinite) "
					+ "RealDecimal128 results of \(BenchmarkInputs.rowCount) were not finite")
			}
			doubleChecksum = doubleChecksum &+ timing.double.checksum
			decimalChecksum = decimalChecksum &+ timing.decimal.checksum
			output(pad(operation.label, 34)
				+ pad(nanoseconds(timing.double.minimum), 12) + pad(nanoseconds(timing.double.median), 12)
				+ pad(nanoseconds(timing.decimal.minimum), 13) + pad(nanoseconds(timing.decimal.median), 13)
				+ pad(ratio(timing.decimal.minimum, timing.double.minimum), 10)
				+ ratio(timing.decimal.median, timing.double.median))
		}
		output("")
		output("A time under 0.05 ns is at the resolution of the loop-overhead subtraction, and a ratio against it is not shown.")
		output("checksum (Double): \(doubleChecksum)  checksum (RealDecimal128): \(decimalChecksum)")
		return 0
	}

	private static func pad(_ text: String, _ width: Int) -> String {
		text.count >= width ? text + " " : text + String(repeating: " ", count: width - text.count)
	}
}
