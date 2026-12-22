#!/usr/bin/env python3
"""Nelson-Siegel calibration oracle (2026-12-21): bond prices generated exactly from known parameters.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath 1.4.1> python3 generate_nelson_siegel_calibration.py

Writes Tests/BusinessMathTests/Fixtures/nelsonSiegelCalibration.json. Nothing is drawn: each case is a fixed parameter set and a
fixed bond list. The prices are the library's own pricing rule written out in mpmath at 60 digits (continuous compounding,
`floor(maturity * frequency)` coupons at `t / frequency`, the face at the maturity, yield
`b0 + b1 f1(t) + b2 (f1(t) - exp(-t/lambda))`, `f1 = (1 - exp(-t/lambda)) / (t/lambda)`), so a fit to them has an exact answer: the
generating parameters, residual zero. The test asserts the fitted parameters against them.
"""
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "nelsonSiegelCalibration.json"
mp.dps = 60

BONDS = [  # maturity, coupon rate, face value, frequency
    ("0.5", "0.03", "100", 2), ("1", "0.035", "100", 2), ("2", "0.04", "100", 2), ("3", "0.045", "100", 2),
    ("5", "0.05", "100", 2), ("7", "0.0525", "100", 2), ("10", "0.055", "100", 2), ("20", "0.06", "100", 2),
]
CASES = [
    {"name": "humped", "beta0": "0.05", "beta1": "-0.02", "beta2": "0.01", "lambda": "2.5"},
    {"name": "inverted", "beta0": "0.04", "beta1": "0.015", "beta2": "-0.03", "lambda": "2.5"},
]


def yield_at(b0, b1, b2, lam, t):
    scaled = t / lam
    f1 = -mpmath.expm1(-scaled) / scaled
    return b0 + b1 * f1 + b2 * (f1 - mpmath.exp(-scaled))


def price(b0, b1, b2, lam, maturity, coupon, face, frequency):
    total = mpmath.floor(maturity * frequency)
    payment = face * coupon / frequency
    value = mpf(0)
    for k in range(1, int(max(1, total)) + 1):
        t = mpf(k) / frequency
        value += payment * mpmath.exp(-yield_at(b0, b1, b2, lam, t) * t)
    return value + face * mpmath.exp(-yield_at(b0, b1, b2, lam, maturity) * maturity)


def main():
    cases = []
    for case in CASES:
        b0, b1, b2, lam = (mpf(case[k]) for k in ("beta0", "beta1", "beta2", "lambda"))
        bonds = []
        for m, c, f, freq in BONDS:
            p = price(b0, b1, b2, lam, mpf(m), mpf(c), mpf(f), freq)
            bonds.append({"maturity": m, "couponRate": c, "faceValue": f, "frequency": freq, "marketPrice": mpmath.nstr(p, 50, min_fixed=-20, max_fixed=50)})
        cases.append({**case, "bonds": bonds})
    OUTPUT.write_text(json.dumps({"reference": f"mpmath {mpmath.__version__} at {mp.dps} digits", "cases": cases}, indent=1, sort_keys=True) + "\n")
    print(f"wrote {len(cases)} cases to {OUTPUT}")


if __name__ == "__main__":
    main()
