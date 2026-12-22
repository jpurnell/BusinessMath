#!/usr/bin/env python3
"""Which `Double` values of the `MomentFit` pin row moved, and whether each moved toward the true value (2026-12-21, second change: the analytic Jacobian of the unbounded member, the quadrature's range and strip).

`DoubleSamplingPinTests` pins `DistributionMomentFit(mean: 1, standardDeviation: 2, skewness: 0.5, kurtosis: 4)` (a Johnson SU
member) as the first six draws of the seeded stream (inverse transform), a digest of 200 draws and a digest of pdf, cdf and
quantile on a grid. The shape solve changed (the Newton run stops one step later and the start order differs), so the draws
moved in their last bits. The table is the six `first` values before and after, as bit patterns. A draw is the quantile of the
stream's uniform `p`, which is a multiple of 2^-53, and the uniform is not in the table, so for each moved draw this script
takes every multiple of 2^-53 within 3e-16 of the true distribution function at the old and at the new value, computes the
true quantile of each (mpmath, shape solved at 60 digits and certified, `generate_moment_fit_bands.build`) and keeps the
`p` for which the true quantile is nearest to either value: the draw is that quantile, to an ulp, whichever library produced it.
It prints the distance of the old and of the new value from the true quantile in units in the last place.

    python3 moment_fit_pin_change.py

It draws nothing.
"""

import struct

import mpmath
from mpmath import mp, mpf

import generate_moment_fit_bands as bands

mp.dps = 60

OLD = [0x3fcd1b2e45fa05b8, 0x40105555bc78d674, 0x3ff40d45af768146, 0x4013d7c37051ff93, 0x400040df97b1feb5, 0xbfe27ab804819701]
NEW = [0x3fcd1b2e45fa05c0, 0x40105555bc78d672, 0x3ff40d45af768144, 0x4013d7c37051ff92, 0x400040df97b1feb4, 0xbfe27ab804819701]


def value(bits):
    return mpf(struct.unpack(">d", struct.pack(">Q", bits))[0])


def ulp(x):
    exponent = mpmath.floor(mpmath.log(abs(x), 2))
    return mpf(2) ** (exponent - 52)


def main():
    family, pdf, cdf, quantile = bands.build(mpf(1), mpf(2), mpf("0.5"), mpf(4))
    print("member:", family)
    step = mpf(2) ** -53
    for index, (old, new) in enumerate(zip(OLD, NEW), start=1):
        if old == new:
            print(f"draw {index}: unchanged")
            continue
        x_old, x_new = value(old), value(new)
        best = None
        for center in (cdf(x_old), cdf(x_new)):
            base = mpmath.nint(center / step)
            for offset in range(-4, 5):
                p = (base + offset) * step
                exact = quantile(p)
                nearest = min(abs(exact - x_old), abs(exact - x_new))
                if best is None or nearest < best[0]:
                    best = (nearest, exact)
        exact = best[1]
        scale = ulp(exact)
        print(f"draw {index}: old {float(abs(x_old - exact) / scale):.2f} ulp, new {float(abs(x_new - exact) / scale):.2f} ulp from the true quantile")


if __name__ == "__main__":
    main()
