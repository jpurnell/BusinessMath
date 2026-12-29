//
//  doubleWordArithmetic.swift
//  BusinessMath
//
//  Created 2026-12-21. Unevaluated sums of two numbers of the working type, for the continued fraction of the incomplete beta.
//

import Foundation
import Numerics

/// The unevaluated sum `high + low` of two numbers of the working type, `|low| <= ulp(high)/2`: about twice the type's digits,
/// in the type's own arithmetic and with no wider type to reach for.
///
/// The incomplete beta's continued fraction at a shape of 1e5 or more is a recurrence whose terms are all of size one and
/// differ from the fixed point by `1/a`. A relative rounding error of `ε` in one coefficient moves the value by `a ε` in a
/// few terms (measured: 2.8e-11 in `Double` at 500,000 and `x` = 1 - 4e-6, in the forward and the backward evaluation alike,
/// and the same size when only the coefficients are rounded), and no rewriting of the recurrence in the working type removes
/// it. Held to two words it is `a ε²`.
///
/// The error-free transformations are Knuth's `TwoSum` and Dekker's `TwoProduct` with Veltkamp's splitting. They are valid in
/// any radix (a binary `Double`, and the decimal128 whose precision of 34 digits is even) for a type that rounds to nearest.
@usableFromInline
struct DoubleWord<T: Real> {
	/// The leading word.
	@usableFromInline var high: T
	/// The correction, at most half a unit in the last place of `high`.
	@usableFromInline var low: T

	/// The word `high + low`, unevaluated.
	@inlinable
	init(high: T, low: T) {
		self.high = high
		self.low = low
	}

	/// The sum of two words that is exact: `x + y` as `high + low`, with no rounding lost.
	@inlinable @inline(__always)
	static func exactSum(_ x: T, _ y: T) -> DoubleWord<T> {
		let sum: T = x + y
		let virtual: T = sum - x
		let anchor: T = sum - virtual
		let leftError: T = x - anchor
		let rightError: T = y - virtual
		return DoubleWord(high: sum, low: leftError + rightError)
	}

	/// `x - y` with no rounding lost.
	@inlinable @inline(__always)
	static func exactDifference(_ x: T, _ y: T) -> DoubleWord<T> {
		exactSum(x, -y)
	}

	/// The word's value rounded to the working type.
	@inlinable
	var rounded: T { high + low }
}

extension DoubleWord: Sendable where T: Sendable {}

extension DoubleWordArithmetic: Sendable where T: Sendable {}

/// The arithmetic on ``DoubleWord``, holding the splitting constant of the working type.
@usableFromInline
struct DoubleWordArithmetic<T: Real> {
	/// `radix^ceil(p/2) + 1` for a type of `p` digits: Veltkamp's constant.
	@usableFromInline let splitter: T
	/// `π` as two words (``piWord()``).
	@usableFromInline let pi: DoubleWord<T>
	/// Euler's `e` as two words (``eulerWord()``).
	@usableFromInline let euler: DoubleWord<T>

	/// The arithmetic of the working type, with its three constants.
	///
	/// The constants are functions of the type alone, and deriving them costs two logarithms and three series of some fifty
	/// two-word terms: a quarter of a call of the incomplete gamma in `RealDecimal128` while every call derived them again
	/// (measured 2026-12-25). `Double`'s are written out, as they always were (the correctly rounded second words, which
	/// ``derived()`` reaches to `ε²`); any other type's are derived once and kept (``TwoWordConstantCache``), and are the
	/// values ``derived()`` computes bit for bit.
	@inlinable
	init() {
		let known = DoubleWordArithmetic<Double>(
			splitter: 134_217_729, pi: DoubleWord(high: 3.141592653589793, low: 1.2246467991473532e-16),
			euler: DoubleWord(high: 2.718281828459045, low: 1.4456468917292502e-16))
		if let same = known as? DoubleWordArithmetic<T> {
			self = same
		} else {
			self = TwoWordConstantCache.shared.arithmetic(T.self)
		}
	}

	/// The arithmetic with its constants given.
	@usableFromInline
	init(splitter: T, pi: DoubleWord<T>, euler: DoubleWord<T>) {
		self.splitter = splitter
		self.pi = pi
		self.euler = euler
	}

	/// The arithmetic with its constants derived from the type: the splitter from the radix and the precision that
	/// `T.ulpOfOne` records (`radix^(1 - p)`), `π` by Machin's formula and `e` by its series.
	@usableFromInline
	static func derived() -> DoubleWordArithmetic<T> {
		let zero = DoubleWord<T>(high: 0, low: 0)
		let bare = DoubleWordArithmetic<T>(splitter: derivedSplitter(), pi: zero, euler: zero)
		return DoubleWordArithmetic<T>(splitter: bare.splitter, pi: bare.derivedPi(), euler: bare.derivedEuler())
	}

	/// Veltkamp's constant from the radix and the precision of the type.
	@usableFromInline
	static func derivedSplitter() -> T {
		let radix: T = T(T.radix)
		let logRadix: T = T.log(radix)
		let logUnit: T = T.log(T.ulpOfOne)
		let ratio: T = -logUnit / logRadix
		let nearest: T = ratio.rounded()
		var digits: Int = 1
		var counted: T = 0
		while counted < nearest {
			counted += 1
			digits += 1
		}
		let half: Int = (digits + 1) / 2
		var power: T = 1
		for _ in 0..<half { power *= radix }
		return power + 1
	}

	/// The high and low halves of `x`, each of at most half the digits, `x = high + low` exactly.
	@inlinable @inline(__always)
	func split(_ x: T) -> (high: T, low: T) {
		let scaled: T = splitter * x
		let gap: T = scaled - x
		let high: T = scaled - gap
		return (high, x - high)
	}

	/// `x * y` as a word with no rounding lost.
	///
	/// In a binary type by Dekker's product. In any other the second word is one fused multiply-add, `x y - round(x y)`
	/// exactly (IEEE 754's `fusedMultiplyAdd`): the same word Dekker's product gives, for a seventh of the multiplications
	/// (``exactProductBySplitting(_:_:)`` is that product, and `NonCentralWalkHelperTests` holds the two equal).
	///
	/// **On arm64, in the binary64 format,** it is the fused form too wherever ``fusedProductIsSafe(_:_:product:)`` holds, and
	/// Dekker's everywhere else. There the fused multiply-add is one instruction of the processor's base set, and inside that
	/// guard the two forms are the same two words by proof and by comparison of 17.7 million pairs
	/// (`Scripts/reference-fixtures/evidence/2026-12-29_fma_exact_product/`), so this function returns what it returned before
	/// for every pair of `Double`s: 2 operations and four comparisons where it took 17. On every other platform the binary
	/// path is Dekker's product alone, as it was: the fused operation is not asked of a C library, whose `fma` would then be
	/// deciding the result.
	///
	/// - Important: The arm64 path assumes what `FloatingPoint` requires, that `T.addingProduct` is the fused operation, rounded
	///   once. It is taken for any type whose format is binary64 (``hasBinary64Format``), not only `Double`; a type of that
	///   format whose `addingProduct` rounded twice would get a wrong second word here, silently. `Double` and the tests'
	///   forwarding type satisfy it.
	@inlinable @inline(__always)
	func exactProduct(_ x: T, _ y: T) -> DoubleWord<T> {
		guard T.radix == 2 else {
			let product: T = x * y
			let negated: T = -product
			return DoubleWord(high: product, low: negated.addingProduct(x, y))
		}
		#if arch(arm64)
		if Self.hasBinary64Format {
			let product: T = x * y
			if fusedProductIsSafe(x, y, product: product) { return exactProductByFusedMultiplyAdd(x, y) }
		}
		#endif
		return exactProductBySplitting(x, y)
	}

	/// `x * y` as a word with no rounding lost, by one fused multiply-add: `p = RN(x y)` and `RN(x y - p)`.
	///
	/// In binary64 it is the same two words as ``exactProductBySplitting(_:_:)`` wherever ``fusedProductIsSafe(_:_:product:)``
	/// holds, and not everywhere else (a splitting that overflows gives `nan` where this gives the true error; below the
	/// underflow condition neither is exact and they differ). The derivation, the table of what each returns outside the common
	/// domain, and the comparison of the two on millions of pairs are in
	/// `Scripts/reference-fixtures/evidence/2026-12-29_fma_exact_product/`.
	///
	/// Declared on arm64 only, on purpose. There `Double.addingProduct` is one instruction of the base set. On another
	/// architecture it can compile to a call of the C library's `fma`, and no result of this library may be decided by a
	/// library call; with the declaration absent, no code off arm64 can reach it, now or later.
	#if arch(arm64)
	@inlinable @inline(__always)
	func exactProductByFusedMultiplyAdd(_ x: T, _ y: T) -> DoubleWord<T> {
		let product: T = x * y
		let negated: T = -product
		return DoubleWord(high: product, low: negated.addingProduct(x, y))
	}
	#endif

	/// Whether the fused and the split exact products of `x` and `y` are certain to be the same two words, in binary64:
	/// `2^-960 <= |x y| <= 2^960` for the rounded product, and both operands at most `2^960` in magnitude. That implies both are
	/// finite and not zero, that the splitting does not overflow (it needs operands below `2^996`), that the product does not,
	/// and that `e(x) + e(y) > -963`, inside the `-970` at which the error of a product stops being representable. A NaN fails
	/// every comparison.
	@inlinable @inline(__always)
	func fusedProductIsSafe(_ x: T, _ y: T, product: T) -> Bool {
		let limit: T = T(sign: .plus, exponent: 960, significand: 1)
		let floor: T = T(sign: .plus, exponent: -960, significand: 1)
		let size: T = abs(product)
		return size >= floor && size <= limit && abs(x) <= limit && abs(y) <= limit
	}

	/// `x * y` as a word with no rounding lost, by Dekker's product with Veltkamp's splitting.
	@inlinable @inline(__always)
	func exactProductBySplitting(_ x: T, _ y: T) -> DoubleWord<T> {
		let product: T = x * y
		let left = split(x)
		let right = split(y)
		let highs: T = left.high * right.high
		let first: T = highs - product
		let cross1: T = left.high * right.low
		let cross2: T = left.low * right.high
		let lows: T = left.low * right.low
		let second: T = first + cross1
		let third: T = second + cross2
		return DoubleWord(high: product, low: third + lows)
	}

	/// Renormalises `high + low` where `|high| >= |low|`.
	@inlinable @inline(__always)
	func fastSum(_ high: T, _ low: T) -> DoubleWord<T> {
		let sum: T = high + low
		let remainder: T = sum - high
		return DoubleWord(high: sum, low: low - remainder)
	}

	@inlinable @inline(__always)
	func add(_ x: DoubleWord<T>, _ y: DoubleWord<T>) -> DoubleWord<T> {
		let heads = DoubleWord<T>.exactSum(x.high, y.high)
		let tails = DoubleWord<T>.exactSum(x.low, y.low)
		let middle: T = heads.low + tails.high
		let first = fastSum(heads.high, middle)
		let last: T = first.low + tails.low
		return fastSum(first.high, last)
	}

	@inlinable @inline(__always)
	func add(_ x: DoubleWord<T>, _ y: T) -> DoubleWord<T> {
		let heads = DoubleWord<T>.exactSum(x.high, y)
		let middle: T = heads.low + x.low
		return fastSum(heads.high, middle)
	}

	@inlinable @inline(__always)
	func negate(_ x: DoubleWord<T>) -> DoubleWord<T> {
		DoubleWord(high: -x.high, low: -x.low)
	}

	@inlinable @inline(__always)
	func subtract(_ x: DoubleWord<T>, _ y: DoubleWord<T>) -> DoubleWord<T> {
		add(x, negate(y))
	}

	@inlinable
	func multiply(_ x: DoubleWord<T>, _ y: DoubleWord<T>) -> DoubleWord<T> {
		let head = exactProduct(x.high, y.high)
		let crossLeft: T = x.high * y.low
		let crossRight: T = x.low * y.high
		let cross: T = crossLeft + crossRight
		let low: T = head.low + cross
		return fastSum(head.high, low)
	}

	@inlinable
	func multiply(_ x: DoubleWord<T>, _ y: T) -> DoubleWord<T> {
		let head = exactProduct(x.high, y)
		let cross: T = x.low * y
		let low: T = head.low + cross
		return fastSum(head.high, low)
	}

	/// Whether the working type's format is IEEE binary64: radix 2, 53 significant bits, exponents from -1022 to 1023. It is
	/// the format and not the name that the two-digit divide's bound is derived for, so a type that forwards every operation to
	/// `Double` qualifies, and `Float` and an 80-bit extended type do not.
	@inlinable
	static var hasBinary64Format: Bool {
		T.radix == 2 && T.ulpOfOne.exponent == -52 && T.greatestFiniteMagnitude.exponent == 1023
			&& T.leastNormalMagnitude.exponent == -1022
	}

	/// `x / y` to twice the working precision.
	///
	/// In a type whose format is IEEE binary64 (``hasBinary64Format``: `Double`, and a type that forwards to it) it is two
	/// quotient digits (``divideByTwoDigits(_:_:)``): at most `14u² + 71u³` from exact by the derivation there, for 30
	/// operations and two divisions. Until 2026-12-28 every type took the three quotient digits below, 100 operations and
	/// three divisions, with no bound proved; the largest errors observed are `2.63 u²` for them and `7.72 u²` for the two
	/// digits. Every caller rounds to one word or accumulates at most about thirty million such steps, so either is more than
	/// fifteen binary orders under what it needs (the callers are gone through one by one in `DERIVATION.md`).
	///
	/// In any other format it is the three quotient digits still. The derivation is for binary64: it uses a normalized pair's
	/// `|low| <= u |high|` and Sterbenz's lemma in their binary forms, and its range hypothesis in binary64's exponents.
	/// Nothing has been proved for a decimal type, a `Float` or an 80-bit extended one.
	@inlinable
	func divide(_ x: DoubleWord<T>, _ y: DoubleWord<T>) -> DoubleWord<T> {
		guard !Self.hasBinary64Format else { return divideByTwoDigits(x, y) }
		return divideByThreeDigits(x, y)
	}

	/// `x / y` by three quotient digits of the working type: a first quotient and two corrections, each from the remainder
	/// formed in two words. What every type took until 2026-12-28 and every format but binary64 still takes; no bound is proved
	/// for it (measured in `Double`, the largest error observed is `2.63 u²`).
	@inlinable
	func divideByThreeDigits(_ x: DoubleWord<T>, _ y: DoubleWord<T>) -> DoubleWord<T> {
		let first: T = x.high / y.high
		let firstTimes = multiply(y, first)
		let remainder1 = subtract(x, firstTimes)
		let second: T = remainder1.high / y.high
		let secondTimes = multiply(y, second)
		let remainder2 = subtract(remainder1, secondTimes)
		let third: T = remainder2.high / y.high
		let head = fastSum(first, second)
		return add(head, third)
	}

	/// `x / y` by two quotient digits, for IEEE binary64 arithmetic rounding to nearest: at most `14u² + 71u³` from exact,
	/// relatively (`u = 2^-53`; under `14.01 · 2^-106`), under exactly these hypotheses: `x` and `y` are normalized two-word
	/// numbers, `y` is not zero, nothing is a NaN or an infinity, and the leading words `xh` and `yh` and their quotient
	/// `xh / yh` are each between `2^-900` and `2^900` in magnitude (or `x` is zero, and the result is zero). The second words
	/// may be anything a normalized pair allows, subnormal and zero included.
	///
	/// Outside those hypotheses it gives no signal that it is: a leading word below `2^-900` returns a finite quotient that
	/// can be wrong from its 17th digit (`(2^-1000, 0) / (3, 0)` is `4.3e9 u²` off), a quotient of `2^997` or more returns
	/// `(nan, nan)` though the quotient is finite (the splitting of the first digit overflows), and a zero or subnormal divisor
	/// returns `nan`. The callers keep their operands inside: see `DERIVATION.md`, "Outside the domain".
	///
	/// The steps, with `RN` rounding to nearest: `t1 = RN(xh / yh)`; `r = y · t1` as two words (``multiply(_:_:)-(_,T)``);
	/// `p = xh - rh`; `d = RN(xl - rl)`; `δ = RN(p + d)`; `t2 = RN(δ / yh)`; the result is the exact sum `t1 + t2` renormalized.
	/// This is Algorithm 17 of Joldes, Muller and Popescu (ACM TOMS 44(2), 2017) with their Algorithm 8 for the product, where
	/// they prove `15u² + 56u³` with their Algorithm 7. The derivation of the bound for these exact steps is
	/// `Scripts/reference-fixtures/evidence/2026-12-28_two_word_divide/DERIVATION.md`; in outline:
	///
	/// 1. Write `x = xh (1 + μ)`, `y = yh (1 + ν)`, `|μ|, |ν| <= u` (a normalized pair has `|low| <= u |high|`), and
	///    `t1 = (xh / yh)(1 + ε1)`, `|ε1| <= u`. Then the true remainder `ρ = x - y t1 = xh (μ - ν - ε1 - ν ε1)` has
	///    `|ρ| <= (3u + u²) |xh|`.
	/// 2. The product: `yh t1 = ch + c1` exactly (Dekker), `c2 = RN(yl t1)`, `c3 = RN(c1 + c2)`, `r = ch + c3` exactly. Its
	///    error is at most `u² + (2u² + 2u³)` of `|yh t1|`, so `r = y t1 (1 + ε2)` with `|ε2| <= 3u² + 6u³`.
	/// 3. `rh` is within `4u` of `xh` relatively, so `p = xh - rh` is exact (Sterbenz). `d` rounds a number of magnitude at most
	///    `(2u + 4u²)|xh|`, an error of at most `(2u² + 4u³)|xh|`; `δ` rounds one of at most `(3u + 6u² + 17u³)|xh|`, an error of
	///    at most `(3u² + 6u³ + 17u⁴)|xh|`. With the product's `(3u² + 13u³)|xh|`: `δ = ρ + E`, `|E| <= (8u² + 24u³)|xh|`.
	/// 4. `x / y - (t1 + t2) = ρ / y - (ρ + E)(1 + ε5) / yh`, `|ε5| <= u`, which is `ρ (1/y - 1/yh) - ρ ε5 / yh - E (1 + ε5) / yh`:
	///    at most `[(3u² + 7u³) + (3u² + u³) + (8u² + 33u³)] |xh / yh| <= (14u² + 42u³)|xh / yh|`, and
	///    `|x / y| >= (1 - 2u)|xh / yh|`. So the relative error is at most `14u² + 71u³`.
	/// 5. `|t2| <= 4u |t1|`, so the last sum is exact and the pair is normalized.
	///
	/// The bound is a proof; the measurement is only a check on it. The largest error observed is `7.72 u²`, at a pair an
	/// independent reviewer's hill-climb found (it is a case of `TwoWordDivideDumpTests`); the largest among 4.3 million drawn
	/// pairs held to exact rational arithmetic is `6.85 u²`, where three quotient digits' largest is `2.63 u²`
	/// (`check_two_word_divide.py`; `RESULT.txt` in that directory). Neither figure is a supremum.
	@inlinable
	func divideByTwoDigits(_ x: DoubleWord<T>, _ y: DoubleWord<T>) -> DoubleWord<T> {
		let first: T = x.high / y.high
		let product = multiply(y, first)
		let headGap: T = x.high - product.high
		let tailGap: T = x.low - product.low
		let remainder: T = headGap + tailGap
		let second: T = remainder / y.high
		return fastSum(first, second)
	}

	/// `1 / y`.
	@inlinable
	func reciprocal(_ y: DoubleWord<T>) -> DoubleWord<T> {
		divide(DoubleWord(high: 1, low: 0), y)
	}

	/// `x / y` for a divisor of one word, by two quotient digits of the working type.
	@inlinable
	func divide(_ x: DoubleWord<T>, _ y: T) -> DoubleWord<T> {
		let first: T = x.high / y
		let product = exactProduct(first, y)
		let headGap: T = x.high - product.high
		let tailGap: T = x.low - product.low
		let remainder: T = headGap + tailGap
		let second: T = remainder / y
		return fastSum(first, second)
	}

	/// Whether a positive `value` and its reciprocal can both be split without overflow: Veltkamp's splitting multiplies by
	/// ``splitter``, and a product that overflows turns every word made from it into `nan`.
	@inlinable
	func canSplitWithReciprocal(_ value: T) -> Bool {
		let bound: T = T.greatestFiniteMagnitude / (4 * splitter)
		guard value.isFinite, value > T.zero, value < bound else { return false }
		let reciprocal: T = 1 / value
		return reciprocal < bound
	}

	/// The factor of a recurrence: `value` and its reciprocal as two words, or, where `value` cannot be split
	/// (``canSplitWithReciprocal(_:)``), its leading word alone and the reciprocal of that, used in the working type's own arithmetic.
	@inlinable
	func recurrenceFactor(_ value: DoubleWord<T>) -> RecurrenceFactor<T> {
		guard canSplitWithReciprocal(value.high) else {
			let single = DoubleWord<T>(high: value.high, low: 0)
			return RecurrenceFactor(word: single, inverse: DoubleWord(high: 1 / value.high, low: 0), twoWords: false)
		}
		return RecurrenceFactor(word: value, inverse: reciprocal(value), twoWords: true)
	}

	/// `value * factor / divisor`.
	@inlinable
	func scale(_ value: DoubleWord<T>, by factor: RecurrenceFactor<T>, over divisor: T) -> DoubleWord<T> {
		guard factor.twoWords else {
			let product: T = value.high * factor.word.high
			return DoubleWord(high: product / divisor, low: 0)
		}
		return divide(multiply(value, factor.word), divisor)
	}
}

/// A positive number that a recurrence multiplies and divides by at every step, with its reciprocal: see
/// ``DoubleWordArithmetic/recurrenceFactor(_:)``.
///
/// A recurrence of `k` steps raises its factor to the `k`th power, so a factor held in one word puts `k` times that word's rounding
/// into the last term (a relative `k ε / 2`: thousands of units in the last place over the window of a non-central distribution at a
/// non-centrality of a few thousand). Held to two words the factor's own error is `ε²`.
@usableFromInline
struct RecurrenceFactor<T: Real> {
	/// The factor.
	@usableFromInline let word: DoubleWord<T>
	/// Its reciprocal.
	@usableFromInline let inverse: DoubleWord<T>
	/// Whether both are two words; `false` where the factor is too large or too small to split, and one word is used.
	@usableFromInline let twoWords: Bool

	/// A factor from its parts.
	@inlinable
	init(word: DoubleWord<T>, inverse: DoubleWord<T>, twoWords: Bool) {
		self.word = word
		self.inverse = inverse
		self.twoWords = twoWords
	}
}

/// A two-word number times a power of the radix that is carried apart: `word · radix^exponent`.
///
/// A step term of an incomplete function, a Poisson weight far from its mode, or a power such as `(x / x0)^a` at a shape in the
/// thousands can each be far outside the range of the working type while the product that is wanted is not. Carried this way a
/// product can neither underflow nor overflow on the way, a result under the smallest normal number is rounded once, at the end,
/// and no bit is lost to a subnormal intermediate. ``DoubleWordArithmetic/normalized(_:)`` keeps the word within `radix^±64`, where
/// Dekker's products are exact.
@usableFromInline
struct ScaledWord<T: Real> {
	/// The significant digits, as two words.
	@usableFromInline var word: DoubleWord<T>
	/// The power of the radix that multiplies them.
	@usableFromInline var exponent: Int

	/// `word · radix^exponent`.
	@inlinable
	init(word: DoubleWord<T>, exponent: Int) {
		self.word = word
		self.exponent = exponent
	}
}

extension DoubleWordArithmetic {
	/// `radix^n`, exact for an `n` within the type's exponent range.
	@inlinable
	func radixPower(_ n: Int) -> T {
		T(sign: .plus, exponent: T.Exponent(n), significand: 1)
	}

	/// `value · radix^n`, the power applied in pieces of at most 256 so that none of them overflows or underflows on its own. The
	/// odd piece goes first and every later one is a full 256, so only the last multiplication can land below the smallest normal
	/// number, and a subnormal result is rounded once.
	@inlinable
	func shifted(_ value: T, by n: Int) -> T {
		var result: T = value
		var remaining = n
		let first = remaining % 256
		if first != 0 {
			result *= radixPower(first)
			remaining -= first
		}
		// At most `|n| / 256` passes; a result that has reached zero or infinity stays there.
		while remaining != 0, result != T.zero, result.isFinite {
			let step = remaining > 0 ? 256 : -256
			result *= radixPower(step)
			remaining -= step
		}
		return result
	}

	/// `s` with its word brought within `radix^±64` and the difference moved to the exponent.
	@inlinable
	func normalized(_ s: ScaledWord<T>) -> ScaledWord<T> {
		let high: T = s.word.high
		guard high != T.zero, high.isFinite else { return s }
		let size = Int(high.exponent)
		guard size > 64 || size < -64 else { return s }
		return ScaledWord(word: DoubleWord(high: shifted(high, by: -size), low: shifted(s.word.low, by: -size)), exponent: s.exponent + size)
	}

	/// A two-word number as a scaled one.
	@inlinable
	func scaled(_ word: DoubleWord<T>) -> ScaledWord<T> {
		normalized(ScaledWord(word: word, exponent: 0))
	}

	/// A one-word number as a scaled one.
	@inlinable
	func scaled(_ value: T) -> ScaledWord<T> {
		normalized(ScaledWord(word: DoubleWord(high: value, low: 0), exponent: 0))
	}

	/// The scaled number as one word of the working type, rounded once: zero or infinity where it is outside the type's range.
	@inlinable
	func collapsed(_ s: ScaledWord<T>) -> T {
		let leading: T = shifted(s.word.high, by: s.exponent)
		// Beyond the type's range the second word may overflow with the other sign, and the sum of two infinities is not a number.
		guard leading.isFinite else { return leading }
		return leading + shifted(s.word.low, by: s.exponent)
	}

	/// The scaled number as two words of the working type: for a number known to be within the type's range.
	@inlinable
	func collapsedWord(_ s: ScaledWord<T>) -> DoubleWord<T> {
		DoubleWord(high: shifted(s.word.high, by: s.exponent), low: shifted(s.word.low, by: s.exponent))
	}

	/// `1 - s` for a scaled `s` in [0, 1], as a scaled number.
	@inlinable
	func complement(_ s: ScaledWord<T>) -> ScaledWord<T> {
		scaled(subtract(DoubleWord(high: 1, low: 0), collapsedWord(s)))
	}

	@inlinable
	func multiply(_ a: ScaledWord<T>, _ b: ScaledWord<T>) -> ScaledWord<T> {
		normalized(ScaledWord(word: multiply(a.word, b.word), exponent: a.exponent + b.exponent))
	}

	@inlinable
	func multiply(_ a: ScaledWord<T>, _ b: DoubleWord<T>) -> ScaledWord<T> {
		normalized(ScaledWord(word: multiply(a.word, b), exponent: a.exponent))
	}

	@inlinable
	func multiply(_ a: ScaledWord<T>, _ b: T) -> ScaledWord<T> {
		normalized(ScaledWord(word: multiply(a.word, b), exponent: a.exponent))
	}

	@inlinable
	func divide(_ a: ScaledWord<T>, _ b: T) -> ScaledWord<T> {
		normalized(ScaledWord(word: divide(a.word, b), exponent: a.exponent))
	}

	@inlinable
	func divide(_ a: ScaledWord<T>, _ b: ScaledWord<T>) -> ScaledWord<T> {
		normalized(ScaledWord(word: divide(a.word, b.word), exponent: a.exponent - b.exponent))
	}

	/// `a + b`. A term more than three times the type's precision below the other, in digits of the radix, cannot reach its two
	/// words and is left out.
	@inlinable
	func add(_ a: ScaledWord<T>, _ b: ScaledWord<T>) -> ScaledWord<T> {
		if a.word.high == T.zero { return b }
		if b.word.high == T.zero { return a }
		let digits = -Int(T.ulpOfOne.exponent)
		let reach = 3 * digits + 130
		let gap = b.exponent - a.exponent
		if gap > reach { return b }
		if gap < -reach { return a }
		if gap >= 0 {
			let aligned = DoubleWord<T>(high: shifted(a.word.high, by: -gap), low: shifted(a.word.low, by: -gap))
			return normalized(ScaledWord(word: add(aligned, b.word), exponent: b.exponent))
		}
		let aligned = DoubleWord<T>(high: shifted(b.word.high, by: gap), low: shifted(b.word.low, by: gap))
		return normalized(ScaledWord(word: add(a.word, aligned), exponent: a.exponent))
	}

	/// `a / b` as one word, zero or infinity where the quotient is outside the type's range: for comparing two scaled numbers.
	@inlinable
	func ratio(_ a: ScaledWord<T>, to b: ScaledWord<T>) -> T {
		let leading: T = a.word.high / b.word.high
		return shifted(leading, by: a.exponent - b.exponent)
	}

	/// `z^n` for a whole `n >= 0`, by binary powering: each product costs `ε²`, and an error in `z` is multiplied by `n`.
	@inlinable
	func power(_ z: ScaledWord<T>, _ n: Int) -> ScaledWord<T> {
		var result = ScaledWord<T>(word: DoubleWord(high: 1, low: 0), exponent: 0)
		var base = z
		var remaining = n
		while remaining > 0 {
			if remaining & 1 == 1 { result = multiply(result, base) }
			remaining >>= 1
			if remaining > 0 { base = multiply(base, base) }
		}
		return result
	}

	/// `z^s` for a positive `z` and any `s >= 0` below 2^41; `nil` for any other `s`. See ``power(_:whole:fraction:)``.
	func power(_ z: ScaledWord<T>, exponent s: T) -> ScaledWord<T>? {
		guard s >= T.zero, let whole = wholeNumberFloor(s) else { return nil }
		return power(z, whole: whole, fraction: s - T(whole))
	}

	/// `z^(whole + fraction)` for a positive `z`, a whole number `whole >= 0` and a `fraction` in [0, 1): the whole part by
	/// ``power(_:_:)``; a fraction of one half by a two-word square root; and any other fraction as `exp(f ln z)` with the
	/// logarithm and the exponential both two words (``logarithm(_:)``, ``exponentialScaled(_:)``). Only where `z` is outside the
	/// type's range, or within `1 / ε²` of its smallest normal number, is the fractional power the type's own, one word. `nil` for a `z` that
	/// is not positive.
	///
	/// Until 2026-12-25 every fraction but one half was the type's own power, right to a unit or so in the last place. A step
	/// term with that error is harmless where it is the answer and not where the answer is its complement: `Q(a, x)` at a shape
	/// of 0.056 and `x` = 0.85 is `1 - P` with `P` = 0.983, sixty times the term's error, and measured 21.6 units in the last
	/// place in `Double` (34 for the incomplete beta) on the 2,000 drawn shapes of `hoistedConstantDraws.json`. The fixtures of
	/// `centralIncomplete.json` have shapes that are whole numbers of sixteenths, most of them halves, and did not show it.
	///
	/// A power `x^a` of the argument of an incomplete function, written `exp(a ln x)`, has the relative error of `a ln x` times `ε`:
	/// `25 ln y` is 248 at `y` = 5e-5.
	func power(_ z: ScaledWord<T>, whole: Int, fraction: T) -> ScaledWord<T>? {
		guard whole >= 0, fraction >= T.zero, z.word.high > T.zero else { return nil }
		let wholePart = power(z, whole)
		guard fraction > T.zero else { return wholePart }
		let half: T = 1 / T(2)
		if fraction == half {
			// An odd exponent of the radix goes into the word first: the root of the radix is not a number of the type.
			var word = z.word
			var exponent = z.exponent
			if exponent % 2 != 0 {
				word = DoubleWord(high: shifted(word.high, by: 1), low: shifted(word.low, by: 1))
				exponent -= 1
			}
			let root = ScaledWord<T>(word: squareRoot(word), exponent: exponent / 2)
			return multiply(wholePart, root)
		}
		// Any other fraction, to two words wherever `z` is a number of the type with both its words: z^f = exp(f ln z).
		let inRange = collapsedWord(z)
		let smallest: T = T.leastNormalMagnitude / (T.ulpOfOne * T.ulpOfOne)
		if inRange.high.isFinite, inRange.high > smallest, let logarithm = logarithm(inRange) {
			return multiply(wholePart, exponentialScaled(multiply(logarithm, fraction)))
		}
		let leading: T = collapsed(ScaledWord(word: DoubleWord(high: z.word.high, low: 0), exponent: z.exponent))
		guard leading > T.zero, leading.isFinite else { return nil }
		let partial: T = T.pow(leading, fraction)
		let relative: T = fraction * z.word.low / z.word.high
		return multiply(wholePart, partial + partial * relative)
	}

	/// `ln(w)` for a positive two-word `w`, to two words: the type's logarithm of the leading word and one Newton step,
	/// `ln w = L + ln(w e^(-L))`, where `w e^(-L) = 1 + δ` with `δ` of the size of `ε` and `ln(1 + δ) = δ - δ²/2` to `ε³`. `nil`
	/// for a `w` that is not positive and finite.
	func logarithm(_ w: DoubleWord<T>) -> DoubleWord<T>? {
		guard w.high > T.zero, w.high.isFinite else { return nil }
		let first: T = T.log(w.high)
		guard first.isFinite else { return nil }
		let back = collapsedWord(multiply(exponentialScaled(DoubleWord(high: -first, low: 0)), w))
		let excess = add(back, T(-1))
		let square = multiply(excess, excess)
		let correction = subtract(excess, multiply(square, T(1) / T(2)))
		return add(correction, first)
	}

	/// `e^r` for a two-word `r` of any size, with its exponent carried apart: `e` or `1 / e` to the whole number nearest `|r|` by
	/// ``power(_:_:)``, times ``exponential(_:)`` of what is left, at most one half.
	func exponentialScaled(_ r: DoubleWord<T>) -> ScaledWord<T> {
		let half: T = T(1) / T(2)
		let size: T = abs(r.high)
		guard size > half, let count = wholeNumberFloor(size + half, bits: 52) else {
			return scaled(exponential(r))
		}
		let signedCount: T = r.high < T.zero ? -T(count) : T(count)
		let rest = add(r, -signedCount)
		let base = r.high < T.zero ? reciprocal(euler) : euler
		return multiply(power(scaled(base), count), exponential(rest))
	}

	/// The square root of a positive two-word number, to two words: the type's root of the leading word and one Newton step
	/// from the exact square of that root.
	func squareRoot(_ value: DoubleWord<T>) -> DoubleWord<T> {
		let root: T = T.sqrt(value.high)
		guard root > T.zero, root.isFinite, canSplitWithReciprocal(root) else { return DoubleWord(high: root, low: 0) }
		let square = exactProduct(root, root)
		let residual: T = (value.high - square.high) + (value.low - square.low)
		return fastSum(root, residual / (2 * root))
	}

	/// `e^r` for a two-word `r` of magnitude at most one, to two words, by its series (41 terms reach 1e-50 at `r` = 1).
	func exponential(_ r: DoubleWord<T>) -> DoubleWord<T> {
		var term = DoubleWord<T>(high: 1, low: 0)
		var sum = DoubleWord<T>(high: 1, low: 0)
		let floor: T = T.ulpOfOne * T.ulpOfOne / 16
		for k in 1...80 {
			term = divide(multiply(term, r), T(k))
			sum = add(sum, term)
			if abs(term.high) < floor { break }
		}
		return sum
	}

	/// `arctan(1 / q)` for a whole `q >= 2`, to two words, by its series `1/q - 1/(3 q³) + 1/(5 q⁵) - …`.
	func arctangentOfReciprocal(_ q: Int) -> DoubleWord<T> {
		let divisor: T = T(q)
		let square: T = T(q * q)
		var power = divide(DoubleWord<T>(high: 1, low: 0), divisor)
		var sum = power
		let floor: T = T.ulpOfOne * T.ulpOfOne / 16
		// 1 / 5^(2k + 1) is under 1e-70 at k = 50.
		for k in 1...120 {
			power = divide(power, square)
			let term = divide(power, T(2 * k + 1))
			sum = k % 2 == 1 ? subtract(sum, term) : add(sum, term)
			if term.high < floor { break }
		}
		return sum
	}

	/// `π` as two words, by Machin's formula `π = 16 arctan(1/5) - 4 arctan(1/239)`: the type's own `π` is one word, and half a
	/// unit in its last place is a quarter of one in every `1 / sqrt(2π a)`.
	@inlinable
	func piWord() -> DoubleWord<T> { pi }

	/// ``piWord()``, derived.
	func derivedPi() -> DoubleWord<T> {
		let first = multiply(arctangentOfReciprocal(5), T(16))
		let second = multiply(arctangentOfReciprocal(239), T(4))
		return subtract(first, second)
	}

	/// Euler's `e` as two words, by its series: the type's own `exp(1)` is one word.
	@inlinable
	func eulerWord() -> DoubleWord<T> { euler }

	/// ``eulerWord()``, derived.
	func derivedEuler() -> DoubleWord<T> {
		var term = DoubleWord<T>(high: 1, low: 0)
		var sum = DoubleWord<T>(high: 1, low: 0)
		let floor: T = T.ulpOfOne * T.ulpOfOne / 16
		// 1/k! is under 1e-68 at k = 52.
		for k in 1...80 {
			term = divide(term, T(k))
			sum = add(sum, term)
			if term.high < floor { break }
		}
		return sum
	}
}

/// The two-word arithmetic of each type other than `Double`, derived once.
///
/// A generic function cannot hold a stored constant per type, so the constants are kept here by the type's identity.
// Justification: the only mutable state is the dictionary, and every read and write of it is inside `lock`.
@usableFromInline
final class TwoWordConstantCache: @unchecked Sendable {
	/// The one cache.
	@usableFromInline static let shared = TwoWordConstantCache()
	private let lock = NSLock()
	private var known: [ObjectIdentifier: Any] = [:] // Justification: guarded by `lock` in `arithmetic(_:)`, its only user.

	/// The arithmetic of `T`: what ``DoubleWordArithmetic/derived()`` returns, computed on the first request.
	@usableFromInline
	func arithmetic<T: Real>(_ type: T.Type) -> DoubleWordArithmetic<T> {
		let key = ObjectIdentifier(type)
		lock.lock()
		let found = known[key] as? DoubleWordArithmetic<T>
		lock.unlock()
		if let found { return found }
		// Derived outside the lock: two threads may both derive it, and both store the same value.
		let made = DoubleWordArithmetic<T>.derived()
		lock.lock()
		known[key] = made
		lock.unlock()
		return made
	}
}
