// Does Swift fuse a multiply and an add into one FMA on arm64? Compile and read the assembly:
//
//     swiftc -O -emit-assembly -parse-as-library contraction.swift -o contraction.s && grep -E "fmadd|fmul|fadd" contraction.s
//
// Measured 2026-12-24 on arm64 macOS with Swift 6.4.3: `fmul d0, d0, d1` then `fadd d0, d0, d2`, no `fmadd`. Swift does
// not contract floating-point expressions, so arm64's fused multiply-add is not why the platforms' Double results differ;
// BusinessMath's Double code calls no explicit FMA (`addingProduct`/`fma` appear only in BusinessMathDecimal). What differs
// is the C library (see probe.swift and result-2026-12-24.txt).
@inline(never) public func f(_ a: Double, _ b: Double, _ c: Double) -> Double { a * b + c }
