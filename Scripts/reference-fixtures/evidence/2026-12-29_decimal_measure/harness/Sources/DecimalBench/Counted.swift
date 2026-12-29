//
//  Counted.swift
//  DecimalBench
//
//  A `Real` that wraps another and counts every operation the library performs on it, so the
//  number of arithmetic operations and function calls a library routine makes can be read for
//  `Double` and for `RealDecimal128` without editing the library. Every requirement forwards to
//  the wrapped type, including `radix`, `ulpOfOne` and the rest of the type's description, so the
//  library takes the same path it takes for the wrapped type. `check` confirms that by comparing
//  the counted result with the plain one bit for bit; a row where they differ is reported.
//
//  Used only untimed. Single-threaded.
//

import Foundation
import Numerics

/// The kinds of operation counted.
enum OpKind: Int, CaseIterable {
	case add, sub, mul, div, fma, sqrt, compare, fromInt, literal, other
	case exp, expm1, log, log1p, pow, powInt, root, trig, hyperbolic, erf, gamma, otherFunction

	/// Whether this is one arithmetic primitive (as opposed to an elementary or special function call).
	var isPrimitive: Bool { rawValue <= OpKind.other.rawValue }
}

/// The running counts. A plain global: the counting runs on one thread, untimed.
enum Tally {
	// Justification: written only by the single-threaded, untimed counting pass of this harness.
	nonisolated(unsafe) static var counts = [Int](repeating: 0, count: OpKind.allCases.count)
	static func reset() { for i in counts.indices { counts[i] = 0 } }
	@inline(__always) static func bump(_ kind: OpKind) { counts[kind.rawValue] &+= 1 }
}

struct Counted<T: BenchReal>: Real, BenchReal {
	var v: T
	init(v: T) { self.v = v }

	// MARK: BenchReal
	static func fromString(_ s: String) -> Counted { Counted(v: T.fromString(s)) }
	static func fromDouble(_ d: Double) -> Counted { Counted(v: T.fromDouble(d)) }
	var asDouble: Double { v.asDouble }
	var benchHash: UInt64 { v.benchHash }
	static var typeName: String { "Counted<\(T.typeName)>" }

	// MARK: Literals, conversions
	typealias IntegerLiteralType = T.IntegerLiteralType
	init(integerLiteral value: T.IntegerLiteralType) { Tally.bump(.literal); v = T(integerLiteral: value) }
	init(_ value: Int) { Tally.bump(.fromInt); v = T(value) }
	init<Source: BinaryInteger>(_ value: Source) { Tally.bump(.fromInt); v = T(value) }
	init?<Source: BinaryInteger>(exactly value: Source) {
		Tally.bump(.fromInt)
		guard let x = T(exactly: value) else { return nil }
		v = x
	}
	typealias Exponent = T.Exponent
	init(sign: FloatingPointSign, exponent: T.Exponent, significand: Counted) {
		Tally.bump(.other); v = T(sign: sign, exponent: exponent, significand: significand.v)
	}
	init(signOf: Counted, magnitudeOf: Counted) { Tally.bump(.other); v = T(signOf: signOf.v, magnitudeOf: magnitudeOf.v) }

	// MARK: Constants and properties (forwarded, not counted)
	static var radix: Int { T.radix }
	static var nan: Counted { Counted(v: T.nan) }
	static var signalingNaN: Counted { Counted(v: T.signalingNaN) }
	static var infinity: Counted { Counted(v: T.infinity) }
	static var greatestFiniteMagnitude: Counted { Counted(v: T.greatestFiniteMagnitude) }
	static var pi: Counted { Counted(v: T.pi) }
	static var ulpOfOne: Counted { Counted(v: T.ulpOfOne) }
	static var leastNormalMagnitude: Counted { Counted(v: T.leastNormalMagnitude) }
	static var leastNonzeroMagnitude: Counted { Counted(v: T.leastNonzeroMagnitude) }
	static var zero: Counted { Counted(v: T.zero) }
	var ulp: Counted { Counted(v: v.ulp) }
	var sign: FloatingPointSign { v.sign }
	var exponent: T.Exponent { v.exponent }
	var significand: Counted { Counted(v: v.significand) }
	var magnitude: Counted { Counted(v: v.magnitude) }
	var nextUp: Counted { Counted(v: v.nextUp) }
	var nextDown: Counted { Counted(v: v.nextDown) }
	var isNormal: Bool { v.isNormal }
	var isFinite: Bool { v.isFinite }
	var isZero: Bool { v.isZero }
	var isSubnormal: Bool { v.isSubnormal }
	var isInfinite: Bool { v.isInfinite }
	var isNaN: Bool { v.isNaN }
	var isSignalingNaN: Bool { v.isSignalingNaN }
	var isCanonical: Bool { v.isCanonical }
	var floatingPointClass: FloatingPointClassification { v.floatingPointClass }

	// MARK: Arithmetic (counted)
	static func + (a: Counted, b: Counted) -> Counted { Tally.bump(.add); return Counted(v: a.v + b.v) }
	static func - (a: Counted, b: Counted) -> Counted { Tally.bump(.sub); return Counted(v: a.v - b.v) }
	static func * (a: Counted, b: Counted) -> Counted { Tally.bump(.mul); return Counted(v: a.v * b.v) }
	static func / (a: Counted, b: Counted) -> Counted { Tally.bump(.div); return Counted(v: a.v / b.v) }
	static func += (a: inout Counted, b: Counted) { Tally.bump(.add); a.v += b.v }
	static func -= (a: inout Counted, b: Counted) { Tally.bump(.sub); a.v -= b.v }
	static func *= (a: inout Counted, b: Counted) { Tally.bump(.mul); a.v *= b.v }
	static func /= (a: inout Counted, b: Counted) { Tally.bump(.div); a.v /= b.v }
	static prefix func - (a: Counted) -> Counted { Counted(v: -a.v) }
	mutating func negate() { v.negate() }
	mutating func formRemainder(dividingBy other: Counted) { Tally.bump(.other); v.formRemainder(dividingBy: other.v) }
	mutating func formTruncatingRemainder(dividingBy other: Counted) { Tally.bump(.other); v.formTruncatingRemainder(dividingBy: other.v) }
	mutating func formSquareRoot() { Tally.bump(.sqrt); v.formSquareRoot() }
	mutating func addProduct(_ a: Counted, _ b: Counted) { Tally.bump(.fma); v.addProduct(a.v, b.v) }
	func addingProduct(_ a: Counted, _ b: Counted) -> Counted { Tally.bump(.fma); return Counted(v: v.addingProduct(a.v, b.v)) }
	mutating func round(_ rule: FloatingPointRoundingRule) { Tally.bump(.other); v.round(rule) }
	func rounded(_ rule: FloatingPointRoundingRule) -> Counted { Tally.bump(.other); return Counted(v: v.rounded(rule)) }
	func squareRoot() -> Counted { Tally.bump(.sqrt); return Counted(v: v.squareRoot()) }

	// MARK: Comparison (counted)
	func isEqual(to other: Counted) -> Bool { Tally.bump(.compare); return v.isEqual(to: other.v) }
	func isLess(than other: Counted) -> Bool { Tally.bump(.compare); return v.isLess(than: other.v) }
	func isLessThanOrEqualTo(_ other: Counted) -> Bool { Tally.bump(.compare); return v.isLessThanOrEqualTo(other.v) }
	func isTotallyOrdered(belowOrEqualTo other: Counted) -> Bool { Tally.bump(.compare); return v.isTotallyOrdered(belowOrEqualTo: other.v) }
	static func == (a: Counted, b: Counted) -> Bool { Tally.bump(.compare); return a.v == b.v }
	static func < (a: Counted, b: Counted) -> Bool { Tally.bump(.compare); return a.v < b.v }
	static func <= (a: Counted, b: Counted) -> Bool { Tally.bump(.compare); return a.v <= b.v }
	static func > (a: Counted, b: Counted) -> Bool { Tally.bump(.compare); return a.v > b.v }
	static func >= (a: Counted, b: Counted) -> Bool { Tally.bump(.compare); return a.v >= b.v }
	func hash(into hasher: inout Hasher) { v.hash(into: &hasher) }

	// MARK: Strideable
	func distance(to other: Counted) -> Counted { Tally.bump(.sub); return Counted(v: other.v - v) }
	func advanced(by n: Counted) -> Counted { Tally.bump(.add); return Counted(v: v + n.v) }

	// MARK: Codable
	init(from decoder: any Decoder) throws { v = try T(from: decoder) }
	func encode(to encoder: any Encoder) throws { try v.encode(to: encoder) }

	// MARK: Elementary and special functions (counted, one call each)
	private static func f(_ k: OpKind, _ x: T) -> Counted { Tally.bump(k); return Counted(v: x) }
	static func exp(_ x: Counted) -> Counted { f(.exp, T.exp(x.v)) }
	static func expMinusOne(_ x: Counted) -> Counted { f(.expm1, T.expMinusOne(x.v)) }
	static func exp2(_ x: Counted) -> Counted { f(.exp, T.exp2(x.v)) }
	static func exp10(_ x: Counted) -> Counted { f(.exp, T.exp10(x.v)) }
	static func log(_ x: Counted) -> Counted { f(.log, T.log(x.v)) }
	static func log(onePlus x: Counted) -> Counted { f(.log1p, T.log(onePlus: x.v)) }
	static func log2(_ x: Counted) -> Counted { f(.log, T.log2(x.v)) }
	static func log10(_ x: Counted) -> Counted { f(.log, T.log10(x.v)) }
	static func pow(_ x: Counted, _ y: Counted) -> Counted { f(.pow, T.pow(x.v, y.v)) }
	static func pow(_ x: Counted, _ n: Int) -> Counted { f(.powInt, T.pow(x.v, n)) }
	static func sqrt(_ x: Counted) -> Counted { f(.sqrt, T.sqrt(x.v)) }
	static func root(_ x: Counted, _ n: Int) -> Counted { f(.root, T.root(x.v, n)) }
	static func hypot(_ x: Counted, _ y: Counted) -> Counted { f(.otherFunction, T.hypot(x.v, y.v)) }
	static func cos(_ x: Counted) -> Counted { f(.trig, T.cos(x.v)) }
	static func sin(_ x: Counted) -> Counted { f(.trig, T.sin(x.v)) }
	static func tan(_ x: Counted) -> Counted { f(.trig, T.tan(x.v)) }
	static func acos(_ x: Counted) -> Counted { f(.trig, T.acos(x.v)) }
	static func asin(_ x: Counted) -> Counted { f(.trig, T.asin(x.v)) }
	static func atan(_ x: Counted) -> Counted { f(.trig, T.atan(x.v)) }
	static func atan2(y: Counted, x: Counted) -> Counted { f(.trig, T.atan2(y: y.v, x: x.v)) }
	static func cosh(_ x: Counted) -> Counted { f(.hyperbolic, T.cosh(x.v)) }
	static func sinh(_ x: Counted) -> Counted { f(.hyperbolic, T.sinh(x.v)) }
	static func tanh(_ x: Counted) -> Counted { f(.hyperbolic, T.tanh(x.v)) }
	static func acosh(_ x: Counted) -> Counted { f(.hyperbolic, T.acosh(x.v)) }
	static func asinh(_ x: Counted) -> Counted { f(.hyperbolic, T.asinh(x.v)) }
	static func atanh(_ x: Counted) -> Counted { f(.hyperbolic, T.atanh(x.v)) }
	static func erf(_ x: Counted) -> Counted { f(.erf, T.erf(x.v)) }
	static func erfc(_ x: Counted) -> Counted { f(.erf, T.erfc(x.v)) }
	static func gamma(_ x: Counted) -> Counted { f(.gamma, T.gamma(x.v)) }
	static func logGamma(_ x: Counted) -> Counted { f(.gamma, T.logGamma(x.v)) }
	static func signGamma(_ x: Counted) -> FloatingPointSign { Tally.bump(.otherFunction); return T.signGamma(x.v) }
	static func cosMinusOne(_ x: Counted) -> Counted { f(.trig, T.cosMinusOne(x.v)) }
	static func _mulAdd(_ a: Counted, _ b: Counted, _ c: Counted) -> Counted { Tally.bump(.fma); return Counted(v: T._mulAdd(a.v, b.v, c.v)) }
	static func _relaxedAdd(_ a: Counted, _ b: Counted) -> Counted { Tally.bump(.add); return Counted(v: T._relaxedAdd(a.v, b.v)) }
	static func _relaxedMul(_ a: Counted, _ b: Counted) -> Counted { Tally.bump(.mul); return Counted(v: T._relaxedMul(a.v, b.v)) }
	var reciprocal: Counted? { Tally.bump(.div); return v.reciprocal.map { Counted(v: $0) } }
}

extension Counted: CustomStringConvertible {
	var description: String { "\(v)" }
}
