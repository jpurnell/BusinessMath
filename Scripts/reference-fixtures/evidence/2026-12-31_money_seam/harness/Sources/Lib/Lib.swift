import Kernels

// Every function here is kept unspecialized, as BusinessMath's generic code is for RealDecimal128 (it carries
// `@_specialize` for Double only), so the rows measure the seam as an unspecialized caller pays it.

/// The work without any seam: one multiply, one conversion, one add.
@inline(never)
@_semantics("optimize.sil.specialize.generic.never")
public func paymentPlain<T: Arith>(presentValue: T, rate: T, periods: Int) -> T {
	presentValue * rate + T(periods)
}

/// The same work behind the seam. A binary type leaves at the radix test; any other type asks for the
/// kernel, and a type without one falls through to the plain work.
@inline(never)
@_semantics("optimize.sil.specialize.generic.never")
public func paymentSeam<T: Arith>(presentValue: T, rate: T, periods: Int) -> T {
	if T.radixValue != 2, let kernels = T.self as? any MoneyKernels.Type,
	   let value: T = viaKernels(kernels, presentValue, rate, periods) {
		return value
	}
	return presentValue * rate + T(periods)
}

/// Only the metatype test, no call: what a type without kernels pays.
@inline(never)
@_semantics("optimize.sil.specialize.generic.never")
public func paymentProbeOnly<T: Arith>(presentValue: T, rate: T, periods: Int) -> T {
	if T.self is any MoneyKernels.Type { return presentValue + rate }
	return presentValue * rate + T(periods)
}

@_semantics("optimize.sil.specialize.generic.never")
func viaKernels<K: MoneyKernels, T: Arith>(_ kernels: K.Type, _ presentValue: T, _ rate: T, _ periods: Int) -> T? {
	guard let pv = presentValue as? K, let r = rate as? K,
		  let out = K.kernelPayment(presentValue: pv, rate: r, periods: periods) else { return nil }
	return out as? T
}
