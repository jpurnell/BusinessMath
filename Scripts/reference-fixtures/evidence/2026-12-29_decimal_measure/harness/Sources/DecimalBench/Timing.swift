//
//  Timing.swift
//  DecimalBench
//

#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
#endif
import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// The 1-, 5- and 15-minute load averages.
func loadAverages() -> (Double, Double, Double) {
	var loads = [Double](repeating: 0, count: 3)
	let got = getloadavg(&loads, 3)
	guard got == 3 else { return (.nan, .nan, .nan) }
	return (loads[0], loads[1], loads[2])
}

/// Nanoseconds now, from the monotonic clock that does not stop in sleep (`mach_continuous_time`
/// through `clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)`).
/// On Linux: `clock_gettime(CLOCK_MONOTONIC_RAW)`, the raw monotonic clock, not slewed by NTP.
#if canImport(Darwin)
@inline(__always)
func nowNanoseconds() -> UInt64 { clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) }
#else
@inline(__always)
func nowNanoseconds() -> UInt64 {
	var ts = timespec()
	_ = clock_gettime(CLOCK_MONOTONIC_RAW, &ts)
	return UInt64(ts.tv_sec) &* 1_000_000_000 &+ UInt64(ts.tv_nsec)
}
#endif

/// Runs every point of a row `iterations` times; returns the checksum so the work is kept.
@inline(never)
func runBatch<T: BenchReal>(_ points: [() -> T], iterations: Int) -> UInt64 {
	var hash: UInt64 = 0
	for _ in 0..<iterations {
		for point in points { hash &+= point().benchHash }
	}
	return hash
}

/// The checksum of one pass over the points: deterministic, independent of the iteration count.
func passChecksum<T: BenchReal>(_ points: [() -> T]) -> UInt64 { runBatch(points, iterations: 1) }

struct Timed {
	var iterations: Int
	var perCall: [Double] // ns per call, one per batch, in batch order
	var minimum: Double { perCall.min() ?? .nan }
	var median: Double {
		let s = perCall.sorted()
		guard !s.isEmpty else { return .nan }
		return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
	}
	var batchMilliseconds: Double = 0
}

/// Sink for checksums of timed batches, printed at the end so no batch can be removed.
// Justification: written only by the single-threaded timing loop of this harness.
nonisolated(unsafe) var timedSink: UInt64 = 0

/// The number of iterations that makes one batch take about `targetNanoseconds`.
func calibrate<T: BenchReal>(_ points: [() -> T], targetNanoseconds: Double) -> Int {
	// Warm-up and pilot: grow the iteration count until a batch takes at least 2 ms, then scale.
	var iterations = 1
	while true {
		let start = nowNanoseconds()
		timedSink &+= runBatch(points, iterations: iterations)
		let elapsed = Double(nowNanoseconds() - start)
		if elapsed >= 2_000_000 || iterations >= 1 << 30 {
			let scaled = (targetNanoseconds / max(elapsed, 1)) * Double(iterations)
			return max(1, Int(scaled.rounded(.up)))
		}
		iterations *= 4
	}
}

@inline(never)
func timeBatch<T: BenchReal>(_ points: [() -> T], iterations: Int) -> Double {
	let start = nowNanoseconds()
	timedSink &+= runBatch(points, iterations: iterations)
	let elapsed = Double(nowNanoseconds() - start)
	let calls = Double(iterations * points.count)
	return elapsed / calls
}

/// Times the Double version of one row alone, for a build without the decimal side (Linux): calibrate,
/// warm with one untimed batch, then `repetitions` batches back to back. Same calibration, warm-up and
/// batch count as `timeRow(double:decimal:)`, but without a decimal batch between Double batches.
func timeRowDouble(double d: [() -> Double], targetMilliseconds: Double, repetitions: Int) -> Timed {
	let target = targetMilliseconds * 1_000_000
	let dIterations = calibrate(d, targetNanoseconds: target)
	_ = timeBatch(d, iterations: dIterations)
	var dTimed = Timed(iterations: dIterations, perCall: [])
	for _ in 0..<repetitions {
		dTimed.perCall.append(timeBatch(d, iterations: dIterations))
	}
	dTimed.batchMilliseconds = (dTimed.median * Double(dIterations * d.count)) / 1_000_000
	return dTimed
}

#if canImport(BusinessMathDecimal)
/// Times the Double and decimal versions of one row: calibrate each, warm each with one untimed
/// batch, then `repetitions` batches alternating Double, decimal, Double, decimal, ...
func timeRow(double d: [() -> Double], decimal x: [() -> RealDecimal128], targetMilliseconds: Double, repetitions: Int)
	-> (Timed, Timed) {
	let target = targetMilliseconds * 1_000_000
	let dIterations = calibrate(d, targetNanoseconds: target)
	let xIterations = calibrate(x, targetNanoseconds: target)
	_ = timeBatch(d, iterations: dIterations)
	_ = timeBatch(x, iterations: xIterations)
	var dTimed = Timed(iterations: dIterations, perCall: [])
	var xTimed = Timed(iterations: xIterations, perCall: [])
	for _ in 0..<repetitions {
		dTimed.perCall.append(timeBatch(d, iterations: dIterations))
		xTimed.perCall.append(timeBatch(x, iterations: xIterations))
	}
	dTimed.batchMilliseconds = (dTimed.median * Double(dIterations * d.count)) / 1_000_000
	xTimed.batchMilliseconds = (xTimed.median * Double(xIterations * x.count)) / 1_000_000
	return (dTimed, xTimed)
}
#endif
