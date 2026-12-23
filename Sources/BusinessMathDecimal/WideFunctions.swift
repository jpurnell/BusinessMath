import DecimalCore
import Numerics

/// The exponential and the logarithm on ``Wide``, and Stirling's series.
///
/// These are the primitives `erf`, `erfc`, `gamma` and `logGamma` are assembled from. They are
/// not general-purpose: each states the range its caller keeps it in.
@available(anyAppleOS 26.0, *)
extension Wide {

	/// `e^x` for a magnitude up to about 10^8, and `nil` beyond, where the power of ten would not
	/// fit in an `Int` and no caller has a result to put it in.
	///
	/// The argument is reduced to `x = k·ln 10 + r` with `|r| ≤ 1.2`, so the power of ten comes
	/// out exactly; `r` is divided by 1024, the Taylor series is summed (about 30 terms for 100
	/// digits), and the result is squared ten times. The squarings lose about 3 of the 100 digits.
	static func exp(_ x: Wide) -> Wide? {
		if x.isZero { return Wide.one }
		guard x.topExponent <= 8 else { return nil }
		let estimate: Double = (x.approximation / 2.302585092994046).rounded()
		guard let multiple = Int(exactly: estimate) else { return nil }
		let reduced: Wide = x - Wide(multiple) * WideConstants.ln10
		// r/1024 = r × 9765625 × 10^-10, exactly.
		let small: Wide = reduced * Wide(9_765_625, exponent: -10)
		var term: Wide = Wide.one
		var sum: Wide = Wide.one
		var n: UInt32 = 1
		while n < 400 {
			term = (term * small).divided(bySmall: n)
			if term.isZero || term.topExponent < -(Wide.precision + 5) { break }
			sum = sum + term
			n += 1
		}
		for _ in 0..<10 { sum = sum * sum }
		return sum.scaled(byPowerOfTen: multiple)
	}

	/// `ln x` for a positive `x`; `nil` for any other.
	///
	/// The decimal exponent comes off exactly and is returned as a multiple of ln 10; the
	/// mantissa, in `[1, 10)`, is found by Halley's iteration `y ← y + 2(m − e^y)/(m + e^y)`
	/// from `Double`'s logarithm, which is cubically convergent: 16 digits, 48, then past 100.
	///
	/// **Accurate in absolute terms only**, to about `10^-97`: the iteration compares the mantissa with
	/// `e^y`, and ``exp(_:)`` loses about three of its 100 digits. A result much smaller than one keeps
	/// correspondingly fewer digits of its own (a result of `10^-33` about 64), so this is not the function
	/// for a logarithm near zero whose rounding is settled far down: `log(1 − 10^-33)` is a tie but for a
	/// term `3·10^-67` of the result, and that is why the reference for `log` near one is
	/// `DecimalMath.logOnePlusSeries` instead. Its remaining callers are in `logGamma` (the logarithm
	/// of the shifted product, of `π`, and of `|sin πx|`), where the smallest result a 34-digit argument
	/// can produce is about `4·10^-34` (one unit from 1 or 2), so at least 60 digits of the result are
	/// right, against the 34 kept; and the expansions of `log Γ` about 1 and 2 have no term that makes a
	/// tie by construction, as the logarithm's does.
	static func ln(_ x: Wide) -> Wide? {
		guard !x.isZero, !x.negative else { return nil }
		let count: Int = x.magnitude.digitCount
		let mantissa: Wide = Wide(negative: false, magnitude: x.magnitude, exponent: 1 - count).rounded()
		let power: Int = x.exponent + count - 1
		let lead = mantissa.leadingDigits(17)
		let leading: Double = Double(lead.leading) / 1e16
		var estimate: Wide = Wide(estimate: Double.log(leading))
		for _ in 0..<2 {
			guard let e = exp(estimate) else { return nil }
			let numerator: Wide = (mantissa - e) + (mantissa - e)
			estimate = estimate + numerator * (mantissa + e).reciprocal()
		}
		return estimate + Wide(power) * WideConstants.ln10
	}

	/// `log Γ(y)` for `y ≥ 80` by Stirling's series
	/// `(y − ½)·ln y − y + ½·ln 2π + Σ B₂ₖ / (2k(2k − 1) y^(2k−1))`, 40 terms.
	///
	/// The first omitted term is below 10^-100 for `y ≥ 80`, which is what fixes the 80 and the 40
	/// (measured with mpmath: the truncation error at `y = 80` is 3.5e-101). Above 10^50 the
	/// series is smaller than the last digit kept and is left out.
	static func stirling(_ y: Wide) -> Wide? {
		guard let logY = ln(y) else { return nil }
		let half: Wide = Wide(5, exponent: -1)
		let main: Wide = (y - half) * logY - y + WideConstants.halfLogTwoPi
		guard y.topExponent < 50 else { return main }
		let inverse: Wide = y.reciprocal()
		let square: Wide = inverse * inverse
		let coefficients: [Wide] = WideConstants.stirling
		var sum: Wide = coefficients[coefficients.count - 1]
		var index: Int = coefficients.count - 2
		while index >= 0 {
			sum = sum * square + coefficients[index]
			index -= 1
		}
		return main + sum * inverse
	}

	/// Whether the value is below a whole number limit; safe for any magnitude.
	func isBelow(_ limit: Int) -> Bool {
		if negative { return true }
		if topExponent > 6 { return false }
		return approximation < Double(limit)
	}

	/// `log Γ(y)` at `y = x + n`, the least `n ≥ 0` that makes `y ≥ 80`, and the product
	/// `x(x + 1)…(x + n − 1)` that relates it to `Γ(x)`, for a positive `x`.
	///
	/// `Γ(x) = Γ(y) / product`. Shifting multiplies up to 80 factors, so it is done here in 100
	/// digits, where it loses nothing that matters; in 34 it would lose several of them. The
	/// method is mpmath's `mpf_gamma` (libmp/gammazeta.py): shift until Stirling's series is
	/// accurate, then take the quotient. `product` is `nil` when `n` is zero; the whole result is `nil` only if an argument is out of the range of `exp` and `ln`.
	static func logGammaShifted(_ x: Wide) -> (logGamma: Wide, product: Wide?)? {
		guard x.isBelow(80) else {
			guard let value = stirling(x) else { return nil }
			return (value, nil)
		}
		guard let floorValue = Int(exactly: x.approximation.rounded(.down)) else { return nil }
		let shift: Int = Swift.max(1, 80 - floorValue + 1)
		var product: Wide = Wide.one
		var factor: Wide = x
		for _ in 0..<shift {
			product = product * factor
			factor = factor + Wide.one
		}
		guard let value = stirling(factor) else { return nil }
		return (value, product)
	}
}
