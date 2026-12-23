#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
import Foundation
import Testing
import TestSupport
@testable import DecimalSweep

/// The fast paths compute the same bits on every platform that builds them.
///
/// Nothing in a fast path's decision is floating point: a `Double` only picks which multiple of ln 2 or
/// ln 10 to subtract, and the code checks the result of the choice. So the estimates, the decisions and the
/// results should be identical on macOS arm64 and Linux x86_64. "Should be" is a claim; these digests are
/// the check. They were recorded on macOS arm64 (Swift 6.4.3) from `decimal-sweep ziv-hash <function>
/// 20261221 2000`, and the same test runs in the Linux job, which therefore compares itself with macOS:
/// 2,000 seeded draws and the structured points of each function, digested argument by argument (the
/// numerals drawn, each raw 192-bit estimate with its bound, each decision, each public result).
///
/// A digest of the arguments is included so that a change in the draws reads as that, not as a platform
/// difference. A change to the sweep's regions or to a function's method changes these values by design:
/// re-record them from `ziv-hash` on macOS, and say so.
@Suite("RealDecimal128 fast paths: identical bits across platforms")
struct FastPathPlatformTests {

	/// (function, arguments, digest of the numerals, of the estimates, of the decisions, of the results).
	static let recorded: [(String, Int, String, String, String, String)] = [
		("exp", 2050, "cb0b0d97bf8a58bb", "4836e8044ae043af", "2d244838c3bd21d2", "68d9a214175ac625"),
		("log", 2036, "b37aac07794a68bb", "155c1b4e0c58d615", "f468d71ea9044954", "6a41f674b3125623"),
		("logGamma", 2046, "bc06bdce4348c51d", "2700cd4c38d245ba", "d4d4276be822a837", "fb1b1102444a1baa"),
		("erf", 2028, "8455a7400f5e0938", "2aec6c5a7471eab9", "c832770a56c279e0", "1bdd9078242b686b"),
		("erfc", 2028, "c4a11eb87dc9b85d", "1528648b2d458fbe", "c9b9c98f0f6120ce", "7a0e6dd15a83673d")
	]

	@Test("The digests of 2,000 draws per function equal the ones recorded on macOS arm64", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func digestsMatchTheRecord() throws {
		var differences: [String] = []
		for (name, total, arguments, estimates, decisions, results) in Self.recorded {
			let function = try #require(DecimalFastPath.Function(rawValue: name))
			let prints = try #require(ZivDifferential.fingerprints(for: function, seed: 20_261_221, count: 2_000))
			let expected = ZivDifferential.Fingerprints(
				total: total, arguments: arguments, estimates: estimates, decisions: decisions, results: results)
			if prints != expected {
				differences.append("(\"\(name)\", \(prints.total), \"\(prints.arguments)\", \"\(prints.estimates)\", \"\(prints.decisions)\", \"\(prints.results)\")")
			}
		}
		#expect(differences.isEmpty, "digests that differ from the record; this machine computes:\n\(differences.joined(separator: ",\n"))")
	}
}
#endif
