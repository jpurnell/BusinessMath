import DecimalCore

/// Unsigned fixed-point arithmetic with 38 decimal digits after the point, on `UInt128`.
///
/// A value `v` stands for `v / 10^38`, so the type reaches just past 3.4. `Decimal128` holds
/// 34 digits; working here gives its functions four guard digits, and `UInt128`'s full-width
/// multiply and divide make each step exact until the one truncation at its end.
///
/// Every operation returns `nil` in place of a result that would not fit. The callers keep
/// their arguments in range by construction, so `nil` means that reasoning was wrong, and they
/// answer NaN.
@available(anyAppleOS 26.0, *)
enum Fixed38 {

	/// One: `10^38`.
	static let one: UInt128 = 100_000_000_000_000_000_000_000_000_000_000_000_000
	/// `10^34`.
	static let tenTo34: UInt128 = 10_000_000_000_000_000_000_000_000_000_000_000
	/// `10^4`.
	static let tenTo4: UInt128 = 10_000
	/// ln 10, truncated (mpmath, 120 digits).
	static let ln10: UInt128 = 230_258_509_299_404_568_401_799_145_468_436_420_760
	/// ln 2, truncated (mpmath, 120 digits).
	static let ln2: UInt128 = 69_314_718_055_994_530_941_723_212_145_817_656_807
	/// `(ln 10 − DecimalMath.ln10High) × 10^44`, rounded: the part of ln 10 past its 29th digit.
	static let ln10LowTimesTenTo44: Int128 = 8_436_420_760_110_149

	/// `10^n` for `0 ≤ n ≤ 38`; one for anything else, which no caller passes.
	static func powerOfTen(_ n: Int) -> UInt128 {
		guard n > 0, n <= 38 else { return 1 }
		var power: UInt128 = 1
		for _ in 0..<n { power *= 10 }
		return power
	}

	/// The fixed-point digits of a non-negative decimal below 3.4, truncated.
	static func digits(of value: Decimal128) -> UInt128? {
		guard value.isFinite, value.sign == .plus || value.isZero else { return nil }
		let lifted: Decimal128 = Decimal128(sign: .plus, exponent: 38, significand: value)
		return UInt128(exactly: lifted.rounded(.towardZero))
	}

	/// `a × b`, truncated.
	static func multiply(_ a: UInt128, _ b: UInt128) -> UInt128? {
		let wide = a.multipliedFullWidth(by: b)
		guard wide.high < one else { return nil }
		return one.dividingFullWidth(wide).quotient
	}

	/// `a / b`, truncated.
	static func divide(_ a: UInt128, _ b: UInt128) -> UInt128? {
		let wide = a.multipliedFullWidth(by: one)
		guard wide.high < b else { return nil }
		return b.dividingFullWidth(wide).quotient
	}

	/// `k × (ln 10 − ln10High)` as signed fixed-point digits, rounded.
	static func ln10LowMultiple(_ k: Int) -> Int128 {
		let product: Int128 = Int128(k) * ln10LowTimesTenTo44
		let half: Int128 = product < 0 ? -500_000 : 500_000
		return (product + half) / 1_000_000
	}

	/// How many Taylor terms bring `a^n / n!` below one part in 10^40.
	static func exponentialTermCount(_ a: Double) -> Int {
		var term: Double = 1
		var n: Int = 0
		while term > 1e-40, n < 200 {
			n += 1
			let divisor: Double = Double(n)
			guard divisor > 0 else { break }
			term *= a / divisor
		}
		return n
	}

	/// `e^r` for `0 ≤ r ≤ 1.2`.
	///
	/// The Taylor series, innermost term first, so each truncation is multiplied by factors
	/// below one on its way out.
	static func exponential(_ r: UInt128) -> UInt128? {
		let count: Int = exponentialTermCount(Double(r) / 1e38)
		var sum: UInt128 = one
		var n: Int = count
		while n >= 1 {
			guard let product = multiply(r, sum) else { return nil }
			sum = one + product / UInt128(n)
			n -= 1
		}
		return sum
	}

	/// `(e^x − 1)/x = 1 + x/2 + x²/6 + …` for `|x| ≤ 0.35`, given `|x|` and its sign.
	static func exponentialQuotient(_ magnitude: UInt128, negative: Bool) -> UInt128? {
		let count: Int = exponentialTermCount(Double(magnitude) / 1e38) + 1
		var sum: UInt128 = one
		var n: Int = count
		while n >= 2 {
			guard let product = multiply(magnitude, sum) else { return nil }
			let term: UInt128 = product / UInt128(n)
			sum = negative ? one - term : one + term
			n -= 1
		}
		return sum
	}

	/// `sinh(x)/x` or `cosh(x)` for `w = x²` up to 1.44, by its series in `w`.
	///
	/// - Parameters:
	///   - w: The square of the argument.
	///   - sine: `true` for `sinh(x)/x = 1 + w/3! + w²/5! + …`, `false` for
	///     `cosh(x) = 1 + w/2! + w²/4! + …`.
	static func hyperbolicSeries(_ w: UInt128, sine: Bool) -> UInt128? {
		let argument: Double = (Double(w) / 1e38).squareRoot()
		var n: Int = exponentialTermCount(argument) / 2 + 2
		var sum: UInt128 = one
		while n >= 1 {
			let first: Int = sine ? 2 * n : 2 * n - 1
			guard let product = multiply(w, sum) else { return nil }
			sum = one + product / UInt128(first * (first + 1))
			n -= 1
		}
		return sum
	}

	/// How many terms of an alternating series in `w` bring a term below one part in 10^42.
	private static func alternatingTermCount(_ w: UInt128, sine: Bool) -> Int {
		let ratio: Double = Double(w) / 1e38
		var term: Double = 1
		var n: Int = 0
		while term > 1e-42, n < 200 {
			n += 1
			let first: Double = sine ? Double(2 * n) : Double(2 * n - 1)
			let divisor: Double = first * (first + 1)
			// `first` is at least one, so this never fires; it keeps the division visibly safe.
			guard divisor > 0 else { return n }
			term *= ratio / divisor
		}
		return n
	}

	/// The alternating series `1 − w/(a(a+1))·(1 − w/((a+2)(a+3))·(1 − …))`, innermost term first.
	///
	/// Every inner sum stays between zero and one when `w` is small enough that the series for
	/// the function does not cancel, so none of the subtractions leaves the unsigned range.
	private static func alternatingSeries(_ w: UInt128, sine: Bool) -> UInt128? {
		var sum: UInt128 = one
		var n: Int = alternatingTermCount(w, sine: sine)
		while n >= 1 {
			let first: Int = sine ? 2 * n : 2 * n - 1
			guard let product = multiply(w, sum) else { return nil }
			let term: UInt128 = product / UInt128(first * (first + 1))
			guard term <= one else { return nil }
			sum = one - term
			n -= 1
		}
		return sum
	}

	/// `sin(t)/t = 1 − w/3! + w²/5! − …` for `w = t²` up to 2.47, which covers `t ≤ π/2`.
	///
	/// The caller reduces its argument to that range and multiplies by `t`; keeping the factor
	/// out is what preserves the relative accuracy of a small argument.
	///
	/// Called by no production code (only by `DecimalMath.sinPi` and the kernel tests): the public
	/// `sin` is computed in `Wide`. It is kept, with its tests, as the 38-digit sine.
	static func sineSeries(_ w: UInt128) -> UInt128? {
		alternatingSeries(w, sine: true)
	}

	/// `cos(t) = 1 − w/2! + w²/4! − …` for `w = t²` up to 1, that is `t ≤ 1`.
	///
	/// Past that the sum approaches zero near `t = π/2` and loses its relative accuracy, so a
	/// caller reduces to `|t| ≤ π/4` first.
	///
	/// Called by no production code, only by the kernel tests; kept with them (see ``sineSeries(_:)``).
	static func cosineSeries(_ w: UInt128) -> UInt128? {
		guard w <= one else { return nil }
		return alternatingSeries(w, sine: false)
	}

	/// `atanh(z)/z = 1 + w/3 + w²/5 + …` for `w = z²` up to about 0.28.
	static func inverseTangentSeries(_ w: UInt128) -> UInt128? {
		var count: Int = 1
		var term: Double = Double(w) / 1e38
		let ratio: Double = term
		while term > 1e-40, count < 400 {
			count += 1
			term *= ratio
		}
		var sum: UInt128 = one / UInt128(2 * count + 1)
		var k: Int = count - 1
		while k >= 0 {
			guard let product = multiply(w, sum) else { return nil }
			sum = one / UInt128(2 * k + 1) + product
			k -= 1
		}
		return sum
	}
}
