// swift-tools-version:6.0
// Micro-measurement of a module-boundary seam: a generic library function that asks, at run time,
// whether its number type supplies a kernel (`T.self as? any MoneyKernels.Type`), opens the existential,
// casts its arguments, calls the kernel and casts the result back. No external dependencies.
import PackageDescription

let package = Package(
	name: "SeamBench",
	targets: [
		.target(name: "Kernels"),
		.target(name: "Lib", dependencies: ["Kernels"]),
		.target(name: "Num", dependencies: ["Kernels"]),
		.executableTarget(name: "SeamBench", dependencies: ["Kernels", "Lib", "Num"])
	]
)
