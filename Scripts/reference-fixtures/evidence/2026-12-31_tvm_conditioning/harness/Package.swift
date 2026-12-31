// swift-tools-version: 6.2
//
// tvm-measure: evaluates the time-value functions of a BusinessMath tree on the measurement inputs, in
// Double and RealDecimal128, so the same inputs can be run through the tree before and after a change.
// The library is taken by path from `BM_TREE`; build once per tree with its own scratch path, testable
// (it calls the internal `annuityResidual`):
//
//   BM_TREE=/path/to/BusinessMath swift build -c release -Xswiftc -enable-testing --scratch-path .build-old
//
// `BM_TREE` must name a checkout whose last path component is `BusinessMath` or whose Package.swift is
// named `BusinessMath`; SwiftPM takes the package identity from the manifest's name.
import PackageDescription

let tree: String = Context.environment["BM_TREE"] ?? "../../../../.."

let package = Package(
	name: "tvm-measure",
	platforms: [.macOS("26.0")],
	dependencies: [
		.package(path: tree),
		.package(url: "https://github.com/apple/swift-numerics", from: "1.0.0"),
		.package(url: "https://github.com/jpurnell/SwiftDeterminism.git", from: "1.4.0")
	],
	targets: [
		.executableTarget(
			name: "TVMMeasure",
			dependencies: [
				.product(name: "BusinessMath", package: "BusinessMath"),
				.product(name: "BusinessMathDecimal", package: "BusinessMath"),
				.product(name: "Numerics", package: "swift-numerics")
			]
		),
		// 2026-12-31 (re-review gap 3): kahanSum, mean and sumOfSquaredAvgDiff on drawn arrays, printed as exact bit
		// patterns, to compare one tree against another.
		.executableTarget(
			name: "SumIdentity",
			dependencies: [
				.product(name: "BusinessMath", package: "BusinessMath"),
				.product(name: "BusinessMathDecimal", package: "BusinessMath"),
				.product(name: "SwiftDeterminism", package: "SwiftDeterminism")
			]
		)
	]
)
