//
//  DecimalSweepCommand.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-09.
//

import BusinessMathDecimal
import Foundation

/// The `decimal-sweep` command line.
///
/// ```
/// decimal-sweep sweep <function> <seed> <count>
/// decimal-sweep strata <function>
/// decimal-sweep arguments <function> <seed> <count>
/// decimal-sweep draws <seed>
/// decimal-sweep bench [--quick] [--only name,name]
/// decimal-sweep double-bits
/// decimal-sweep ziv <function> <seed> <count> [widen-bits]
/// decimal-sweep ziv-hash <function> <seed> <count>
/// decimal-sweep ziv-bench [repetitions]
/// ```
///
/// `sweep` prints `count` lines, `function argument... result`, for arguments drawn from the
/// function's regions (see ``SweepCases``). Same function, seed and count: byte-identical
/// output on every run and every toolchain, because every draw is a documented function of
/// `Xoshiro256StarStar`'s raw output (see ``SweepDraws``).
///
/// `draws` is a draw server for Python's fixture generator, so that script draws nothing
/// itself. It reads one request per line from standard input and prints one answer per line:
/// `integer LOW HIGH`, `coin` (0 or 1), `digits N` and `fraction N`. Its stream is labelled
/// `fixture`.
///
/// `bench` times `Double` against `RealDecimal128` (see ``Benchmark``) and refuses to run in a debug
/// build: `swift run -c release decimal-sweep bench`.
@available(anyAppleOS 26.0, *)
enum DecimalSweepCommand {
	/// Runs the command; returns the process exit code.
	///
	/// - Parameters:
	///   - arguments: The command-line arguments after the program name.
	///   - input: Where `draws` reads its requests from, one line at a time.
	///   - output: Where lines are written.
	static func run(
		arguments: [String],
		input: () -> String?,
		output: (String) -> Void
	) -> Int32 {
		guard let command = arguments.first else {
			output(usage)
			return 2
		}
		switch command {
		case "double-bits":
			return DoubleBitsSweep.run(output: output)
		case "sweep":
			return sweep(Array(arguments.dropFirst()), output: output)
		case "strata":
			guard arguments.count == 2 else { output(usage); return 2 }
			let regions: [SweepStratum]
			if SolverCases.isKnown(arguments[1]) {
				regions = SolverCases.strata(for: SolverCases.baseName(arguments[1]))
			} else if DistributionCases.isKnown(arguments[1]) {
				regions = DistributionCases.strata(for: DistributionCases.baseName(arguments[1]))
			} else {
				regions = SweepCases.strata(for: arguments[1])
			}
			guard !regions.isEmpty else { output(usage); return 2 }
			for region in regions { output(region.label) }
			return 0
		case "arguments":
			return printArguments(Array(arguments.dropFirst()), output: output)
		case "family", "family-arguments", "family-regions", "family-names":
			return family(command, Array(arguments.dropFirst()), output: output)
		case "draws":
			return serve(Array(arguments.dropFirst()), input: input, output: output)
		case "moment-fit-draws", "moment-fit-margins", "moment-fit-time", "moment-fit-work", "moment-fit-trace", "moment-fit-member":
			return MomentFitTimes.run(command, Array(arguments.dropFirst()), output: output)
		case "bench":
			return Benchmark.run(arguments: Array(arguments.dropFirst()), output: output)
		case "ziv-bench":
			return FastPathBenchmark.run(Array(arguments.dropFirst()), output: output)
		case "ziv-hash":
			let code = ZivDifferential.hash(Array(arguments.dropFirst()), output: output)
			if code == 2 { output(usage) }
			return code
		case "ziv":
			let code = ZivDifferential.run(Array(arguments.dropFirst()), output: output)
			if code == 2 { output(usage) }
			return code
		default:
			output(usage)
			return 2
		}
	}

	/// The usage text.
	static let usage = """
		usage: decimal-sweep sweep <function> <seed> <count> [only-index]   (the index form: distribution sweeps)
		       decimal-sweep strata <function>
		       decimal-sweep arguments <function> <seed> <count>   (a distribution sweep's draws, not evaluated)
		       decimal-sweep draws <seed>
		       decimal-sweep bench [--quick] [--only name,name]   (release builds only)
		       decimal-sweep ziv <function> <seed> <count> [widen-bits]   (a fast path beside its reference; see ZivDifferential)
		       decimal-sweep ziv-hash <function> <seed> <count>   (digests of a ziv run's arguments, estimates, decisions and results)
		       decimal-sweep ziv-bench [repetitions]   (the fast paths timed against what they replaced; release builds only)
		       decimal-sweep family <Name> <seed> <per-region> [from-case]   (the family sweep; see FamilyCases)
		       decimal-sweep family-arguments <Name> <seed> <per-region>
		       decimal-sweep family-regions <Name>
		       decimal-sweep family-names
		       decimal-sweep moment-fit-draws   (the moment-fit termination test's draws; see MomentFitTimes)
		       decimal-sweep moment-fit-margins   (moment sets 1e-6 to 1e-1 above the boundary; see MomentFitTimes)
		       decimal-sweep moment-fit-time <double|decimal> <must-fit 0|1> <skewness> <kurtosis>
		       decimal-sweep moment-fit-work <double|decimal> <skewness> <kurtosis>   (Newton iterations the shape solve spends)
		       decimal-sweep moment-fit-trace <double|decimal> <skewness> <kurtosis> <gamma> <delta>   (one Newton run, per iteration)
		functions: \(SweepCases.functionNames.joined(separator: " "))
		solvers: \(SolverCases.functionNames.joined(separator: " "))  (add Double to a name to evaluate in Double)
		distributions: \(DistributionCases.functionNames.joined(separator: " "))  (likewise)
		"""

	/// `decimal-sweep arguments <function> <seed> <count>`: the drawn arguments of a distribution sweep, one case
	/// to a line (`function argument...`), without evaluating the function. The fixture generator reads these
	/// instead of a full sweep, which would run every case through the library first.
	private static func printArguments(_ arguments: [String], output: (String) -> Void) -> Int32 {
		guard arguments.count == 3, DistributionCases.isKnown(arguments[0]), let seed = UInt64(arguments[1]),
			let count = Int(arguments[2]), count >= 0,
			let drawn = DistributionCases.drawn(function: arguments[0], seed: seed, count: count) else {
			output(usage)
			return 2
		}
		for words in drawn { output(([arguments[0]] + words).joined(separator: " ")) }
		return 0
	}

	/// The family sweep: `family <Name> <seed> <per-region> [from]` prints the evaluated lines, one per case, each as it is
	/// computed; `family-arguments` prints the draws without evaluating; `family-regions <Name>` the five region labels;
	/// `family-names` every family. A `Double` suffix on the name evaluates in `Double`.
	private static func family(_ command: String, _ arguments: [String], output: (String) -> Void) -> Int32 {
		switch command {
		case "family-names":
			for name in FamilyCases.familyNames { output(name) }
			return 0
		case "family-regions":
			guard arguments.count == 1, FamilyCases.isKnown(arguments[0]) else { output(usage); return 2 }
			for label in FamilyCases.regions(for: arguments[0]) { output(label) }
			return 0
		default:
			let fromGiven = command == "family" && arguments.count == 4
			let start: Int = fromGiven ? (Int(arguments[3]) ?? -1) : 0
			guard arguments.count == 3 || fromGiven, FamilyCases.isKnown(arguments[0]), let seed = UInt64(arguments[1]),
				let perRegion = Int(arguments[2]), perRegion >= 0, start >= 0 else {
				output(usage)
				return 2
			}
			if command == "family-arguments" {
				guard let cases = FamilyCases.drawn(family: arguments[0], seed: seed, perRegion: perRegion) else { return 2 }
				for draw in cases { output(arguments[0] + " " + draw.argumentLine) }
				return 0
			}
			let known = FamilyCases.forEachLine(family: arguments[0], seed: seed, perRegion: perRegion, from: start) { output($0) }
			return known ? 0 : 2
		}
	}

	private static func sweep(_ arguments: [String], output: (String) -> Void) -> Int32 {
		let only: Int? = arguments.count == 4 ? Int(arguments[3]) : nil
		guard arguments.count == 3 || (arguments.count == 4 && only != nil),
			let seed = UInt64(arguments[1]), let count = Int(arguments[2]), count >= 0 else {
			output(usage)
			return 2
		}
		let drawn: [String]?
		if SolverCases.isKnown(arguments[0]) {
			drawn = only == nil ? SolverCases.lines(function: arguments[0], seed: seed, count: count) : nil
		} else if DistributionCases.isKnown(arguments[0]) {
			drawn = DistributionCases.lines(function: arguments[0], seed: seed, count: count, only: only)
		} else if only == nil {
			drawn = SweepCases.lines(function: arguments[0], seed: seed, count: count)
		} else {
			drawn = nil
		}
		guard let lines = drawn else {
			output("unknown function or unparseable argument: \(arguments[0])")
			return 2
		}
		for line in lines { output(line) }
		return 0
	}

	private static func serve(
		_ arguments: [String],
		input: () -> String?,
		output: (String) -> Void
	) -> Int32 {
		guard arguments.count == 1, let seed = UInt64(arguments[0]) else {
			output(usage)
			return 2
		}
		var draws = SweepDraws(seed: seed, label: "fixture")
		while let line = input() {
			let parts = line.split(separator: " ").map(String.init)
			switch (parts.first, parts.count) {
			case ("integer", 3):
				guard let low = Int(parts[1]), let high = Int(parts[2]), low <= high else {
					output("error")
					continue
				}
				output(String(draws.integer(in: low...high)))
			case ("coin", 1):
				output(draws.coin() ? "1" : "0")
			case ("digits", 2):
				guard let count = Int(parts[1]), count > 0 else {
					output("error")
					continue
				}
				output(draws.digits(count))
			case ("fraction", 2):
				guard let count = Int(parts[1]), count >= 0 else {
					output("error")
					continue
				}
				output(draws.fraction(digits: count))
			default:
				output("error")
			}
		}
		return 0
	}
}
