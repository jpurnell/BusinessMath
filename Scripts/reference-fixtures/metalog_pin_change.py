#!/usr/bin/env python3
"""What the metalog's distribution function change did to the `Double` values that `DoubleSamplingPinTests` records (row `Metalog`).

The pinned metalog is `DistributionMetalog(coefficients: [1, 0.5, 0.2, 0.05])`, unbounded, and the pinned grid is the
density and the distribution function at `points` and the quantile at `probabilities`. The quantile did not change; the
distribution function and the density, which is `1 / q'(p)` at the probability the distribution function finds, did.

This script replays both in IEEE double arithmetic (Python floats: the same operations in the same order as the Swift source,
before and after the change), checks that each replay reproduces the recorded digest of the whole grid (the FNV-1a digest of
the bit patterns, 20 values plus the 7 quantiles), and measures every moved value against mpmath at 60 digits, evaluated at
the exact `Double` argument. It draws nothing.

    .venv/bin/python metalog_pin_change.py

Exit status 1 if either replay misses its recorded digest.
"""

import math
import struct

import mpmath
from mpmath import mp, mpf

mp.dps = 60

COEFFICIENTS = [1.0, 0.5, 0.2, 0.05]
POINTS = [-2.0, -0.5, 0.0, 0.3, 0.5, 1.0, 2.0, 3.5, 7.0, 25.0]
PROBABILITIES = [1e-9, 0.01, 0.1, 0.5, 0.9, 0.99, 1 - 1e-9]
OLD_DIGEST = 0xaae963ce28b5967f
NEW_DIGEST = 0x211295cc835ed23a
ULP_OF_ONE = 2.0 ** -52
TAIL = ULP_OF_ONE * 4096
LEAST_NORMAL = 2.0 ** -1022
STEPS = (1023 - (-1022)) + 52


def bits(x):
    return struct.unpack(">Q", struct.pack(">d", x))[0]


def digest(values):
    value = 0xcbf29ce484222325
    for x in values:
        b = 0x7ff8000000000000 if x != x else bits(x)
        for _ in range(8):
            value ^= b & 0xff
            value = (value * 0x100000001b3) & 0xffffffffffffffff
            b >>= 8
    return value


def basis(y, s):
    ratio = y / s
    logit = math.log(ratio)
    centred = y - 0.5
    return [1.0, logit, centred * logit, centred]


def evaluate(y, s):
    total = 0.0
    for a, b in zip(COEFFICIENTS, basis(y, s)):
        total += a * b
    return total


def derivative(y, s):
    span = y * s
    logit = math.log(y / s)
    slope = 1 / span
    centred = y - 0.5
    return [0.0, slope, logit + centred * slope, 1.0]


def inner_slope(y, s):
    total = 0.0
    for a, d in zip(COEFFICIENTS, derivative(y, s)):
        total += a * d
    return total


def quantile(p):
    return evaluate(p, 1 - p)


def old_cdf(x):
    low, high = TAIL, 1 - TAIL
    if x <= quantile(low):
        return 0.0
    if x >= quantile(high):
        return 1.0
    for _ in range(STEPS):
        middle = (low + high) / 2
        if middle <= low or middle >= high:
            break
        if quantile(middle) < x:
            low = middle
        else:
            high = middle
    return (low + high) / 2


def old_pdf(x):
    p = old_cdf(x)
    if not (0 < p < 1):
        return 0.0
    slope = inner_slope(p, 1 - p)
    return 1 / slope if slope > 0 else 0.0


def new_pair(z):
    at_median = evaluate(0.5, 0.5)
    lower_side = z <= at_median

    def pair(searched):
        other = 1 - searched
        return (searched, other) if lower_side else (other, searched)

    low, high = LEAST_NORMAL, 0.5
    at_low = evaluate(*pair(low))
    if (z < at_low) if lower_side else (z > at_low):
        return (0.0, 1.0) if lower_side else (1.0, 0.0)
    for _ in range(STEPS):
        wide = high > low * 2
        middle = math.sqrt(low) * math.sqrt(high) if wide else (low + high) / 2
        if middle <= low or middle >= high:
            break
        value = evaluate(*pair(middle))
        below = (value < z) if lower_side else (value > z)
        if below:
            low = middle
        else:
            high = middle
    return pair((low + high) / 2)


def new_cdf(x):
    y, s = new_pair(x)
    return y if y <= 0.5 else 1 - s


def new_pdf(x):
    y, s = new_pair(x)
    if not (y > 0 and s > 0):
        return 0.0
    slope = inner_slope(y, s)
    return 1 / slope if slope > 0 else 0.0


def oracle(x):
    """(cdf, pdf) at the exact Double x, from the unbounded metalog in the variable w = logit(p), at 60 digits."""
    a = [mpf(c) for c in COEFFICIENTS]

    def m(w):
        c = mpmath.tanh(w / 2) / 2
        return a[0] + a[1] * w + a[2] * c * w + a[3] * c

    target = mpf(x)
    low, high = mpf(-500), mpf(500)
    for _ in range(300):
        middle = (low + high) / 2
        if m(middle) < target:
            low = middle
        else:
            high = middle
    w = (low + high) / 2
    p = 1 / (1 + mpmath.exp(-w))
    s = 1 / (1 + mpmath.exp(w))
    return p, p * s / mpmath.diff(m, w)


def ulps(value, exact):
    """Distance from the exact value in units in the last place of the exact value."""
    spacing = mpf(2) ** (mpmath.floor(mpmath.log(abs(exact), 2)) - 52)
    return abs(mpf(value) - exact) / spacing


def main():
    old_values = [old_pdf(x) for x in POINTS] + [old_cdf(x) for x in POINTS]
    new_values = [new_pdf(x) for x in POINTS] + [new_cdf(x) for x in POINTS]
    unchanged = [quantile(p) for p in PROBABILITIES]
    old_digest = digest(old_values + unchanged)
    new_digest = digest(new_values + unchanged)
    print(f"old replay digest {old_digest:#018x} (recorded {OLD_DIGEST:#018x}): {'reproduced' if old_digest == OLD_DIGEST else 'MISSED'}")
    print(f"new replay digest {new_digest:#018x} (recorded {NEW_DIGEST:#018x}): {'reproduced' if new_digest == NEW_DIGEST else 'MISSED'}")
    names = [("pdf", x) for x in POINTS] + [("cdf", x) for x in POINTS]
    nearer_new = nearer_old = same = 0
    worst_old = worst_new = mpf(0)
    for (function, x), old, new in zip(names, old_values, new_values):
        cdf, pdf = oracle(x)
        exact = pdf if function == "pdf" else cdf
        old_error, new_error = ulps(old, exact), ulps(new, exact)
        worst_old, worst_new = max(worst_old, old_error), max(worst_new, new_error)
        if old == new:
            same += 1
            mark = "unchanged"
        elif new_error < old_error:
            nearer_new += 1
            mark = "new nearer"
        else:
            nearer_old += 1
            mark = "old nearer"
        print(f"{function} x={x:<5} old {bits(old):#018x} ({mpmath.nstr(old_error, 3)} ulp)  new {bits(new):#018x} ({mpmath.nstr(new_error, 3)} ulp)  {mark}")
    print(f"unchanged {same}, new nearer {nearer_new}, old nearer {nearer_old}; worst {mpmath.nstr(worst_old, 3)} ulp before, {mpmath.nstr(worst_new, 3)} after")
    return 0 if old_digest == OLD_DIGEST and new_digest == NEW_DIGEST else 1


if __name__ == "__main__":
    raise SystemExit(main())
