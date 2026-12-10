#!/usr/bin/env python3
"""What the `DistributionGeneral.quantile` change did to the `Double` values that `DoubleSamplingPinTests` records.

The pinned parameters are lower -1, upper 10, values [2, 5, 8], weights [1, 3, 2]. This script replays the quantile in IEEE
double arithmetic (Python floats, the same operations in the same order as the Swift source, before and after the change),
checks that the replay reproduces the recorded bit pattern of the one draw that moved, and measures each against mpmath at 60
digits. It draws nothing: the probabilities are the pin's own grid and the fifth uniform of seed 20261210 (bit pattern
0x3fe738d30e83cb92).

    .venv/bin/python general_quantile_pin_change.py
"""

import math
import struct

import mpmath
from mpmath import mp, mpf

mp.dps = 60

LOWER, UPPER = -1.0, 10.0
VALUES, WEIGHTS = [2.0, 5.0, 8.0], [1.0, 3.0, 2.0]
PROBABILITIES = [1e-9, 0.01, 0.1, 0.5, 0.9, 0.99, 1 - 1e-9]
FIFTH_UNIFORM = struct.unpack(">d", struct.pack(">Q", 0x3fe738d30e83cb92))[0]


def bits(x):
    return struct.unpack(">Q", struct.pack(">d", x))[0]


def knots():
    xs, ws = [LOWER] + VALUES + [UPPER], [0.0] + WEIGHTS + [0.0]
    area = 0.0
    for i in range(1, len(xs)):
        area += (xs[i] - xs[i - 1]) * ((ws[i] + ws[i - 1]) / 2)
    inverse = 1 / area
    ds = [w * inverse for w in ws]
    spans = [1 / (xs[i] - xs[i - 1]) for i in range(1, len(xs))]
    cum, running = [0.0], 0.0
    for i in range(1, len(xs)):
        running += (xs[i] - xs[i - 1]) * ((ds[i] + ds[i - 1]) / 2)
        cum.append(running)
    cum[-1] = 1.0
    return xs, ds, spans, cum


def quantile(p, stable):
    xs, ds, spans, cum = knots()
    for i in range(1, len(cum)):
        if p <= cum[i]:
            needed = p - cum[i - 1]
            span = xs[i] - xs[i - 1]
            start = ds[i - 1]
            rise = ds[i] - ds[i - 1]
            target = needed * spans[i - 1]
            if target <= 0:
                return xs[i - 1]
            if stable:
                curvature = (2 * rise) * target
                root = math.sqrt(max(start * start + curvature, 0.0))
                denominator = start + root
                if not denominator > 0:
                    return xs[i - 1]
                t = (2 * target) / denominator
            else:
                if abs(rise) < 1e-15:
                    if not start > 0:
                        return xs[i - 1]
                    return xs[i - 1] + span * min(target / start, 1)
                curvature = (4 * (rise / 2)) * target
                root = math.sqrt(max(start * start + curvature, 0.0))
                t = (root - start) / rise
            return xs[i - 1] + span * min(max(t, 0.0), 1.0)
    return UPPER


def exact(p):
    xs, ws = [LOWER] + VALUES + [UPPER], [mpf(0)] + [mpf(w) for w in WEIGHTS] + [mpf(0)]
    area = sum((xs[i] - xs[i - 1]) * (ws[i] + ws[i - 1]) / 2 for i in range(1, len(xs)))
    ds = [w / area for w in ws]
    cum = [mpf(0)]
    for i in range(1, len(xs)):
        cum.append(cum[-1] + (xs[i] - xs[i - 1]) * (ds[i] + ds[i - 1]) / 2)
    p = mpf(p)
    for i in range(1, len(xs)):
        if p <= cum[i]:
            span = xs[i] - xs[i - 1]
            target = (p - cum[i - 1]) / span
            a, b = (ds[i] - ds[i - 1]) / 2, ds[i - 1]
            t = target / b if a == 0 else (-b + mpmath.sqrt(b * b + 4 * a * target)) / (2 * a)
            return xs[i - 1] + span * t
    return mpf(UPPER)


def main():
    assert bits(quantile(FIFTH_UNIFORM, False)) == 0x401b2940db7ffbbd, "the replay of the old code must give the recorded bits"
    assert bits(quantile(FIFTH_UNIFORM, True)) == 0x401b2940db7ffbbe
    print("probability        old - oracle (ulp)   new - oracle (ulp)   moved")
    for p in PROBABILITIES + [FIFTH_UNIFORM]:
        old, new, truth = quantile(p, False), quantile(p, True), exact(p)
        ulp = mpf(math.ulp(new))
        print(f"{p!r:<22} {float((mpf(old) - truth) / ulp):+.3f}              {float((mpf(new) - truth) / ulp):+.3f}"
              f"              {'yes' if old != new else 'no'}")


if __name__ == "__main__":
    main()
