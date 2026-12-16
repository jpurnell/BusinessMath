#!/usr/bin/env python3
"""Which `DistributionPearson6<Double>` values moved when its quantile took the upper tail from the complement, and
whether each moved toward the true value (2026-12-10).

`DoubleSamplingPinTests` pins `Pearson6(alpha1: 3, alpha2: 4, beta: 2)` by bit pattern: the first six draws, a digest of
200, and a digest of `pdf`, `cdf` and `quantile` on a grid. After the fix 24 of the 200 draws (all with a uniform above
one half) and the quantile at `1 - 1e-9` differ from what the old formula `beta * z / (1 - z)` gave; no other value moved.
The table is the 25 rows, each with the probability (the pinned stream's uniform, or the grid point) and the old and
new bit patterns, recorded from the two versions of the code running the same probe. This script measures each against
mpmath at 120 digits, at the exact `Double` probability, and prints how far each is from the true value in units in the
last place of the true value, and which is nearer.

    .venv/bin/python pearson6_pin_change.py

It draws nothing.
"""

import struct

import mpmath
from mpmath import mp, mpf

import generate_pearson6_tails as oracle

mp.dps = 120

# (what, probability bits, old quantile bits, new quantile bits)
MOVED = [
    ("draw 1", 0x3fedd4adfd2ce8f2, 0x4012f96496fb49a3, 0x4012f96496fb49a4),
    ("draw 4", 0x3fe738d30e83cb92, 0x4002aebe9f39afba, 0x4002aebe9f39afb9),
    ("draw 17", 0x3fea7ef415e74180, 0x4008888fd1b94461, 0x4008888fd1b94462),
    ("draw 25", 0x3fef533049cd5456, 0x401da73f6f32ac88, 0x401da73f6f32ac89),
    ("draw 42", 0x3fe99333d025dc62, 0x40068a9846f0ed7f, 0x40068a9846f0ed80),
    ("draw 54", 0x3fec5317817700cc, 0x400e06e3a7a6f33a, 0x400e06e3a7a6f33c),
    ("draw 62", 0x3fe964c74c476a1a, 0x4006305d3bca4c4a, 0x4006305d3bca4c49),
    ("draw 67", 0x3feb2ed8fd2ee42e, 0x400a4c52dcf6206c, 0x400a4c52dcf6206e),
    ("draw 74", 0x3feff2b3d6834cd0, 0x4030c179a56b42e7, 0x4030c179a56b42e6),
    ("draw 82", 0x3fe855af731bc284, 0x400455af9374d6d4, 0x400455af9374d6d3),
    ("draw 101", 0x3fe772836e3019c2, 0x4002ff38b677eeb4, 0x4002ff38b677eeb3),
    ("draw 104", 0x3fef21049b2c0096, 0x401b10409f9eb956, 0x401b10409f9eb957),
    ("draw 108", 0x3fecf53fd6601822, 0x401061be73154e52, 0x401061be73154e51),
    ("draw 109", 0x3fee2cf6a274085e, 0x4014614b21455932, 0x4014614b21455933),
    ("draw 117", 0x3fe987d43f27592e, 0x40067436dc2ea164, 0x40067436dc2ea163),
    ("draw 119", 0x3fec3868160375d6, 0x400da1b070723e5f, 0x400da1b070723e5e),
    ("draw 131", 0x3feef9d0059c1e88, 0x40197f7b1e54475a, 0x40197f7b1e54475b),
    ("draw 133", 0x3fe7fe3c12dcbc90, 0x4003ccadb357a836, 0x4003ccadb357a835),
    ("draw 143", 0x3fefa4c193af7568, 0x402271b047309ccb, 0x402271b047309cca),
    ("draw 150", 0x3fe9d4c06c8e96d2, 0x40070f3f1365f300, 0x40070f3f1365f301),
    ("draw 161", 0x3fee9a51387cc650, 0x4016a8b27e70ae21, 0x4016a8b27e70ae20),
    ("draw 163", 0x3fe87edd2b1ff38e, 0x400498ad10fc44dc, 0x400498ad10fc44db),
    ("draw 192", 0x3feb97aa3e393836, 0x400b7ffd33d88e30, 0x400b7ffd33d88e2e),
    ("draw 196", 0x3fe9043714fb20ee, 0x40057dace23ad8fc, 0x40057dace23ad8fb),
    ("grid(1-1e-9)", 0x3fefffffff768fa1, 0x4085c90193a0c765, 0x4085c90193a0c73d),
]


def double(bits):
    return struct.unpack(">d", struct.pack(">Q", bits))[0]


def units(value_bits, exact):
    """Distance of the `Double` with these bits from `exact`, in units in the last place of `exact`."""
    value = mpf(double(value_bits))
    spacing = mpf(2) ** (mp.floor(mp.log(exact, 2)) - 52)
    return abs(value - exact) / spacing


def main():
    nearer = equal = farther = 0
    for label, p_bits, old_bits, new_bits in MOVED:
        exact = oracle.quantile(mpf(3), mpf(4), mpf(2), mpf(double(p_bits)))
        old, new = units(old_bits, exact), units(new_bits, exact)
        verdict = "new nearer" if new < old else ("equal" if new == old else "OLD NEARER")
        nearer, equal, farther = nearer + (new < old), equal + (new == old), farther + (new > old)
        print(f"{label:14s} old {mpmath.nstr(old, 4):>8s} ulp  new {mpmath.nstr(new, 4):>8s} ulp  {verdict}")
    print(f"{len(MOVED)} values moved: new nearer {nearer}, equal {equal}, old nearer {farther}")


if __name__ == "__main__":
    main()
