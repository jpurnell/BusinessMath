# What a run-time kernel seam costs an unspecialized generic caller (2026-12-31)

A micro-measurement for `project/plans/proposals/ClosedFormMoneyCore.md`, section 7 (the module seam). **No library
source was used or changed**: the harness has its own stand-in types, so these numbers bound the shape of the cost,
not RealDecimal128's exact figure.

## What was measured

`harness/` is a four-module package with no dependencies:

- `Kernels`: `Arith` (a stand-in for `Real`) and `MoneyKernels: Arith`, the seam protocol, with one static
  requirement `kernelPayment(presentValue:rate:periods:) -> Self?`.
- `Lib`: three generic functions, each marked `@inline(never)` and
  `@_semantics("optimize.sil.specialize.generic.never")` so they run unspecialized, as BusinessMath's generic code does
  for `RealDecimal128` (it carries `@_specialize` for `Double` only):
  - `paymentPlain`: one multiply, one `T(Int)`, one add.
  - `paymentSeam`: `if T.radixValue != 2, let k = T.self as? any MoneyKernels.Type`, open the existential into a
    generic helper, cast both value arguments `as? K`, call the kernel, cast the result back `as? T`; otherwise the
    plain work.
  - `paymentProbeOnly`: `T.self is any MoneyKernels.Type`, no call.
- `Num`: `Dec` (16 bytes, radix 10, conforms to `MoneyKernels`; its kernel does the same work as the plain path),
  `DecNoKernels` (the same without the conformance), `Bin` (8 bytes, radix 2).

Each row is 5,000,000 calls, minimum of 7 repetitions, `CLOCK_MONOTONIC_RAW`. Three runs (`raw/run-1..3.tsv`).

## Machine and build

Starscream (AMD Ryzen 5 8640HS, Linux x86_64), Swift 6.4.3 (swift-6.4.3-RELEASE), `swift build -c release`, exit 0,
binary sha256 prefix `c560ea20a0f47fe4`. 1-minute load before each run: 0.10, 0.17, 0.37. Directory
`~/design-money-20261231/harness`.

## Results (MEASURED, ns per call; range over the three runs)

| row | ns per call | over its own plain row |
|---|---|---|
| `Dec` plain | 9.55 to 9.93 | |
| `Dec` through the seam, kernel taken | 88.69 to 92.64 | **+79 to +83** |
| `DecNoKernels` plain | 9.40 to 9.70 | |
| `DecNoKernels` through the seam, cast fails | 44.03 to 47.57 | **+35 to +38** |
| `DecNoKernels`, metatype `is` test only | 24.37 to 26.38 | +15 to +17 |
| `Bin` plain | 8.85 to 8.86 | |
| `Bin` through the seam, leaves at the radix test | 26.27 to 26.57 | **+17.4 to +17.7** |

## What it says

1. **A naive seam costs about 80 ns per call on the decimal path** (metatype cast, two value casts, one result cast,
   unspecialized). Against payment's measured 2,464 ns today that is 3%; against the ESTIMATE of 300 to 500 ns for a
   Float192 payment it would be 16 to 27%. So the seam's shape matters once the kernel is fast.
2. **A binary type pays about 17.5 ns even though it leaves at the first test**, when the seam's code sits in the same
   unspecialized function body. This is the effect `wholePower.swift:35-38` already records (a generic function that
   names further generic machinery fetches metadata on entry; 50 ns there). The library's `Double` path is
   specialized, where the radix test folds away, so this row does **not** predict a `Double` cost; it says the seam
   must sit in an out-of-line function behind the radix test, as `wholePowerInTwoWords` does.
3. These are stand-in types. RealDecimal128's own cast cost was not measured; the proposal treats 80 ns as the order of
   magnitude to design against, not as its figure.
