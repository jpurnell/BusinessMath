//
//  main.swift
//  GammaParts
//
//  Added 2026-12-29 (evidence/2026-12-29_decimal_measure). Harness code only; the library is not edited.
//  Counted.swift and BenchReal.swift are copies of the DecimalBench files of the same name.
//
//  Splits two library calls into their internal parts, through `@testable import BusinessMath` (build with
//  -enable-testing), so the operations of each part can be counted (Counted<RealDecimal128>, untimed) and the
//  part timed (RealDecimal128, in this -enable-testing build):
//
//    P(2.5, 1.667) = regularizedLowerIncompleteGamma(a:x:)
//      arith     DoubleWordArithmetic<T>()                          (regularizedLowerIncompleteGamma.swift:51)
//      series    incompleteGammaOverStepTerm(a:x:arithmetic:...)    (:52-53, body :475-523)
//      shape     GammaStepTermShape(a, arithmetic:)                 (incompleteFunctionStepTerms.swift:55-95)
//      stirling  stirlingRemainderWord(_:arithmetic:)               (incompleteFunctionStepTerms.swift:97-135), inside shape
//      term      incompleteGammaStepTermScaled(prepared:...)        (incompleteFunctionStepTerms.swift:137-170)
//      whole     regularizedLowerIncompleteGamma(a:x:)
//    payment(250000, 0.005, 360)
//      power     wholePower(1.005, 360)   (two-word powering until 2026-12-31; the type's whole power since Stage B)
//      whole     payment(presentValue:rate:periods:)
//
//  Usage: GammaParts count | GammaParts time
//

@testable import BusinessMath
import BusinessMathDecimal
import Foundation
#if canImport(Glibc)
import Glibc
#endif

struct Part<T: BenchReal> {
	let name: String
	let body: () -> T
}

func parts<T: BenchReal>(_: T.Type) -> [Part<T>] {
	let a: T = T.fromString("2.5")
	let x: T = T.fromString("1.667")
	let arithmetic = DoubleWordArithmetic<T>()
	let factor = arithmetic.recurrenceFactor(DoubleWord(high: x, low: 0))
	let prepared = GammaStepTermShape(a, arithmetic: arithmetic)
	let base: T = T(1) + T.fromString("0.005")
	let pv: T = T(250_000)
	let rate: T = T.fromString("0.005")
	return [
		Part(name: "gammaP.arith") { DoubleWordArithmetic<T>().splitter },
		Part(name: "gammaP.series") {
			guard let e = incompleteGammaOverStepTerm(a: a, x: factor, arithmetic: arithmetic, iterationLimit: nil, oneWordTail: true) else { return T.nan }
			switch e {
			case .lower(let w): return w.high
			case .upper(let w): return w.high
			}
		},
		Part(name: "gammaP.shape") { GammaStepTermShape(a, arithmetic: arithmetic)?.atShape.high ?? T.nan },
		Part(name: "gammaP.stirling") {
			let shape = arithmetic.add(DoubleWord<T>(high: T(3), low: 0), a - T(2))
			return stirlingRemainderWord(shape, arithmetic: arithmetic).high
		},
		Part(name: "gammaP.term") {
			guard let p = prepared else { return T.nan }
			return incompleteGammaStepTermScaled(prepared: p, argument: factor.word, arithmetic: arithmetic)?.word.high ?? T.nan
		},
		Part(name: "gammaP.whole") { regularizedLowerIncompleteGamma(a: a, x: x) },
		Part(name: "payment.power") { wholePower(base, 360) },
		Part(name: "payment.whole") { payment(presentValue: pv, rate: rate, periods: 360) }
	]
}

func runCount() -> Int32 {
	let kinds = OpKind.allCases
	print("part,type," + kinds.map { "\($0)" }.joined(separator: ",") + ",primitives,function_calls")
	for (label, list) in [("Counted<RealDecimal128>", parts(Counted<RealDecimal128>.self).map { p in (p.name, { _ = p.body() }) })] {
		for (name, body) in list {
			body() // uncounted first pass: the two-word constants are derived once per type and cached
			Tally.reset()
			body()
			let c = Tally.counts
			let primitives = kinds.indices.filter { kinds[$0].isPrimitive }.map { c[$0] }.reduce(0, +)
			let functions = kinds.indices.filter { !kinds[$0].isPrimitive }.map { c[$0] }.reduce(0, +)
			print("\(name),\(label)," + c.map { "\($0)" }.joined(separator: ",") + ",\(primitives),\(functions)")
		}
	}
	// The counted parts must give the plain type's answers, bit for bit, or the count is of another path.
	let plain = parts(RealDecimal128.self)
	let counted = parts(Counted<RealDecimal128>.self)
	for i in plain.indices {
		let same = plain[i].body().benchHash == counted[i].body().v.benchHash
		print("# \(plain[i].name): counted answer identical to plain: \(same)")
	}
	return 0
}

@inline(__always)
func nowNanoseconds() -> UInt64 {
	var ts = timespec()
	_ = clock_gettime(CLOCK_MONOTONIC_RAW, &ts)
	return UInt64(ts.tv_sec) &* 1_000_000_000 &+ UInt64(ts.tv_nsec)
}

// Justification: written only by this single-threaded timing loop.
nonisolated(unsafe) var sink: UInt64 = 0

func loadAverage() -> Double {
	var loads = [Double](repeating: 0, count: 3)
	return getloadavg(&loads, 3) == 3 ? loads[0] : .nan
}

func runTime() -> Int32 {
	print("part,type,min_ns,median_ns,batches_ns,load1_before,load1_after")
	for p in parts(RealDecimal128.self) {
		let before = loadAverage()
		var iterations = 1
		while true {
			let start = nowNanoseconds()
			for _ in 0..<iterations { sink &+= p.body().benchHash }
			let elapsed = Double(nowNanoseconds() - start)
			if elapsed >= 2_000_000 {
				iterations = max(1, Int((20_000_000 / elapsed * Double(iterations)).rounded(.up)))
				break
			}
			iterations *= 4
		}
		for _ in 0..<iterations { sink &+= p.body().benchHash }
		var perCall: [Double] = []
		for _ in 0..<7 {
			let start = nowNanoseconds()
			for _ in 0..<iterations { sink &+= p.body().benchHash }
			perCall.append(Double(nowNanoseconds() - start) / Double(iterations))
		}
		let sorted = perCall.sorted()
		let after = loadAverage()
		print("\(p.name),RealDecimal128,\(String(format: "%.1f", sorted[0])),\(String(format: "%.1f", sorted[3])),\"\(perCall.map { String(format: "%.1f", $0) }.joined(separator: " "))\",\(String(format: "%.2f", before)),\(String(format: "%.2f", after))")
	}
	print("# sink \(sink)")
	return 0
}

#if DEBUG
print("REFUSING: debug build")
exit(2)
#else
switch CommandLine.arguments.dropFirst().first ?? "" {
case "count": exit(runCount())
case "time": exit(runTime())
default:
	print("usage: GammaParts count | time")
	exit(2)
}
#endif
