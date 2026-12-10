// swift-tools-version: 6.2
// legibility:description: Production-ready Swift library for financial analysis, forecasting, and quantitative modeling.
// The swift-tools-version declares the minimum version of Swift required to build this package.

import CompilerPluginSupport
import PackageDescription

// MARK: - Products

var products: [Product] = [
	.library(
		name: "BusinessMath",
		targets: ["BusinessMath"]
	),
	.library(
		name: "BusinessMathDSL",
		targets: ["BusinessMathDSL"]
	)
]

#if !os(Linux)
	products.append(
		.library(
			name: "BusinessMathMacros",
			type: .static,
			targets: ["BusinessMathMacros"]
		)
	)
#endif

// MARK: - Dependencies

var dependencies: [Package.Dependency] = [
	.package(
		url: "https://github.com/apple/swift-numerics",
		from: "1.1.1"
	),
	.package(
		url: "https://github.com/swiftlang/swift-syntax.git",
		from: "600.0.0"
	),
	// Swift Collections provides Deque for O(1) removeFirst operations
	// Cross-platform: works on macOS, iOS, Linux, and all other Swift platforms
	.package(
		url: "https://github.com/apple/swift-collections.git",
		from: "1.1.0"
	),
	.package(
		url: "https://github.com/swiftlang/swift-docc-plugin",
		from: "1.4.3"
	),
	// One seeded generator for the portfolio. BusinessMath's SplitMix64 was one of
	// several byte-identical copies; the algorithm now lives in SwiftDeterminism,
	// tested against Vigna's published vectors, and BusinessMath re-exports it so
	// `BusinessMath.SplitMix64` keeps resolving for existing callers.
	// Distributions stay here — that package produces bits, this one gives them meaning.
	.package(
		url: "https://github.com/jpurnell/SwiftDeterminism.git",
		from: "1.4.0"
	)
]

// swift-crypto backs `import Crypto` on platforms without a built-in CryptoKit (Linux, Android).
// Declared UNCONDITIONALLY: a package manifest's `#if os(...)` reflects the build *host*, not the
// target, so the old `#if os(Linux)` never fired when cross-compiling from an Apple host (which
// broke Android and cross-built Linux alike). The product is only *linked* where needed — see
// the `.when(platforms:)` condition in businessMathDeps below — so Apple builds pay no cost.
dependencies.append(
	.package(
		url: "https://github.com/apple/swift-crypto.git",
		from: "5.1.2"
	)
)

// A decimal number type for the package's generic APIs. DecimalAnnex declares Swift tools 6.4,
// and a toolchain refuses to resolve a dependency whose manifest is newer than itself, even one
// no target uses. So the dependency, its target and its product exist only when the compiler
// building this manifest is 6.4 or later; older toolchains build the rest of the package as
// before. `traits: []` turns off DecimalAnnex's literal macro, which would otherwise raise
// swift-syntax to 604 for every client of this package.
#if compiler(>=6.4)
	dependencies.append(
		.package(
			url: "https://github.com/xwu/DecimalAnnex.git",
			.upToNextMinor(from: "0.4.2"),
			traits: []
		)
	)
	products.append(
		.library(
			name: "BusinessMathDecimal",
			targets: ["BusinessMathDecimal"]
		)
	)
	// A tool, not a library: it draws the arguments the decimal accuracy sweeps run on.
	products.append(
		.executable(
			name: "decimal-sweep",
			targets: ["DecimalSweep"]
		)
	)
#endif

// MARK: - Targets

// Prepare BusinessMath dependencies
var businessMathDeps: [Target.Dependency] = [
	.product(name: "Numerics", package: "swift-numerics"),
	.product(name: "Collections", package: "swift-collections"),
	.product(name: "SwiftDeterminism", package: "SwiftDeterminism")
]

// Link swift-crypto's Crypto only where CryptoKit is absent. `.when(platforms:)` is evaluated
// against the TARGET triple, so it works under cross-compilation — unlike the host-based
// `#if os(Linux)` it replaces. Apple targets keep using built-in CryptoKit via `canImport`.
businessMathDeps.append(
	.product(
		name: "Crypto",
		package: "swift-crypto",
		condition: .when(platforms: [.linux, .android])
	)
)

var testDeps: [Target.Dependency] = [
	"BusinessMath",
	"BusinessMathDSL",
	"TestSupport"
]
#if compiler(>=6.4)
	testDeps.append("BusinessMathDecimal")
	testDeps.append("DecimalSweep")
#endif

var targets: [Target] = [

	// Core library (NO macro dependency to avoid Playground crashes)
	// Macros are available separately via BusinessMathMacros product
	.target(
		name: "BusinessMath",
		dependencies: businessMathDeps,
		exclude: [
			// Exclude Metal shaders to avoid Metal Toolchain requirement in Playgrounds/Xcode
			// GPU acceleration is optional - only needed for large-scale optimizations
			"Simulation/MonteCarlo/GPU/MonteCarloKernel.metal",
			"Simulation/MonteCarlo/GPU/MonteCarloRNG.metal",
			"Simulation/MonteCarlo/GPU/MonteCarloDistributions.metal",
			"Statistics/Regression/MatrixOperations/MatrixOperations.metal"
		],
		resources: [
			.process("BusinessMath.docc")
		],
		cSettings: [
			// Use new Accelerate LAPACK interface (macOS 13.3+) to silence deprecation warnings
			.define("ACCELERATE_NEW_LAPACK"),
			.define("ACCELERATE_LAPACK_ILP64")
		],
		swiftSettings: [
			.enableUpcomingFeature("StrictConcurrency")
		]
	),

	// DSL
	.target(
		name: "BusinessMathDSL",
		dependencies: [
			"BusinessMath",
			.product(name: "Numerics", package: "swift-numerics")
		],
		exclude: [
			"README.md"
		],
		swiftSettings: [
			.enableUpcomingFeature("StrictConcurrency")
		]
	),

	// Test Support (cross-platform utilities)
	.target(
		name: "TestSupport",
		dependencies: ["BusinessMath"],
		path: "Tests/TestSupport"
	),

	// Tests (core)
	.testTarget(
		name: "BusinessMathTests",
		dependencies: testDeps,
		exclude: [
			"DocumentationExamples/README.md"
		],
		resources: [
			// Reference values generated once by Scripts/reference-fixtures/generate.py
			// and committed. CI never runs Python; the suite reads this JSON.
			.copy("Fixtures")
		],
		swiftSettings: [
			.enableUpcomingFeature("StrictConcurrency")
		]
	)
]

// MARK: - Decimal Target (Swift 6.4 and later)

#if compiler(>=6.4)
	targets.append(
		// Depends on swift-numerics and DecimalCore only, not on BusinessMath: the type is a
		// number, and any `Real`-generic code can use it.
		.target(
			name: "BusinessMathDecimal",
			dependencies: [
				.product(name: "Numerics", package: "swift-numerics"),
				.product(name: "DecimalCore", package: "DecimalAnnex")
			],
			swiftSettings: [
				.enableUpcomingFeature("StrictConcurrency")
			]
		)
	)
	targets.append(
		// `decimal-sweep`: draws a function's arguments from SwiftDeterminism's generator by
		// documented rules and prints the function's value at each, for
		// `Scripts/reference-fixtures/sweep_decimal_functions.py` to check against mpmath. Not a
		// library product; the tests import it only to pin its draws. Its `bench` command times
		// `Double` against `RealDecimal128` through BusinessMath's own generic functions, which is why
		// it depends on BusinessMath.
		.executableTarget(
			name: "DecimalSweep",
			dependencies: [
				"BusinessMath",
				"BusinessMathDecimal",
				.product(name: "DecimalCore", package: "DecimalAnnex"),
				.product(name: "SwiftDeterminism", package: "SwiftDeterminism"),
				.product(name: "Numerics", package: "swift-numerics")
			],
			swiftSettings: [
				.enableUpcomingFeature("StrictConcurrency")
			]
		)
	)
#endif

// MARK: - Macro Targets (non-Linux only)

#if !os(Linux)
	targets += [

		.macro(
			name: "BusinessMathMacrosImpl",
			dependencies: [
				.product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
				.product(name: "SwiftSyntax", package: "swift-syntax"),
				.product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
				.product(name: "SwiftSyntaxBuilder", package: "swift-syntax"),
				.product(name: "SwiftDiagnostics", package: "swift-syntax")
			],
			swiftSettings: [
				.enableUpcomingFeature("StrictConcurrency")
			]
		),

		.target(
			name: "BusinessMathMacros",
			dependencies: ["BusinessMathMacrosImpl"],
			exclude: [
				"README.md",
				"ValidationMacros-README.md"
			],
			swiftSettings: [
				.enableUpcomingFeature("StrictConcurrency")
			]
		)

		// BusinessMathMacrosTests target removed - all test files are currently disabled (.swift.disabled)
	]
#endif

// MARK: - Package

let package = Package(
	name: "BusinessMath",
	platforms: [
		.iOS(.v17),
		.macOS(.v14),
		.tvOS(.v17),
		.watchOS(.v10),
		.visionOS(.v1)
	],
	products: products,
	dependencies: dependencies,
	targets: targets
)
