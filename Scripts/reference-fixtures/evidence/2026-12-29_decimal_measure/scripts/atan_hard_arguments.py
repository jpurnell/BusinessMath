#!/usr/bin/env python3
"""Decimal128 arguments for the atan bit-identity check: the table's points i/64 and their reciprocals, the midpoints
(2i+1)/128 where the table index changes, powers of ten and of two across the converted range, and one. Each is
rounded to 34 digits; DecimalDiff adds neighbours at +-1 and +-2 units in the last place. Computes; draws nothing.
    python3 -I atan_hard_arguments.py OUT
"""
import sys
from fractions import Fraction


def round34(q):
    """A positive fraction rounded to 34 significant digits, as a numeral (ties cannot matter here)."""
    e = len(str(q.numerator // q.denominator)) - 34 if q >= 1 else -34
    while q / Fraction(10) ** e >= 10 ** 34:
        e += 1
    while q / Fraction(10) ** e < 10 ** 33:
        e -= 1
    c = round(q / Fraction(10) ** e)
    return f"{c}E{e}"


values = [Fraction(1)]
for i in range(1, 65):
    values += [Fraction(i, 64), Fraction(64, i)]
for i in range(0, 64):
    values += [Fraction(2 * i + 1, 128), Fraction(128, 2 * i + 1)]
for k in range(-150, 151):
    values.append(Fraction(10) ** k)
for k in range(-480, 481, 3):
    values.append(Fraction(2) ** k)
with open(sys.argv[1], "w") as f:
    f.write("# atan_hard_arguments.py (see the docstring)\n")
    f.write("\n".join(round34(v) for v in values) + "\n")
print(len(values))
