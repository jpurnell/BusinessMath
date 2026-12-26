//
//  discreteProbabilitiesInDouble.swift
//  BusinessMath
//
//  Created 2026-12-25. The discrete probabilities at ordinary counts in `Double`, by a short two-word evaluation.
//

import Foundation
import Numerics

/// The discrete probabilities in `Double` at counts up to 1,024, each as a handful of two-word products: a tabulated constant,
/// one or two whole powers by repeated squaring, and (for the Poisson) an exponential of a number below 1/256.
///
/// ## Why this exists
///
/// The general evaluations (``incompleteGammaStepTermScaled(shape:argument:arithmetic:)``,
/// ``incompleteBetaStepTermScaled(a:b:x:y:arithmetic:)``) are built for any real shape below 2^52: Stirling's remainder in two
/// words after lifting the shape to 40 by a product, a two-word logarithm and exponential for a fractional power, an exponential
/// by a series of up to 80 two-word terms, and every number carried with its exponent apart. That is about 9,000 floating-point
/// operations a call (counted 2026-12-25 on `poisson(k, µ: 3.5)` and `(k, 20.25)`), where the logarithm form it replaced used
/// seven. At a whole count none of it is needed: the part of the probability that is hard to form, `k^k e^-k / k!`, depends on
/// the count alone and is a constant.
///
/// ## The forms
///
/// With `S(k) = k^k e^-k / k!` (``TwoWordTables/modeTerms``, and its reciprocal ``TwoWordTables/inverseModeTerms``; the same
/// function at half-integers, ``TwoWordTables/halfModeTerms``, serves the incomplete gamma's step term there):
///
/// - Poisson: `e^-µ µ^k / k! = S(k) · (µ/k)^k · e^(k - µ)`.
/// - Binomial: `C(n, k) s^k f^(n-k) = S(k) S(n-k) / S(n) · (n s / k)^k · (n f / (n - k))^(n-k)`, for any positive `s` and `f`.
/// - Negative binomial: `C(k + s - 1, k) p^s q^k = s / (k + s)` times the binomial term of `s` successes in `k + s` trials.
/// - Hypergeometric: `b(x; r) · b(n - x; N - r) · S(N) / (S(n) S(N - n))` with the binomial terms `b` at `s = n/N` and
///   `f = (N - n)/N`. Loader's identity `b(x; r) b(n - x; N - r) / b(n; N)` holds for any `s` and `f` whatever, because their
///   powers cancel; and `b(n; N)` at these is `S(n) S(N - n) / S(N)` times `(N s / n)^n (N f / (N - n))^(N - n)`, which is one to
///   within `2 N` times the rounding of the two quotients.
/// - Geometric: `(1 - p)^(k - 1) p`.
///
/// Each factor is near one where the probability is not negligible, so nothing overflows; where a factor would leave
/// `2^±900` the function returns `nil` and the caller takes the general evaluation.
///
/// ## Error bounds (proved, for IEEE binary64 rounding to nearest, with no underflow or overflow)
///
/// Write `u = 2^-53`. The two-word operations of ``DoubleWordArithmetic`` are, operation for operation, algorithms of Joldes,
/// Muller and Popescu, "Tight and rigorous error bounds for basic building blocks of double-word arithmetic", ACM TOMS 44(2),
/// 2017, whose relative error bounds are: a two-word number times a word (their Algorithm 8), `3u²`; over a word (Algorithm 15),
/// `3u²`; times a two-word number (Algorithm 10), `7u²`; plus a word (Algorithm 4), `2u²`; plus a two-word number of the same
/// sign (Algorithm 6), `3u² + 13u³`. The exact product inside them is Dekker's, by Veltkamp's splitting, which is exact below
/// `2^996`. Every function here returns `nil` unless each intermediate is between `2^-960` and `2^960`, which keeps the
/// operations inside those bounds' hypotheses (a second word below the normal range costs at most `2^-1074` absolutely, under
/// `2^-114` of a number above `2^-960`).
///
/// 1. **A whole power** ``power(_:_:)``, `z^n` by binary powering. An error `ε` in `z` is `nε` in `z^n` to first order, and
///    each of the at most `2 log2 n` products adds `7u²`, raised to at most the remaining power: in all at most
///    `n (ε + 7u²)(1 + n(ε + 7u²))`.
/// 2. **The exponential** ``exponential(_:)``, `e^x = 2^q · 2^(j/128) · e^r` with `x = (128 q + j) C + r`, `C = ln 2 / 128`.
///    `count = RN(x · 128/ln 2)` is a whole number of magnitude below `2^18`, and `C` is held as `C1 + C2` with `C1` of 35
///    significant bits, so `count · C1` is exact. `x - count · C1` is exact too: where `count` is not zero, `|x| >= 2^-9`, so
///    both numbers are multiples of `2^-61`, and their difference is below `0.0027082 < 2^-8 = 2^53 · 2^-61`. The rest of the
///    reduction, `x.low - count · C2`, is two roundings of a number below `2.1e-8` and `count` times the rounding of `C2` itself
///    (`2^-53 |C2|`, under `1.2e-29`): an error under `7e-24`. So `r` is known as
///    two words with `|r| <= 0.0027078`, and `e^r = 1 + r + P(t)`, `P(t) = t²/2 + … + t^7/7!`, `t = RN(r)`. The series' tail is
///    under `|r|^8 / 8! · 1.001 < 7.3e-26`. `P` is evaluated by Horner's rule in one word: the bracket `1/2 + t(1/6 + …)` is
///    right to `1.02u`, the square to `u`, their product adds `u`, and `t` for `r` costs `2u` more, `5.1u` in all of a number
///    below `r² e^|r| / 2 < 3.68e-6`: `2.1e-21`. The two one-word additions that join `P` to the exact `1 + r.high` round a
///    number below `3.68e-6` each: `8.2e-22`. In all `|error| < 2.92e-21`, and `e^r >= 0.9972`, so the relative error is below
///    `2^-68`. The table's root is right to `2^-106` and one two-word product joins them: `e^x / 2^q` is right to `2^-67.9`.
/// 3. **The Poisson term** ``poissonTerm(count:mean:)``. `µ/k` to `3u²`, its `k`th power to `1,024 · 10u² < 2^-92`, `k - µ`
///    exactly (a sum of two words), its exponential to `2^-67.9`, the table to `2^-106`, two products at `7u²`: `2^-67.8`.
/// 4. **The binomial term** ``binomialTerm(trials:successes:success:failure:)``. `n s / k` and `n f / (n - k)` to `6u²` beyond
///    the error of `s` and `f` themselves, their powers (exponents summing to `n <= 1,024`) to `1,024 · 13u² < 2^-92`, three
///    table entries and four products: `2^-91` beyond `n` times the error of `s` and `f`. In ``binomial(trials:successes:p:)``
///    `s = p` and `f = 1 - p` are exact (the difference is a sum of two words). In ``hypergeometric(total:marked:draws:count:)``
///    the identity holds for the rounded quotients exactly, and the missing third term is one to `2 · 1,024 · 3.1u² < 2^-93`.
/// 5. **The Poisson sums** ``poissonLowerTail(through:mean:)`` and ``poissonUpperTail(from:mean:)``. Each term is the last
///    times a word over a word (`6u²` a step, at most 256 steps), all of one sign, added in two words (`3.1u²` each): the sum is
///    right to `2^-67.8 + 256 · 9.1u² < 2^-67.7`. A sum stopped early stops where the ratio of successive terms is at most one
///    half and stays so, and the last term is under `2^-70` of the sum, so what is left is under `2^-70` of it. The upper tail
///    at a count not above the mean is one less the lower sum, and is at least one half there (the Poisson's median is at least
///    `µ - ln 2`: Choi, "On the medians of gamma distributions and an equation of Ramanujan", Proc. AMS 121, 1994), so its
///    relative error is at most twice the lower sum's.
///
/// The leading word of a two-word number is the two words' sum rounded to nearest, so a result here is the exact value
/// rounded to nearest wherever that value is further than `2^-67.7` of itself from a midpoint between two `Double`s, and one
/// neighbour or the other within `2^-14` of a unit in the last place of the midpoint otherwise: **at most `0.5001` units in the
/// last place from exact** for the Poisson forms and `0.5 + 2^-30` for the others (the geometric's power may be the 2^20th).
enum DoubleDiscrete {
	typealias Word = DoubleWord<Double>

	static let arithmetic = DoubleWordArithmetic<Double>()

	/// The largest count the tables reach.
	static let largestCount: Int = 1024

	/// The magnitude, as a power of two, that no intermediate may pass.
	static let rangeLimit: Double = 900

	/// `2^-960` and `2^960`: every product is checked against them.
	static let smallest: Double = 0x1p-960
	static let largest: Double = 0x1p960

	/// The two words at `index` of a table laid out as ``TwoWordTables/modeTerms`` is.
	@inline(__always)
	static func word(_ table: [UInt64], _ index: Int) -> Word {
		Word(high: Double(bitPattern: table[2 * index]), low: Double(bitPattern: table[2 * index + 1]))
	}

	/// Bounds on `log2 x` for a positive finite `x = m · 2^e`, `1 <= m < 2`: `e + (m - 1) <= log2 x <= e + min(1, 1.4427 (m - 1))`,
	/// because `log2` is concave on `[1, 2]`, where it meets its chord `m - 1` at both ends and lies below its tangent at one.
	@inline(__always)
	static func logTwoBounds(_ x: Double) -> (low: Double, high: Double) {
		let exponent: Double = Double(x.exponent)
		let excess: Double = x.significand - 1
		let tangent: Double = 1.4427 * excess
		return (exponent + excess, exponent + Swift.min(1, tangent))
	}

	/// `x · y`, or `nil` where the product leaves `[2^-960, 2^960]`.
	@inline(__always)
	static func times(_ x: Word, _ y: Word) -> Word? {
		let product = arithmetic.multiply(x, y)
		guard product.high >= smallest, product.high <= largest else { return nil }
		return product
	}

	/// `z^n` for a positive two-word `z` and a whole `n >= 0`, by binary powering; `nil` where it would leave `2^±900`.
	static func power(_ z: Word, _ n: Int) -> Word? {
		guard n >= 0, z.high > 0, z.high.isFinite else { return nil }
		let bounds = logTwoBounds(z.high)
		let count: Double = Double(n)
		guard count * bounds.low >= -rangeLimit, count * bounds.high <= rangeLimit else { return nil }
		var result = Word(high: 1, low: 0)
		var base = z
		var remaining = n
		while remaining > 0 {
			if remaining & 1 == 1 { result = arithmetic.multiply(result, base) }
			remaining >>= 1
			if remaining > 0 { base = arithmetic.multiply(base, base) }
		}
		return result
	}

	/// `e^x` for a two-word `x` of magnitude at most 1,100, as `word · 2^exponent` with `word` in `[0.99, 2.01]`; `nil` beyond.
	static func exponential(_ x: Word) -> (word: Word, exponent: Int)? {
		guard abs(x.high) <= 1100 else { return nil }
		let stepHigh: Double = Double(bitPattern: TwoWordTables.logTwoOver128High)
		let stepLow: Double = Double(bitPattern: TwoWordTables.logTwoOver128Low)
		let perUnit: Double = 184.6649652337873 // 128 / ln 2
		let count: Double = (x.high * perUnit).rounded()
		let reducedHigh: Double = x.high - count * stepHigh
		let reducedLow: Double = x.low - count * stepLow
		let t: Double = reducedHigh + reducedLow
		// P(t) = t²/2 + t³/6 + … + t^7/7!, by Horner's rule.
		let sixth: Double = 1.0 / 5040.0
		let fifth: Double = 1.0 / 720.0 + t * sixth
		let fourth: Double = 1.0 / 120.0 + t * fifth
		let third: Double = 1.0 / 24.0 + t * fourth
		let second: Double = 1.0 / 6.0 + t * third
		let bracket: Double = 0.5 + t * second
		let square: Double = t * t
		let polynomial: Double = square * bracket
		let leading = Word.exactSum(1, reducedHigh)
		let rest: Double = reducedLow + polynomial
		let tail: Double = leading.low + rest
		let series = arithmetic.fastSum(leading.high, tail)
		let whole: Int = Int(count)
		let index: Int = whole & 127
		let exponent: Int = (whole - index) / 128
		return (arithmetic.multiply(word(TwoWordTables.rootsOfTwo, index), series), exponent)
	}

	/// `word · 2^exponent` as a `Double`, the two words' sum rounded to nearest; `nil` where it is below `2^-960` or the exponent is
	/// past 1,000 either way.
	@inline(__always)
	static func finish(_ word: Word, exponent: Int) -> Double? {
		guard exponent >= -1000, exponent <= 1000 else { return nil }
		let scale: Double = Double(sign: .plus, exponent: exponent, significand: 1)
		let value: Double = word.high * scale
		guard value >= smallest, value <= largest else { return nil }
		return value
	}

	// MARK: Poisson

	/// `e^-µ µ^k / k!` as `word · 2^exponent`, for `0 <= k <= 1,024` and `2^-64 <= µ <= 1,024`; `nil` otherwise or out of range.
	static func poissonTerm(count k: Int, mean: Double) -> (word: Word, exponent: Int)? {
		poissonTerm(count: k, mean: Word(high: mean, low: 0))
	}

	/// ``poissonTerm(count:mean:)`` at a two-word mean: `k - µ` is then one exact sum and one two-word addition (`2u²`), which is
	/// an error of `2u² |k - µ| <= 2^-95` in the exponent and so in the term.
	static func poissonTerm(count k: Int, mean: Word) -> (word: Word, exponent: Int)? {
		guard k >= 0, k <= largestCount, mean.high >= 0x1p-64, mean.high <= 1024 else { return nil }
		guard k > 0 else { return exponential(arithmetic.negate(mean)) }
		let count: Double = Double(k)
		let ratio = arithmetic.divide(mean, count)
		guard let raised = power(ratio, k) else { return nil }
		let gap = arithmetic.add(Word.exactSum(count, -mean.high), -mean.low)
		guard let growth = exponential(gap) else { return nil }
		guard let atMode = times(word(TwoWordTables.modeTerms, k), raised), let value = times(atMode, growth.word) else { return nil }
		return (value, growth.exponent)
	}

	/// `P(X = k)` for a Poisson of mean `µ`.
	static func poisson(count k: Int, mean: Double) -> Double? {
		guard let term = poissonTerm(count: k, mean: mean) else { return nil }
		return finish(term.word, exponent: term.exponent)
	}

	/// The sum of the Poisson terms from `k` down, as `word · 2^exponent`: `P(X <= k)`. For `k <= 128` and `µ <= 100`.
	static func poissonLowerSum(through k: Int, mean: Double) -> (word: Word, exponent: Int)? {
		guard k >= 0, k <= 128, mean <= 100, let anchor = poissonTerm(count: k, mean: mean) else { return nil }
		var term = anchor.word
		var sum = term
		var index = k
		let negligible: Double = 0x1p-70
		while index > 0 {
			// t(j - 1) = t(j) · j / µ
			term = arithmetic.divide(arithmetic.multiply(term, Double(index)), mean)
			index -= 1
			sum = arithmetic.add(sum, term)
			// Below here every ratio j / µ is at most one half, so what is left is at most this term.
			if Double(2 * index) <= mean, term.high < negligible * sum.high { break }
		}
		return (sum, anchor.exponent)
	}

	/// `P(X <= k)` for a Poisson of mean `µ`.
	static func poissonLowerTail(through k: Int, mean: Double) -> Double? {
		guard let sum = poissonLowerSum(through: k, mean: mean), let value = finish(sum.word, exponent: sum.exponent) else { return nil }
		return Swift.min(value, 1)
	}

	/// `P(X >= k)` for a Poisson of mean `µ <= 100`: one less the lower sum where `k <= µ`, the terms from `k` up otherwise.
	static func poissonUpperTail(from k: Int, mean: Double) -> Double? {
		guard k >= 0, mean >= 0x1p-64, mean <= 100 else { return nil }
		guard k > 0 else { return 1 }
		if Double(k) <= mean {
			guard let below = poissonLowerSum(through: k - 1, mean: mean), below.exponent >= -1000, below.exponent <= 0 else { return nil }
			let scale: Double = Double(sign: .plus, exponent: below.exponent, significand: 1)
			let lower = Word(high: -below.word.high * scale, low: -below.word.low * scale)
			guard -lower.high >= smallest else { return nil }
			return arithmetic.add(lower, 1).high
		}
		guard let anchor = poissonTerm(count: k, mean: mean) else { return nil }
		var term = anchor.word
		var sum = term
		var index = k
		let negligible: Double = 0x1p-70
		var converged = false
		for _ in 0..<256 {
			// t(j + 1) = t(j) · µ / (j + 1)
			index += 1
			term = arithmetic.divide(arithmetic.multiply(term, mean), Double(index))
			sum = arithmetic.add(sum, term)
			// From here every ratio µ / (j + 1) is at most one half, so what is left is at most this term.
			if Double(index + 1) >= 2 * mean, term.high < negligible * sum.high {
				converged = true
				break
			}
		}
		guard converged, let value = finish(sum, exponent: anchor.exponent) else { return nil }
		return Swift.min(value, 1)
	}

	/// The incomplete gamma's step term `x^a e^-x / Γ(a + 1)` at a whole shape from 1 to 1,024 or a half-integer one from 1/2 to
	/// 1,023 1/2, and an argument up to 1,024, with its exponent apart; `nil` at any other shape.
	///
	/// At a whole shape it is the Poisson term of that count at that mean. At `a = k + 1/2` it is the same form with the
	/// constant at a half-integer (``TwoWordTables/halfModeTerms``), `S(a) (x/a)^a e^(a - x)`, and
	/// `(x/a)^a = (x/a)^k sqrt(x/a)`. The square root is the type's root of the leading word and one Newton step from the exact
	/// square of that root: Algorithm 6 of Lefèvre, Louvet, Muller, Picot and Rideau, "Accurate calculation of Euclidean norms
	/// using double-word arithmetic", ACM TOMS 49(1), 2023 (bound `25u²/8`), with the residual's second word subtracted
	/// separately, which is one more rounding of a number below `u x`: under `4u²` in all. With the quotient's `3u²`, the power's
	/// `1,024 · 10u²` and one more product, the half-integer term is right to `2^-67.8` like the whole one; the exponential is
	/// still nearly all of it.
	static func gammaStepTerm(shape a: Double, argument x: Word) -> ScaledWord<Double>? {
		guard a >= 0.5, a <= Double(largestCount) else { return nil }
		let whole: Double = a.rounded(.down)
		// IEEE comparisons, chosen deliberately: `a` is a whole number, or it is exactly one half above one (the difference of
		// two `Double`s this close is exact).
		if a.isEqual(to: whole) {
			guard let term = poissonTerm(count: Int(a), mean: x) else { return nil }
			return arithmetic.normalized(ScaledWord(word: term.word, exponent: term.exponent))
		}
		let fraction: Double = a - whole
		guard fraction.isEqual(to: 0.5), x.high >= 0x1p-64, x.high <= 1024 else { return nil }
		let count: Int = Int(whole)
		let ratio = arithmetic.divide(x, a)
		guard let raised = power(ratio, count) else { return nil }
		let root = arithmetic.squareRoot(ratio)
		let gap = arithmetic.add(Word.exactSum(a, -x.high), -x.low)
		guard let growth = exponential(gap) else { return nil }
		guard let rooted = times(raised, root), let atMode = times(word(TwoWordTables.halfModeTerms, count), rooted),
			let value = times(atMode, growth.word) else { return nil }
		return arithmetic.normalized(ScaledWord(word: value, exponent: growth.exponent))
	}

	// MARK: Binomial family

	/// `C(n, k) s^k f^(n - k)` for positive two-word `s` and `f` (which need not sum to one) and `1 <= n <= 1,024`.
	static func binomialTerm(trials n: Int, successes k: Int, success: Word, failure: Word) -> Word? {
		guard n >= 1, n <= largestCount, k >= 0, k <= n else { return nil }
		guard success.high >= 0x1p-64, success.high <= 0x1p64, failure.high >= 0x1p-64, failure.high <= 0x1p64 else { return nil }
		if k == 0 { return power(failure, n) }
		if k == n { return power(success, n) }
		let trials: Double = Double(n)
		let up = arithmetic.divide(arithmetic.multiply(success, trials), Double(k))
		let down = arithmetic.divide(arithmetic.multiply(failure, trials), Double(n - k))
		guard let first = power(up, k), let second = power(down, n - k) else { return nil }
		let parts = arithmetic.multiply(word(TwoWordTables.modeTerms, k), word(TwoWordTables.modeTerms, n - k))
		let modes = arithmetic.multiply(parts, word(TwoWordTables.inverseModeTerms, n))
		guard let partial = times(modes, first), let value = times(partial, second) else { return nil }
		return value
	}

	/// `C(n, k) p^k (1 - p)^(n - k)` for `0 < p < 1`.
	static func binomial(trials n: Int, successes k: Int, p: Double) -> Double? {
		guard p > 0, p < 1 else { return nil }
		let success = Word(high: p, low: 0)
		let failure = Word.exactDifference(1, p)
		return binomialTerm(trials: n, successes: k, success: success, failure: failure)?.high
	}

	/// `C(k + s - 1, k) p^s (1 - p)^k`, the probability of `k` failures before the `s`-th success, for `0 < p < 1`.
	static func negativeBinomial(failures k: Int, successes s: Int, p: Double) -> Double? {
		guard k >= 0, s >= 1, s <= largestCount, k <= largestCount - s, p > 0, p < 1 else { return nil }
		let success = Word(high: p, low: 0)
		let failure = Word.exactDifference(1, p)
		guard let term = binomialTerm(trials: k + s, successes: s, success: success, failure: failure) else { return nil }
		// C(k + s - 1, k) = C(k + s, s) · s / (k + s)
		let weighted = arithmetic.divide(arithmetic.multiply(term, Double(s)), Double(k + s))
		guard weighted.high >= smallest else { return nil }
		return weighted.high
	}

	/// `C(r, x) C(N - r, n - x) / C(N, n)` for `0 < n < N <= 1,024`.
	static func hypergeometric(total: Int, marked r: Int, draws n: Int, count x: Int) -> Double? {
		guard total >= 2, total <= largestCount, n >= 1, n < total, r >= 0, r <= total, x >= 0, x <= r, x <= n, n - x <= total - r else {
			return nil
		}
		let size: Double = Double(total)
		let drawn = arithmetic.divide(Word(high: Double(n), low: 0), size)
		let left = arithmetic.divide(Word(high: Double(total - n), low: 0), size)
		var value = Word(high: 1, low: 0)
		if r > 0 {
			guard let marked = binomialTerm(trials: r, successes: x, success: drawn, failure: left) else { return nil }
			value = marked
		}
		if total - r > 0 {
			guard let unmarked = binomialTerm(trials: total - r, successes: n - x, success: drawn, failure: left),
				let both = times(value, unmarked) else { return nil }
			value = both
		}
		// 1 / b(n; N) at these quotients: S(N) / (S(n) S(N - n)), to within 2^-93.
		let inverses = arithmetic.multiply(word(TwoWordTables.inverseModeTerms, n), word(TwoWordTables.inverseModeTerms, total - n))
		let whole = arithmetic.multiply(inverses, word(TwoWordTables.modeTerms, total))
		guard let ratio = times(value, whole) else { return nil }
		return Swift.min(ratio.high, 1)
	}

	/// `(1 - p)^(k - 1) p` for `0 < p < 1` and `1 <= k <= 2^20`.
	static func geometric(trials k: Int, p: Double) -> Double? {
		guard k >= 1, k <= 1 << 20, p >= 0x1p-64, p < 1 else { return nil }
		let failure = Word.exactDifference(1, p)
		guard let survival = power(failure, k - 1) else { return nil }
		let value = arithmetic.multiply(survival, p)
		guard value.high >= smallest else { return nil }
		return value.high
	}
}
