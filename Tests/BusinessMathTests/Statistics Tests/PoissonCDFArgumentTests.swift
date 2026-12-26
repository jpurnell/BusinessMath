import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// `poissonCDF` at arguments that are not counts a `Double` can hold: what each returns, and that none stops the process.
///
/// The argument is a real number, floored to a count inside the function. A count past 2^53 has no successor in `Double`, so
/// `Q(k + 1, µ)` cannot be formed. Until 2026-12-26 every such argument answered `nan`, including one a thousand orders of
/// magnitude above the mean, where the probability is one beyond any doubt.
@Suite("poissonCDF at arguments that are not representable counts", .timeLimit(testHangGuard))
struct PoissonCDFArgumentTests {

	@Test("A nan argument is nan, and an infinite one is certain")
	func notNumbers() {
		let fromNaN: Double = poissonCDF(Double.nan, µ: 3.0)
		#expect(fromNaN.isNaN)
		let fromInfinity: Double = poissonCDF(Double.infinity, µ: 3.0)
		#expect(fromInfinity.bitPattern == (1.0).bitPattern)
		let belowSupport: Double = poissonCDF(-Double.infinity, µ: 3.0)
		#expect(belowSupport.bitPattern == (0.0).bitPattern)
	}

	/// For `k > µ`, `P(X > k) <= e^-µ (e µ / k)^k` (Chernoff). At `µ <= k / 2` that is at most `(sqrt(e) / 2)^k = 0.83^k`, which at
	/// `k >= 2^53` is zero in any type: the distribution function is one.
	@Test("A count past 2^53 is certain where the mean is at most half of it, and has no answer otherwise")
	func hugeCounts() {
		let far: Double = poissonCDF(1e300, µ: 3.0)
		#expect(far.bitPattern == (1.0).bitPattern, "poissonCDF(1e300, µ: 3) = \(far)")
		let atTheEdge: Double = poissonCDF(0x1p53, µ: 5.0)
		#expect(atTheEdge.bitPattern == (1.0).bitPattern, "poissonCDF(2^53, µ: 5) = \(atTheEdge)")
		let halfway: Double = poissonCDF(1e300, µ: 5e299)
		#expect(halfway.bitPattern == (1.0).bitPattern, "poissonCDF(1e300, µ: 5e299) = \(halfway)")
		// Above half the count nothing here can say how near one it is.
		let beside: Double = poissonCDF(1e300, µ: 9e299)
		#expect(beside.isNaN, "poissonCDF(1e300, µ: 9e299) = \(beside)")
	}

	@Test("An ordinary count beside the limit of the short evaluation is the same function on both sides")
	func besideTheTabulatedLimit() {
		// 128 is the last count the two-word sum takes; 129 goes to the incomplete gamma. Both are probabilities, and they rise.
		let inside: Double = poissonCDF(128.0, µ: 120.0)
		let outside: Double = poissonCDF(129.0, µ: 120.0)
		#expect(inside > 0.75 && inside < outside && outside < 1, "\(inside), \(outside)")
		let fractional: Double = poissonCDF(128.9, µ: 120.0)
		#expect(fractional.bitPattern == inside.bitPattern)
	}
}
