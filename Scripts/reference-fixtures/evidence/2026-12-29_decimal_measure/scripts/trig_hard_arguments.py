#!/usr/bin/env python3
"""Decimal128 arguments near multiples of pi/2, for the trigonometric bit-identity and fast-path checks.

Computes; draws nothing (every argument is an enumeration or a continued-fraction construction).
Run with the venv that has mpmath 1.4.1:  python -I trig_hard_arguments.py OUT

1. round34(k pi/2) for k = 1 .. 20000.
2. round34(k pi/2) for k = m 10^j, m = 1..9, j = 1 .. 6140 step 37 (up to the type's largest values).
3. For each decimal exponent e in a set from -33 to 6111, the 34-digit coefficients M that bring M 10^e closest to a
   multiple of pi/2: with a = frac(10^e 2/pi), the continued-fraction convergent denominators q of a below 10^34,
   and for each the smallest multiple t q at or above 10^33 (t q is then within t ||q a|| of an integer, the best
   approximations available at that size).
DecimalDiff `file` adds each argument's neighbours at +-1 and +-2 units in the last place.
"""
import sys

import mpmath as mp


def round34(x):
    """The nearest 34-digit decimal (ties to even are immaterial here: no tie arises), as a numeral."""
    if x == 0:
        return "0"
    e = int(mp.floor(mp.log10(abs(x)))) - 33
    c = int(mp.nint(x / mp.mpf(10) ** e))
    if c >= 10**34:
        c //= 10
        e += 1
    return f"{c}E{e}"


def main(out):
    lines = []
    mp.mp.dps = 120
    half_pi = mp.pi / 2
    for k in range(1, 20001):
        lines.append(round34(k * half_pi))
    for j in range(1, 6141, 37):
        mp.mp.dps = j + 80
        hp = mp.pi / 2
        for m in range(1, 10):
            x = m * mp.mpf(10) ** j * hp
            if x < mp.mpf(10) ** 6144:
                lines.append(round34(x))
    exponents = list(range(-33, 300)) + list(range(300, 6112, 11))
    for e in exponents:
        mp.mp.dps = max(e, 0) + 140
        a = mp.frac(mp.mpf(10) ** e * 2 / mp.pi) if e >= 0 else mp.frac(2 / (mp.pi * mp.mpf(10) ** (-e)))
        # Continued fraction of a; convergent denominators by the usual recurrence.
        q_prev, q = 0, 1
        r = a
        seen = set()
        for _ in range(200):
            if r == 0:
                break
            r = 1 / r
            n = int(mp.floor(r))
            r = r - n
            q_prev, q = q, n * q + q_prev
            if q >= 10**34:
                break
            t = max(1, -(-(10**33) // q))
            m = t * q
            if 10**33 <= m < 10**34 and m not in seen:
                seen.add(m)
                lines.append(f"{m}E{e}")
    with open(out, "w") as f:
        f.write("# trig_hard_arguments.py: near multiples of pi/2 (see the docstring)\n")
        f.write("\n".join(lines) + "\n")
    print(f"{len(lines)} arguments written to {out}")


if __name__ == "__main__":
    main(sys.argv[1])
