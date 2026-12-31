//
//  Compounding.swift
//  BusinessMath
//
//  Added 2026-12-31: the compounding factors of a per-period rate, computed so that no
//  subtraction loses digits the problem itself does not lose.
//

import Numerics

/// `(1 + r)^m` and `(1 + r)^m − 1` for a per-period rate `r > −1`, each to a few units in the
/// last place for every `m`.
///
/// ## Why this exists
///
/// The time-value formulas used to form `g = pow(1 + r, n)` and then subtract one. When `r·n` is
/// small, `g` is close to one and `g − 1` keeps only the digits of `g` that differ from one:
/// `log10(1/(r·n))` of them are lost, two million units in the last place at `r = 1.5e-7`,
/// `n = 12`, in `Double` and `RealDecimal128` alike. The cancellation is in the formula, not in the
/// problem, because `(1 + r)^m − 1 = expm1(m·log1p(r))`, and neither `log1p` nor `expm1` of a
/// negative argument loses anything.
///
/// ## The two quantities and their error bounds
///
/// Write `u` for the unit roundoff (`2^-53` for `Double`, `5·10^-34` for `RealDecimal128`) and
/// `λ = log1p(r)`, `x = m·λ`.
///
/// - `powerMinusOne(_:)`, for `1/2 < (1 + r)^m < 2`: `expm1(x)`. The computed `x` carries a relative
///   error of at most `3u` (`log1p` within one unit, `2u`, and one rounding in the product), and
///   `expm1` turns a relative error `δ` in its argument into `δ·x·e^x/(e^x − 1)` in its result. That
///   factor is at most 1 for `x ≤ 0` and at most `2·ln 2 < 1.39` for `0 < x < ln 2`, so the result is
///   within `3u + ε_expm1` below one and `3u·1.39 + ε_expm1` above.
/// - Otherwise: ``power(_:)`` minus one. The subtraction amplifies the power's relative error by
///   `g/|g − 1|`, at most 2 from 2 up and at most 1 from 1/2 down, and adds one rounding: within
///   `2·(ε_pow + 2u) + u` above and `ε_pow + 3u` below. (`expm1` there would carry `3u·|x|`, which grows
///   with the term: worse than the power for a long annuity at a high rate.)
/// - ``power(_:)``: `pow(fl(1 + r), m)`, corrected for the rounding of `1 + r`. The exact error
///   `e = (1 + r) − fl(1 + r)` is formed by subtractions that are exact in any radix (see
///   `roundingCorrection(rate:base:)`). Then `(1 + r)^m = fl(1 + r)^m·(1 + e/fl(1 + r))^m`, and the
///   second factor is applied as `p + p·expm1(m·log1p(e/fl(1 + r)))`, whose own error is of order
///   `m·u²`. The result is within `ε_pow + 2u`, `ε_pow` being `pow`'s bound. Without the correction,
///   `Double` carried a relative error of up to `m·u` from rounding `1 + r` alone: 360 units in the
///   last place at `m = 360`.
///
/// For `RealDecimal128` a rate with at most 33 significant digits after the point makes
/// `1 + r` exact, the correction is zero and ``power(_:)`` is `pow(1 + r, m)` bit for bit.
internal struct CompoundingRate<T: Real> {
	/// The per-period rate `r`.
	let rate: T
	/// `fl(1 + r)`.
	let base: T
	/// `log1p(r)`, from the rate itself rather than from the rounded base. (An exact-base `log(1 + r)` was
	/// tried on 2026-12-31 and removed: no case of the measured corpus or the fixture told the two apart, so
	/// the refinement was neither required by the bound nor visible to a test.)
	let logGrowth: T
	/// `e/fl(1 + r)`, where `e` is the exact rounding error of `1 + r`; zero when the base is exact
	/// or lies outside `[1/2, 2]`.
	let baseCorrection: T

	/// The factors of `rate`. Meaningful for `rate > −1`.
	///
	/// - Parameter rate: The per-period rate.
	init(rate: T) {
		self.rate = rate
		let base: T = T(1) + rate
		self.base = base
		self.baseCorrection = Self.roundingCorrection(rate: rate, base: base)
		self.logGrowth = T.log(onePlus: rate)
	}

	/// `e/fl(1 + r)`, with `e = (1 + r) − fl(1 + r)` computed exactly, in any radix.
	///
	/// The rounding error of a sum rounded to nearest is itself representable, so it is enough to
	/// form it by subtractions that are exact:
	/// - `fl(1 + r)` in `[1/2, 2]` (which is `r` in `[−1/2, 1]`): `fl(1 + r) − 1` is exact by
	///   Sterbenz's lemma, and `e = r − (fl(1 + r) − 1)`.
	/// - `r ≥ 1`: `r ≤ fl(1 + r) ≤ 2r`, so `fl(1 + r) − r` is exact, and `e = 1 − (fl(1 + r) − r)`.
	/// - `r` in `[−1, −1/2)`: `1 + r` is itself exact (Sterbenz again), so `e = 0`.
	///
	/// - Parameters:
	///   - rate: The rate `r`.
	///   - base: `fl(1 + r)`.
	/// - Returns: `e/fl(1 + r)`, or zero.
	private static func roundingCorrection(rate: T, base: T) -> T {
		// An infinite rate or base has no rounding error to correct; `inf − inf` would make it NaN, and a
		// NaN correction would turn `pow(inf, 0) = 1` into NaN.
		guard rate.isFinite, base.isFinite else { return T.zero }
		let half: T = T(1) / T(2)
		if base >= half && base <= T(2) {
			let carried: T = base - T(1)
			let error: T = rate - carried
			return error / base
		}
		if rate >= T(1) {
			let excess: T = base - rate
			let error: T = T(1) - excess
			return error / base
		}
		return T.zero
	}

	/// `(1 + r)^m`, within `pow`'s bound plus one rounding, for any `m`.
	///
	/// - Parameter m: The exponent.
	/// - Returns: The power.
	func power(_ m: T) -> T {
		let rounded: T = T.pow(base, m)
		guard baseCorrection != T.zero, rounded.isFinite, rounded != T.zero else { return rounded }
		let logCorrection: T = T.log(onePlus: baseCorrection)
		let exponent: T = m * logCorrection
		let fix: T = T.expMinusOne(exponent)
		let adjustment: T = rounded * fix
		return rounded + adjustment
	}

	/// `(1 + r)^m` for a whole `m`: ``power(_:)``, or at or below −100% the whole-number power (see
	/// `textbookGrowth(_:_:)`), which has a value where the real power of a negative base does not.
	func power(whole m: Int) -> T {
		guard base <= T.zero else { return power(T(m)) }
		return T.pow(base, m)
	}

	/// `(1 + r)^m − 1`, with no cancellation: see the type's discussion for the bound.
	///
	/// - Parameter m: The exponent.
	/// - Returns: The power minus one.
	func powerMinusOne(_ m: T) -> T {
		let exponent: T = m * logGrowth
		let grown: T = power(m)
		// From 2 up, or from 1/2 down, the subtraction loses at most one bit and keeps the power's own
		// accuracy, which does not grow with |m·λ| as expm1's sensitivity to a rounded argument does.
		let half: T = T(1) / T(2)
		if grown >= T(2) || grown <= half { return grown - T(1) }
		return T.expMinusOne(exponent)
	}

	/// `1 − (1 + r)^−m`, the fraction of a level annuity's payments that is not discounted away:
	/// `−powerMinusOne(−m)`, so `−expm1(−m·λ)` while `(1 + r)^−m > 1/2` and one minus the power below
	/// that. Within `max(3u + ε_expm1, ε_pow + 3u)` however small or large `m·r` is.
	///
	/// - Parameter m: The number of periods.
	/// - Returns: `1 − (1 + r)^−m`.
	func discountComplement(_ m: T) -> T {
		let negated: T = -m
		return -powerMinusOne(negated)
	}
}

/// `(1 + r)^n` for a whole `n` by the textbook rule: a product of `n` factors, which has a value for every base.
///
/// Above −100% (a positive base) this is `pow(1 + r, n)` exactly as before, bit for bit. At or below −100% the base is
/// zero or negative, where `Double`'s real-valued `pow` is NaN; the whole-number power is taken instead, so `Double`
/// returns the textbook value as `RealDecimal128` always did (owner decision, 2026-12-31).
///
/// - Parameters:
///   - onePlusRate: `1 + r`.
///   - n: The whole exponent.
/// - Returns: `(1 + r)^n`.
internal func textbookGrowth<T: Real>(_ onePlusRate: T, _ n: Int) -> T {
	guard onePlusRate <= T.zero else { return T.pow(onePlusRate, T(n)) }
	return T.pow(onePlusRate, n)
}

/// `x^(1/n) − 1` for `x > 0`, with no cancellation when the result is small.
///
/// `pow(x, 1/n) − 1` keeps only the digits of the root that differ from one. Here, when the root
/// lies strictly between 1/2 and 2, the result is `expm1(log(x)/n)`: `log(x)/n` carries a relative
/// error of at most `3u`, and `expm1` amplifies it by at most `2·ln 2 < 1.39` on that range, so the
/// result is within `3u·1.39 + 2u < 6.2u`. Outside that range the subtraction loses at most one bit,
/// and the old expression `pow(x, 1/n) − 1` is kept, bit for bit. `n == 1` is `x − 1`, one rounding. A
/// non-finite `x` or `n`, or a negative `x`, keeps the old expression.
///
/// - Parameters:
///   - x: The growth ratio. Positive.
///   - n: The number of periods. Positive.
/// - Returns: `x^(1/n) − 1`.
internal func rootMinusOne<T: Real>(_ x: T, periods n: T) -> T {
	// Non-finite inputs, and a negative ratio, keep the old expression bit for bit: `inf^0` and the root of a
	// negative ratio have no value the stable form could improve on, and `x − 1` at `n = 1` would turn the
	// old NaN for a negative ratio into a finite rate.
	guard x.isFinite, n.isFinite, x >= T.zero else { return T.pow(x, T(1) / n) - T(1) }
	if n == T(1) { return x - T(1) }
	let exponent: T = T(1) / n
	let root: T = T.pow(x, exponent)
	let half: T = T(1) / T(2)
	guard root > half, root < T(2) else { return root - T(1) }
	let logarithm: T = T.log(x)
	let scaled: T = logarithm / n
	return T.expMinusOne(scaled)
}

/// A level annuity's payment, balance and principal portion, in forms with no cancellation the problem
/// does not have.
///
/// With `g_m = (1 + r)^m`, the textbook forms are
///
/// ```
/// PMT  = r·(pv·g_n − fv)/(g_n − 1)
/// B_j  = pv·g_j − PMT·(g_j − 1)/r                    (balance after j payments)
/// PPMT = PMT − r·B_{k−1}                              (principal in payment k)
/// ```
///
/// and each subtracts quantities that are nearly equal: `g_n − 1` when `r·n` is small, the two terms of
/// `B_j` (each of size `pv·g_j`) when `g_j` is large, and `PMT − r·B` when nearly all of a payment is
/// interest. Substituting `PMT` into the other two and collecting terms gives
///
/// ```
/// B_j  = [pv·(g_n − g_j) + fv·(g_j − 1)]/(g_n − 1)
/// PPMT = r·(pv − fv)·g_{k−1}/(g_n − 1)
/// ```
///
/// Every difference left is of factors this type computes directly. For `r > 0`, dividing through by
/// `g_n` turns each into the factors `d_m = (1 + r)^−m` and `D_m = 1 − d_m` (``CompoundingRate/power(_:)``
/// and ``CompoundingRate/discountComplement(_:)``), with `m = n − j`:
///
/// ```
/// PMT  = r·(pv − fv·d_n)/D_n
/// B_j  = [pv·D_m + fv·d_m·D_j]/D_n
/// PPMT = r·(pv − fv)·d_m/D_n
/// ```
///
/// For `−1 < r < 0`, with `E_m = g_m − 1 = expm1(m·log1p(r))`, which is negative:
///
/// ```
/// PMT  = r·(pv·g_n − fv)/E_n
/// B_j  = [pv·g_j·E_m + fv·E_j]/E_n
/// PPMT = r·(pv − fv)·g_j/E_n
/// ```
///
/// Each `D` and `E` here is `(1 + r)^x − 1` for a non-positive exponent (``CompoundingRate/powerMinusOne(_:)``)
/// and each `d` or `g` is a power no larger than one, so none overflows and none cancels. These forms can
/// still subtract terms much larger than the answer: the payment of a bullet loan (`fv ≈ pv`), whose
/// `pv − fv·d_n` cancels although the payment `r·pv` is not small, and a balance early in a loan, whose
/// factors each carry a few u that the old form did not. So the payment and the balance are each taken in
/// whichever of two exact forms adds smaller terms (see ``payment`` and ``balance(afterPayments:)``).
/// What cancellation remains is between the caller's own `pv` and `fv` when the answer itself is small.
/// The error bounds are derived in `Scripts/reference-fixtures/evidence/2026-12-31_tvm_conditioning/README.md`;
/// they hold while no intermediate underflows (an exact value below about 1e-296 in `Double` or 1e-6143 in
/// `RealDecimal128` can be wrong in every digit, as the old formulas were).
internal struct LevelAnnuity<T: Real> {
	/// The rate's factors.
	let compounding: CompoundingRate<T>
	/// `n`.
	let periods: Int
	/// `pv`.
	let presentValue: T
	/// `fv`, the balance left after the last payment.
	let futureValue: T
	/// `r > 0`.
	let grows: Bool
	/// `D_n` when `r > 0`, `E_n` when `r < 0`.
	let whole: T

	/// The annuity, or `nil` for a rate this form does not cover: zero (the caller's linear case), not
	/// finite, or at or below −100%.
	init?(presentValue: T, rate: T, periods: Int, futureValue: T) {
		guard rate.isFinite, rate > T(-1), rate != T.zero, periods > 0 else { return nil }
		let compounding: CompoundingRate<T> = CompoundingRate(rate: rate)
		self.compounding = compounding
		self.periods = periods
		self.presentValue = presentValue
		self.futureValue = futureValue
		self.grows = rate > T.zero
		self.whole = Self.fraction(compounding, rate > T.zero, periods)
	}

	/// `D_m` for `r > 0`, `E_m` for `r < 0`.
	private static func fraction(_ compounding: CompoundingRate<T>, _ grows: Bool, _ m: Int) -> T {
		let exponent: T = T(m)
		return grows ? compounding.discountComplement(exponent) : compounding.powerMinusOne(exponent)
	}

	/// `D_m` for `r > 0`, `E_m` for `r < 0`.
	func fraction(_ m: Int) -> T { Self.fraction(compounding, grows, m) }

	/// `d_m = (1 + r)^−m` for `r > 0`, `g_m = (1 + r)^m` for `r < 0`: the factor no larger than one.
	func shrink(_ m: Int) -> T {
		let exponent: T = grows ? T(-m) : T(m)
		return compounding.power(exponent)
	}

	/// The ordinary annuity's payment, in whichever of two exact forms adds smaller terms.
	///
	/// ```
	/// F1:  r·(pv − fv·d_n)/D_n                (r > 0)     r·(pv·g_n − fv)/E_n           (r < 0)
	/// F2:  r·pv + r·(pv − fv)·d_n/D_n         (r > 0)     r·pv + r·(pv − fv)/E_n         (r < 0)
	/// ```
	///
	/// F2 is F1 with `pv·D_n` (or `pv·E_n`) added and taken away. F1 cancels when `fv·d_n` is close to
	/// `pv` although the payment is not small: a bullet loan, `fv ≈ pv`, whose payment is `r·pv`; F2 there
	/// is `r·pv` plus a small term, and `pv − fv` is exact (Sterbenz). F2 cancels instead when `r < 0` and
	/// `|E_n|` is near one (the payment is `r·pv·g_n/E_n`, far smaller than `r·pv`). Their error bounds, in
	/// units of `|r|·u`, are `C1 = K·(|pv| + |fv|·d_n)/D_n` and `C2 = 2|pv| + (K + 1)·|pv − fv|·d_n/D_n`
	/// (with `g_n` and `1/|E_n|` for `r < 0`), `K = P + E⁻ + 4`: the `pv` in F2 is exact, so only the second
	/// term carries the factors' errors. F2 is taken when F1's numerator cancels (its terms exceed twice
	/// their difference) and F2's bound is the smaller (by `Double`'s weights, `K = 13`); otherwise F1, which
	/// then keeps its digits and avoids F2's extra rounding. Either way the payment is within the chosen
	/// form's bound, and where F1 is kept without cancelling that is within `2K·u` of the payment itself.
	var payment: T {
		let rate: T = compounding.rate
		let small: T = shrink(periods)
		let net: T = presentValue - futureValue
		let absPV: T = abs(presentValue)
		let absFV: T = abs(futureValue)
		let absNet: T = abs(net)
		let absWhole: T = abs(whole)
		// The terms' sizes, divided by |r|: F1's numerator over |whole|, and F2's.
		let numeratorSize: T
		let numeratorValue: T
		let netShare: T
		if grows {
			let balloonSize: T = absFV * small
			numeratorSize = absPV + balloonSize
			let balloon: T = futureValue * small
			numeratorValue = abs(presentValue - balloon)
			netShare = small / absWhole
		} else {
			let grownSize: T = absPV * small
			numeratorSize = grownSize + absFV
			let grown: T = presentValue * small
			numeratorValue = abs(grown - futureValue)
			netShare = T(1) / absWhole
		}
		let first: T = numeratorSize / absWhole
		let secondTail: T = absNet * netShare
		let twicePV: T = absPV + absPV
		let weightedTail: T = Self.paymentSecondK * secondTail
		let costFirst: T = Self.paymentFirstK * first
		let costSecond: T = twicePV + weightedTail
		// F1's numerator cancels (loses more than a bit) only when its two terms are more than twice their
		// difference; otherwise F1 keeps its digits and is kept, since F2 adds a rounding of its own.
		let twiceValue: T = numeratorValue + numeratorValue
		let cancels: Bool = numeratorSize > twiceValue
		if cancels, costSecond < costFirst {
			let interestOnly: T = rate * presentValue
			let share: T = grows ? small / whole : T(1) / whole
			let amortising: T = net * share
			let scaledTail: T = rate * amortising
			return interestOnly + scaledTail
		}
		let numerator: T
		if grows {
			let balloon: T = futureValue * small
			numerator = presentValue - balloon
		} else {
			let grown: T = presentValue * small
			numerator = grown - futureValue
		}
		let scaled: T = rate * numerator
		return scaled / whole
	}

	/// The weights of the two payment forms' error bounds, `K` and `K + 1` for `Double` (`P = 4`, `E⁻ = 5`
	/// units of u). `RealDecimal128`'s are 29 and 30; where the two choices differ the two bounds are within
	/// a few percent of each other, and the generator's bound for a case is the larger of them there.
	private static var paymentFirstK: T { T(13) }
	private static var paymentSecondK: T { T(14) }

	/// The balance after `j` ordinary payments, `0 ≤ j ≤ n`, in whichever of two exact forms adds smaller
	/// terms.
	///
	/// With `X = (g_j − 1)/(g_n − 1)`, the share of `pv − fv` repaid after `j` payments (`d_m·D_j/D_n` for
	/// `r > 0`, `E_j/E_n` for `r < 0`, in `[0, 1]`):
	///
	/// ```
	/// B1 = [pv·D_m + fv·d_m·D_j]/D_n         (r > 0)     [pv·g_j·E_m + fv·E_j]/E_n     (r < 0)
	/// B2 = pv − (pv − fv)·X
	/// ```
	///
	/// B1 never subtracts when `pv` and `fv` have the same sign but each of its factors carries a few u;
	/// B2 is nearly exact early in the loan (`X` small), where the exact `pv` dominates and the factors'
	/// errors touch only the small term, and cancels late (`X` near one). Their error bounds, in units of u,
	/// are `C1 = K·(|pv·D_m| + |fv·d_m·D_j|)/D_n` and `C2 = |pv| + (K + 1)·|pv − fv|·X`, `K = P + 2E⁻ + 4`;
	/// the smaller is taken (by `Double`'s weights, `K = 18`). For `X ≤ 1/2`, `(|pv| + |fv|)·X` is at most
	/// `|pv|·(1 − X) + |fv|·X`, the sum B1 adds.
	func balance(afterPayments j: Int) -> T {
		let remaining: Int = periods - j
		let paidShare: T = fraction(j)
		let remainingShare: T = fraction(remaining)
		let principalTerm: T
		let balloonTerm: T
		let repaid: T
		if grows {
			let discount: T = shrink(remaining)
			principalTerm = presentValue * remainingShare
			let discounted: T = futureValue * discount
			balloonTerm = discounted * paidShare
			let discountedShare: T = discount * paidShare
			repaid = discountedShare / whole
		} else {
			let grown: T = presentValue * shrink(j)
			principalTerm = grown * remainingShare
			balloonTerm = futureValue * paidShare
			repaid = paidShare / whole
		}
		let net: T = presentValue - futureValue
		let firstSize: T = abs(principalTerm) + abs(balloonTerm)
		let first: T = firstSize / abs(whole)
		let netPart: T = abs(net) * repaid
		let weightedPart: T = Self.balanceSecondK * netPart
		let costFirst: T = Self.balanceFirstK * first
		let costSecond: T = abs(presentValue) + weightedPart
		if costSecond < costFirst {
			let paidDown: T = net * repaid
			return presentValue - paidDown
		}
		let total: T = principalTerm + balloonTerm
		return total / whole
	}

	/// The weights of the two balance forms' bounds, `K` and `K + 1` for `Double` (see the payment's);
	/// `RealDecimal128`'s are 42 and 43.
	private static var balanceFirstK: T { T(18) }
	private static var balanceSecondK: T { T(19) }

	/// The principal portion of ordinary payment `k`, `1 ≤ k ≤ n`.
	func principal(period k: Int) -> T {
		let paid: Int = k - 1
		let factor: T = grows ? shrink(periods - paid) : shrink(paid)
		let net: T = presentValue - futureValue
		let scaled: T = compounding.rate * net
		let portion: T = scaled * factor
		return portion / whole
	}
}

/// The sum of `values` by pairwise (cascade) summation.
///
/// Each value passes through at most `⌈log2 N⌉` additions, so the result is within
/// `⌈log2 N⌉·u·Σ|values|` of the exact sum, in any radix; a left-to-right sum is within `(N − 1)·u·Σ|values|`.
///
/// - Parameter values: The terms.
/// - Returns: Their sum; zero for none.
internal func pairwiseSum<T: Real>(_ values: [T]) -> T {
	guard let first = values.first else { return T.zero }
	var level: [T] = values
	while level.count > 1 {
		var next: [T] = []
		next.reserveCapacity((level.count + 1) / 2)
		var index: Int = 0
		while index + 1 < level.count {
			let pair: T = level[index] + level[index + 1]
			next.append(pair)
			index += 2
		}
		if index < level.count { next.append(level[index]) }
		level = next
	}
	return level.first ?? first
}
