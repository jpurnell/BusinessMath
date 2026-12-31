import Kernels
import Lib
import Num
#if canImport(Glibc)
import Glibc
#endif

let calls: Int = 5_000_000
let repeats: Int = 7

func nanos() -> UInt64 {
	var spec = timespec()
	clock_gettime(CLOCK_MONOTONIC_RAW, &spec)
	return UInt64(spec.tv_sec) * 1_000_000_000 + UInt64(spec.tv_nsec)
}

/// Minimum over `repeats` of ns per call, with a fold of the results so nothing is dead.
func time<T: Arith>(_ name: String, _ make: (Int) -> T, _ fold: (T) -> UInt64, _ body: (T, T, Int) -> T) {
	var best: Double = .infinity
	var sink: UInt64 = 0
	for _ in 0..<repeats {
		let start = nanos()
		for i in 0..<calls {
			let out = body(make(i), make(i &+ 7), i & 511)
			sink &+= fold(out)
		}
		let elapsed = Double(nanos() - start) / Double(calls)
		best = Swift.min(best, elapsed)
	}
	print("\(name)\t\((best * 100).rounded() / 100)\tsink \(sink & 0xff)")
}

let makeDec: (Int) -> Dec = { Dec(hi: UInt64(truncatingIfNeeded: $0), lo: 3) }
let makeNo: (Int) -> DecNoKernels = { DecNoKernels(hi: UInt64(truncatingIfNeeded: $0), lo: 3) }
let makeBin: (Int) -> Bin = { Bin(v: UInt64(truncatingIfNeeded: $0)) }

print("row\tns_per_call")
time("dec.plain", makeDec, { $0.hi }, { paymentPlain(presentValue: $0, rate: $1, periods: $2) })
time("dec.seam(kernel taken)", makeDec, { $0.hi }, { paymentSeam(presentValue: $0, rate: $1, periods: $2) })
time("decNoKernels.plain", makeNo, { $0.hi }, { paymentPlain(presentValue: $0, rate: $1, periods: $2) })
time("decNoKernels.seam(cast fails)", makeNo, { $0.hi }, { paymentSeam(presentValue: $0, rate: $1, periods: $2) })
time("decNoKernels.probeOnly", makeNo, { $0.hi }, { paymentProbeOnly(presentValue: $0, rate: $1, periods: $2) })
time("bin.plain", makeBin, { $0.v }, { paymentPlain(presentValue: $0, rate: $1, periods: $2) })
time("bin.seam(radix exit)", makeBin, { $0.v }, { paymentSeam(presentValue: $0, rate: $1, periods: $2) })
