#!/usr/bin/env python3
"""What the inverse Gaussian quantile change did to the `Double` draws that `DoubleSamplingPinTests` records.

Above the median `DistributionInverseGaussian.quantile` now bisects the survival function against the exact `1 - p`, where it
bisected the distribution function against `p`. The pinned parameters are mu 2, lambda 3 and seed 20261210; the six uniforms
below are the first six of that stream (`Double.openUnitRandom(using: &DeterministicRNG(seed: 20261210))`, bit patterns), and
the old and new draws are the bit patterns recorded before and after (`git show` of the pin file at `c5a42c3d` and at the
change). The script evaluates the exact quantile at the exact value of each uniform with mpmath at 60 digits and prints each
draw's error in units in the last place. It draws nothing.

    .venv/bin/python inverse_gaussian_pin_change.py
"""

import struct

import mpmath
from mpmath import mp, mpf

mp.dps = 60

MU, LAMBDA = mpf(2), mpf(3)
UNIFORMS = [0x3fd74c2e11bfb109, 0x3fedd4adfd2ce8f2, 0x3fe2a5ac98910c66, 0x3feee5811ad69788, 0x3fe738d30e83cb92, 0x3fcac3a3158994ee]
OLD = [0x3ff2adfd017fe726, 0x4012945fa0d2c4aa, 0x3ffc572fbf1554dc, 0x401760f4e606a0a8, 0x400317c5d3102748, 0x3fead7a0f3e9cd42]
NEW = [0x3ff2adfd017fe726, 0x4012945fa0d2c4a8, 0x3ffc572fbf1554dc, 0x401760f4e606a0ac, 0x400317c5d310274c, 0x3fead7a0f3e9cd42]


def double(bits):
    return struct.unpack(">d", struct.pack(">Q", bits))[0]


def cdf(x):
    root = mpmath.sqrt(LAMBDA / x)
    return mp.ncdf(root * (x / MU - 1)) + mpmath.exp(2 * LAMBDA / MU) * mp.ncdf(-root * (x / MU + 1))


def quantile(p):
    low, high = mpf(0), mpf(100)
    for _ in range(300):
        middle = (low + high) / 2
        if cdf(middle) < p:
            low = middle
        else:
            high = middle
    return (low + high) / 2


def ulps(value, exact):
    spacing = mpf(2) ** (mpmath.floor(mpmath.log(exact, 2)) - 52)
    return abs(mpf(value) - exact) / spacing


def main():
    for index, bits in enumerate(UNIFORMS):
        u = mpf(double(bits))
        exact = quantile(u)
        print("draw %d: u=%.17g old %.1f ulp, new %.1f ulp" % (index, double(bits), ulps(double(OLD[index]), exact),
                                                           ulps(double(NEW[index]), exact)))


if __name__ == "__main__":
    main()
