#!/usr/bin/env python3
"""Which `DistributionPearson5<Double>` values moved when its quantile took the upper-tail probability directly, and whether
each moved toward the true value (2026-12-16).

`DoubleSamplingPinTests` pins `Pearson5(alpha: 3, beta: 2)` by bit pattern. `DistributionPearson5.quantile` used to ask the lower
incomplete gamma inverse for `1 - p`, which keeps only `epsilon / p` of the answer; it now asks the upper inverse for `p`. The
table is every probe value that moved (75 of the 207: the 200 draws of seed 20261210 and the 7 grid probabilities), each with the
probability's bit pattern (the pinned stream's uniform, or the grid point) and the old and new quantile bit patterns, recorded from
the two versions of the code running the same probe (a test that calls `next(using:)` on the pinned generator and `quantile` on the
grid, run before and after the change). This script measures each against mpmath at 60 digits, at the exact `Double` probability,
and prints the distance from the true value in units in the last place of the true value and which is nearer.

    python3 pearson5_pin_change.py

It draws nothing.
"""

import struct

import mpmath
from mpmath import mp, mpf

mp.dps = 60

ALPHA, BETA = mpf(3), mpf(2)

# (what, probability bits, old quantile bits, new quantile bits)
MOVED = [
    ("draw 6", 0x3fdda6104024bd91, 0x3fe6a56f451ebc19, 0x3fe6a56f451ebc1d),
    ("draw 7", 0x3fd6a50ab7f084f7, 0x3fe33afed7c4db92, 0x3fe33afed7c4db8e),
    ("draw 12", 0x3f51ff308a61dd00, 0x3fc7074a5f2c20c5, 0x3fc7074a5f2c20e6),
    ("draw 16", 0x3fc2940a12e1876e, 0x3fdad1a2c61fdc00, 0x3fdad1a2c61fdbff),
    ("draw 19", 0x3f8d9361f636ce20, 0x3fd0204567d9c080, 0x3fd0204567d9c082),
    ("draw 23", 0x3f9e1ba611c93ff0, 0x3fd24220d4e2ceed, 0x3fd24220d4e2ceee),
    ("draw 24", 0x3fc3096efa76b35a, 0x3fdb06fb5076018c, 0x3fdb06fb5076018d),
    ("draw 28", 0x3f9feeb07e8b1750, 0x3fd276ce43b92bf4, 0x3fd276ce43b92bf5),
    ("draw 29", 0x3fcad35e31728aaa, 0x3fde70992280db67, 0x3fde70992280db6d),
    ("draw 30", 0x3faea40fb0c9bd58, 0x3fd529aa1b1c313c, 0x3fd529aa1b1c313b),
    ("draw 31", 0x3fd9fc7f9cef2c7f, 0x3fe4cbab754ff7b5, 0x3fe4cbab754ff7b3),
    ("draw 34", 0x3fbc7f551d7fc2bc, 0x3fd8c6821d867de3, 0x3fd8c6821d867de6),
    ("draw 36", 0x3fd3822a8d47de79, 0x3fe1d5ebd3134a73, 0x3fe1d5ebd3134a71),
    ("draw 37", 0x3fd4eaa1d6bdd6b3, 0x3fe27470db8b863a, 0x3fe27470db8b8638),
    ("draw 39", 0x3fd23b9cfa074bd1, 0x3fe14841d7675d81, 0x3fe14841d7675d7e),
    ("draw 40", 0x3fc4804916a0092a, 0x3fdbaf66ce094674, 0x3fdbaf66ce094677),
    ("draw 43", 0x3f9c0b771f7568b0, 0x3fd2045026c4f8ee, 0x3fd2045026c4f8ed),
    ("draw 46", 0x3fccfd93d766707e, 0x3fdf5d9db2a9ff7f, 0x3fdf5d9db2a9ff7d),
    ("draw 48", 0x3fd19f0690258ced, 0x3fe104d4910b35cd, 0x3fe104d4910b35cc),
    ("draw 49", 0x3fd9425f99b922b1, 0x3fe4724995690b6c, 0x3fe4724995690b6d),
    ("draw 50", 0x3fd35c48cc76e8d7, 0x3fe1c56728619d13, 0x3fe1c56728619d11),
    ("draw 52", 0x3fd916c705440f17, 0x3fe45d8b4802109d, 0x3fe45d8b48021099),
    ("draw 55", 0x3fc63bee1057aa96, 0x3fdc73969088cd5c, 0x3fdc73969088cd5f),
    ("draw 56", 0x3fd0558214effc07, 0x3fe077ae265df2f3, 0x3fe077ae265df2f6),
    ("draw 58", 0x3fa80489ab7815e8, 0x3fd40db7f1a6ea12, 0x3fd40db7f1a6ea10),
    ("draw 61", 0x3f9fecbdd7ad52f0, 0x3fd27696f03670ed, 0x3fd27696f03670ea),
    ("draw 64", 0x3fded701aa19017d, 0x3fe7498cdfb3d27c, 0x3fe7498cdfb3d27e),
    ("draw 65", 0x3fa0c1d023f8bce8, 0x3fd2a31f6baae493, 0x3fd2a31f6baae496),
    ("draw 69", 0x3fba26579f6cc414, 0x3fd830821165b0d7, 0x3fd830821165b0d9),
    ("draw 70", 0x3fb9b0ed09d570fc, 0x3fd812aa1e751fc6, 0x3fd812aa1e751fc5),
    ("draw 71", 0x3fce75b1a0843206, 0x3fdffe17516c258b, 0x3fdffe17516c2589),
    ("draw 72", 0x3fb8f257d2df9edc, 0x3fd7e1d030544c18, 0x3fd7e1d030544c17),
    ("draw 76", 0x3fdfd9f1fc8a9d51, 0x3fe7d97b108e6032, 0x3fe7d97b108e602d),
    ("draw 78", 0x3fcbea55bf0dfd22, 0x3fdee80799baeaa1, 0x3fdee80799baeaa3),
    ("draw 87", 0x3fd1930cda8e5fb1, 0x3fe0ffaf47119a3d, 0x3fe0ffaf47119a40),
    ("draw 90", 0x3fdc4b17a4df642d, 0x3fe5f116dfc62156, 0x3fe5f116dfc62155),
    ("draw 91", 0x3fd906d7b030a0a5, 0x3fe455fad2306d39, 0x3fe455fad2306d38),
    ("draw 98", 0x3fc0947bc50eec56, 0x3fd9e51b57321d00, 0x3fd9e51b57321d01),
    ("draw 99", 0x3fd18f1deff17a95, 0x3fe0fdfeb374a2c1, 0x3fe0fdfeb374a2c2),
    ("draw 102", 0x3fa3013f2084bb68, 0x3fd31b1747c5b5f9, 0x3fd31b1747c5b5fb),
    ("draw 110", 0x3fdbf98efac1f163, 0x3fe5c79df258b2ff, 0x3fe5c79df258b2fa),
    ("draw 111", 0x3fa0dbfee470e858, 0x3fd2a8c485236326, 0x3fd2a8c485236325),
    ("draw 115", 0x3fd4c7ec773abfdd, 0x3fe2650ff68d0b16, 0x3fe2650ff68d0b15),
    ("draw 121", 0x3fddeca7b0dd8821, 0x3fe6caefaacda186, 0x3fe6caefaacda187),
    ("draw 122", 0x3fd745db2fb99f1d, 0x3fe384799defe7eb, 0x3fe384799defe7e7),
    ("draw 127", 0x3fdec7f54112ecc3, 0x3fe74151ab6bdd1f, 0x3fe74151ab6bdd1e),
    ("draw 132", 0x3f46257749408200, 0x3fc5e3c49cb82a4f, 0x3fc5e3c49cb82a83),
    ("draw 136", 0x3fd364d54035fe25, 0x3fe1c920e1f4324a, 0x3fe1c920e1f43245),
    ("draw 137", 0x3fb15ce58bc88ce4, 0x3fd5ca4ee072059a, 0x3fd5ca4ee072059c),
    ("draw 139", 0x3fdea6642b5b377d, 0x3fe72f027202634d, 0x3fe72f027202634b),
    ("draw 140", 0x3fc82ab641e3f556, 0x3fdd4b57fa3d0c71, 0x3fdd4b57fa3d0c6f),
    ("draw 141", 0x3fd3e89f8bea0d0b, 0x3fe202b9066c6311, 0x3fe202b9066c6313),
    ("draw 142", 0x3f864958260c83a0, 0x3fced917fc51c96f, 0x3fced917fc51c976),
    ("draw 144", 0x3fd96ee5490fd7e3, 0x3fe4878ba9ec9bb0, 0x3fe4878ba9ec9bac),
    ("draw 146", 0x3fb23b74ba6d0824, 0x3fd60c14e729d189, 0x3fd60c14e729d18a),
    ("draw 151", 0x3fc703bb616987aa, 0x3fdccb0be6c129cd, 0x3fdccb0be6c129d0),
    ("draw 153", 0x3fce66b63d00b65a, 0x3fdff7b356cbdc26, 0x3fdff7b356cbdc28),
    ("draw 156", 0x3fbf4019b85e22bc, 0x3fd971525799ad85, 0x3fd971525799ad86),
    ("draw 157", 0x3f8502857c40e3e0, 0x3fce928314c7a888, 0x3fce928314c7a886),
    ("draw 158", 0x3fd929efb5111cab, 0x3fe466a6bb7311ee, 0x3fe466a6bb7311eb),
    ("draw 159", 0x3fdaf2e12404d993, 0x3fe5442aea810a53, 0x3fe5442aea810a52),
    ("draw 164", 0x3fc843c7d0c5f41e, 0x3fdd56350124fff5, 0x3fdd56350124fff4),
    ("draw 166", 0x3fa5db79c0fb1478, 0x3fd3a8c46d4952ff, 0x3fd3a8c46d4952fe),
    ("draw 172", 0x3fd260ff2b1a3af1, 0x3fe15865d407a56b, 0x3fe15865d407a570),
    ("draw 173", 0x3fdcdc658e3d8277, 0x3fe63bd57617990f, 0x3fe63bd576179911),
    ("draw 176", 0x3fdc2706f43d8b25, 0x3fe5deb43be13241, 0x3fe5deb43be13248),
    ("draw 177", 0x3fde6ff095499949, 0x3fe71174c6c5c13c, 0x3fe71174c6c5c13b),
    ("draw 179", 0x3fde0f98a1359ae3, 0x3fe6dd9af383faab, 0x3fe6dd9af383faae),
    ("draw 181", 0x3fa3498bbf89b7c8, 0x3fd3299aa37bf92f, 0x3fd3299aa37bf931),
    ("draw 182", 0x3fdbc976300c79d5, 0x3fe5af4e2c1389fe, 0x3fe5af4e2c138a02),
    ("draw 184", 0x3fdd7e66fe1daf47, 0x3fe6907d3d59e1f0, 0x3fe6907d3d59e1f1),
    ("draw 189", 0x3fca66eff5f2e346, 0x3fde4215010c9bf9, 0x3fde4215010c9bf7),
    ("draw 191", 0x3fd98e3846d4ad37, 0x3fe4968c2caf7c1e, 0x3fe4968c2caf7c1c),
    ("grid", 0x3e112e0be826d695, 0x3fb3322a131d1556, 0x3fb3322a137b4e4e),
    ("grid", 0x3fb999999999999a, 0x3fd80cb695c53851, 0x3fd80cb695c53855),
]


def double(bits):
    return struct.unpack(">d", struct.pack(">Q", bits))[0]


def exact_quantile(p):
    """`x` with `Q(alpha, beta / x) = p`: bisection on log of `u = beta / x` against the upper regularised gamma."""
    low, high = mpf(-60), mpf(10)
    for _ in range(400):
        middle = (low + high) / 2
        if mpmath.gammainc(ALPHA, mp.exp(middle), mp.inf, regularized=True) > p:
            low = middle
        else:
            high = middle
    return BETA / mp.exp((low + high) / 2)


def ulps(value, exact):
    spacing = mpf(2) ** (mpmath.floor(mpmath.log(exact, 2)) - 52)
    return abs(mpf(value) - exact) / spacing


def main():
    nearer_new = nearer_old = 0
    worst_old = worst_new = mpf(0)
    for what, p_bits, old_bits, new_bits in MOVED:
        exact = exact_quantile(mpf(double(p_bits)))
        old, new = ulps(double(old_bits), exact), ulps(double(new_bits), exact)
        nearer_new += new < old
        nearer_old += old < new
        worst_old, worst_new = max(worst_old, old), max(worst_new, new)
        print("%-9s p=%.6g old %.1f ulp, new %.1f ulp" % (what, double(p_bits), old, new))
    print("%d moved: new nearer for %d, old nearer for %d; worst old %.1f ulp, worst new %.1f ulp"
          % (len(MOVED), nearer_new, nearer_old, worst_old, worst_new))


if __name__ == "__main__":
    main()
