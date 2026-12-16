//
//  MomentFitDrawsAgreementTests.swift
//  BusinessMath
//
//  `decimal-sweep moment-fit-draws` carries a copy of `MomentFitTerminationTests.draws()` (the sweep tool cannot see the test
//  target, and the test cannot see the tool on a toolchain older than 6.4), so the two are held equal here.
//

#if canImport(BusinessMathDecimal)
import Foundation
import Testing
import TestSupport  // testHangGuard
@testable import DecimalSweep

@Suite("The moment-fit draws of the test and of the tool")
struct MomentFitDrawsAgreementTests {

	@Test("decimal-sweep draws the same 72 moment sets, in the same order, as the termination test", .timeLimit(testHangGuard))
	@available(anyAppleOS 26.0, *)
	func toolDrawsAgreeWithTest() {
		let test = MomentFitTerminationTests.draws()
		let tool = MomentFitTimes.draws()
		#expect(test.count == 72)
		#expect(tool.count == test.count)
		for (expected, actual) in zip(test, tool) {
			#expect(actual.band == expected.band)
			#expect(actual.skewness == expected.skewness, "\(expected.band): skewness")
			#expect(actual.kurtosis == expected.kurtosis, "\(expected.band): kurtosis")
			#expect(actual.mustFit == expected.mustFit, "\(expected.band): must fit")
		}
	}
}
#endif
