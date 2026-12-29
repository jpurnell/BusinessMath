#if canImport(BusinessMathDecimal)
@testable import BusinessMathDecimal
import DecimalCore
import Foundation
import Testing

/// The gamma function's fast path (`DecimalFastPath.gammaEstimate`; derivation in
/// `Scripts/reference-fixtures/evidence/2026-12-29_decimal_measure/GAMMA_FAST_PATH.md`): where it is tried, the bounds it
/// declares, the encoding rule, and that its results are the reference's, bit for bit.
@Suite("Gamma fast path: domain, declared bounds, encoding and bit identity")
struct GammaFastPathTests {

	/// Arguments across the branch: below and above 48, beside 1 and 2, small and large, short numerals.
	static let arguments: [String] = [
		"0.75", "2.5", "7.25", "15.5", "33.75", "47.9", "48.1", "100.5", "170.5", "1000.5", "2124.5", "0.001", "1e-30",
		"1e-100", "1.000000000000000000000000000000001", "1.999999999999999999999999999999999", "0.5", "1.5", "3.5",
		"10.25", "79.5", "80.5", "199.5", "200", "201", "250", "1234.5678", "0.1234567890123456789012345678901234",
		"12.34567890123456789012345678901234", "56.78901234567890123456789012345678", "999.9999999999999999999999999999999"
	]

	@Test("The fast path is tried only where gammaPositive answers")
	@available(anyAppleOS 26.0, *)
	func domain() throws {
		for text in ["-0.5", "-2.5", "-1e-10", "1", "2", "3", "48", "199", "2200", "2500", "1e6"] {
			let x: Decimal128 = try #require(Decimal128(text))
			#expect(DecimalFastPath.estimate(.gamma, x) == nil, "an estimate at \(text)")
		}
		for text in ["0.5", "200", "201", "2199.5"] {
			let x: Decimal128 = try #require(Decimal128(text))
			#expect(DecimalMath.gammaTakesShiftedPath(x), "\(text) should take the shifted branch")
		}
	}

	@Test("The declared bound is 2^-177 below 48 and 2^-172 from 48, as derived")
	@available(anyAppleOS 26.0, *)
	func declaredBounds() throws {
		for (text, bits) in [("0.75", 177), ("33.75", 177), ("47.9", 177), ("48.1", 172), ("100.5", 172), ("2124.5", 172)] {
			let x: Decimal128 = try #require(Decimal128(text))
			let estimate = try #require(DecimalFastPath.estimate(.gamma, x), "no estimate at \(text)")
			#expect(estimate.bound == .relative(bits: bits), "\(text) declares \(estimate.bound)")
		}
	}

	@Test("No decided gamma has a coefficient ending in zero, and every public result is the reference's, bit for bit")
	@available(anyAppleOS 26.0, *)
	func encodingAndBitIdentity() throws {
		var decided: Int = 0
		var mismatches: [String] = []
		var shortCoefficients: [String] = []
		var values: [String] = Self.arguments
		// Steps through (0, 60) and (60, 2200) on a fixed grid, so the rule is exercised on about a thousand values.
		for k in 1..<600 { values.append(String(Double(k) * 0.0999)) }
		for k in 1..<400 { values.append(String(60.0 + Double(k) * 5.3)) }
		for text in values {
			let x: Decimal128 = try #require(Decimal128(text))
			if let fast = DecimalFastPath.value(.gamma, x) {
				decided += 1
				if fast.significandBitPattern % 10 == 0 { shortCoefficients.append(text) }
			}
			let publicValue: Decimal128 = RealDecimal128.gamma(RealDecimal128(raw: x)).raw
			let reference: Decimal128 = DecimalMath.gammaReference(x)
			if publicValue.bitPattern != reference.bitPattern { mismatches.append(text) }
		}
		#expect(decided >= 700, "the fast path decided only \(decided)")
		#expect(shortCoefficients.isEmpty, "decided results with a coefficient ending in zero: \(shortCoefficients.prefix(5))")
		#expect(mismatches.isEmpty, "public results whose bits differ from the reference's: \(mismatches.prefix(5))")
	}
}
#endif
