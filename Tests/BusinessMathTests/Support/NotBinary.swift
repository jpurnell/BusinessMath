import Foundation
import Numerics

/// A number that conforms to `Real` but not to `BinaryFloatingPoint`.
///
/// It stands in for a decimal type, which the package does not have yet. `Float` and `Double`
/// cannot show that an API works without binary floating point, because both are binary: a
/// constraint left behind compiles for them and fails only for the type it was meant to admit.
/// Every operation forwards to `Double`, so results can be compared exactly.
struct NotBinary: Real, Sendable, Codable, CustomStringConvertible {
    var value: Double

    init(_ value: Double) { self.value = value }

    var description: String { "\(value)" }

    // MARK: Literals and conversion from integers

    init(integerLiteral literal: Int) { value = Double(literal) }
    init<Source: BinaryInteger>(_ source: Source) { value = Double(source) }
    init?<Source: BinaryInteger>(exactly source: Source) {
        guard let exact = Double(exactly: source) else { return nil }
        value = exact
    }

    // MARK: FloatingPoint construction

    init(sign: FloatingPointSign, exponent: Int, significand: NotBinary) {
        value = Double(sign: sign, exponent: exponent, significand: significand.value)
    }
    init(signOf: NotBinary, magnitudeOf: NotBinary) {
        value = Double(signOf: signOf.value, magnitudeOf: magnitudeOf.value)
    }

    // MARK: Constants

    static var radix: Int { Double.radix }
    static var nan: NotBinary { NotBinary(Double.nan) }
    static var signalingNaN: NotBinary { NotBinary(Double.signalingNaN) }
    static var infinity: NotBinary { NotBinary(Double.infinity) }
    static var greatestFiniteMagnitude: NotBinary { NotBinary(Double.greatestFiniteMagnitude) }
    static var pi: NotBinary { NotBinary(Double.pi) }
    static var leastNormalMagnitude: NotBinary { NotBinary(Double.leastNormalMagnitude) }
    static var leastNonzeroMagnitude: NotBinary { NotBinary(Double.leastNonzeroMagnitude) }

    // MARK: Properties

    var ulp: NotBinary { NotBinary(value.ulp) }
    var sign: FloatingPointSign { value.sign }
    var exponent: Int { Int(value.exponent) }
    var significand: NotBinary { NotBinary(value.significand) }
    var magnitude: NotBinary { NotBinary(value.magnitude) }
    var nextUp: NotBinary { NotBinary(value.nextUp) }
    var isNormal: Bool { value.isNormal }
    var isFinite: Bool { value.isFinite }
    var isZero: Bool { value.isZero }
    var isSubnormal: Bool { value.isSubnormal }
    var isInfinite: Bool { value.isInfinite }
    var isNaN: Bool { value.isNaN }
    var isSignalingNaN: Bool { value.isSignalingNaN }
    var isCanonical: Bool { value.isCanonical }

    // MARK: Arithmetic

    static func + (a: NotBinary, b: NotBinary) -> NotBinary { NotBinary(a.value + b.value) }
    static func - (a: NotBinary, b: NotBinary) -> NotBinary { NotBinary(a.value - b.value) }
    static func * (a: NotBinary, b: NotBinary) -> NotBinary { NotBinary(a.value * b.value) }
    static func / (a: NotBinary, b: NotBinary) -> NotBinary { NotBinary(a.value / b.value) }
    static func += (a: inout NotBinary, b: NotBinary) { a.value += b.value }
    static func -= (a: inout NotBinary, b: NotBinary) { a.value -= b.value }
    static func *= (a: inout NotBinary, b: NotBinary) { a.value *= b.value }
    static func /= (a: inout NotBinary, b: NotBinary) { a.value /= b.value }
    static prefix func - (a: NotBinary) -> NotBinary { NotBinary(-a.value) }

    mutating func formRemainder(dividingBy other: NotBinary) { value.formRemainder(dividingBy: other.value) }
    mutating func formTruncatingRemainder(dividingBy other: NotBinary) {
        value.formTruncatingRemainder(dividingBy: other.value)
    }
    mutating func formSquareRoot() { value.formSquareRoot() }
    mutating func addProduct(_ a: NotBinary, _ b: NotBinary) { value.addProduct(a.value, b.value) }
    mutating func round(_ rule: FloatingPointRoundingRule) { value.round(rule) }

    // MARK: Comparison

    func isEqual(to other: NotBinary) -> Bool { value.isEqual(to: other.value) }
    func isLess(than other: NotBinary) -> Bool { value.isLess(than: other.value) }
    func isLessThanOrEqualTo(_ other: NotBinary) -> Bool { value.isLessThanOrEqualTo(other.value) }
    func isTotallyOrdered(belowOrEqualTo other: NotBinary) -> Bool {
        value.isTotallyOrdered(belowOrEqualTo: other.value)
    }
    func distance(to other: NotBinary) -> NotBinary { NotBinary(value.distance(to: other.value)) }
    func advanced(by stride: NotBinary) -> NotBinary { NotBinary(value.advanced(by: stride.value)) }

    // MARK: RealFunctions

    private static func apply(_ x: NotBinary, _ f: (Double) -> Double) -> NotBinary { NotBinary(f(x.value)) }

    static func exp(_ x: NotBinary) -> NotBinary { apply(x) { Double.exp($0) } }
    static func expMinusOne(_ x: NotBinary) -> NotBinary { apply(x) { Double.expMinusOne($0) } }
    static func cosh(_ x: NotBinary) -> NotBinary { apply(x) { Double.cosh($0) } }
    static func sinh(_ x: NotBinary) -> NotBinary { apply(x) { Double.sinh($0) } }
    static func tanh(_ x: NotBinary) -> NotBinary { apply(x) { Double.tanh($0) } }
    static func cos(_ x: NotBinary) -> NotBinary { apply(x) { Double.cos($0) } }
    static func sin(_ x: NotBinary) -> NotBinary { apply(x) { Double.sin($0) } }
    static func tan(_ x: NotBinary) -> NotBinary { apply(x) { Double.tan($0) } }
    static func log(_ x: NotBinary) -> NotBinary { apply(x) { Double.log($0) } }
    static func log(onePlus x: NotBinary) -> NotBinary { NotBinary(Double.log(onePlus: x.value)) }
    static func acosh(_ x: NotBinary) -> NotBinary { apply(x) { Double.acosh($0) } }
    static func asinh(_ x: NotBinary) -> NotBinary { apply(x) { Double.asinh($0) } }
    static func atanh(_ x: NotBinary) -> NotBinary { apply(x) { Double.atanh($0) } }
    static func acos(_ x: NotBinary) -> NotBinary { apply(x) { Double.acos($0) } }
    static func asin(_ x: NotBinary) -> NotBinary { apply(x) { Double.asin($0) } }
    static func atan(_ x: NotBinary) -> NotBinary { apply(x) { Double.atan($0) } }
    static func pow(_ x: NotBinary, _ y: NotBinary) -> NotBinary { NotBinary(Double.pow(x.value, y.value)) }
    static func pow(_ x: NotBinary, _ n: Int) -> NotBinary { NotBinary(Double.pow(x.value, n)) }
    static func sqrt(_ x: NotBinary) -> NotBinary { apply(x) { Double.sqrt($0) } }
    static func root(_ x: NotBinary, _ n: Int) -> NotBinary { NotBinary(Double.root(x.value, n)) }
    static func atan2(y: NotBinary, x: NotBinary) -> NotBinary { NotBinary(Double.atan2(y: y.value, x: x.value)) }
    static func erf(_ x: NotBinary) -> NotBinary { apply(x) { Double.erf($0) } }
    static func erfc(_ x: NotBinary) -> NotBinary { apply(x) { Double.erfc($0) } }
    static func exp2(_ x: NotBinary) -> NotBinary { apply(x) { Double.exp2($0) } }
    static func exp10(_ x: NotBinary) -> NotBinary { apply(x) { Double.exp10($0) } }
    static func hypot(_ x: NotBinary, _ y: NotBinary) -> NotBinary { NotBinary(Double.hypot(x.value, y.value)) }
    static func gamma(_ x: NotBinary) -> NotBinary { apply(x) { Double.gamma($0) } }
    static func log2(_ x: NotBinary) -> NotBinary { apply(x) { Double.log2($0) } }
    static func log10(_ x: NotBinary) -> NotBinary { apply(x) { Double.log10($0) } }
    static func logGamma(_ x: NotBinary) -> NotBinary { apply(x) { Double.logGamma($0) } }
}
