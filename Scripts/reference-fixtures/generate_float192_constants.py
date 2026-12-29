#!/usr/bin/env python3
"""The constants in Sources/BusinessMathDecimal/Float192Constants.swift, from mpmath at 130 digits.

Run by hand and commit the output; nothing in CI executes it.

    PYTHONPATH=<mpmath> python3 generate_float192_constants.py > ../../Sources/BusinessMathDecimal/Float192Constants.swift
    PYTHONPATH=<mpmath> python3 generate_float192_constants.py --check    # the facts the error bounds rely on

Every floating constant is rounded to the nearest 192-bit binary significand (an exactly representable one
is exact), so its relative error is at most 2^-192; the two series' coefficients are fixed point, rounded to
the nearest unit of 2^-191. This script draws nothing.

`--check` prints, and asserts, the three facts about the tables that the derivations in
`Float192Functions.swift` quote:

- the largest |m * inv - 1| over each interval of the logarithm's table (the reduced argument of the series);
- the truncation of each series at the edge of its region;
- the first omitted term of Stirling's series at the smallest argument it is used at.

Each assertion is the figure the derivation quotes, not a weaker one. `Float192ConstantFactsTests` re-derives
the same facts in whole-number arithmetic from the committed constants, so they are checked wherever the
test suite runs, without Python.
"""

import sys
from fractions import Fraction

import mpmath
from mpmath import mp, mpf

mp.dps = 130

BITS = 192
POWER_RANGE = 150
"""Powers of ten from 10^-150 to 10^150: an argument or a result outside them takes the reference path."""

EXP_DEGREE = 20
"""Degree of the Taylor polynomial of e^s, for |s| < 2^-7: the first omitted term is below 2^-212."""

LOG_DEGREE = 25
"""log(1 + r) = r * sum_{j=0}^{25} (-r)^j / (j + 1), for |r| <= 2^-7.9."""

LOG_TABLE_BITS = 7
LOG_SCALE_BITS = 16

SINE_DEGREE = 21
COSINE_DEGREE = 22
TRIG_REDUCED_LIMIT = mpf("0.8")
"""sin r = r * sum_{j=0}^{21} (-t)^j/(2j+1)!, cos r = sum_{j=0}^{22} (-t)^j/(2j)!, t = r^2, for |r| < 0.8 (added
2026-12-29; derivation in Scripts/reference-fixtures/evidence/2026-12-29_decimal_measure/TRIG_FAST_PATH.md)."""

ARCTAN_TABLE_STEPS = 64
ARCTAN_DEGREE = 14
ARCTAN_REDUCED_LIMIT = mpf(2) ** -7
"""atan w = atan(i/64) + atan(z), z = (w - i/64)/(1 + w i/64), |z| < 2^-7; atan z = z * sum_{j=0}^{14} (-z^2)^j/(2j+1)
(added 2026-12-29; derivation in Scripts/reference-fixtures/evidence/2026-12-29_decimal_measure/TRIG_FAST_PATH.md)."""

STIRLING_TERMS = 26
STIRLING_FLOOR = 48
"""Stirling's series is used at y >= 48 with 26 terms; `--check` prints the first omitted term there."""


def limbs(value):
    """(negative, exponent, significand) with value = significand / 2^192 * 2^exponent, significand in
    [2^191, 2^192), rounded to nearest."""
    value = mpf(value)
    if value == 0:
        return (False, 0, 0)
    negative = value < 0
    magnitude = -value if negative else value
    mantissa, exponent = mpmath.frexp(magnitude)  # mantissa in [0.5, 1)
    significand = int(mpmath.nint(mpmath.ldexp(mantissa, BITS)))
    if significand == 1 << BITS:
        significand >>= 1
        exponent += 1
    assert (1 << (BITS - 1)) <= significand < (1 << BITS)
    return (negative, int(exponent), significand)


def literal(value):
    negative, exponent, significand = limbs(value)
    high = significand >> 128
    middle = (significand >> 64) & ((1 << 64) - 1)
    low = significand & ((1 << 64) - 1)
    sign = "true" if negative else "false"
    return (f"Float192(negative: {sign}, exponent: {exponent}, high: 0x{high:016x}, "
            f"middle: 0x{middle:016x}, low: 0x{low:016x})")


def fixed_literal(value):
    """A non-negative value below 2 as a whole number of units of 2^-191, rounded to nearest."""
    units = int(mpmath.nint(mpmath.ldexp(mpf(value), 191)))
    assert 0 <= units < (1 << 192)
    high = units >> 128
    middle = (units >> 64) & ((1 << 64) - 1)
    low = units & ((1 << 64) - 1)
    return f"Fixed191(high: 0x{high:016x}, middle: 0x{middle:016x}, low: 0x{low:016x})"


def log_table():
    """(inverse numerator, -ln(inverse)) for each of the 128 intervals of m in [1, 2), and the largest
    |m * inverse - 1| over all of them, as an exact fraction."""
    count = 1 << LOG_TABLE_BITS
    scale = 1 << LOG_SCALE_BITS
    rows = []
    worst = Fraction(0)
    for index in range(count):
        low = Fraction(count + index, count)
        high = Fraction(count + index + 1, count)
        middle = (low + high) / 2
        numerator = int(round(Fraction(scale) / middle))
        inverse = Fraction(numerator, scale)
        worst = max(worst, abs(low * inverse - 1), abs(high * inverse - 1))
        rows.append((numerator, -mpmath.log(mpf(numerator) / scale)))
    return rows, worst


def stirling_coefficient(k):
    return mpmath.bernoulli(2 * k) / (2 * k * (2 * k - 1))


def check():
    rows, worst = log_table()
    bound = mpmath.log(mpf(worst.numerator) / worst.denominator, 2)
    print(f"log table: largest |m * inv - 1| = 2^{mpmath.nstr(bound, 8)}")
    assert bound < mpf("-7.9")
    rho = mpf(2) ** mpf("-7.9")
    tail = rho ** (LOG_DEGREE + 1) / (LOG_DEGREE + 2) / (1 - rho)
    print(f"log series: omitted part of sum (-r)^j/(j+1) at |r| = 2^-7.9 is below 2^{mpmath.nstr(mpmath.log(tail, 2), 8)}")
    assert tail < mpf(2) ** -210, "the logarithm's derivation quotes 2^-210"
    s = mpf(2) ** -7
    tail = s ** (EXP_DEGREE + 1) / mpmath.factorial(EXP_DEGREE + 1) / (1 - s / (EXP_DEGREE + 2))
    print(f"exp series: omitted part at |s| = 2^-7 is below 2^{mpmath.nstr(mpmath.log(tail, 2), 8)}")
    assert tail < mpf(2) ** -212, "the exponential's derivation quotes 2^-212"
    y = mpf(STIRLING_FLOOR)
    omitted = abs(stirling_coefficient(STIRLING_TERMS + 1)) / y ** (2 * STIRLING_TERMS + 1)
    print(f"Stirling: first omitted term at y = {STIRLING_FLOOR} with {STIRLING_TERMS} terms is "
          f"2^{mpmath.nstr(mpmath.log(omitted, 2), 8)}")
    assert omitted < mpf(2) ** -212, "Stirling's derivation quotes 2^-212"
    print(f"Stirling: the first omitted coefficient, B_{2 * STIRLING_TERMS + 2}/({2 * STIRLING_TERMS + 2}*{2 * STIRLING_TERMS + 1}), "
          f"for Float192ConstantFactsTests: {literal(stirling_coefficient(STIRLING_TERMS + 1))}")
    largest = max(abs(stirling_coefficient(k + 1) / stirling_coefficient(k)) for k in range(1, STIRLING_TERMS))
    print(f"Stirling: largest ratio of successive coefficients is {mpmath.nstr(largest, 6)} "
          f"(below y^2/32 = {STIRLING_FLOOR ** 2 // 32})")
    assert largest < STIRLING_FLOOR ** 2 / 32
    # The trigonometric fast path (2026-12-29): truncation at |r| < 0.8 and the Horner bounds the derivation quotes.
    t = TRIG_REDUCED_LIMIT ** 2
    sine = [(-1) ** j / mpmath.factorial(2 * j + 1) for j in range(SINE_DEGREE + 1)]
    cosine = [(-1) ** j / mpmath.factorial(2 * j) for j in range(COSINE_DEGREE + 1)]
    sine_omitted = t ** (SINE_DEGREE + 1) / mpmath.factorial(2 * SINE_DEGREE + 3)
    cosine_omitted = t ** (COSINE_DEGREE + 1) / mpmath.factorial(2 * COSINE_DEGREE + 2)
    print(f"sine series: first omitted term at |r| = 0.8 is 2^{mpmath.nstr(mpmath.log(sine_omitted, 2), 8)}")
    print(f"cosine series: first omitted term at |r| = 0.8 is 2^{mpmath.nstr(mpmath.log(cosine_omitted, 2), 8)}")
    # Alternating series with decreasing terms: the tail is below the first omitted term.
    assert sine_omitted < mpf(2) ** -200, "the derivation quotes 2^-200"
    assert cosine_omitted < mpf(2) ** -206, "the derivation quotes 2^-206"

    def horner_bound(a):
        """Upper bound, in units of u, of the Horner error at |t| <= 0.64 by E_k <= t E_{k+1} + (|P_{k+1}| t +
        |a_k|/2 + |P_k|), with |P_k| bounded by sum_{j>=k} |a_j| t^(j-k)."""
        n = len(a) - 1
        bound = [mpf(0)] * (n + 2)
        for k in range(n, -1, -1):
            bound[k] = abs(a[k]) + bound[k + 1] * t
        error = mpf(0)
        for k in range(n, -1, -1):
            error = t * error + bound[k + 1] * t + abs(a[k]) / 2 + bound[k]
        derivative = sum(j * abs(a[j]) * t ** (j - 1) for j in range(1, n + 1))
        return error, derivative, bound[0]

    sine_error, sine_slope, _ = horner_bound(sine)
    cosine_error, cosine_slope, _ = horner_bound(cosine)
    print(f"sine Horner: {mpmath.nstr(sine_error, 6)}u absolute, |S'| <= {mpmath.nstr(sine_slope, 6)}")
    print(f"cosine Horner: {mpmath.nstr(cosine_error, 6)}u absolute, |C'| <= {mpmath.nstr(cosine_slope, 6)}")
    assert sine_error <= mpf("1.90") and sine_slope <= mpf("0.178"), "the derivation quotes 1.90u and 0.178"
    assert cosine_error <= mpf("2.72") and cosine_slope <= mpf("0.556"), "the derivation quotes 2.72u and 0.556"
    s_min = mpmath.sin(TRIG_REDUCED_LIMIT) / TRIG_REDUCED_LIMIT
    c_min = mpmath.cos(TRIG_REDUCED_LIMIT)
    print(f"at |r| = 0.8: sin(r)/r >= {mpmath.nstr(s_min, 8)}, cos(r) >= {mpmath.nstr(c_min, 8)}")
    assert s_min >= mpf("0.8966") and c_min >= mpf("0.6967")
    # The inverse tangent's fast path (2026-12-29).
    t = ARCTAN_REDUCED_LIMIT ** 2
    arctan = [mpf((-1) ** j) / (2 * j + 1) for j in range(ARCTAN_DEGREE + 1)]
    arctan_omitted = t ** (ARCTAN_DEGREE + 1) / (2 * ARCTAN_DEGREE + 3)
    print(f"arctangent series: first omitted term at |z| = 2^-7 is 2^{mpmath.nstr(mpmath.log(arctan_omitted, 2), 8)}")
    assert arctan_omitted < mpf(2) ** -213, "the derivation quotes 2^-213"
    n = len(arctan) - 1
    bound = [mpf(0)] * (n + 2)
    for k in range(n, -1, -1):
        bound[k] = abs(arctan[k]) + bound[k + 1] * t
    error = mpf(0)
    for k in range(n, -1, -1):
        error = t * error + bound[k + 1] * t + abs(arctan[k]) / 2 + bound[k]
    slope = sum(j * abs(arctan[j]) * t ** (j - 1) for j in range(1, n + 1))
    print(f"arctangent Horner: {mpmath.nstr(error, 6)}u absolute, |A'| <= {mpmath.nstr(slope, 6)}")
    assert error <= mpf("1.501") and slope <= mpf("0.3334"), "the derivation quotes 1.501u and 0.3334"
    for power in range(0, 58):
        assert limbs(mpf(10) ** power)[2] * (1 << 0) and mpf(10) ** power < mpf(2) ** BITS
    print("powers of ten: 10^0 to 10^57 are below 2^192, so their entries are exact")


def emit():
    print(f"""/// Constants for ``Float192``, generated by `Scripts/reference-fixtures/generate_float192_constants.py`
/// with mpmath {mpmath.__version__} at {mp.dps} digits. Do not edit by hand.
///
/// Each ``Float192`` is the nearest 192-bit significand to the exact value, so its relative error is at
/// most 2^-192; a value that 192 bits hold (a power of ten up to 10^57) is exact. Each ``Fixed191`` is the
/// nearest whole number of units of 2^-191, so its absolute error is at most 2^-192.
@available(anyAppleOS 26.0, *)
enum Float192Constants {{

	/// ln 2.
	static let ln2: Float192 = {literal(mpmath.log(2))}

	/// ln 10.
	static let ln10: Float192 = {literal(mpmath.log(10))}

	/// ln(2π)/2.
	static let halfLogTwoPi: Float192 = {literal(mpmath.log(2 * mp.pi) / 2)}

	/// 2/√π.
	static let twoOverSqrtPi: Float192 = {literal(2 / mpmath.sqrt(mp.pi))}

	/// π/2, the trigonometric fast path's reduction constant.
	static let halfPi: Float192 = {literal(mp.pi / 2)}

	/// The exponent of the first entry of ``powersOfTen``: the table runs from `10^-{POWER_RANGE}` to `10^{POWER_RANGE}`.
	static let lowestPowerOfTen: Int = -{POWER_RANGE}

	/// `10^n` for `n` from {-POWER_RANGE} to {POWER_RANGE}.
	static let powersOfTen: [Float192] = [""")
    for power in range(-POWER_RANGE, POWER_RANGE + 1):
        comma = "," if power < POWER_RANGE else ""
        print(f"\t\t{literal(mpf(10) ** power)}{comma}")
    print(f"""	]

	/// `1/k!` for `k` from 0 to {EXP_DEGREE}, in units of `2^-191`: the Taylor coefficients of `e^s`.
	static let exponentialSeries: [Fixed191] = [""")
    for k in range(EXP_DEGREE + 1):
        comma = "," if k < EXP_DEGREE else ""
        print(f"\t\t{fixed_literal(1 / mpmath.factorial(k))}{comma}")
    print(f"""	]

	/// `1/(j + 1)` for `j` from 0 to {LOG_DEGREE}, in units of `2^-191`: `log(1 + r) = r · Σ (−r)^j / (j + 1)`.
	static let logarithmSeries: [Fixed191] = [""")
    for j in range(LOG_DEGREE + 1):
        comma = "," if j < LOG_DEGREE else ""
        print(f"\t\t{fixed_literal(mpf(1) / (j + 1))}{comma}")
    rows, _ = log_table()
    print(f"""	]

	/// For each of the {1 << LOG_TABLE_BITS} intervals `[1 + i/{1 << LOG_TABLE_BITS}, 1 + (i + 1)/{1 << LOG_TABLE_BITS})` of a mantissa, the
	/// numerator `n` of a multiplier `n / 2^{LOG_SCALE_BITS}` near the reciprocal of the interval's midpoint.
	static let logarithmMultipliers: [UInt64] = [""")
    for start in range(0, len(rows), 8):
        chunk = ", ".join(str(rows[i][0]) for i in range(start, min(start + 8, len(rows))))
        comma = "," if start + 8 < len(rows) else ""
        print(f"\t\t{chunk}{comma}")
    print(f"""	]

	/// `-ln(n / 2^{LOG_SCALE_BITS})` for each multiplier of ``logarithmMultipliers``: the logarithm of the exact
	/// multiplier, so the reduction `m · n / 2^{LOG_SCALE_BITS}` introduces no error of its own.
	static let logarithmOffsets: [Float192] = [""")
    for index, row in enumerate(rows):
        comma = "," if index < len(rows) - 1 else ""
        print(f"\t\t{literal(row[1])}{comma}")
    print(f"""	]

	/// `B_2k / (2k(2k − 1))` for `k` from 1 to {STIRLING_TERMS}: the coefficients of Stirling's series for `log Γ`.
	static let stirling: [Float192] = [""")
    for k in range(1, STIRLING_TERMS + 1):
        comma = "," if k < STIRLING_TERMS else ""
        print(f"\t\t{literal(stirling_coefficient(k))}{comma}")
    print(f"""	]

	/// `(−1)^j / (2j + 1)!` for `j` from 0 to {SINE_DEGREE}: `sin r = r · Σ a_j t^j` with `t = r²`.
	static let sineSeries: [Float192] = [""")
    for j in range(SINE_DEGREE + 1):
        comma = "," if j < SINE_DEGREE else ""
        print(f"\t\t{literal((-1) ** j / mpmath.factorial(2 * j + 1))}{comma}")
    print(f"""	]

	/// `(−1)^j / (2j)!` for `j` from 0 to {COSINE_DEGREE}: `cos r = Σ a_j t^j` with `t = r²`.
	static let cosineSeries: [Float192] = [""")
    for j in range(COSINE_DEGREE + 1):
        comma = "," if j < COSINE_DEGREE else ""
        print(f"\t\t{literal((-1) ** j / mpmath.factorial(2 * j))}{comma}")
    print(f"""	]

	/// `atan(i/{ARCTAN_TABLE_STEPS})` for `i` from 0 to {ARCTAN_TABLE_STEPS}: the inverse tangent's table.
	static let arctangentTable: [Float192] = [""")
    for i in range(ARCTAN_TABLE_STEPS + 1):
        comma = "," if i < ARCTAN_TABLE_STEPS else ""
        print(f"\t\t{literal(mpmath.atan(mpf(i) / ARCTAN_TABLE_STEPS))}{comma}")
    print(f"""	]

	/// `(−1)^j / (2j + 1)` for `j` from 0 to {ARCTAN_DEGREE}: `atan z = z · Σ a_j t^j` with `t = z²`.
	static let arctangentSeries: [Float192] = [""")
    for j in range(ARCTAN_DEGREE + 1):
        comma = "," if j < ARCTAN_DEGREE else ""
        print(f"\t\t{literal(mpf((-1) ** j) / (2 * j + 1))}{comma}")
    print("\t]")
    print("}")


if __name__ == "__main__":
    if "--check" in sys.argv[1:]:
        check()
    else:
        emit()
