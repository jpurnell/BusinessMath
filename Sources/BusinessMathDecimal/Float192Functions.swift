/// The exponential, the logarithm, Stirling's series and the series for `erf` on ``Float192``, each with
/// the error bound its caller rounds by.
///
/// ## How the bounds are derived
///
/// Every bound below is a forward error analysis that uses only the contract of ``Float192``: with
/// `u = 2^-191`, each multiply, add, subtract and division by a whole number returns its exact result times
/// `(1 − δ)`, `0 ≤ δ < u`; each table constant is within `2^-192 = u/2` (relative) of its exact value; and
/// ``Float192/reciprocal()`` is within `2^-188 = 8u`. Second-order terms (products of two errors, about
/// `2^-370`) are absorbed by rounding each stated constant up, and every *declared* bound, the one the
/// rounding test actually uses, is the derived figure rounded up again to a whole power of two.
///
/// The bounds are checked, not just stated: `Scripts/reference-fixtures/check_fast_path.py` compares the
/// raw ``Float192`` value of every swept argument with mpmath at 120 digits and reports the largest
/// observed error as a fraction of the declared bound, and `generate_float192_constants.py --check`
/// asserts the three facts about the tables that the derivations quote.
///
/// Two of the series (`e^s` and `log(1 + r)/r`) are summed in fixed point, ``Fixed191``, whose own
/// analysis gives an absolute error of at most `1.52u` on a value near 1. Stirling's series is summed in
/// ``Float192`` by Horner's rule; for `P(t) = Σ a_j t^j` evaluated as `p ← p·t + a_j`, with
/// `P_k = Σ_{j≥k} a_j t^(j−k)` the exact partial value and `E_k` the error of the computed one, a step
/// multiplies (error `u|p·t|`), adds a constant that is off by `u|a_k|/2`, and rounds the sum (`u|P_k|`):
/// `E_k ≤ |t|·E_{k+1} + u·(|P_{k+1}||t| + |a_k|/2 + |P_k|)·(1 + tiny)`.
@available(anyAppleOS 26.0, *)
enum Float192Math {

	/// `1/ln 2`, to pick the multiple of ln 2 an argument is reduced by.
	static let inverseLn2: Double = 1.4426950408889634
	/// `1/ln 10`, to pick the power of ten a result carries.
	static let inverseLn10: Double = 0.4342944819032518

	/// `Σ coefficients[j]·t^j` by Horner's rule, highest power first.
	static func polynomial(_ coefficients: [Float192], at t: Float192) -> Float192 {
		var index: Int = coefficients.count - 1
		guard index >= 0 else { return Float192.zero }
		var sum: Float192 = coefficients[index]
		while index > 0 {
			index -= 1
			sum = sum.multiplied(by: t).adding(coefficients[index])
		}
		return sum
	}

	/// `count × constant` for a whole number `count` of either sign: the constant times `|count|`, rounded
	/// toward zero, with the sign of `count`.
	static func signedMultiple(_ constant: Float192, _ count: Int) -> Float192 {
		let multiple: Float192 = constant.multiplied(bySmall: UInt64(count.magnitude))
		return count < 0 ? multiple.negated : multiple
	}

	// MARK: exp

	/// `e^v` for `|v| < 2^15`, with relative error at most `(164 + 1.04·|k|)·u`, where `k` is the multiple
	/// of ln 2 taken out, `|k| ≤ 1.45·|v| + 1`. `nil` outside that range.
	///
	/// The bound is on the function of the *given* `v`; an error already in `v` adds to it as an absolute
	/// error of the argument, which is a relative error of the result.
	///
	/// **Method.** `k = round(v / ln 2)` from a `Double` (any nearby whole number serves: the next step
	/// checks what it needs), `r = v − k·ln 2`, `s = r/64`, the Taylor polynomial of degree 20 in `s`, six
	/// squarings, and the exponent raised by `k`.
	///
	/// **Derivation.**
	///
	/// 1. *Reduction.* `k·ln 2` is the table constant (`u/2`) times a whole number, rounded (`u`): off by at
	///    most `1.5u·|k|·ln 2 = 1.04u·|k|`. The subtraction rounds the difference: `u·|r|`. The code
	///    requires `|r| < 1/2` and returns `nil` otherwise, so the computed `r` is within
	///    `u·(0.5 + 1.04|k|)` of `v − k·ln 2`. An absolute error `Δ` in the argument is a relative error
	///    `e^Δ − 1` in the result.
	/// 2. *Series.* `|s| < 2^-7`, exactly `r/64` (a change of exponent). The omitted terms sum to less than
	///    `2^-212` (asserted by the generator, and by `Float192ConstantFactsTests`). The polynomial is summed by ``Fixed191/series(_:at:)``:
	///    within `1.52u` absolute, and `e^s ≥ 0.992`, so a relative `1.54u`. Holding `s` in units of
	///    `2^-198` moves `r` by less than `64·2^-198 = 0.5u`.
	/// 3. *Squarings.* A square doubles a relative error and rounds once: `ε ← 2ε + u`. Six of them:
	///    `64·1.54u + 63u < 161.6u`.
	/// 4. *Total.* `161.6u + 0.5u + 0.5u + 1.04u|k| < (164 + 1.04|k|)·u`.
	static func exponential(_ v: Float192) -> Float192? {
		if v.isZero { return Float192.one }
		guard v.exponent <= 15 else { return nil }
		let estimate: Double = (v.approximation * inverseLn2).rounded()
		guard let k = Int(exactly: estimate) else { return nil }
		var reduced: Float192 = v
		if k != 0 { reduced = v.subtracting(signedMultiple(Float192Constants.ln2, k)) }
		guard reduced.isZero || reduced.exponent <= -1 else { return nil }
		let small: Float192 = reduced.scaled(byPowerOfTwo: -6)
		guard var power = Fixed191.series(Float192Constants.exponentialSeries, at: small) else { return nil }
		for _ in 0..<6 { power = power.multiplied(by: power) }
		return power.scaled(byPowerOfTwo: k)
	}

	// MARK: log

	/// `log(1 + d)` for `|d| < 2^-7.9`, as `d·P(d)`: within `2.55u·|d|` of the logarithm of the *given*
	/// `d`, so a relative error of at most `2.57u`. `nil` if `|d| ≥ 2^-6`.
	///
	/// `P(d) = Σ_{j=0}^{25} (−d)^j/(j + 1)`, a series with positive coefficients in `−d`. The omitted terms
	/// are below `2^-210` (asserted by the generator at `|d| = 2^-7.9`), and ``Fixed191/series(_:at:)``
	/// sums the rest within `1.52u`, so the computed `P` is within `1.54u` of `log(1 + d)/d`. The final
	/// product rounds once more: `|d|·1.54u + u·|d·P| ≤ 2.55u·|d|`. And `|log(1 + d)| ≥ 0.996·|d|`.
	static func logOnePlusSmall(_ d: Float192) -> Float192? {
		guard let series = Fixed191.series(Float192Constants.logarithmSeries, at: d.negated) else { return nil }
		return d.multiplied(by: series)
	}

	/// `ln v` for a positive `v = m·2^k`, `m` in `[1, 2)`, with absolute error at most `(3 + 2.5·|k|)·u`.
	/// `nil` for a value that is not positive.
	///
	/// **Method.** The top seven bits of `m` after its leading one pick a multiplier `n/2^16` near `1/m`
	/// from a table. Then `ln v = k·ln 2 − ln(n/2^16) + log(1 + r)` with `r = m·n/2^16 − 1`, the middle term
	/// tabulated for the exact multiplier, and `log(1 + r)` from ``logOnePlusSmall(_:)``.
	///
	/// **Derivation.**
	///
	/// 1. *Reduced argument.* The generator proves `|m·n/2^16 − 1| ≤ 2^-8.0056` over each of the 128
	///    intervals (the expression is linear in `m`, so the two ends of an interval bound it). The product
	///    `m·n` is rounded (`u`, on a value within `2^-8` of 1: at most `1.005u`). Subtracting one from it
	///    is exact: the two agree in their leading seven bits or more, and the one-bit alignment stays
	///    inside the guard word. So the computed `r` is within `1.005u` of the exact one, and
	///    `log(1 + ·)` has slope at most `1.005` there: `1.011u`. The series adds `2.55u·|r| ≤ 0.011u`.
	///    Together under `1.03u`.
	/// 2. *Constants.* `k·ln 2`: `1.5u·|k|·ln 2 = 1.04u·|k|`. The tabulated offset, at most `ln 2` in
	///    size: `0.35u`.
	/// 3. *The two sums.* Each rounds its result: `u·(0.6932|k| + 0.7)` and `u·|ln v| ≤ u·0.6932(|k| + 1)`.
	/// 4. *Total.* `u·(1.03 + 1.04|k| + 0.35 + 0.6932|k| + 0.7 + 0.6932|k| + 0.6932) < (2.8 + 2.43|k|)·u`,
	///    declared as `(3 + 2.5|k|)·u`.
	///
	/// An error already in `v`, relative `ε`, adds `ε` (the slope of the logarithm in relative terms).
	static func logarithm(_ v: Float192) -> (value: Float192, power: Int)? {
		guard !v.isZero, !v.negative else { return nil }
		let k: Int = v.exponent - 1
		let mantissa: Float192 = Float192(negative: false, exponent: 1, high: v.high, middle: v.middle, low: v.low)
		let index: Int = Int(truncatingIfNeeded: (v.high >> 56) & 0x7F)
		let multipliers: [UInt64] = Float192Constants.logarithmMultipliers
		let offsets: [Float192] = Float192Constants.logarithmOffsets
		guard index < multipliers.count, index < offsets.count else { return nil }
		let product: Float192 = mantissa.multiplied(bySmall: multipliers[index]).scaled(byPowerOfTwo: -16)
		let reduced: Float192 = product.subtracting(Float192.one)
		guard reduced.isZero || reduced.exponent <= -7, let series = logOnePlusSmall(reduced) else { return nil }
		var sum: Float192 = offsets[index]
		if k != 0 { sum = signedMultiple(Float192Constants.ln2, k).adding(sum) }
		return (sum.adding(series), k)
	}

	// MARK: log Γ

	/// The smallest argument Stirling's series is evaluated at; an argument below it is shifted up first.
	static let stirlingFloor: UInt64 = 48

	/// `log Γ(y)` for `y ≥ 48` by Stirling's series, with absolute error at most `u·y·(11.61·ln y + 9.1)`
	/// when `y` itself is within `3u` (relative) of the argument meant. `nil` only if `y` is not positive.
	///
	/// `log Γ(y) = (y − ½)·ln y − y + ½·ln 2π + Σ_{j=1}^{26} c_j·y^(1 − 2j)`, `c_j = B_2j / (2j(2j − 1))`.
	///
	/// **Derivation**, with `k = ⌊log2 y⌋ ≤ 1.4427·ln y`:
	///
	/// 1. `ln y`: the logarithm's own `(3 + 2.5k)u` plus `3u` from `y`: `(6 + 2.5k)·u`.
	/// 2. `y − ½`: `3u·y` from `y` and `u·y` from the rounding: `4u·y`.
	/// 3. Their product: `4u·y·ln y + y·(6 + 2.5k)u + u·y·ln y = u·y·(5·ln y + 6 + 2.5k)`.
	/// 4. Subtracting `y`: `3u·y` from `y`, and the rounding, at most `u·y·ln y`.
	/// 5. Adding `½·ln 2π`: the constant's `0.46u`, and the rounding, at most `u·y·ln y`.
	/// 6. The series. The remainder after 26 terms is smaller than the first omitted term (the series is
	///    enveloping for a positive real argument), which is below `2^-212` at `y = 48` and smaller beyond
	///    (asserted by the generator). `1/y` is within `11u` and its square within `23u`. Successive
	///    coefficients grow by at most a factor 62.06 (asserted), against `y² ≥ 2304`, so each partial sum
	///    is within 4% of its leading term and the Horner recurrence gives an error below `0.21u`; times
	///    `1/y ≤ 1/48` and with the final product's own errors, under `0.05u`.
	/// 7. The last sum rounds: `u·y·ln y`.
	///
	/// Total: `u·y·(8·ln y + 2.5k + 9) + 0.52u ≤ u·y·(11.61·ln y + 9.1)`.
	///
	/// Since `log Γ(y) ≥ 0.731·y·ln y` for `y ≥ 48`, the relative error is at most
	/// `u·(11.61·ln y + 9.1)/(0.731·ln y) ≤ 19.1u < 2^-186`.
	static func stirling(_ y: Float192) -> Float192? {
		guard let logY = logarithm(y) else { return nil }
		let shifted: Float192 = y.subtracting(Float192.half)
		let main: Float192 = shifted.multiplied(by: logY.value).subtracting(y).adding(Float192Constants.halfLogTwoPi)
		let inverse: Float192 = y.reciprocal()
		let square: Float192 = inverse.multiplied(by: inverse)
		let series: Float192 = polynomial(Float192Constants.stirling, at: square)
		return main.adding(series.multiplied(by: inverse))
	}

	/// Whether a positive value is at least ``stirlingFloor`` (48 = 0.75 × 2^6).
	static func isAtLeastStirlingFloor(_ x: Float192) -> Bool {
		if x.exponent != 6 { return x.exponent > 6 }
		return x.high >= 0xC000_0000_0000_0000
	}

	/// `log Γ(x)` for a positive `x̂` within `2u` (relative) of the argument `x`, `2^-401 ≤ x̂ < 2^96`, and
	/// what is proved about it. `nil` outside that range.
	///
	/// **Where this always falls back.** Within about `1e-17` of 1 or of 2 the result is below `6e-18` in
	/// size, and an absolute `2^-178` on it leaves fewer than the 113 bits the rounding test needs: every
	/// such argument is estimated and then answered by the reference path. That costs time, not
	/// correctness, and is left as it is: a bound relative to `x − 1` would need its own series and proof.
	///
	/// **From 48 up** the value is ``stirling(_:)`` at `x̂`: relative error below `2^-186`.
	///
	/// **Below 48** the argument is shifted: with `n = 49 − ⌊x̂⌋` (2 to 49),
	/// `log Γ(x) = log Γ(x + n) − ln(x(x + 1)…(x + n − 1))`, and `y = x̂ + n` lies in `[49, 50)`.
	///
	/// 1. *The product.* Its first factor is `x̂` (`2u`); each other factor `x̂ + j` is within `2u` of
	///    `x + j` and is rounded (`u`): `3u`. There are `n − 1` multiplications (`u` each). In all
	///    `(4n − 2)u ≤ 194u`, relative. Its logarithm is off by that, plus the logarithm's own
	///    `(3 + 2.5|k_p|)u`; the product lies between `2^-401·48! > 2^-199` and `49!/0.8856 < 2^209`, so
	///    `|k_p| ≤ 210` and this is at most `528u`.
	/// 2. *Stirling at `y < 50`* (`y` is within `3u`): `50·(11.61·3.912 + 9.1)u < 2726u`.
	/// 3. *The difference* rounds: `u·|log Γ(x)| ≤ 280u` on this range.
	///
	/// Total `194.1 + 528 + 2726 + 280 < 3729u = 2^-179.1`, declared as `2^-178`, **absolute**. The difference cancels where
	/// `log Γ` is small (near 1 and 2), and the absolute form is what sends those arguments to the
	/// reference path: see ``ZivRounding/Bound``.
	static func logGamma(_ x: Float192) -> (value: Float192, bound: ZivRounding.Bound)? {
		guard !x.isZero, !x.negative, x.exponent >= -400, x.exponent <= 96 else { return nil }
		if isAtLeastStirlingFloor(x) {
			guard let value = stirling(x) else { return nil }
			return (value, .relative(bits: 186))
		}
		// Below 48 the exponent is at most 6, so the whole part is the top `exponent` bits.
		let whole: UInt64 = x.exponent <= 0 ? 0 : x.high >> UInt64(64 - x.exponent)
		guard whole < stirlingFloor else { return nil }
		let count: UInt64 = stirlingFloor + 1 - whole
		var product: Float192 = x
		var step: UInt64 = 1
		while step < count {
			product = product.multiplied(by: x.adding(Float192(step)))
			step += 1
		}
		let y: Float192 = x.adding(Float192(count))
		guard let high = stirling(y), let logProduct = logarithm(product) else { return nil }
		return (high.subtracting(logProduct.value), .absolute(exponent: -178))
	}

	// MARK: erf

	/// The most terms of the series for `erf` that are summed; below 6 it needs about 250.
	static let erfTermLimit: UInt64 = 400

	/// Whether a non-negative value is below 6 (= 0.75 × 2^3).
	static func isBelowSix(_ a: Float192) -> Bool {
		if a.exponent != 3 { return a.exponent < 3 }
		return a.high < 0xC000_0000_0000_0000
	}

	/// `erf(a)` for `0 < a < 6`, given `â` within `2u` (relative) of `a`: relative error below
	/// `3206u < 2^-179 = 4096u`. `nil` at 6 or beyond, or if the series has not converged in 400 terms.
	///
	/// **Where the result is estimated and then not used.** Below about `1.1e-116` the result needs a power
	/// of ten beyond the table (`10^150`), so the rounding test declines and the reference path answers.
	///
	/// `erf a = (2/√π)·a·e^(−a²)·S`, `S = Σ_{n≥0} (2a²)^n / (2n + 1)!!` (Abramowitz and Stegun 7.1.6):
	/// every term is positive, so nothing cancels.
	///
	/// **Derivation.**
	///
	/// 1. `a²` is within `5u` (twice `2u`, and the rounding); doubling is exact.
	/// 2. *Terms.* Each is the one before times `2a²` (`5u` and a rounding) over a whole number (a
	///    rounding): `7u` a step, so term `n` is within `7n·u`.
	/// 3. *Sum.* Adding positive terms, each partial sum is rounded once per later term, so a term that
	///    enters at step `i` of `N` carries at most `7i·u + (N − i + 1)u ≤ (7N + 1)·u`. With `N ≤ 400`: `2801u`.
	/// 4. *Truncation.* The loop stops at a term `n` that is at least 200 binary places below the sum's
	///    leading place and has `2n + 3 ≥ 2.5·(2a²)`, so every later ratio is at most 0.41 and the omitted
	///    tail is below `0.7` of that term, which is below `2^-199 = u/256` of the sum.
	/// 5. *`e^(−a²)`.* The argument is within `5u·a² ≤ 180u` (absolute), and ``exponential(_:)`` adds
	///    `(164 + 1.04·52)u = 218.1u`: `398.1u`.
	/// 6. *The product* of the constant (`u/2`), `â` (`2u`), the exponential and the sum, three roundings:
	///    `0.5 + 2 + 398.1 + 2801 + 0.01 + 3 = 3204.61u < 3206u = 2^-179.35`.
	static func errorFunction(_ a: Float192) -> Float192? {
		guard !a.isZero, !a.negative, isBelowSix(a) else { return nil }
		let square: Float192 = a.multiplied(by: a)
		let doubled: Float192 = square.scaled(byPowerOfTwo: 1)
		let ratioLimit: Double = 2.5 * doubled.approximation
		var term: Float192 = Float192.one
		var sum: Float192 = Float192.one
		var n: UInt64 = 1
		var converged: Bool = false
		while n <= erfTermLimit {
			term = term.multiplied(by: doubled).divided(bySmall: 2 * n + 1)
			sum = sum.adding(term)
			let negligible: Bool = term.exponent <= sum.exponent - 200
			if negligible, Double(2 * n + 3) >= ratioLimit {
				converged = true
				break
			}
			n += 1
		}
		guard converged, let decay = exponential(square.negated) else { return nil }
		let front: Float192 = Float192Constants.twoOverSqrtPi.multiplied(by: a)
		return front.multiplied(by: decay).multiplied(by: sum)
	}
}
