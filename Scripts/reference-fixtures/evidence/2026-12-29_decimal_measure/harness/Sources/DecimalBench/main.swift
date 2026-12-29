//
//  main.swift
//  DecimalBench
//
//  decimal-bench check            untimed: both types' answers compared, the counted type's answers compared
//                                 with the plain ones bit for bit, every input numeral proved exact in both types
//  decimal-bench count            untimed: operations and function calls per call, for each type, through the library
//  decimal-bench time --out FILE [--run LABEL] [--target-ms 20] [--reps 7] [--only id,id]
//                                 timed: Double and RealDecimal128 batches alternated, CSV to FILE
//

import BusinessMath
#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation

let isOptimized: Bool = {
	#if DEBUG
	return false
	#else
	return true
	#endif
}()

func csvField(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "'") + "\"" }

func fmt(_ x: Double, _ places: Int = 3) -> String { String(format: "%.\(places)f", x) }

#if canImport(BusinessMathDecimal)
/// Whether a numeral is `k / 2^20` with `|k| < 2^53`, read exactly in decimal, and `Double` reads it as the same number.
enum RealDecimalProbe {
	static func scaled(_ s: String) -> Bool? {
		guard let x = RealDecimal128(s), let d = Double(s) else { return nil }
		let factor = RealDecimal128(1 << 20)
		let y = x * factor
		guard y.rounded(.towardZero) == y, y.magnitude < RealDecimal128(1 << 53) else { return false }
		// y is an integer below 2^53, so k = y is held by Int64 and by Double exactly.
		guard let k = Int64(y.description.split(separator: "E")[0].split(separator: ".")[0]),
			  RealDecimal128(k) == y else { return false }
		let back = Double(k) / Double(1 << 20)
		return back == d
	}
}

#endif

func arguments() -> [String: String] {
	var map: [String: String] = [:]
	var args = Array(CommandLine.arguments.dropFirst(2))
	while !args.isEmpty {
		let key = args.removeFirst()
		guard key.hasPrefix("--") else { continue }
		map[String(key.dropFirst(2))] = args.isEmpty ? "" : args.removeFirst()
	}
	return map
}

#if canImport(BusinessMathDecimal)
func runCheck() -> Int32 {
	let d = buildRows(Double.self)
	let x = buildRows(RealDecimal128.self)
	let cd = buildRows(Counted<Double>.self)
	let cx = buildRows(Counted<RealDecimal128>.self)
	print("row,points,max_rel_diff,max_double_ulps,nonfinite_double,nonfinite_decimal,counted_double_identical,counted_decimal_identical")
	var problems = 0
	for i in d.indices {
		var maxRel = 0.0
		var maxUlps = 0.0
		var nfD = 0, nfX = 0, sameD = 0, sameX = 0
		for p in d[i].points.indices {
			let a: Double = d[i].points[p]()
			let b: RealDecimal128 = x[i].points[p]()
			let ca: Counted<Double> = cd[i].points[p]()
			let cb: Counted<RealDecimal128> = cx[i].points[p]()
			if !a.isFinite { nfD += 1 }
			if !b.isFinite { nfX += 1 }
			if ca.v.benchHash == a.benchHash { sameD += 1 }
			if cb.v.benchHash == b.benchHash { sameX += 1 }
			let bd = b.asDouble
			if a.isFinite, bd.isFinite {
				let diff = abs(a - bd)
				let rel = bd == 0 ? diff : diff / abs(bd)
				maxRel = max(maxRel, rel)
				let ulp = bd == 0 ? Double.leastNonzeroMagnitude : bd.ulp
				maxUlps = max(maxUlps, diff / ulp)
			}
		}
		let n = d[i].points.count
		if sameD != n || sameX != n || nfD > 0 || nfX > 0 { problems += 1 }
		print("\(d[i].id),\(n),\(String(format: "%.3e", maxRel)),\(fmt(maxUlps, 1)),\(nfD),\(nfX),\(sameD)/\(n),\(sameX)/\(n)")
	}
	print("")
	print("numeral,exact_in_both")
	var inexact = 0
	for (s, ok) in Inputs.verifyExact() {
		if !ok { inexact += 1 }
		print("\(s),\(ok)")
	}
	print("")
	print("summary: rows \(d.count), rows with a non-finite result or a counted/plain mismatch: \(problems), inexact numerals: \(inexact)")
	return 0
}

func runCount() -> Int32 {
	let cd = buildRows(Counted<Double>.self)
	let cx = buildRows(Counted<RealDecimal128>.self)
	let kinds = OpKind.allCases
	print("row,type,points," + kinds.map { "\($0)" }.joined(separator: ",") + ",primitives_per_call,function_calls_per_call")
	for i in cd.indices {
		for (label, points) in [("Double", cd[i].points.map { f in { _ = f() } }), ("RealDecimal128", cx[i].points.map { f in { _ = f() } })] {
			var totals = [Int](repeating: 0, count: kinds.count)
			// 2026-12-29: one uncounted pass first, so a one-time cost (the two-word constants that
			// `DoubleWordArithmetic<T>.derived()` computes on a type's first use and caches) is not charged
			// to whichever row happens to run first. A chained row advances its state by this pass; its
			// counts do not depend on the state.
			for point in points { point() }
			for point in points {
				Tally.reset()
				point()
				for k in kinds.indices { totals[k] += Tally.counts[k] }
			}
			let n = Double(points.count)
			let perCall = totals.map { Double($0) / n }
			let primitives = kinds.indices.filter { kinds[$0].isPrimitive }.map { perCall[$0] }.reduce(0, +)
			let functions = kinds.indices.filter { !kinds[$0].isPrimitive }.map { perCall[$0] }.reduce(0, +)
			print("\(cd[i].id),\(label),\(points.count)," + perCall.map { fmt($0, 2) }.joined(separator: ",") + ",\(fmt(primitives, 2)),\(fmt(functions, 2))")
		}
	}
	return 0
}

func runTime() -> Int32 {
	let args = arguments()
	guard let out = args["out"] else { print("time needs --out FILE"); return 2 }
	guard !FileManager.default.fileExists(atPath: out) else { print("refusing to overwrite \(out)"); return 2 }
	let label = args["run"] ?? "run"
	let target = Double(args["target-ms"] ?? "20") ?? 20
	let reps = Int(args["reps"] ?? "7") ?? 7
	let only: Set<String>? = args["only"].map { Set($0.split(separator: ",").map(String.init)) }
	let d = buildRows(Double.self)
	let x = buildRows(RealDecimal128.self)
	var lines: [String] = []
	lines.append("run,category,row,name,inputs,points,divisor,double_iterations,decimal_iterations,double_batch_ms,decimal_batch_ms,"
		+ "double_min_ns,double_median_ns,decimal_min_ns,decimal_median_ns,ratio_min,ratio_median,"
		+ "double_batches_ns,decimal_batches_ns,load1_before,load1_after,double_checksum,decimal_checksum,note")
	let start = loadAverages()
	print("decimal-bench time: run \(label), build \(isOptimized ? "release (optimized)" : "DEBUG"), target \(target) ms per batch, \(reps) batches per type, alternated")
	print("load at start: \(fmt(start.0, 2)) \(fmt(start.1, 2)) \(fmt(start.2, 2))")
	guard isOptimized else { print("REFUSING: debug build"); return 2 }
	for i in d.indices {
		if let only, !only.contains(d[i].id), d[i].id != "identity" { continue }
		// The checksum of one pass, taken first: a chained row carries its state from call to call, and its state is
		// deterministic only before the timed batches, whose iteration counts depend on the machine.
		let csD = passChecksum(d[i].points)
		let csX = passChecksum(x[i].points)
		let before = loadAverages().0
		let (td, tx) = timeRow(double: d[i].points, decimal: x[i].points, targetMilliseconds: target, repetitions: reps)
		let after = loadAverages().0
		let ratioMin = tx.minimum / td.minimum
		let ratioMed = tx.median / td.median
		let fields: [String] = [
			label, d[i].category, d[i].id, csvField(d[i].name), csvField(d[i].inputs), "\(d[i].points.count)", "\(d[i].divisor)",
			"\(td.iterations)", "\(tx.iterations)", fmt(td.batchMilliseconds, 2), fmt(tx.batchMilliseconds, 2),
			fmt(td.minimum), fmt(td.median), fmt(tx.minimum), fmt(tx.median), fmt(ratioMin, 2), fmt(ratioMed, 2),
			csvField(td.perCall.map { fmt($0) }.joined(separator: " ")), csvField(tx.perCall.map { fmt($0) }.joined(separator: " ")),
			fmt(before, 2), fmt(after, 2), "\(csD)", "\(csX)", csvField(d[i].note)
		]
		lines.append(fields.joined(separator: ","))
		print("\(d[i].id): Double \(fmt(td.minimum)) / \(fmt(td.median)) ns, decimal \(fmt(tx.minimum)) / \(fmt(tx.median)) ns, ratio \(fmt(ratioMin, 1))x  (load \(fmt(before, 1)) -> \(fmt(after, 1)))")
	}
	let end = loadAverages()
	print("load at end: \(fmt(end.0, 2)) \(fmt(end.1, 2)) \(fmt(end.2, 2))")
	print("timed-batch sink: \(timedSink)")
	lines.append("# load at start \(fmt(start.0, 2)) \(fmt(start.1, 2)) \(fmt(start.2, 2)); at end \(fmt(end.0, 2)) \(fmt(end.1, 2)) \(fmt(end.2, 2)); sink \(timedSink)")
	do {
		try (lines.joined(separator: "\n") + "\n").write(toFile: out, atomically: true, encoding: .utf8)
	} catch {
		print("could not write \(out): \(error)")
		return 1
	}
	return 0
}

#else
// MARK: - Linux variant (branch linux-double): Double side only

func runCheck() -> Int32 {
	let d = buildRows(Double.self)
	let cd = buildRows(Counted<Double>.self)
	print("row,points,nonfinite_double,counted_double_identical")
	var problems = 0
	for i in d.indices {
		var nfD = 0, sameD = 0
		for p in d[i].points.indices {
			let a: Double = d[i].points[p]()
			let ca: Counted<Double> = cd[i].points[p]()
			if !a.isFinite { nfD += 1 }
			if ca.v.benchHash == a.benchHash { sameD += 1 }
		}
		let n = d[i].points.count
		if sameD != n || nfD > 0 { problems += 1 }
		print("\(d[i].id),\(n),\(nfD),\(sameD)/\(n)")
	}
	print("")
	print("numeral,exact_in_double_by_foundation_decimal")
	var inexact = 0
	for (s, ok) in Inputs.verifyExact() {
		if !ok { inexact += 1 }
		print("\(s),\(ok)")
	}
	print("")
	print("summary: rows \(d.count), rows with a non-finite result or a counted/plain mismatch: \(problems), inexact numerals: \(inexact)")
	return 0
}

func runCount() -> Int32 {
	let cd = buildRows(Counted<Double>.self)
	let kinds = OpKind.allCases
	print("row,type,points," + kinds.map { "\($0)" }.joined(separator: ",") + ",primitives_per_call,function_calls_per_call")
	for i in cd.indices {
		var totals = [Int](repeating: 0, count: kinds.count)
		for point in cd[i].points {
			Tally.reset()
			_ = point()
			for k in kinds.indices { totals[k] += Tally.counts[k] }
		}
		let n = Double(cd[i].points.count)
		let perCall = totals.map { Double($0) / n }
		let primitives = kinds.indices.filter { kinds[$0].isPrimitive }.map { perCall[$0] }.reduce(0, +)
		let functions = kinds.indices.filter { !kinds[$0].isPrimitive }.map { perCall[$0] }.reduce(0, +)
		print("\(cd[i].id),Double,\(cd[i].points.count)," + perCall.map { fmt($0, 2) }.joined(separator: ",") + ",\(fmt(primitives, 2)),\(fmt(functions, 2))")
	}
	return 0
}

func runTime() -> Int32 {
	let args = arguments()
	guard let out = args["out"] else { print("time needs --out FILE"); return 2 }
	guard !FileManager.default.fileExists(atPath: out) else { print("refusing to overwrite \(out)"); return 2 }
	let label = args["run"] ?? "run"
	let target = Double(args["target-ms"] ?? "20") ?? 20
	let reps = Int(args["reps"] ?? "7") ?? 7
	let only: Set<String>? = args["only"].map { Set($0.split(separator: ",").map(String.init)) }
	let d = buildRows(Double.self)
	var lines: [String] = []
	lines.append("run,category,row,name,inputs,points,divisor,double_iterations,double_batch_ms,"
		+ "double_min_ns,double_median_ns,double_batches_ns,load1_before,load1_after,double_checksum,note")
	let start = loadAverages()
	print("decimal-bench time (linux-double, Double only): run \(label), build \(isOptimized ? "release (optimized)" : "DEBUG"), target \(target) ms per batch, \(reps) batches")
	print("load at start: \(fmt(start.0, 2)) \(fmt(start.1, 2)) \(fmt(start.2, 2))")
	guard isOptimized else { print("REFUSING: debug build"); return 2 }
	for i in d.indices {
		if let only, !only.contains(d[i].id), d[i].id != "identity" { continue }
		let csD = passChecksum(d[i].points)
		let before = loadAverages().0
		let td = timeRowDouble(double: d[i].points, targetMilliseconds: target, repetitions: reps)
		let after = loadAverages().0
		let fields: [String] = [
			label, d[i].category, d[i].id, csvField(d[i].name), csvField(d[i].inputs), "\(d[i].points.count)", "\(d[i].divisor)",
			"\(td.iterations)", fmt(td.batchMilliseconds, 2), fmt(td.minimum), fmt(td.median),
			csvField(td.perCall.map { fmt($0) }.joined(separator: " ")),
			fmt(before, 2), fmt(after, 2), "\(csD)", csvField(d[i].note)
		]
		lines.append(fields.joined(separator: ","))
		print("\(d[i].id): Double \(fmt(td.minimum)) / \(fmt(td.median)) ns  (load \(fmt(before, 1)) -> \(fmt(after, 1)))")
	}
	let end = loadAverages()
	print("load at end: \(fmt(end.0, 2)) \(fmt(end.1, 2)) \(fmt(end.2, 2))")
	print("timed-batch sink: \(timedSink)")
	lines.append("# load at start \(fmt(start.0, 2)) \(fmt(start.1, 2)) \(fmt(start.2, 2)); at end \(fmt(end.0, 2)) \(fmt(end.1, 2)) \(fmt(end.2, 2)); sink \(timedSink)")
	do {
		try (lines.joined(separator: "\n") + "\n").write(toFile: out, atomically: true, encoding: .utf8)
	} catch {
		print("could not write \(out): \(error)")
		return 1
	}
	return 0
}
#endif

let mode = CommandLine.arguments.dropFirst().first ?? ""
let status: Int32
switch mode {
case "check": status = runCheck()
case "count": status = runCount()
case "time": status = runTime()
#if canImport(BusinessMathDecimal)
case "iterations": status = runIterations()
case "values":
	// decimal-bench values ROW: each point's answer in both types, untimed.
	let wanted = CommandLine.arguments.dropFirst(2).first ?? ""
	let d = buildRows(Double.self)
	let x = buildRows(RealDecimal128.self)
	for i in d.indices where d[i].id == wanted {
		print("\(d[i].id): \(d[i].inputs)")
		for p in d[i].points.indices {
			let a: Double = d[i].points[p]()
			let b: RealDecimal128 = x[i].points[p]()
			print("  point \(p): Double \(a)  decimal \(b)")
		}
	}
	status = 0
#else
case "values":
	let wanted = CommandLine.arguments.dropFirst(2).first ?? ""
	let d = buildRows(Double.self)
	for i in d.indices where d[i].id == wanted {
		print("\(d[i].id): \(d[i].inputs)")
		for p in d[i].points.indices { print("  point \(p): Double \(d[i].points[p]())") }
	}
	status = 0
#endif
default:
	print("usage: decimal-bench check | count | time --out FILE [--run LABEL] [--target-ms 20] [--reps 7] [--only id,id]")
	print("build: \(isOptimized ? "release (optimized)" : "DEBUG")")
	status = 2
}
exit(status)
