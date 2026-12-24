// Prints bit patterns of the C library's elementary functions on a fixed, deterministic grid (SplitMix64, seed 0x11B3,
// 20,000 arguments per function), one line per (function, argument), so that platforms' outputs can be compared and each
// difference measured against mpmath:
//
//     swiftc -O probe.swift -o probe && ./probe > arm64.txt        # likewise intel.txt, linux.txt on the other hosts
//     python3 judge.py arm64=arm64.txt intel=intel.txt linux=linux.txt
//
// Result of 2026-12-24 (arm64 macOS 27, x86_64 macOS 15.8.4 "Chromedome", Linux x86_64 glibc "Starscream", Swift 6.4.3 on
// all three) in result-2026-12-24.txt. arm64 and x86_64 macOS disagree, out of 20,000 arguments each, at: lgamma 5,514,
// cos 3,671, sin 3,714, tan 1,828, expm1 142, exp 70, pow 22, log1p 3, log 0, sqrt 0. Neither Apple library is correctly
// rounded where they disagree (lgamma: arm64 worst 3.41 ulp, x86_64 3.12); glibc's lgamma, sin, cos and tan are.
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

struct SplitMix64 {
	var state: UInt64
	mutating func next() -> UInt64 {
		state &+= 0x9E3779B97F4A7C15
		var z = state
		z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
		z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
		return z ^ (z >> 31)
	}
	mutating func unit() -> Double { Double(next() >> 11) / 9007199254740992.0 }
}

func hex(_ x: Double) -> String { String(x.bitPattern, radix: 16) }

var rng = SplitMix64(state: 0x11B3)
let n = 20000
var out = ""
for _ in 0..<n {
	let u = rng.unit()
	let a = -30 + 60 * u          // exp argument
	let l = 1e-6 + 100 * rng.unit()  // log/lgamma argument
	let m = -0.9 + 1.8 * rng.unit()  // log1p/expm1 argument
	let b = 0.1 + 5 * rng.unit()     // pow exponent
	out += "exp \(hex(a)) \(hex(exp(a)))\n"
	out += "log \(hex(l)) \(hex(log(l)))\n"
	out += "log1p \(hex(m)) \(hex(log1p(m)))\n"
	out += "expm1 \(hex(m)) \(hex(expm1(m)))\n"
	out += "pow \(hex(l)),\(hex(b)) \(hex(pow(l, b)))\n"
	out += "lgamma \(hex(l)) \(hex(lgamma(l)))\n"
	out += "tan \(hex(m)) \(hex(tan(m)))\n"
	out += "sin \(hex(a)) \(hex(sin(a)))\n"
	out += "cos \(hex(a)) \(hex(cos(a)))\n"
	out += "sqrt \(hex(l)) \(hex(l.squareRoot()))\n"
}
print(out, terminator: "")
