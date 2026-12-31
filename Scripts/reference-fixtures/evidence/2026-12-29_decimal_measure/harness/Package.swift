// swift-tools-version: 6.2
//
// decimal-bench: Double against RealDecimal128 on identical work, through BusinessMath's own
// public generic functions. The library is taken by path from `BM_TREE` (a checkout whose last
// path component is `BusinessMath`), so the harness is built once per tree without editing it:
//
//   BM_TREE=/path/to/A/BusinessMath swift build -c release --scratch-path .build-A
//
// Package.resolved is committed so both trees resolve the same dependency revisions.
import PackageDescription

let tree: String = Context.environment["BM_TREE"] ?? "../../decimal-bench-trees/A/BusinessMath"

let package = Package(
	name: "decimal-bench",
	platforms: [.macOS("26.0")],
	dependencies: [
		.package(path: tree),
		.package(url: "https://github.com/apple/swift-numerics", from: "1.0.0"),
		.package(url: "https://github.com/xwu/DecimalAnnex.git", .upToNextMinor(from: "0.4.2"), traits: []),
		.package(url: "https://github.com/jpurnell/SwiftDeterminism.git", from: "1.4.0")
	],
	targets: [
		.executableTarget(
			name: "DecimalBench",
			dependencies: [
				.product(name: "BusinessMath", package: "BusinessMath"),
				.product(name: "BusinessMathDecimal", package: "BusinessMath"),
				.product(name: "Numerics", package: "swift-numerics"),
				.product(name: "DecimalCore", package: "DecimalAnnex")
			]
		),
		// 2026-12-29: reads the decimal type's internal arithmetic through `@testable import`. Build it alone,
		// with the library made testable: swift build -c release -Xswiftc -enable-testing --product DecimalInternals
		.executableTarget(
			name: "DecimalInternals",
			dependencies: [
				.product(name: "BusinessMathDecimal", package: "BusinessMath"),
				.product(name: "DecimalCore", package: "DecimalAnnex"),
				.product(name: "SwiftDeterminism", package: "SwiftDeterminism")
			]
		),
		// 2026-12-29: splits P(a, x) and payment into their internal parts through `@testable import BusinessMath`.
		// swift build -c release -Xswiftc -enable-testing --product GammaParts
		.executableTarget(
			name: "GammaParts",
			dependencies: [
				.product(name: "BusinessMath", package: "BusinessMath"),
				.product(name: "BusinessMathDecimal", package: "BusinessMath"),
				.product(name: "Numerics", package: "swift-numerics"),
				.product(name: "DecimalCore", package: "DecimalAnnex")
			]
		),
		// 2026-12-29: the bit-identity check; public API only, built against the tree before and after a change.
		.executableTarget(
			name: "DecimalDiff",
			dependencies: [
				.product(name: "BusinessMathDecimal", package: "BusinessMath"),
				.product(name: "DecimalCore", package: "DecimalAnnex"),
				.product(name: "SwiftDeterminism", package: "SwiftDeterminism")
			]
		),
		// 2026-12-31: the large-notional stress test (STRESS.md); public API only.
		.executableTarget(
			name: "MoneyStress",
			dependencies: [
				.product(name: "BusinessMath", package: "BusinessMath"),
				.product(name: "BusinessMathDecimal", package: "BusinessMath"),
				.product(name: "SwiftDeterminism", package: "SwiftDeterminism")
			]
		),
		// 2026-12-31: Stage B, the correctly rounded pow. Public API only, built against the trees before and after.
		.executableTarget(
			name: "PowPublic",
			dependencies: [
				.product(name: "BusinessMathDecimal", package: "BusinessMath"),
				.product(name: "DecimalCore", package: "DecimalAnnex"),
				.product(name: "SwiftDeterminism", package: "SwiftDeterminism")
			]
		),
		// 2026-12-31: Stage B's estimates and their bounds, through `@testable import`. Build with TESTABLE=1.
		.executableTarget(
			name: "PowEstimates",
			dependencies: [
				.product(name: "BusinessMathDecimal", package: "BusinessMath"),
				.product(name: "DecimalCore", package: "DecimalAnnex")
			]
		),
		// 2026-12-31: Stage B's timing of pow and the money functions; public API only.
		.executableTarget(
			name: "PowBench",
			dependencies: [
				.product(name: "BusinessMath", package: "BusinessMath"),
				.product(name: "BusinessMathDecimal", package: "BusinessMath")
			]
		),
		// 2026-12-31: the trap census after the re-review; public API only.
		.executableTarget(
			name: "PowCensus",
			dependencies: [
				.product(name: "BusinessMath", package: "BusinessMath"),
				.product(name: "BusinessMathDecimal", package: "BusinessMath"),
				.product(name: "DecimalCore", package: "DecimalAnnex"),
				.product(name: "SwiftDeterminism", package: "SwiftDeterminism")
			]
		)
	]
)
