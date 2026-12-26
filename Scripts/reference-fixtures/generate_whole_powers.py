#!/usr/bin/env python3
"""Exact values of `(1 + r)^n` for the whole exponents the time-value functions use (2026-12-25).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python. Standard library only.

    python3 generate_whole_powers.py

Writes Tests/BusinessMathTests/Fixtures/wholePowers.json. This script draws **nothing**: 52 rates from 0.001 to 0.5 (three
decimal places each) and 20 exponents from 1 to 360, and the negative of six of them. The arithmetic is exact: `Fraction`s
throughout, rounded once at the end.

Each case is `rate` (the numeral), `exponent`, and two answers, because the two types hold different bases:

- `decimal`: `(1 + rate)^exponent` for the decimal number `1 + rate` exactly, rounded to 34 significant digits, ties to even: the
  one `RealDecimal128` that is correct.
- `double`: `b^exponent` for `b = RN(1 + RN(rate))`, the `Double` a caller's `1 + rate` is, rounded to the nearest `Double`
  (16 hex digits of its bit pattern).

Why: every time-value function formed `(1 + r)^n` with the real-exponent power. Measured over all 18,720 pairs of these rates
with `n` from 1 to 360 (`measure_whole_powers.py`), that power is up to 1.37 units in the last place from exact in
`RealDecimal128` and not the correctly rounded value at 2,964 of them; binary powering in two words is correctly rounded at
every one, and several times cheaper there.
"""

import decimal
import hashlib
import json
import struct
from fractions import Fraction
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "Tests" / "BusinessMathTests" / "Fixtures" / "wholePowers.json"

RATES = [f"0.{j:03d}" for j in range(1, 21)] + [f"0.{j:03d}" for j in range(25, 101, 5)] + [f"0.{j:03d}" for j in range(125, 501, 25)]
EXPONENTS = [1, 2, 3, 5, 7, 10, 12, 24, 36, 60, 84, 120, 127, 180, 240, 256, 300, 321, 348, 360]
NEGATIVE = [-1, -12, -56, -120, -127, -360]


def to_decimal34(value):
    context = decimal.Context(prec=34, rounding=decimal.ROUND_HALF_EVEN, Emax=6144, Emin=-6143)
    return str(context.divide(decimal.Decimal(value.numerator), decimal.Decimal(value.denominator)))


def to_double_bits(value):
    # int / int is correctly rounded in Python.
    return f"{struct.unpack('>Q', struct.pack('>d', value.numerator / value.denominator))[0]:016x}"


def main():
    assert len(RATES) == 52
    cases = []
    for rate in RATES:
        exact_base = 1 + Fraction(rate)
        double_base = Fraction(1.0 + float(rate))
        for n in EXPONENTS + NEGATIVE:
            cases.append({"rate": rate, "exponent": n, "decimal": to_decimal34(exact_base ** n),
                          "double": to_double_bits(double_base ** n)})
    document = {"reference": "exact rational arithmetic (Python fractions), rounded once", "cases": cases}
    text = json.dumps(document, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(len(cases), "cases", hashlib.sha256(text.encode()).hexdigest())


if __name__ == "__main__":
    main()
