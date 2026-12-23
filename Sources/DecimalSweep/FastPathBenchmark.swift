//
//  FastPathBenchmark.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-21.
//

import BusinessMathDecimal
import DecimalCore
import Foundation

/// `decimal-sweep ziv-bench [repetitions]`: each fast-path function timed against what it replaced, in
/// one process.
///
/// For each row, 64 arguments are drawn (``SweepDraws``, seed 20261221, stream `ziv-bench:<row>`) and
/// three things are timed over the same arguments, in nanoseconds per call:
///
/// - `before`: the function as the public API computed it before the fast paths (38-digit fixed point
///   for `exp` and `log`, `Wide` for the others);
/// - `reference`: the function in `Wide`, 100 digits, which answers when the fast path cannot;
/// - `now`: the public function.
///
/// The ratio `before / now` is the speed-up a caller sees. Both sides of each ratio are measured in the
/// same process within a second of each other, so the ratio survives a loaded machine far better than
/// either figure does; the minimum and the median of the repetitions are both printed so the spread can
/// be read. It refuses to run in a debug build.
@available(anyAppleOS 26.0, *)
enum FastPathBenchmark {

	/// One row: a function over a range of ordinary arguments.
	struct Row {
		/// Names the row.
		let label: String
		/// The function timed.
		let function: DecimalFastPath.Function
		/// The inclusive lower end of the arguments.
		let low: String
		/// The exclusive upper end of the arguments.
		let high: String
	}

	/// The rows: ordinary arguments, then the ranges the solvers and the sweeps actually use.
	static let rows: [Row] = [
		Row(label: "exp, |x| < 20", function: .exp, low: "-20", high: "20"),
		Row(label: "exp, 100 <= x < 1000", function: .exp, low: "100", high: "1000"),
		Row(label: "log, 0.01 <= x < 100", function: .log, low: "0.01", high: "100"),
		Row(label: "log, 0.999 <= x < 1.001", function: .log, low: "0.999", high: "1.001"),
		Row(label: "logGamma, 1 <= x < 48", function: .logGamma, low: "1", high: "48"),
		Row(label: "logGamma, 48 <= x < 1000", function: .logGamma, low: "48", high: "1000"),
		Row(label: "erf, 0.1 <= x < 3", function: .erf, low: "0.1", high: "3"),
		Row(label: "erf, 3 <= x < 6", function: .erf, low: "3", high: "6"),
		Row(label: "erfc, 0.1 <= x < 3", function: .erfc, low: "0.1", high: "3"),
		Row(label: "erfc, 3 <= x < 6", function: .erfc, low: "3", high: "6")
	]

	/// The seed of every row's arguments.
	static let seed: UInt64 = 20_261_221
	/// Arguments per row.
	static let argumentCount: Int = 64

	/// What is timed.
	enum Subject {
		/// The pre-fast-path computation.
		case before
		/// `Wide`.
		case reference
		/// The public function.
		case now
	}

	/// One evaluation of a subject.
	@inline(never)
	static func evaluate(_ subject: Subject, _ function: DecimalFastPath.Function, _ x: Decimal128) -> Decimal128 {
		switch subject {
		case .before: return DecimalFastPath.previous(function, x)
		case .reference: return DecimalFastPath.reference(function, x)
		case .now: return ZivDifferential.publicValue(function, RealDecimal128(raw: x)).raw
		}
	}

	private static func seconds(_ duration: Duration) -> Double {
		let parts = duration.components
		return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
	}

	/// The minimum and median nanoseconds per call over `repetitions` timed blocks of about 10 ms.
	static func time(
		_ subject: Subject, _ function: DecimalFastPath.Function, _ inputs: [Decimal128], repetitions: Int
	) -> (minimum: Double, median: Double, checksum: UInt64) {
		let clock = ContinuousClock()
		var checksum: UInt64 = 0
		let pilotStart = clock.now
		for x in inputs { checksum = checksum &+ UInt64(truncatingIfNeeded: evaluate(subject, function, x).bitPattern) }
		let pilot: Double = max(seconds(pilotStart.duration(to: clock.now)), 1e-7)
		guard pilot > 0 else { return (0, 0, checksum) }
		let wanted: Double = (0.010 / pilot).rounded(.towardZero)
		let iterations: Int = max(1, Int(exactly: wanted) ?? 1)
		var perCall: [Double] = []
		for _ in 0..<max(repetitions, 1) {
			let start = clock.now
			for _ in 0..<iterations {
				for x in inputs { checksum = checksum &+ UInt64(truncatingIfNeeded: evaluate(subject, function, x).bitPattern) }
			}
			let elapsed: Double = seconds(start.duration(to: clock.now))
			let calls: Double = Double(iterations) * Double(max(inputs.count, 1))
			guard calls > 0 else { return (0, 0, checksum) }
			perCall.append(elapsed * 1e9 / calls)
		}
		perCall.sort()
		return (perCall[0], perCall[perCall.count / 2], checksum)
	}

	private static func shown(_ value: Double) -> String {
		value.formatted(.number.precision(.fractionLength(value < 100 ? 1 : 0)).grouping(.never))
	}

	private static func pad(_ text: String, _ width: Int) -> String {
		text.count >= width ? text + " " : text + String(repeating: " ", count: width - text.count)
	}

	/// Runs the command; returns the process exit code.
	static func run(_ arguments: [String], output: (String) -> Void) -> Int32 {
		guard Benchmark.isOptimized else {
			output("REFUSING TO RUN: this is a debug build. Run: swift run -c release decimal-sweep ziv-bench")
			return 2
		}
		let repetitions: Int = arguments.first.flatMap { Int($0) } ?? 31
		output("decimal-sweep ziv-bench: the fast paths against what they replaced, ns per call, \(repetitions) repetitions of about 10 ms")
		output(pad("row", 28) + pad("before min", 12) + pad("before med", 12) + pad("reference", 11) + pad("now min", 10)
			+ pad("now med", 10) + pad("x (min)", 9) + pad("x (med)", 9) + "fast")
		for row in rows {
			var draws = SweepDraws(seed: seed, label: "ziv-bench:" + row.label)
			var inputs: [Decimal128] = []
			var decided: Int = 0
			for _ in 0..<argumentCount {
				guard let x = RealDecimal128(draws.uniform(row.low, row.high)) else { return 2 }
				inputs.append(x.raw)
				if DecimalFastPath.value(row.function, x.raw) != nil { decided += 1 }
			}
			let before = time(.before, row.function, inputs, repetitions: repetitions)
			let reference = time(.reference, row.function, inputs, repetitions: repetitions)
			let now = time(.now, row.function, inputs, repetitions: repetitions)
			let byMinimum: Double = now.minimum > 0 ? before.minimum / now.minimum : 0
			let byMedian: Double = now.median > 0 ? before.median / now.median : 0
			output(pad(row.label, 28) + pad(shown(before.minimum), 12) + pad(shown(before.median), 12)
				+ pad(shown(reference.minimum), 11) + pad(shown(now.minimum), 10) + pad(shown(now.median), 10)
				+ pad(shown(byMinimum) + "x", 9) + pad(shown(byMedian) + "x", 9) + "\(decided)/\(argumentCount)")
		}
		return 0
	}
}
