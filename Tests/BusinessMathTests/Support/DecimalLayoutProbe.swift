import Foundation
import Numerics

/// How a ``DecimalLayoutProbe`` prints itself.
///
/// An official decimal type will choose its own `description`, and nothing in `Real` says it
/// must be text that `Double(_:)` can parse. Each style here is one plausible choice.
protocol ProbePrinting {
	static func text(_ value: Double) -> String
}

/// Prints as Swift prints `Double`: `1500.0`, `inf`, `nan`.
enum SwiftPrinting: ProbePrinting {
	static func text(_ value: Double) -> String { "\(value)" }
}

/// Prints in the IEEE 754 decimal character style: `1.5E+3`, `Infinity`, `NaN`.
enum ScientificPrinting: ProbePrinting {
	static func text(_ value: Double) -> String {
		if value.isNaN { return "NaN" }
		if value.isInfinite { return value < 0 ? "-Infinity" : "Infinity" }
		if value.isZero { return value.sign == .minus ? "-0E+0" : "0E+0" }
		let power: Int = decimalExponent(of: value)
		let mantissa: Double = value * Foundation.pow(10.0, Double(-power))
		let sign: String = power < 0 ? "-" : "+"
		return "\(mantissa)E\(sign)\(abs(power))"
	}
}

/// The power of ten at or below a finite, nonzero value's magnitude.
private func decimalExponent(of value: Double) -> Int {
	Int(Foundation.log10(value.magnitude).rounded(.down))
}

/// Prints with its type name around the digits: `Decimal64(1500.0)`. `Double(_:)` cannot parse it.
enum WrappedPrinting: ProbePrinting {
	static func text(_ value: Double) -> String { "Decimal64(\(value))" }
}

/// Prints six significant digits: `123457.0` for 123456.789. `Double(_:)` parses it, to the
/// wrong number.
enum ShortPrinting: ProbePrinting {
	static func text(_ value: Double) -> String {
		guard value.isFinite, !value.isZero else { return "\(value)" }
		let power: Int = 5 - decimalExponent(of: value)
		let shift: Double = Foundation.pow(10.0, Double(power))
		let unshift: Double = Foundation.pow(10.0, Double(-power))
		let shifted: Double = (value * shift).rounded()
		return "\(shifted * unshift)"
	}
}

/// A `Real` number that describes itself the way a decimal type would.
///
/// ``NotBinary`` shows that an API does not need `BinaryFloatingPoint`, but it still reports
/// radix 2, so code that reads `exponent`, `significand` or `ulp` as powers of two passes with
/// it and fails with a decimal type. This probe reports radix 10: its `exponent` counts powers
/// of ten, `T(sign:exponent:significand:)` scales by powers of ten, and `ulpOfOne` is 1e-15,
/// as for `Decimal64`'s sixteen digits. Its range is `Double`'s, trimmed to round powers of ten.
///
/// Arithmetic still forwards to `Double`, so any result that does not depend on the layout
/// matches `Double`'s, and a mismatch points at code that does. It cannot show decimal rounding:
/// that needs a real decimal type. `Printing` chooses its `description`.
struct DecimalLayoutProbe<Printing: ProbePrinting>: Real, Sendable, Codable, CustomStringConvertible {
	var value: Double

	init(_ value: Double) { self.value = value }

	var description: String { Printing.text(value) }

	/// `10^power` in `Double`, in two halves so an intermediate does not overflow or underflow
	/// when the product would not.
	private static func powerOfTen(_ power: Int) -> Double {
		let half: Int = power / 2
		let first: Double = Foundation.pow(10.0, Double(half))
		let second: Double = Foundation.pow(10.0, Double(power - half))
		return first * second
	}

	/// Decimal digits carried, as for `Decimal64`.
	private static var digits: Int { 16 }

	// MARK: Literals and conversion from integers

	init(integerLiteral literal: Int) { value = Double(literal) }
	init<Source: BinaryInteger>(_ source: Source) { value = Double(source) }
	init?<Source: BinaryInteger>(exactly source: Source) {
		guard let exact = Double(exactly: source) else { return nil }
		value = exact
	}

	// MARK: FloatingPoint construction, in powers of ten

	init(sign: FloatingPointSign, exponent: Int, significand: DecimalLayoutProbe) {
		let magnitude: Double = significand.value * Self.powerOfTen(exponent)
		value = sign == .minus ? -magnitude : magnitude
	}
	init(signOf: DecimalLayoutProbe, magnitudeOf: DecimalLayoutProbe) {
		value = Double(signOf: signOf.value, magnitudeOf: magnitudeOf.value)
	}

	// MARK: Constants

	static var radix: Int { 10 }
	static var nan: DecimalLayoutProbe { DecimalLayoutProbe(Double.nan) }
	static var signalingNaN: DecimalLayoutProbe { DecimalLayoutProbe(Double.signalingNaN) }
	static var infinity: DecimalLayoutProbe { DecimalLayoutProbe(Double.infinity) }
	static var greatestFiniteMagnitude: DecimalLayoutProbe { DecimalLayoutProbe(9.999_999_999_999_999e307) }
	static var pi: DecimalLayoutProbe { DecimalLayoutProbe(Double.pi) }
	static var leastNormalMagnitude: DecimalLayoutProbe { DecimalLayoutProbe(1e-307) }
	// Twenty of Double's smallest steps: the Double nearest 1e-322, which is what the literal
	// `1e-322` rounded to, with a compiler warning that it had lost precision.
	static var leastNonzeroMagnitude: DecimalLayoutProbe { DecimalLayoutProbe(20 * Double.leastNonzeroMagnitude) }

	// MARK: Properties, in powers of ten

	var exponent: Int {
		if value.isNaN || value.isInfinite { return Int.max }
		if value.isZero { return Int.min }
		let magnitude: Double = value.magnitude
		var power: Int = Int(Foundation.log10(magnitude).rounded(.down))
		if magnitude < Self.powerOfTen(power) { power -= 1 }
		if magnitude >= Self.powerOfTen(power + 1) { power += 1 }
		return power
	}
	var significand: DecimalLayoutProbe {
		if value.isNaN { return .nan }
		if value.isInfinite { return .infinity }
		if value.isZero { return DecimalLayoutProbe(0) }
		return DecimalLayoutProbe(value.magnitude / Self.powerOfTen(exponent))
	}
	var ulp: DecimalLayoutProbe {
		guard value.isFinite else { return .nan }
		if value.isZero { return .leastNonzeroMagnitude }
		return DecimalLayoutProbe(Self.powerOfTen(exponent - (Self.digits - 1)))
	}
	var sign: FloatingPointSign { value.sign }
	var magnitude: DecimalLayoutProbe { DecimalLayoutProbe(value.magnitude) }
	var nextUp: DecimalLayoutProbe { DecimalLayoutProbe(value.nextUp) }
	var isNormal: Bool { value.isFinite && value.magnitude >= 1e-307 }
	var isFinite: Bool { value.isFinite }
	var isZero: Bool { value.isZero }
	var isSubnormal: Bool { value.isFinite && !value.isZero && value.magnitude < 1e-307 }
	var isInfinite: Bool { value.isInfinite }
	var isNaN: Bool { value.isNaN }
	var isSignalingNaN: Bool { value.isSignalingNaN }
	var isCanonical: Bool { true }

	// MARK: Arithmetic

	static func + (a: DecimalLayoutProbe, b: DecimalLayoutProbe) -> DecimalLayoutProbe { DecimalLayoutProbe(a.value + b.value) }
	static func - (a: DecimalLayoutProbe, b: DecimalLayoutProbe) -> DecimalLayoutProbe { DecimalLayoutProbe(a.value - b.value) }
	static func * (a: DecimalLayoutProbe, b: DecimalLayoutProbe) -> DecimalLayoutProbe { DecimalLayoutProbe(a.value * b.value) }
	static func / (a: DecimalLayoutProbe, b: DecimalLayoutProbe) -> DecimalLayoutProbe { DecimalLayoutProbe(a.value / b.value) }
	static func += (a: inout DecimalLayoutProbe, b: DecimalLayoutProbe) { a.value += b.value }
	static func -= (a: inout DecimalLayoutProbe, b: DecimalLayoutProbe) { a.value -= b.value }
	static func *= (a: inout DecimalLayoutProbe, b: DecimalLayoutProbe) { a.value *= b.value }
	static func /= (a: inout DecimalLayoutProbe, b: DecimalLayoutProbe) { a.value /= b.value }
	static prefix func - (a: DecimalLayoutProbe) -> DecimalLayoutProbe { DecimalLayoutProbe(-a.value) }

	mutating func formRemainder(dividingBy other: DecimalLayoutProbe) { value.formRemainder(dividingBy: other.value) }
	mutating func formTruncatingRemainder(dividingBy other: DecimalLayoutProbe) {
		value.formTruncatingRemainder(dividingBy: other.value)
	}
	mutating func formSquareRoot() { value.formSquareRoot() }
	mutating func addProduct(_ a: DecimalLayoutProbe, _ b: DecimalLayoutProbe) { value.addProduct(a.value, b.value) }
	mutating func round(_ rule: FloatingPointRoundingRule) { value.round(rule) }

	// MARK: Comparison

	func isEqual(to other: DecimalLayoutProbe) -> Bool { value.isEqual(to: other.value) }
	func isLess(than other: DecimalLayoutProbe) -> Bool { value.isLess(than: other.value) }
	func isLessThanOrEqualTo(_ other: DecimalLayoutProbe) -> Bool { value.isLessThanOrEqualTo(other.value) }
	func isTotallyOrdered(belowOrEqualTo other: DecimalLayoutProbe) -> Bool {
		value.isTotallyOrdered(belowOrEqualTo: other.value)
	}
	func distance(to other: DecimalLayoutProbe) -> DecimalLayoutProbe { DecimalLayoutProbe(value.distance(to: other.value)) }
	func advanced(by stride: DecimalLayoutProbe) -> DecimalLayoutProbe { DecimalLayoutProbe(value.advanced(by: stride.value)) }

	// MARK: RealFunctions

	private static func apply(_ x: DecimalLayoutProbe, _ f: (Double) -> Double) -> DecimalLayoutProbe { DecimalLayoutProbe(f(x.value)) }

	static func exp(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.exp($0) } }
	static func expMinusOne(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.expMinusOne($0) } }
	static func cosh(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.cosh($0) } }
	static func sinh(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.sinh($0) } }
	static func tanh(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.tanh($0) } }
	static func cos(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.cos($0) } }
	static func sin(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.sin($0) } }
	static func tan(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.tan($0) } }
	static func log(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.log($0) } }
	static func log(onePlus x: DecimalLayoutProbe) -> DecimalLayoutProbe { DecimalLayoutProbe(Double.log(onePlus: x.value)) }
	static func acosh(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.acosh($0) } }
	static func asinh(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.asinh($0) } }
	static func atanh(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.atanh($0) } }
	static func acos(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.acos($0) } }
	static func asin(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.asin($0) } }
	static func atan(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.atan($0) } }
	static func pow(_ x: DecimalLayoutProbe, _ y: DecimalLayoutProbe) -> DecimalLayoutProbe { DecimalLayoutProbe(Double.pow(x.value, y.value)) }
	static func pow(_ x: DecimalLayoutProbe, _ n: Int) -> DecimalLayoutProbe { DecimalLayoutProbe(Double.pow(x.value, n)) }
	static func sqrt(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.sqrt($0) } }
	static func root(_ x: DecimalLayoutProbe, _ n: Int) -> DecimalLayoutProbe { DecimalLayoutProbe(Double.root(x.value, n)) }
	static func atan2(y: DecimalLayoutProbe, x: DecimalLayoutProbe) -> DecimalLayoutProbe { DecimalLayoutProbe(Double.atan2(y: y.value, x: x.value)) }
	static func erf(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.erf($0) } }
	static func erfc(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.erfc($0) } }
	static func exp2(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.exp2($0) } }
	static func exp10(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.exp10($0) } }
	static func hypot(_ x: DecimalLayoutProbe, _ y: DecimalLayoutProbe) -> DecimalLayoutProbe { DecimalLayoutProbe(Double.hypot(x.value, y.value)) }
	static func gamma(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.gamma($0) } }
	static func log2(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.log2($0) } }
	static func log10(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.log10($0) } }
	static func logGamma(_ x: DecimalLayoutProbe) -> DecimalLayoutProbe { apply(x) { Double.logGamma($0) } }
}
