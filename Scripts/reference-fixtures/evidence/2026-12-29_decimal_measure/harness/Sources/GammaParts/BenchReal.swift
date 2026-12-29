//
//  BenchReal.swift
//  DecimalBench
//

#if canImport(BusinessMathDecimal)
import BusinessMathDecimal
import DecimalCore
#endif
import Foundation
import Numerics

/// What the harness needs of a measured type beyond `Real`.
protocol BenchReal: Real, Sendable, Codable {
	/// The value of a decimal numeral: exact for a decimal type, correctly rounded for `Double`.
	static func fromString(_ s: String) -> Self
	/// A `Double` converted the way a user of the type converts one.
	static func fromDouble(_ d: Double) -> Self
	/// The nearest `Double`, for comparing the two types' answers (untimed).
	var asDouble: Double { get }
	/// A fold of the representation into the checksum, so the optimizer cannot drop the work.
	var benchHash: UInt64 { get }
	static var typeName: String { get }
}

extension Double: BenchReal {
	static func fromString(_ s: String) -> Double { Double(s) ?? .nan }
	@inline(__always) static func fromDouble(_ d: Double) -> Double { d }
	var asDouble: Double { self }
	@inline(__always) var benchHash: UInt64 { bitPattern }
	static var typeName: String { "Double" }
}

#if canImport(BusinessMathDecimal)
extension RealDecimal128: BenchReal {
	static func fromString(_ s: String) -> RealDecimal128 { RealDecimal128(s) ?? .nan }
	@inline(__always) static func fromDouble(_ d: Double) -> RealDecimal128 { RealDecimal128(shortest: d) }
	var asDouble: Double { doubleValue }
	@inline(__always) var benchHash: UInt64 {
		let bits: UInt128 = raw.bitPattern
		return UInt64(truncatingIfNeeded: bits) ^ UInt64(truncatingIfNeeded: bits >> 64)
	}
	static var typeName: String { "RealDecimal128" }
}
#endif
