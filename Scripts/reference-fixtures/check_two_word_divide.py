#!/usr/bin/env python3
"""Holds two-word quotients to exact rational arithmetic (2026-12-28).

Run by hand. Reads the file `TwoWordDivideDumpTests` writes (it draws; this script draws nothing): each line is a category and
eight `Double`s by bit pattern, `xh xl yh yl`, then the two words of `x / y` by three quotient digits and by two. Python integers
only, so every figure is exact until it is printed.

For each quotient `z` it forms `|z y - x| / |x|`, the relative error, in units of `u² = 2^-106`, and prints the worst per
category and overall for both algorithms. It fails (exit 1) if any two-digit quotient is past the derived bound `14 u² + 71 u³`
(`DERIVATION.md` beside the evidence), if a pair it is given is not normalized, or if a result is not.

    python3 check_two_word_divide.py two_word_divide.tsv
"""
import struct
import sys
from fractions import Fraction

U = Fraction(1, 2 ** 53)
BOUND = 14 + 71 * U          # in units of u²
UNIT = Fraction(1, 2 ** 106)


def value(text):
    return Fraction(struct.unpack(">d", struct.pack(">Q", int(text, 16)))[0])


def ulp(x):
    """The spacing of doubles at |x| (a normal number)."""
    m = abs(x)
    e = m.numerator.bit_length() - m.denominator.bit_length()
    if Fraction(2) ** e > m:
        e -= 1
    return Fraction(2) ** (e - 52)


def normalized(high, low):
    return abs(low) <= ulp(high) / 2


def main():
    worst = {}
    counts = {}
    lines = 0
    leading_differs = 0
    for line in open(sys.argv[1]):
        fields = line.rstrip("\n").split("\t")
        if len(fields) != 9:
            continue
        category = fields[0]
        xh, xl, yh, yl, ah, al, bh, bl = (value(f) for f in fields[1:])
        if not (normalized(xh, xl) and normalized(yh, yl)):
            sys.exit(f"an operand is not normalized: {line}")
        if not (normalized(ah, al) and normalized(bh, bl)):
            sys.exit(f"a result is not normalized: {line}")
        x, y = xh + xl, yh + yl
        three = abs((ah + al) * y - x) / abs(x) / UNIT
        two = abs((bh + bl) * y - x) / abs(x) / UNIT
        if two > BOUND:
            sys.exit(f"PAST THE DERIVED BOUND: {float(two)} units at {line}")
        entry = worst.setdefault(category, [Fraction(0), Fraction(0), "", ""])
        if three > entry[0]:
            entry[0], entry[2] = three, line.rstrip("\n")
        if two > entry[1]:
            entry[1], entry[3] = two, line.rstrip("\n")
        counts[category] = counts.get(category, 0) + 1
        if ah != bh:
            leading_differs += 1
        lines += 1
    print(f"{lines} operand pairs; relative error in units of u^2 = 2^-106; derived bound for two digits {float(BOUND):.6f}")
    print(f"{'category':10s} {'pairs':>9s} {'three digits, worst':>20s} {'two digits, worst':>19s}")
    overall = [Fraction(0), Fraction(0)]
    for category, entry in worst.items():
        print(f"{category:10s} {counts[category]:9d} {float(entry[0]):20.4f} {float(entry[1]):19.4f}")
        overall = [max(overall[0], entry[0]), max(overall[1], entry[1])]
    print(f"{'all':10s} {lines:9d} {float(overall[0]):20.4f} {float(overall[1]):19.4f}")
    print(f"leading words differ between the two quotients at {leading_differs} pairs")
    for category, entry in worst.items():
        print(f"worst two-digit case, {category}: {entry[3]}")


if __name__ == "__main__":
    main()
