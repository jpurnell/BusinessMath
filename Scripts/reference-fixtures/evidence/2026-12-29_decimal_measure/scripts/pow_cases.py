#!/usr/bin/env python3
"""Enumerated pow inputs for Stage B (2026-12-31; POW_CORRECTLY_ROUNDED.md). Enumerates; draws nothing.

    python3 pow_cases.py OUT

One line per case, `x y class`, each number as sign:coefficient:exponent (the encoding PowPublic builds):

  tieWhole      x^n exactly a 35-digit number ending in 5 (a tie), n of either sign
  exactWhole35  x^n exactly a 35-digit number not ending in 5
  tieFraction   x^y with a fractional y exactly a 35-digit number ending in 5
  exactFraction x^y with a fractional y exactly representable (4^1.5, 32^0.2, 10^(k·y), ...)
  powersTwoTen  2^n, 10^n, 0.1^n, 0.5^n for n from -400 to 400 and at the range edges
  small         x^0, x^1, x^2, x^-1, x^-2 and negative bases with whole exponents
  edges         results at the overflow threshold and through the subnormals to zero
  special       zeros, infinities, NaN, one and minus one, with whole, odd, huge and fractional exponents
"""
import sys


def enc(value_text):
    """A numeral (int or 'c e' pair) to sign:coefficient:exponent."""
    return value_text


def num(c, e=0, negative=False):
    assert 0 <= c < 10 ** 34
    return f"{'-' if negative else '+'}:{c}:{e}"


def main(out):
    lines = []

    def add(x, y, cls):
        lines.append(f"{x} {y} {cls}")

    def whole(n):
        return num(abs(n), 0, n < 0)

    # Ties with whole exponents: M ending in 5, M^n of exactly 35 digits.
    for m in list(range(15, 1000, 10)) + list(range(1005, 100000, 990)):
        for n in range(2, 120):
            p = m ** n
            if len(str(p)) == 35:
                for e in (0, -1, -len(str(m)), 3):
                    add(num(m, e), whole(n), "tieWhole")
                    add(num(m, e, True), whole(n), "tieWhole")
            if len(str(p)) > 35:
                break
    # Negative n: 1/2^i = 5^i 10^-i. 5^50 has 35 digits and ends in 5.
    for base, n in ((2, -50), (4, -25), (32, -10), (1024, -5)):
        for e in (0, -2, 2):
            add(num(base, e), whole(n), "tieWhole")
    # Exact 35-digit powers that are not ties.
    for base in (2, 3, 7, 11, 13, 6, 12, 98, 99, 101):
        for n in range(2, 200):
            p = base ** n
            if len(str(p)) == 35:
                add(num(base, 0), whole(n), "exactWhole35")
                add(num(base, -1), whole(n), "exactWhole35")
    for base, n in ((5, -113), (5, -114), (5, -115), (5, -116), (25, -57), (125, -38), (5, -112)):
        add(num(base, 0), whole(n), "exactWhole35")

    # Ties with fractional exponents: x = s^b < 10^34, y = a/b (a > b, coprime), s ending in 5 with s^a of 35 digits.
    import math
    for b, a_values in ((2, (3, 5, 7)), (4, (5, 7)), (5, (6, 7, 8, 9)), (8, (9, 11)), (10, (11, 13))):
        for a in a_values:
            start = int(10 ** (34 / a)) - 10
            start -= start % 10
            count = 0
            s = start + 5
            while count < 150:
                p = s ** a
                if len(str(p)) > 35 or s ** b >= 10 ** 34:
                    break
                if len(str(p)) == 35:
                    y_num = a * 10 ** 6 // b
                    add(num(s ** b, 0), num(y_num, -6), "tieFraction")
                    add(num(s ** b, -2 * b), num(y_num, -6), "tieFraction")
                    count += 1
                s += 10 + 10 * (count * 7919 % 13)
    # Negative a: x = 2^(2i), y = -5/2 gives 2^(-5i) = 5^(5i) 10^(-5i); 5^50 is a 35-digit tie at i = 10.
    add(num(2 ** 20, 0), num(25, -1, True), "tieFraction")
    add(num(2 ** 20, -4), num(25, -1, True), "tieFraction")
    add(num(2 ** 10, 0), num(5, 0, True), "tieFraction")  # 2^-50: whole exponent, for comparison

    # Exact results with fractional exponents.
    exact = [(4, 0, 15, -1), (32, 0, 2, -1), (8, 0, 13333333333333333333333333333333, -32),
             (16, 0, 25, -2), (16, 0, 75, -2), (1024, 0, 1, -1), (9, 0, 15, -1), (27, 0, 5, -1),
             (1, 6, 15, -1), (1, 6, 5, -1), (1, 4, 25, -2), (1, 10, 3, -1), (1, -6, 15, -1),
             (25, -2, 15, -1), (125, 0, 2, -1), (243, 0, 2, -1), (3125, 0, 4, -1), (64, 0, 5, -1)]
    for c, e, yc, ye in exact:
        add(num(c, e), num(yc, ye), "exactFraction")
        add(num(c, e), num(yc, ye, True), "exactFraction")

    # Powers of two and ten.
    for n in list(range(-400, 401)) + [6144, 6145, 6143, 6176, 6177, 6175, 6110, 6111, -6143, -6144, -6176, -6177]:
        add(num(10), whole(n), "powersTwoTen")
        add(num(1, -1), whole(n), "powersTwoTen")
    for n in list(range(-400, 401)) + list(range(20400, 20420)) + list(range(-20520, -20400)):
        add(num(2), whole(n), "powersTwoTen")
        add(num(5, -1), whole(n), "powersTwoTen")

    # Small exponents and negative bases.
    bases = [num(3), num(7, -1), num(1234567890123456789012345678901234, -33), num(9999999999999999999999999999999999, 0),
             num(1000000000000000000000000000000001, -33), num(15, -1), num(110, -2), num(1, 0), num(1000, -3)]
    for b in bases:
        for n in (0, 1, 2, -1, -2, 3, -3, 17, -17):
            add(b, whole(n), "small")
            add("-" + b[1:], whole(n), "small")

    # Edges: overflow and the subnormals.
    for c, e, yc, ye in ((10, 0, 6144, 0), (10, 0, 61445, -1), (10, 0, 614449, -2), (10, 0, 6145, 0),
                         (9999, -3, 6144, 0), (10, 0, 6176, 0, ), (10, 0, 6175, 0)):
        add(num(c, e), num(yc, ye), "edges")
        add(num(c, e), num(yc, ye, True), "edges")
    for k in range(6140, 6180):
        add(num(1, -1), num(k), "edges")
        add(num(3, -1), num(k * 1913, -3), "edges")
    for y in range(-20520, -20380, 7):
        add(num(2), num(abs(y) * 10 + 3, -1, True), "edges")

    # Subnormal ties (added 2026-12-31 after review): the exact value P·10^-6177 with P ending in 5 and at most 35
    # digits is halfway between two multiples of 10^-6176. Whole exponents dividing 6177 = 3·29·71, reciprocals, and
    # fractional exponents; and exact subnormal powers that are not ties.
    count = 0
    for m in range(5, 460_000_000_000, 1_536_870_912):
        m = m - m % 10 + 5
        if len(str(m ** 3)) > 35:
            break
        for pad in (0, 2):
            add(num(m * 10 ** pad, -2059 - pad), whole(3), "subnormalTieWhole")
        add(num(m, -2059, True), whole(3), "subnormalTieWhole")
        count += 1
    for m in (5, 15):
        add(num(m, -213), whole(29), "subnormalTieWhole")
        add(num(m * 10, -214), whole(29), "subnormalTieWhole")
    for i in range(1, 17):
        add(num(2 ** i, 2059 - i), whole(-3), "subnormalTieReciprocal")
    add(num(2, 212), whole(-29), "subnormalTieReciprocal")
    for m in range(15, 460_000_000_000, 1_536_870_912):
        m = m - m % 10 + 5
        if len(str(m ** 3)) > 35:
            break
        add(num(m * m, -4118), num(15, -1), "subnormalTieFraction")
    for sbase in (5, 15):
        add(num(sbase ** 2, -426), num(145, -1), "subnormalTieFraction")
        add(num(sbase ** 4, -852), num(725, -2), "subnormalTieFraction")
        add(num(sbase ** 5, -1065), num(58, -1), "subnormalTieFraction")
    for m in (2, 3, 7, 11, 123456789, 98765432123):
        for n, e in ((3, -2059), (3, -2060), (2, -3089)):
            if len(str(m ** n)) <= 34:
                add(num(m, e), whole(n), "subnormalExact")

    # Specials.
    xs = [num(0), num(0, 0, True), "+:0:-5", "inf", "-inf", "nan", num(1), num(1, 0, True), num(5, -1, True), num(2, 0, True)]
    ys = [num(0), num(0, 0, True), num(1), num(1, 0, True), num(2), num(3), num(3, 0, True), num(5, -1), num(5, -1, True),
          "inf", "-inf", "nan", num(1234567890123456789012345678901233), num(1234567890123456789012345678901234),
          num(1234567890123456789012345678901233, 0, True), num(9223372036854775809), num(9223372036854775808),
          num(12345678901234567890123, 2)]
    for x in xs:
        for y in ys:
            add(x, y, "special")

    with open(out, "w") as f:
        f.write("\n".join(lines) + "\n")
    print(len(lines))


if __name__ == "__main__":
    main(sys.argv[1])
