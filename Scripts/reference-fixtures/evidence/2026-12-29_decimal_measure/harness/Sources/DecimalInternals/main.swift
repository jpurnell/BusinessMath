//
//  main.swift
//  DecimalInternals
//
//  Added 2026-12-29 (evidence/2026-12-29_decimal_measure). Harness code only; the library is not edited.
//
//  RealDecimal128's elementary and special functions are computed below Decimal128, in the module's internal
//  number types: `Wide` (about 100 decimal digits, base-10^9 limbs in Swift arrays), `Float192` (192-bit binary),
//  `Fixed191` and `Fixed38` (UInt128 fixed point). The `count` mode of decimal-bench cannot see that work: a
//  counted RealDecimal128 records one function call. This target reads it through `@testable import`, which
//  needs the library built with `-enable-testing`:
//
//    count   For each function and argument: which internal path answers (fast path or `Wide`), and how many
//            internal operations of each kind it performs, from instrumented COPIES of the library's loops
//            (file and line cited on each). Every copy's result is compared with the library's own internal
//            function bit for bit, and with the public function's answer, so a copy that drifted is visible.
//    time    ns per internal operation (Wide add/multiply/divide-by-small/reciprocal/sqrt/round-to-34,
//            Float192 multiply/add/reciprocal, Fixed38 multiply/divide), and the public functions again, so the
//            effect of -enable-testing on the build can be read against the plain release build.
//

@testable import BusinessMathDecimal
import DecimalCore
import Foundation
import SwiftDeterminism
#if canImport(Glibc)
import Glibc
#endif

// MARK: - Counters

enum IK: Int, CaseIterable {
	case wideAdd, wideMul, wideDivSmall, wideRecip, wideSqrt, wideToDecimal, wideFromDecimal, wideReduction
	case f192Mul, f192Add, f192MulSmall, f192DivSmall, f192Recip, fixed191MulAdd
	case fixed38Mul, fixed38Div, fixed38DivSmall
	case d128Op
}

enum ITally {
	// Justification: written only by this single-threaded, untimed counting pass.
	nonisolated(unsafe) static var counts = [Int](repeating: 0, count: IK.allCases.count)
	static func reset() { for i in counts.indices { counts[i] = 0 } }
	@inline(__always) static func bump(_ k: IK, _ n: Int = 1) { counts[k.rawValue] &+= n }
	static func snapshot() -> [Int] { counts }
}

// Counted Wide operations. `reciprocal` is counted once as itself (its 8 multiplies and 4 subtractions are
// inside, Wide.swift:407-421) and `squareRoot` once as itself (7 multiplies, 3 subtractions, 3 small divides,
// WideTrigonometry.swift:17-34); their costs are timed as units.
@inline(__always) func cAdd(_ a: Wide, _ b: Wide) -> Wide { ITally.bump(.wideAdd); return a + b }
@inline(__always) func cSub(_ a: Wide, _ b: Wide) -> Wide { ITally.bump(.wideAdd); return a - b }
@inline(__always) func cMul(_ a: Wide, _ b: Wide) -> Wide { ITally.bump(.wideMul); return a * b }
@inline(__always) func cDivSmall(_ a: Wide, _ d: UInt32) -> Wide { ITally.bump(.wideDivSmall); return a.divided(bySmall: d) }
@inline(__always) func cRecip(_ a: Wide) -> Wide { ITally.bump(.wideRecip); return a.reciprocal() }
@inline(__always) func cCompare(_ a: Wide, _ b: Wide) -> Int { ITally.bump(.wideAdd); return Wide.compare(a, b) }

func same(_ a: Wide, _ b: Wide) -> Bool { a.negative == b.negative && a.magnitude == b.magnitude && a.exponent == b.exponent }

// MARK: - Instrumented copies: Wide paths

/// DecimalMath+Special.swift:213-226
func sineTaylorC(_ t: Wide) -> (Wide, Int) {
	let square: Wide = cMul(t, t)
	var term: Wide = t
	var sum: Wide = t
	var n: UInt32 = 1
	var terms = 0
	while n < 400 {
		let divisor: UInt32 = (2 * n) * (2 * n + 1)
		term = cDivSmall(cMul(term, square), divisor).negated
		terms += 1
		if term.isZero || term.topExponent < sum.topExponent - (Wide.precision + 3) { break }
		sum = cAdd(sum, term)
		n += 1
	}
	return (sum, terms)
}

/// WideTrigonometry.swift:37-50
func cosineTaylorC(_ t: Wide) -> (Wide, Int) {
	let square: Wide = cMul(t, t)
	var term: Wide = Wide.one
	var sum: Wide = Wide.one
	var n: UInt32 = 1
	var terms = 0
	while n < 400 {
		let divisor: UInt32 = (2 * n - 1) * (2 * n)
		term = cDivSmall(cMul(term, square), divisor).negated
		terms += 1
		if term.isZero || term.topExponent < sum.topExponent - (Wide.precision + 3) { break }
		sum = cAdd(sum, term)
		n += 1
	}
	return (sum, terms)
}

struct TrigCount {
	var sine: Wide
	var cosine: Wide
	var sineTerms: Int
	var cosineTerms: Int
	var reductionAttempts: Int
	var sineCopyMatches: Bool
	var cosineCopyMatches: Bool
}

/// WideTrigonometry.swift:181-212, with the reduction (153-178) called from the library and counted as one unit.
func sineAndCosineC(_ x: Decimal128) -> TrigCount? {
	ITally.bump(.wideFromDecimal)
	guard let wide = Wide(x), !wide.isZero else { return nil }
	let magnitude: Wide = wide.absolute
	let half: Wide = Wide(5, exponent: -1)
	var quadrant: Int = 0
	var remainder: Wide = magnitude
	var attempts = 0
	if cCompare(magnitude, half) >= 0 {
		ITally.bump(.wideReduction)
		guard let reduction = DecimalMath.reduceModuloHalfPi(magnitude) else { return nil }
		quadrant = reduction.quadrant
		remainder = reduction.remainder
		attempts = reduction.attempts
	}
	let size: Wide = remainder.absolute
	let (sineValue, sineTerms) = sineTaylorC(size)
	let (cosineValue, cosineTerms) = cosineTaylorC(size)
	let sineMatches = same(sineValue, DecimalMath.sineTaylor(size))
	let cosineMatches = same(cosineValue, Wide.cosineTaylor(size))
	let sine: Wide = remainder.negative ? sineValue.negated : sineValue
	var sinValue: Wide = sine
	var cosValue: Wide = cosineValue
	switch quadrant {
	case 1:
		sinValue = cosineValue
		cosValue = sine.negated
	case 2:
		sinValue = sine.negated
		cosValue = cosineValue.negated
	case 3:
		sinValue = cosineValue.negated
		cosValue = sine
	default:
		break
	}
	return TrigCount(sine: wide.negative ? sinValue.negated : sinValue, cosine: cosValue, sineTerms: sineTerms,
					 cosineTerms: cosineTerms, reductionAttempts: attempts, sineCopyMatches: sineMatches, cosineCopyMatches: cosineMatches)
}

/// WideFunctions.swift:17-36
func wideExpC(_ x: Wide) -> (Wide, Int)? {
	if x.isZero { return (Wide.one, 0) }
	guard x.topExponent <= 8 else { return nil }
	let estimate: Double = (x.approximation / 2.302585092994046).rounded()
	guard let multiple = Int(exactly: estimate) else { return nil }
	let reduced: Wide = cSub(x, cMul(Wide(multiple), WideConstants.ln10))
	let small: Wide = cMul(reduced, Wide(9_765_625, exponent: -10))
	var term: Wide = Wide.one
	var sum: Wide = Wide.one
	var n: UInt32 = 1
	var terms = 0
	while n < 400 {
		term = cDivSmall(cMul(term, small), n)
		terms += 1
		if term.isZero || term.topExponent < -(Wide.precision + 5) { break }
		sum = cAdd(sum, term)
		n += 1
	}
	for _ in 0..<10 { sum = cMul(sum, sum) }
	return (sum.scaled(byPowerOfTen: multiple), terms)
}

/// WideFunctions.swift:54-68
func wideLnC(_ x: Wide, expTerms: inout [Int]) -> Wide? {
	guard !x.isZero, !x.negative else { return nil }
	let count: Int = x.magnitude.digitCount
	let mantissa: Wide = Wide(negative: false, magnitude: x.magnitude, exponent: 1 - count).rounded()
	let power: Int = x.exponent + count - 1
	let lead = mantissa.leadingDigits(17)
	let leading: Double = Double(lead.leading) / 1e16
	var estimate: Wide = Wide(estimate: Double.log(leading))
	for _ in 0..<2 {
		guard let (e, terms) = wideExpC(estimate) else { return nil }
		expTerms.append(terms)
		let numerator: Wide = cAdd(cSub(mantissa, e), cSub(mantissa, e))
		estimate = cAdd(estimate, cMul(numerator, cRecip(cAdd(mantissa, e))))
	}
	return cAdd(estimate, cMul(Wide(power), WideConstants.ln10))
}

/// WideFunctions.swift:76-91
func stirlingC(_ y: Wide, expTerms: inout [Int]) -> Wide? {
	guard let logY = wideLnC(y, expTerms: &expTerms) else { return nil }
	let half: Wide = Wide(5, exponent: -1)
	let main: Wide = cAdd(cSub(cMul(cSub(y, half), logY), y), WideConstants.halfLogTwoPi)
	guard y.topExponent < 50 else { return main }
	let inverse: Wide = cRecip(y)
	let square: Wide = cMul(inverse, inverse)
	let coefficients: [Wide] = WideConstants.stirling
	var sum: Wide = coefficients[coefficients.count - 1]
	var index: Int = coefficients.count - 2
	while index >= 0 {
		sum = cAdd(cMul(sum, square), coefficients[index])
		index -= 1
	}
	return cAdd(main, cMul(sum, inverse))
}

/// WideFunctions.swift:107-122
func logGammaShiftedC(_ x: Wide, expTerms: inout [Int], shiftOut: inout Int) -> (logGamma: Wide, product: Wide?)? {
	guard x.isBelow(80) else {
		guard let value = stirlingC(x, expTerms: &expTerms) else { return nil }
		return (value, nil)
	}
	guard let floorValue = Int(exactly: x.approximation.rounded(.down)) else { return nil }
	let shift: Int = Swift.max(1, 80 - floorValue + 1)
	shiftOut = shift
	var product: Wide = Wide.one
	var factor: Wide = x
	for _ in 0..<shift {
		product = cMul(product, factor)
		factor = cAdd(factor, Wide.one)
	}
	guard let value = stirlingC(factor, expTerms: &expTerms) else { return nil }
	return (value, product)
}

/// DecimalMath+Special.swift:234-238 (gammaPositive) under 241-257 (gamma, positive non-whole branch)
func gammaC(_ x: Decimal128, expTerms: inout [Int], shift: inout Int) -> Decimal128? {
	ITally.bump(.wideFromDecimal)
	guard let wide = Wide(x), x.sign == .plus, !DecimalMath.isWhole(x) else { return nil }
	guard let shifted = logGammaShiftedC(wide, expTerms: &expTerms, shiftOut: &shift),
		  let (value, terms) = wideExpC(shifted.logGamma) else { return nil }
	expTerms.append(terms)
	ITally.bump(.wideToDecimal)
	guard let product = shifted.product else { return value.decimal128() }
	return cMul(value, cRecip(product)).decimal128()
}

/// DecimalMath+Special.swift:39-54 (the Wide erf series), for the arguments where the fast path declines.
func erfSeriesC(_ a: Wide, terms: inout Int, expTerms: inout [Int]) -> Wide? {
	let square: Wide = cMul(a, a)
	let twiceSquare: Wide = cAdd(square, square)
	var term: Wide = Wide.one
	var sum: Wide = Wide.one
	var n: UInt32 = 1
	while n < 2_000 {
		term = cDivSmall(cMul(term, twiceSquare), 2 * n + 1)
		terms += 1
		if term.isZero || term.topExponent < sum.topExponent - (Wide.precision + 3) { break }
		sum = cAdd(sum, term)
		n += 1
	}
	guard let (decay, eTerms) = wideExpC(square.negated) else { return nil }
	expTerms.append(eTerms)
	let front: Wide = cMul(WideConstants.twoOverSqrtPi, a)
	return cMul(cMul(front, decay), sum)
}

// MARK: - Instrumented copies: Float192 fast paths

@inline(__always) func fMul(_ a: Float192, _ b: Float192) -> Float192 { ITally.bump(.f192Mul); return a.multiplied(by: b) }
@inline(__always) func fAdd(_ a: Float192, _ b: Float192) -> Float192 { ITally.bump(.f192Add); return a.adding(b) }
@inline(__always) func fSub(_ a: Float192, _ b: Float192) -> Float192 { ITally.bump(.f192Add); return a.subtracting(b) }

/// Float192Functions.swift:77-89; the series (Fixed191.swift:121-136) is counted as coefficients - 1 multiply-adds.
func exponentialF(_ v: Float192) -> Float192? {
	if v.isZero { return Float192.one }
	guard v.exponent <= 15 else { return nil }
	let estimate: Double = (v.approximation * Float192Math.inverseLn2).rounded()
	guard let k = Int(exactly: estimate) else { return nil }
	var reduced: Float192 = v
	if k != 0 {
		ITally.bump(.f192MulSmall)
		reduced = fSub(v, Float192Math.signedMultiple(Float192Constants.ln2, k))
	}
	guard reduced.isZero || reduced.exponent <= -1 else { return nil }
	let small: Float192 = reduced.scaled(byPowerOfTwo: -6)
	ITally.bump(.fixed191MulAdd, Float192Constants.exponentialSeries.count - 1)
	guard var power = Fixed191.series(Float192Constants.exponentialSeries, at: small) else { return nil }
	for _ in 0..<6 { power = fMul(power, power) }
	return power.scaled(byPowerOfTwo: k)
}

/// DecimalFastPath.swift:74-83
func expEstimateF(_ x: Decimal128) -> Float192? {
	guard x.magnitude >= DecimalFastPath.expTiny, let argument = ZivRounding.float(x), argument.exponent <= 14 else { return nil }
	ITally.bump(.f192Mul) // ZivRounding.float: one multiply by a power of ten (ZivRounding.swift:117-125)
	let estimate: Double = (argument.approximation * Float192Math.inverseLn10).rounded()
	guard let power = Int(exactly: estimate) else { return nil }
	var reduced: Float192 = argument
	if power != 0 {
		ITally.bump(.f192MulSmall)
		reduced = fSub(argument, Float192Math.signedMultiple(Float192Constants.ln10, power))
	}
	guard reduced.isZero || reduced.exponent <= 1, let value = exponentialF(reduced) else { return nil }
	return value
}

/// Float192Functions.swift:100-103 and 128-142
func logarithmF(_ v: Float192) -> Float192? {
	guard !v.isZero, !v.negative else { return nil }
	let k: Int = v.exponent - 1
	let mantissa: Float192 = Float192(negative: false, exponent: 1, high: v.high, middle: v.middle, low: v.low)
	let index: Int = Int(truncatingIfNeeded: (v.high >> 56) & 0x7F)
	let multipliers: [UInt64] = Float192Constants.logarithmMultipliers
	let offsets: [Float192] = Float192Constants.logarithmOffsets
	guard index < multipliers.count, index < offsets.count else { return nil }
	ITally.bump(.f192MulSmall)
	let product: Float192 = mantissa.multiplied(bySmall: multipliers[index]).scaled(byPowerOfTwo: -16)
	let reduced: Float192 = fSub(product, Float192.one)
	ITally.bump(.fixed191MulAdd, Float192Constants.logarithmSeries.count - 1)
	guard reduced.isZero || reduced.exponent <= -7,
		  let series = Fixed191.series(Float192Constants.logarithmSeries, at: reduced.negated) else { return nil }
	let logOnePlus: Float192 = fMul(reduced, series)
	var sum: Float192 = offsets[index]
	if k != 0 {
		ITally.bump(.f192MulSmall)
		sum = fAdd(Float192Math.signedMultiple(Float192Constants.ln2, k), sum)
	}
	return fAdd(sum, logOnePlus)
}

/// DecimalFastPath.swift:99-120, the general branch (a mantissa not within 0.0039 of one)
func logEstimateF(_ x: Decimal128) -> Float192? {
	let parts = DecimalMath.centred(x)
	ITally.bump(.f192Mul) // ZivRounding.float
	guard let mantissa = ZivRounding.float(parts.mantissa), let logMantissa = logarithmF(mantissa) else { return nil }
	if parts.exponent == 0 { return logMantissa }
	ITally.bump(.f192MulSmall)
	let decades: Float192 = Float192Math.signedMultiple(Float192Constants.ln10, parts.exponent)
	return fAdd(decades, logMantissa)
}

/// Float192Functions.swift:268-290
func errorFunctionF(_ a: Float192, terms: inout Int) -> Float192? {
	guard !a.isZero, !a.negative, Float192Math.isBelowSix(a) else { return nil }
	let square: Float192 = fMul(a, a)
	let doubled: Float192 = square.scaled(byPowerOfTwo: 1)
	let ratioLimit: Double = 2.5 * doubled.approximation
	var term: Float192 = Float192.one
	var sum: Float192 = Float192.one
	var n: UInt64 = 1
	var converged: Bool = false
	while n <= Float192Math.erfTermLimit {
		ITally.bump(.f192DivSmall)
		term = fMul(term, doubled).divided(bySmall: 2 * n + 1)
		sum = fAdd(sum, term)
		terms += 1
		let negligible: Bool = term.exponent <= sum.exponent - 200
		if negligible, Double(2 * n + 3) >= ratioLimit {
			converged = true
			break
		}
		n += 1
	}
	guard converged, let decay = exponentialF(square.negated) else { return nil }
	let front: Float192 = fMul(Float192Constants.twoOverSqrtPi, a)
	return fMul(fMul(front, decay), sum)
}

/// Float192Functions.swift:173-181
func stirlingF(_ y: Float192) -> Float192? {
	guard let logY = logarithmF(y) else { return nil }
	let shifted: Float192 = fSub(y, Float192.half)
	let main: Float192 = fAdd(fSub(fMul(shifted, logY), y), Float192Constants.halfLogTwoPi)
	ITally.bump(.f192Recip)
	let inverse: Float192 = y.reciprocal()
	let square: Float192 = fMul(inverse, inverse)
	ITally.bump(.f192Mul, Float192Constants.stirling.count - 1)
	ITally.bump(.f192Add, Float192Constants.stirling.count - 1)
	let series: Float192 = Float192Math.polynomial(Float192Constants.stirling, at: square)
	return fAdd(main, fMul(series, inverse))
}

/// Float192Functions.swift:213-232
func logGammaF(_ x: Float192, factors: inout Int) -> Float192? {
	guard !x.isZero, !x.negative, x.exponent >= -400, x.exponent <= 96 else { return nil }
	if Float192Math.isAtLeastStirlingFloor(x) { return stirlingF(x) }
	let whole: UInt64 = x.exponent <= 0 ? 0 : x.high >> UInt64(64 - x.exponent)
	guard whole < Float192Math.stirlingFloor else { return nil }
	let count: UInt64 = Float192Math.stirlingFloor + 1 - whole
	var product: Float192 = x
	var step: UInt64 = 1
	while step < count {
		product = fMul(product, fAdd(x, Float192(step)))
		step += 1
	}
	factors = Int(count)
	let y: Float192 = fAdd(x, Float192(count))
	guard let high = stirlingF(y), let logProduct = logarithmF(product) else { return nil }
	return fSub(high, logProduct)
}

// MARK: - Instrumented copy: pow through Fixed38 (DecimalMath.swift:276-312, 142-158)

func fixedMul(_ a: UInt128, _ b: UInt128) -> UInt128? { ITally.bump(.fixed38Mul); return Fixed38.multiply(a, b) }
func fixedDiv(_ a: UInt128, _ b: UInt128) -> UInt128? { ITally.bump(.fixed38Div); return Fixed38.divide(a, b) }

/// Fixed38.swift inverseTangentSeries: the number of multiply steps it takes.
func inverseTangentSteps(_ w: UInt128) -> Int {
	var count: Int = 1
	var term: Double = Double(w) / 1e38
	let ratio: Double = term
	while term > 1e-40, count < 400 {
		count += 1
		term *= ratio
	}
	return count
}

func logKernelF(_ d: Decimal128) -> DecimalMath.Scaled? {
	let magnitude: Decimal128 = d.magnitude
	let negative: Bool = d.sign == .minus
	let shift: Int = Swift.max(0, -magnitude.exponent - 1)
	ITally.bump(.d128Op, 2)
	guard let lifted = Fixed38.digits(of: DecimalMath.scaled(magnitude, shift)),
		  let plain = Fixed38.digits(of: magnitude) else { return nil }
	let half: UInt128 = plain / 2
	let denominator: UInt128 = negative ? Fixed38.one - half : Fixed38.one + half
	guard let twiceZ = fixedDiv(lifted, denominator) else { return nil }
	let z: UInt128 = twiceZ / 2
	guard let square = fixedMul(z, z) else { return nil }
	let w: UInt128 = shift >= 19 ? 0 : square / Fixed38.powerOfTen(2 * shift)
	let steps = inverseTangentSteps(w)
	ITally.bump(.fixed38Mul, steps)
	ITally.bump(.fixed38DivSmall, steps + 1)
	guard let series = Fixed38.inverseTangentSeries(w), let value = fixedMul(twiceZ, series) else { return nil }
	return DecimalMath.Scaled(digits: value, shift: shift, negative: negative)
}

func expOfReducedF(_ magnitude: UInt128, negative: Bool) -> UInt128? {
	let count = Fixed38.exponentialTermCount(Double(magnitude) / 1e38)
	ITally.bump(.fixed38Mul, count)
	ITally.bump(.fixed38DivSmall, count)
	guard let positive = Fixed38.exponential(magnitude) else { return nil }
	return negative ? fixedDiv(Fixed38.one, positive) : positive
}

func powerOfPositiveC(_ x: Decimal128, _ y: Decimal128) -> Decimal128 {
	let parts = DecimalMath.centred(x)
	ITally.bump(.d128Op, 2)
	let above: Decimal128 = parts.mantissa - 1
	guard let kernel = above.isZero ? DecimalMath.Scaled(digits: 0, shift: 0, negative: false) : logKernelF(above),
		  let logTen = fixedDiv(kernel.digits, Fixed38.ln10) else { return Decimal128.nan }
	let headInteger: Decimal128 = Decimal128(logTen)
	guard let headDigits = UInt128(exactly: headInteger) else { return Decimal128.nan }
	let tailDigits: Int128 = Int128(logTen) - Int128(headDigits)
	let sign: FloatingPointSign = kernel.negative ? .minus : .plus
	let place: Int = -38 - kernel.shift
	let head: Decimal128 = Decimal128(sign: sign, exponent: place, significand: headInteger)
	let tailMagnitude: Decimal128 = Decimal128(sign: sign, exponent: place, significand: Decimal128(tailDigits.magnitude))
	let tail: Decimal128 = tailDigits < 0 ? -tailMagnitude : tailMagnitude
	let exponent: Decimal128 = Decimal128(parts.exponent)
	let wholeProduct: Decimal128 = y * exponent
	let wholeError: Decimal128 = (-wholeProduct).addingProduct(y, exponent)
	let headProduct: Decimal128 = y * head
	let headError: Decimal128 = (-headProduct).addingProduct(y, head)
	let estimate: Decimal128 = wholeProduct + headProduct
	let nearest: Decimal128 = estimate.rounded(.toNearestOrEven)
	guard let power = Int(exactly: nearest) else { return Decimal128.nan }
	let leading: Decimal128 = (wholeProduct - nearest) + headProduct
	let errors: Decimal128 = (wholeError + headError).addingProduct(y, tail)
	let fraction: Decimal128 = leading + errors
	// Conversions, products, sums, fused products, rounding and comparisons on Decimal128 above, counted by reading.
	ITally.bump(.d128Op, 16)
	guard let fractionDigits = Fixed38.digits(of: fraction.magnitude),
		  let reduced = fixedMul(fractionDigits, Fixed38.ln10),
		  let series = expOfReducedF(reduced, negative: fraction.sign == .minus) else { return Decimal128.nan }
	return Decimal128(sign: .plus, exponent: power - 38, significand: Decimal128(series))
}

// MARK: - Count mode

func row(_ fields: [String]) { print(fields.joined(separator: ",")) }

func countLine(_ function: String, _ arg: String, _ path: String, _ detail: String, _ matches: String) {
	let c = ITally.snapshot()
	row([function, arg, path] + c.map { "\($0)" } + ["\"\(detail)\"", matches])
}

func dec(_ s: String) -> Decimal128 { Decimal128(s) ?? Decimal128.nan }

func runCount() -> Int32 {
	row(["function", "argument", "path"] + IK.allCases.map { "\($0)" } + ["detail", "copy_matches_library"])
	let signed = ["-3.25", "-1.5", "-0.375", "0.0625", "0.5", "1.25", "2.75", "6.5"]
	// sin, cos, tan: the decimal-bench rows' arguments. All take the Wide path (there is no fast path).
	for (name, which) in [("sin", 0), ("cos", 1), ("tan", 2)] {
		for s in signed {
			ITally.reset()
			let x = dec(s)
			guard let parts = sineAndCosineC(x) else { print("\(name),\(s),FAILED"); continue }
			var value: Decimal128
			switch which {
			case 0: value = parts.sine.decimal128()
			case 1: value = parts.cosine.decimal128()
			default: value = cMul(parts.sine, cRecip(parts.cosine)).decimal128()
			}
			ITally.bump(.wideToDecimal)
			let library: Decimal128 = which == 0 ? DecimalMath.sin(x) : (which == 1 ? DecimalMath.cos(x) : DecimalMath.tan(x))
			let publicValue: RealDecimal128 = which == 0 ? RealDecimal128.sin(RealDecimal128(raw: x))
				: (which == 1 ? RealDecimal128.cos(RealDecimal128(raw: x)) : RealDecimal128.tan(RealDecimal128(raw: x)))
			let ok = value.bitPattern == library.bitPattern && library.bitPattern == publicValue.raw.bitPattern
				&& parts.sineCopyMatches && parts.cosineCopyMatches
			countLine(name, s, "Wide", "sine terms \(parts.sineTerms); cosine terms \(parts.cosineTerms); reduction attempts \(parts.reductionAttempts)", ok ? "yes" : "NO")
		}
	}
	// sin and cos as the library computes them from 2026-12-29 (step 1): one series, the one the quadrant selects
	// (WideTrigonometry.swift sineWide/cosineWide). Checked against the library's public functions of the tree built.
	for (name, which) in [("sin.oneSeries", 0), ("cos.oneSeries", 1)] {
		for s in signed {
			ITally.reset()
			let x = dec(s)
			ITally.bump(.wideFromDecimal)
			guard let wide = Wide(x) else { continue }
			let magnitude: Wide = wide.absolute
			var quadrant = 0
			var remainder: Wide = magnitude
			var attempts = 0
			if cCompare(magnitude, Wide(5, exponent: -1)) >= 0 {
				ITally.bump(.wideReduction)
				guard let reduction = DecimalMath.reduceModuloHalfPi(magnitude) else { continue }
				quadrant = reduction.quadrant
				remainder = reduction.remainder
				attempts = reduction.attempts
			}
			let size: Wide = remainder.absolute
			let useSine: Bool = (quadrant % 2 == 0) == (which == 0)
			var value: Wide
			var terms: Int
			if useSine {
				let (v, n) = sineTaylorC(size)
				value = remainder.negative ? v.negated : v
				terms = n
			} else {
				let (v, n) = cosineTaylorC(size)
				value = v
				terms = n
			}
			if which == 0 {
				if quadrant >= 2 { value = value.negated }
				if wide.negative { value = value.negated }
			} else if quadrant == 1 || quadrant == 2 {
				value = value.negated
			}
			ITally.bump(.wideToDecimal)
			let result = value.decimal128()
			let publicValue: RealDecimal128 = which == 0 ? RealDecimal128.sin(RealDecimal128(raw: x)) : RealDecimal128.cos(RealDecimal128(raw: x))
			countLine(name, s, "Wide", "\(useSine ? "sine" : "cosine") terms \(terms); reduction attempts \(attempts)",
					  result.bitPattern == publicValue.raw.bitPattern ? "yes" : "NO")
		}
	}
	// exp: the fast path (Float192) where it decides the rounding, else Wide.
	for s in ["-4.5", "-1.25", "-0.375", "0.0625", "0.5", "1.75", "3.125", "6.5"] {
		ITally.reset()
		let x = dec(s)
		let fast = DecimalFastPath.value(.exp, x)
		var detail = ""
		var ok = false
		if fast != nil {
			let estimate = expEstimateF(x)
			let library = DecimalFastPath.estimate(.exp, x)?.value
			ok = estimate != nil && estimate == library && RealDecimal128.exp(RealDecimal128(raw: x)).raw.bitPattern == fast?.bitPattern
			detail = "fast path decided; Fixed191 series of \(Float192Constants.exponentialSeries.count) coefficients"
			countLine("exp", s, "Float192", detail, ok ? "yes" : "NO")
		} else {
			countLine("exp", s, "Wide (fast path declined)", "not instrumented", "-")
		}
	}
	// log
	for s in ["0.0078125", "0.3125", "0.875", "1.0625", "2.5", "17.75", "1000.5", "123456.25"] {
		ITally.reset()
		let x = dec(s)
		let fast = DecimalFastPath.value(.log, x)
		let parts = DecimalMath.centred(x)
		var flags: DecimalFloatingPointStatusFlags = []
		let difference: Decimal128 = parts.mantissa.subtracting(1, &flags)
		let nearOne = parts.exponent == 0 && !flags.contains(.inexact) && difference.magnitude <= DecimalFastPath.logDirect
		if fast != nil, !nearOne {
			let estimate = logEstimateF(x)
			let library = DecimalFastPath.estimate(.log, x)?.value
			let ok = estimate != nil && estimate == library && RealDecimal128.log(RealDecimal128(raw: x)).raw.bitPattern == fast?.bitPattern
			countLine("log", s, "Float192", "fast path decided; table of 128 + Fixed191 series of \(Float192Constants.logarithmSeries.count) coefficients", ok ? "yes" : "NO")
		} else {
			countLine("log", s, fast != nil ? "Float192 (near-one branch)" : "Wide (fast path declined)", "not instrumented", "-")
		}
	}
	// erf: the fast path for |x| < 6.
	for s in ["-2.25", "-0.875", "-0.125", "0.0625", "0.5", "1.25", "2.75", "4.5"] {
		ITally.reset()
		let x = dec(s)
		let fast = DecimalFastPath.value(.erf, x)
		if fast != nil, let argument = ZivRounding.float(x) {
			ITally.bump(.f192Mul) // ZivRounding.float
			var terms = 0
			let value = errorFunctionF(argument.magnitude, terms: &terms)
			let library = Float192Math.errorFunction(argument.magnitude)
			let ok = value != nil && value == library && RealDecimal128.erf(RealDecimal128(raw: x)).raw.bitPattern == fast?.bitPattern
			countLine("erf", s, "Float192", "series terms \(terms)", ok ? "yes" : "NO")
		} else {
			ITally.reset()
			var terms = 0
			var expTerms: [Int] = []
			guard let wide = Wide(x) else { continue }
			let value = erfSeriesC(wide.absolute, terms: &terms, expTerms: &expTerms)
			let library = DecimalMath.erfSeries(wide.absolute)
			let ok = value != nil && library != nil && same(value ?? Wide.zero, library ?? Wide.one)
			countLine("erf", s, "Wide (fast path declined)", "series terms \(terms); exp terms \(expTerms)", ok ? "yes" : "NO")
		}
	}
	// gamma: Wide only.
	for s in ["0.75", "2.5", "7.25", "15.5", "33.75"] {
		ITally.reset()
		let x = dec(s)
		var expTerms: [Int] = []
		var shift = 0
		let value = gammaC(x, expTerms: &expTerms, shift: &shift)
		let library = DecimalMath.gamma(x)
		let ok = value?.bitPattern == library.bitPattern && RealDecimal128.gamma(RealDecimal128(raw: x)).raw.bitPattern == library.bitPattern
		countLine("gamma", s, "Wide", "shift factors \(shift); Stirling coefficients \(WideConstants.stirling.count); Wide.exp series terms per call \(expTerms) (2 inside ln's Halley steps, 1 for e^logGamma)", ok ? "yes" : "NO")
	}
	// logGamma: the fast path for x > 0.
	for s in ["0.75", "2.5", "7.25", "15.5", "33.75", "120.5"] {
		ITally.reset()
		let x = dec(s)
		let fast = DecimalFastPath.value(.logGamma, x)
		if fast != nil, let argument = ZivRounding.float(x) {
			ITally.bump(.f192Mul)
			var factors = 0
			let value = logGammaF(argument, factors: &factors)
			let library = Float192Math.logGamma(argument)?.value
			let ok = value != nil && value == library && RealDecimal128.logGamma(RealDecimal128(raw: x)).raw.bitPattern == fast?.bitPattern
			countLine("logGamma", s, "Float192", "shift factors \(factors); Stirling coefficients \(Float192Constants.stirling.count)", ok ? "yes" : "NO")
		} else {
			countLine("logGamma", s, "Wide (fast path declined)", "not instrumented", "-")
		}
	}
	// pow with a fractional exponent: Fixed38.
	for (sx, sy) in [("1.03125", "12.5"), ("0.875", "-3.25"), ("10.5", "2.75"), ("7.25", "0.125"), ("3.5", "-0.75"), ("1.005", "360.5")] {
		ITally.reset()
		let x = dec(sx)
		let y = dec(sy)
		let value = powerOfPositiveC(x, y)
		let library = DecimalMath.pow(x, y)
		let ok = value.bitPattern == library.bitPattern
		countLine("pow", "\(sx)^\(sy)", "Fixed38", "log kernel + exp series", ok ? "yes" : "NO")
	}
	// pow(x, n: Int) whose repeated squaring is inexact falls to the same Fixed38 path after the squarings.
	for (sx, n) in [("1.0625", 360), ("1.00390625", 120), ("1.03125", 60), ("0.875", -12), ("1.005", 360)] {
		ITally.reset()
		let x = dec(sx)
		var exact = true
		_ = DecimalMath.wholePower(x, n, exact: &exact)
		let squarings = n.magnitude.bitWidth - n.magnitude.leadingZeroBitCount
		let popcount = n.magnitude.nonzeroBitCount
		ITally.bump(.d128Op, squarings - 1 + popcount + (n < 0 ? 1 : 0))
		var ok = true
		if !exact {
			let value = powerOfPositiveC(x.magnitude, Decimal128(n))
			ok = value.bitPattern == DecimalMath.pow(x, n).bitPattern
		}
		countLine("powInt", "\(sx)^\(n)", exact ? "Decimal128 squaring, exact" : "Decimal128 squaring, inexact, then Fixed38", "squarings \(squarings - 1), multiplies \(popcount)", ok ? "yes" : "NO")
	}
	return 0
}

// MARK: - Time mode

@inline(__always)
func nowNanoseconds() -> UInt64 {
	var ts = timespec()
	_ = clock_gettime(CLOCK_MONOTONIC_RAW, &ts)
	return UInt64(ts.tv_sec) &* 1_000_000_000 &+ UInt64(ts.tv_nsec)
}

// Justification: written only by the single-threaded timing loop.
nonisolated(unsafe) var sink: UInt64 = 0

@inline(never)
func opaqueValue<V>(_ v: V) -> V { v }

/// Times `body` (which performs `perCall` operations and returns a hash): calibrate to ~20 ms, one warm batch,
/// then `reps` batches; returns ns per operation, min and median.
func timeIt(_ perCall: Int, reps: Int, _ body: () -> UInt64) -> (min: Double, median: Double, perBatch: [Double]) {
	var iterations = 1
	while true {
		let start = nowNanoseconds()
		for _ in 0..<iterations { sink &+= body() }
		let elapsed = Double(nowNanoseconds() - start)
		if elapsed >= 2_000_000 {
			iterations = max(1, Int((20_000_000 / elapsed * Double(iterations)).rounded(.up)))
			break
		}
		iterations *= 4
	}
	for _ in 0..<iterations { sink &+= body() }
	var perOp: [Double] = []
	for _ in 0..<reps {
		let start = nowNanoseconds()
		for _ in 0..<iterations { sink &+= body() }
		let elapsed = Double(nowNanoseconds() - start)
		perOp.append(elapsed / Double(iterations * perCall))
	}
	let sorted = perOp.sorted()
	return (sorted[0], sorted[sorted.count / 2], perOp)
}

func hash(_ w: Wide) -> UInt64 { UInt64(truncatingIfNeeded: w.exponent) &+ UInt64(w.magnitude.limbs.first ?? 0) }
func hash(_ f: Float192) -> UInt64 { f.high ^ f.low ^ UInt64(truncatingIfNeeded: f.exponent) }

func loadAverage() -> Double {
	var loads = [Double](repeating: 0, count: 3)
	return getloadavg(&loads, 3) == 3 ? loads[0] : .nan
}

func runTime(_ args: [String]) -> Int32 {
	let reps = 7
	let only: Set<String>? = args.firstIndex(of: "--only").flatMap { $0 + 1 < args.count ? Set(args[$0 + 1].split(separator: ",").map(String.init)) : nil }
	print("operation,ops_per_call,min_ns_per_op,median_ns_per_op,batches_ns_per_op,load1_before,load1_after")
	func report(_ name: String, _ perCall: Int, _ body: () -> UInt64) {
		if let only, !only.contains(name) { return }
		let before = loadAverage()
		let t = timeIt(perCall, reps: reps, body)
		let after = loadAverage()
		print("\(name),\(perCall),\(String(format: "%.3f", t.min)),\(String(format: "%.3f", t.median)),\"\(t.perBatch.map { String(format: "%.3f", $0) }.joined(separator: " "))\",\(String(format: "%.2f", before)),\(String(format: "%.2f", after))")
	}
	// Wide operands: 100-digit values near 1/3 and 1/7 (the reciprocals of 3 and 7, formed in Wide).
	let third: Wide = opaqueValue(Wide(Int(3)).reciprocal())
	let seventh: Wide = opaqueValue(Wide(Int(7)).reciprocal())
	let up: Wide = opaqueValue(Wide.one + seventh)
	let down: Wide = opaqueValue(up.reciprocal())
	let carry = UnsafeMutablePointer<Wide>.allocate(capacity: 1)
	carry.initialize(to: third)
	defer { carry.deinitialize(count: 1); carry.deallocate() }
	report("wide.addsub", 64) {
		var x = carry.pointee
		for _ in 0..<32 { x = x + seventh; x = x - seventh }
		carry.pointee = x
		return hash(x)
	}
	carry.pointee = third
	report("wide.mul", 64) {
		var x = carry.pointee
		for _ in 0..<32 { x = x * up; x = x * down }
		carry.pointee = x
		return hash(x)
	}
	carry.pointee = third
	report("wide.divSmall", 64) {
		// Divide by 7, 64 times: the value shrinks a digit a step, but a Wide's exponent is an Int and its
		// 100 digits are what the division costs.
		var x = carry.pointee
		for _ in 0..<64 { x = x.divided(bySmall: 7) }
		carry.pointee = x
		return hash(x)
	}
	carry.pointee = third
	report("wide.reciprocal", 8) {
		var x = carry.pointee
		for _ in 0..<8 { x = x.reciprocal() }
		carry.pointee = x
		return hash(x)
	}
	carry.pointee = third
	report("wide.squareRoot", 8) {
		var x = carry.pointee
		for _ in 0..<8 { x = (x + third).squareRoot() }
		carry.pointee = x
		return hash(x)
	}
	let decimals: [Decimal128] = opaqueValue(["-3.25", "-1.5", "-0.375", "0.0625", "0.5", "1.25", "2.75", "6.5"].map { dec($0) })
	report("wide.fromDecimal128", 8) {
		var h: UInt64 = 0
		for d in decimals { h &+= hash(Wide(d) ?? Wide.zero) }
		return h
	}
	let wides: [Wide] = opaqueValue(decimals.map { (Wide($0) ?? Wide.zero) * third })
	report("wide.toDecimal128", 8) {
		var h: UInt64 = 0
		for w in wides { h &+= UInt64(truncatingIfNeeded: w.decimal128().bitPattern) }
		return h
	}
	let reduceArgs: [Wide] = opaqueValue(["1.5", "3.25", "1.25", "2.75", "6.5"].map { Wide(dec($0)) ?? Wide.zero })
	report("wide.reduceModuloHalfPi", 5) {
		var h: UInt64 = 0
		for a in reduceArgs { h &+= hash(DecimalMath.reduceModuloHalfPi(a)?.remainder ?? Wide.zero) }
		return h
	}
	let quarter: Wide = opaqueValue(Wide(dec("0.7853981633974483096156608458198757")) ?? Wide.zero)
	report("wide.sineTaylor(pi/4)", 1) { hash(DecimalMath.sineTaylor(quarter)) }
	report("wide.cosineTaylor(pi/4)", 1) { hash(Wide.cosineTaylor(quarter)) }
	// Float192 operands.
	let fThird: Float192 = opaqueValue(Float192(UInt64(3)).reciprocal())
	let fUp: Float192 = opaqueValue(Float192.one.adding(Float192(UInt64(7)).reciprocal()))
	let fDown: Float192 = opaqueValue(fUp.reciprocal())
	let fSeventh: Float192 = opaqueValue(Float192(UInt64(7)).reciprocal())
	let fCarry = UnsafeMutablePointer<Float192>.allocate(capacity: 1)
	fCarry.initialize(to: fThird)
	defer { fCarry.deinitialize(count: 1); fCarry.deallocate() }
	report("float192.mul", 64) {
		var x = fCarry.pointee
		for _ in 0..<32 { x = x.multiplied(by: fUp); x = x.multiplied(by: fDown) }
		fCarry.pointee = x
		return hash(x)
	}
	fCarry.pointee = fThird
	report("float192.addsub", 64) {
		var x = fCarry.pointee
		for _ in 0..<32 { x = x.adding(fSeventh); x = x.subtracting(fSeventh) }
		fCarry.pointee = x
		return hash(x)
	}
	fCarry.pointee = fThird
	report("float192.divSmall", 64) {
		// Divide by 2n + 1 as the erf series does (Float192Functions.swift:278), alternately by 7 and 9; the value
		// shrinks, but a Float192's exponent is an Int and its three words are what the division costs.
		var x = fCarry.pointee
		for _ in 0..<32 { x = x.divided(bySmall: 7); x = x.divided(bySmall: 9) }
		fCarry.pointee = x
		return hash(x)
	}
	fCarry.pointee = fThird
	report("float192.mulSmall", 64) {
		var x = fCarry.pointee
		for _ in 0..<32 { x = x.multiplied(bySmall: 7); x = x.multiplied(bySmall: 9) }
		fCarry.pointee = x
		return hash(x)
	}
	fCarry.pointee = fThird
	report("float192.reciprocal", 8) {
		var x = fCarry.pointee
		for _ in 0..<8 { x = x.reciprocal() }
		fCarry.pointee = x
		return hash(x)
	}
	let smallArg: Float192 = opaqueValue(Float192(UInt64(3)).reciprocal().scaled(byPowerOfTwo: -6))
	report("fixed191.expSeries(21 coeffs)", 1) {
		hash(Fixed191.series(Float192Constants.exponentialSeries, at: smallArg) ?? Float192.zero)
	}
	// Fixed38
	let aFixed: UInt128 = opaqueValue(Fixed38.one / 3)
	let bFixed: UInt128 = opaqueValue(Fixed38.one + Fixed38.one / 7)
	let cFixed: UInt128 = opaqueValue(Fixed38.divide(Fixed38.one, bFixed) ?? 1)
	let uCarry = UnsafeMutablePointer<UInt128>.allocate(capacity: 1)
	uCarry.initialize(to: aFixed)
	defer { uCarry.deinitialize(count: 1); uCarry.deallocate() }
	report("fixed38.mul", 64) {
		var x = uCarry.pointee
		for _ in 0..<32 { x = Fixed38.multiply(x, bFixed) ?? 1; x = Fixed38.multiply(x, cFixed) ?? 1 }
		uCarry.pointee = x
		return UInt64(truncatingIfNeeded: x)
	}
	uCarry.pointee = aFixed
	report("fixed38.div", 64) {
		var x = uCarry.pointee
		for _ in 0..<32 { x = Fixed38.divide(x, bFixed) ?? 1; x = Fixed38.divide(x, cFixed) ?? 1 }
		uCarry.pointee = x
		return UInt64(truncatingIfNeeded: x)
	}
	uCarry.pointee = aFixed
	report("fixed38.divSmall", 64) {
		// The series' division by a whole number (Fixed38.swift exponential: product / UInt128(n)).
		var x = uCarry.pointee
		for i in 0..<64 { x = x / UInt128(3 + (i & 7)) &+ aFixed }
		uCarry.pointee = x
		return UInt64(truncatingIfNeeded: x)
	}
	// The public functions, in this -enable-testing build, against the plain build's decimal-bench rows.
	let sinArgs: [RealDecimal128] = opaqueValue(decimals.map { RealDecimal128(raw: $0) })
	report("public.sin(8 args)", 8) {
		var h: UInt64 = 0
		for a in sinArgs { h &+= UInt64(truncatingIfNeeded: RealDecimal128.sin(a).raw.bitPattern) }
		return h
	}
	let expArgs: [RealDecimal128] = opaqueValue(["-4.5", "-1.25", "-0.375", "0.0625", "0.5", "1.75", "3.125", "6.5"].map { RealDecimal128(raw: dec($0)) })
	report("public.exp(8 args)", 8) {
		var h: UInt64 = 0
		for a in expArgs { h &+= UInt64(truncatingIfNeeded: RealDecimal128.exp(a).raw.bitPattern) }
		return h
	}
	let gammaArgs: [RealDecimal128] = opaqueValue(["0.75", "2.5", "7.25", "15.5", "33.75"].map { RealDecimal128(raw: dec($0)) })
	report("public.gamma(5 args)", 5) {
		var h: UInt64 = 0
		for a in gammaArgs { h &+= UInt64(truncatingIfNeeded: RealDecimal128.gamma(a).raw.bitPattern) }
		return h
	}
	// The Wide reference paths (step 4): what every fallback costs.
	let refArgs: [Decimal128] = opaqueValue(["0.75", "2.5", "7.25", "15.5", "33.75", "-2.5", "1.25", "6.5"].map { dec($0) })
	for function in DecimalFastPath.Function.allCases {
		report("reference.\(function.rawValue)(8 args)", 8) {
			var h: UInt64 = 0
			for a in refArgs { h &+= UInt64(truncatingIfNeeded: DecimalFastPath.reference(function, a).bitPattern) }
			return h
		}
	}
	print("# sink \(sink)")
	return 0
}

// MARK: - Reference mode (step 4): every Wide-dependent result, for a bit-identity comparison between two trees

/// `refs <seed> <count> <out>`: for each drawn argument, the reference (``Wide``) value of every fast-path function
/// and the public value of the functions that only ``Wide`` computes, as hex bit patterns, one line per argument. Built
/// against two trees, the outputs are compared with `cmp`.
func runReferences(_ args: [String]) -> Int32 {
	guard args.count == 3, let seed = UInt64(args[0]), let count = Int(args[1]) else { return 2 }
	var g: Xoshiro256StarStar = DeterministicContext.fixed(seed: seed).makeGenerator(for: "wide-refs")
	func coefficient(_ digits: Int) -> UInt128 {
		var value: UInt128 = UInt128(1 + g.uniform(below: 9))
		for _ in 1..<max(digits, 1) { value = value * 10 + UInt128(g.uniform(below: 10)) }
		return value
	}
	func draw() -> Decimal128 {
		let negative: Bool = g.uniform(below: 2) == 1
		let kind: UInt64 = g.uniform(below: 4)
		let digits: Int = kind == 2 ? 1 + Int(g.uniform(below: 6)) : 34
		let exponent: Int
		switch kind {
		case 0: exponent = Int(g.uniform(below: 7)) - 36          // 1e-3 to 1e4
		case 1: exponent = Int(g.uniform(below: 12288)) - 6176    // the whole range
		case 2: exponent = Int(g.uniform(below: 15)) - 8          // short numerals
		default: exponent = Int(g.uniform(below: 37)) - 73        // tiny
		}
		return Decimal128(sign: negative ? .minus : .plus, exponentBitPattern: UInt(exponent + 6176),
						  significandBitPattern: coefficient(digits))
	}
	func hex(_ d: Decimal128) -> String { String(d.bitPattern, radix: 16) }
	var lines: [String] = []
	lines.reserveCapacity(count)
	for _ in 0..<count {
		let x: Decimal128 = draw()
		let y: Decimal128 = draw()
		var fields: [String] = [hex(x), hex(y)]
		for function in DecimalFastPath.Function.allCases { fields.append(hex(DecimalFastPath.reference(function, x))) }
		let a = RealDecimal128(raw: x)
		let b = RealDecimal128(raw: y)
		fields += [hex(RealDecimal128.expMinusOne(a).raw), hex(RealDecimal128.asin(a).raw), hex(RealDecimal128.acos(a).raw),
				   hex(RealDecimal128.atan2(y: a, x: b).raw), hex(RealDecimal128.exp2(a).raw), hex(RealDecimal128.pow(a, b).raw),
				   hex(DecimalMath.sinPi(x)), hex(RealDecimal128.gamma(a).raw), hex(RealDecimal128.logGamma(a).raw)]
		lines.append(fields.joined(separator: " "))
	}
	let text: String = lines.joined(separator: "\n") + "\n"
	guard FileManager.default.createFile(atPath: args[2], contents: Data(text.utf8)) else { return 1 }
	var digest: UInt64 = 0xcbf2_9ce4_8422_2325
	for byte in text.utf8 { digest = (digest ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
	print("refs seed \(seed) count \(count) functions \(DecimalFastPath.Function.allCases.count)+9 digest \(String(digest, radix: 16))")
	return 0
}

let mode = CommandLine.arguments.dropFirst().first ?? ""
let arguments = Array(CommandLine.arguments.dropFirst(2))
#if DEBUG
print("REFUSING: debug build")
exit(2)
#else
switch mode {
case "count": exit(runCount())
case "time": exit(runTime(arguments))
case "refs": exit(runReferences(arguments))
default:
	print("usage: DecimalInternals count | time [--only name,name]")
	exit(2)
}
#endif
