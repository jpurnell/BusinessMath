/// Stands in for swift-numerics' `Real`: just what the measurement needs.
public protocol Arith: Sendable {
	init(_ value: Int)
	static func + (a: Self, b: Self) -> Self
	static func * (a: Self, b: Self) -> Self
	static var radixValue: Int { get }
}

/// The seam: a number type that supplies a whole-expression kernel.
public protocol MoneyKernels: Arith {
	static func kernelPayment(presentValue: Self, rate: Self, periods: Int) -> Self?
}
