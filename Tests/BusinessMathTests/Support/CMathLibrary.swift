/// The C math library this test process takes `exp`, `log`, `pow`, `lgamma`, `sin`, `cos` and `tan` from.
///
/// Their last bits differ between platforms, and a `Double` result recorded bit for bit on one is a statement about that
/// library, not about BusinessMath. Measured 2026-12-24 on 20,000 arguments per function
/// (`Scripts/reference-fixtures/libm-platform-probe/`, Swift 6.4.3 on all three hosts): arm64 macOS and x86_64 macOS, both
/// Apple's library, disagree at lgamma 5,514, sin 3,714, cos 3,671, tan 1,828, expm1 142, exp 70, pow 22, log1p 3, log 0;
/// glibc disagrees with both again (its lgamma, sin, cos and tan are correctly rounded where Apple's differ, its log1p and expm1
/// are not). Swift does not fuse a multiply and an add on arm64 (`contraction.swift` in the same directory), and BusinessMath's
/// `Double` code calls no FMA, so the C library is the whole of the difference.
enum CMathLibrary: String, Sendable {
	/// Apple's library on Apple silicon: where every bit-for-bit `Double` recording in this suite was made.
	case darwinArm64 = "arm64 macOS"
	/// Apple's library on Intel.
	case darwinX86_64 = "x86_64 macOS"
	/// The GNU C library on x86_64 Linux (Starscream and CI's `ubuntu-24.04`). Not arm64 Linux: glibc builds some functions
	/// differently there, and nothing was measured on it.
	case glibc = "x86_64 Linux (glibc)"
	/// Anything else; nothing has been measured there.
	case unmeasured = "an unmeasured platform"

	/// The library of the running process.
	static var current: CMathLibrary {
		#if canImport(Darwin) && arch(arm64)
		return .darwinArm64
		#elseif canImport(Darwin) && arch(x86_64)
		return .darwinX86_64
		#elseif canImport(Glibc) && arch(x86_64)
		return .glibc
		#else
		return .unmeasured
		#endif
	}
}
