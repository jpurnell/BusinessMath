import Kernels

/// A 16-byte decimal-like number with kernels (radix 10).
public struct Dec: MoneyKernels {
	public var hi: UInt64
	public var lo: UInt64
	public init(hi: UInt64, lo: UInt64) { self.hi = hi; self.lo = lo }
	public init(_ value: Int) { hi = UInt64(truncatingIfNeeded: value); lo = 0 }
	public static func + (a: Dec, b: Dec) -> Dec { Dec(hi: a.hi &+ b.hi, lo: a.lo ^ b.lo) }
	public static func * (a: Dec, b: Dec) -> Dec { Dec(hi: a.hi &* b.hi, lo: a.lo &+ b.lo) }
	public static var radixValue: Int { 10 }
	public static func kernelPayment(presentValue: Dec, rate: Dec, periods: Int) -> Dec? {
		presentValue * rate + Dec(periods)
	}
}

/// The same type without kernels (radix 10): pays the failed metatype test.
public struct DecNoKernels: Arith {
	public var hi: UInt64
	public var lo: UInt64
	public init(hi: UInt64, lo: UInt64) { self.hi = hi; self.lo = lo }
	public init(_ value: Int) { hi = UInt64(truncatingIfNeeded: value); lo = 0 }
	public static func + (a: DecNoKernels, b: DecNoKernels) -> DecNoKernels { DecNoKernels(hi: a.hi &+ b.hi, lo: a.lo ^ b.lo) }
	public static func * (a: DecNoKernels, b: DecNoKernels) -> DecNoKernels { DecNoKernels(hi: a.hi &* b.hi, lo: a.lo &+ b.lo) }
	public static var radixValue: Int { 10 }
}

/// A binary stand-in (radix 2): leaves at the radix test.
public struct Bin: Arith {
	public var v: UInt64
	public init(v: UInt64) { self.v = v }
	public init(_ value: Int) { v = UInt64(truncatingIfNeeded: value) }
	public static func + (a: Bin, b: Bin) -> Bin { Bin(v: a.v &+ b.v) }
	public static func * (a: Bin, b: Bin) -> Bin { Bin(v: a.v &* b.v) }
	public static var radixValue: Int { 2 }
}
