#!/usr/bin/env python3
"""Reference values for the regularized incomplete gamma at large shapes, through the chi-squared, gamma and Erlang cdfs (2026-12-19).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 generate_large_shape_gamma.py        # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/largeShapeGamma.json. This script draws **nothing**. The seeded family sweep reported
`DistributionChiSquared.cdf` at 10.03 digits in `Double` for 1000 <= df < 1e5 (region 4); this fixture isolates it. The shapes `a`
are 500, 2,500, 15,000 and 50,000 (chi-squared degrees of freedom 1000, 5000, 30000, 100000) and, added on 2026-12-19, 35, 50, 70 and 100: the
range between the saddle-point threshold (32 in `Double`) and the 106 that the first version of the threshold used, which no row covered and the arguments are
`y = a + z sqrt(a)` for z in -8, -4, -2, -1, 0, 1, 2, 4, 8 (standard deviations of the gamma, which has variance `a`), rounded to
the nearest `Double` and used as that exact `Double`; the oracle is mpmath's regularized lower `P(a, y)` and upper `Q(a, y)` at 120
digits. A case is kept when both are at least 1e-300.
"""

import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

mp.dps = 120

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "largeShapeGamma.json"
SHAPES = [35, 50, 70, 100, 500, 2500, 15000, 50000]
DEVIATIONS = [-8, -4, -2, -1, 0, 1, 2, 4, 8]


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def main():
    cases = []
    for a in SHAPES:
        for z in DEVIATIONS:
            y = float(a + z * mpmath.sqrt(a))
            if y <= 0:
                continue  # z = -8 at a = 35 is below the support
            lower = mp.gammainc(a, 0, mpf(y), regularized=True)
            upper = mp.gammainc(a, mpf(y), mp.inf, regularized=True)
            if lower < mpf("1e-300") or upper < mpf("1e-300"):
                continue
            cases.append({"shape": a, "z": z, "argument": repr(y), "lower": forty(lower), "upper": forty(upper)})
    document = {"reference": f"mpmath {mpmath.__version__} at {mp.dps} digits, at the exact arguments", "cases": cases}
    OUTPUT.write_text(json.dumps(document, indent=1, sort_keys=True) + "\n")
    print(f"wrote {len(cases)} cases to {OUTPUT}")


if __name__ == "__main__":
    main()
