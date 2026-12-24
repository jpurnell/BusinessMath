#!/usr/bin/env python3
"""The exact least-squares Nelson-Siegel parameters for the four bonds of `NelsonSiegelTests` "Realistic calibration".

    python3 nelson_siegel_realistic_minimizer.py

`NelsonSiegelRefinementTests` measures the fitted betas against these. The bonds are (maturity, coupon, price) = (1, 0.050,
98.8), (2, 0.052, 98.0), (5, 0.058, 96.8), (10, 0.062, 95.5), face 100, semiannual, lambda 2.5, every number read at the exact
value of its `Double`. Prices follow `NelsonSiegelYieldCurve.price(bond:)`: each coupon and the face discounted by
`exp(-y(t) t)` with `y(t) = b0 + b1 f1 + b2 (f1 - exp(-t/lambda))`, `f1 = (1 - exp(-t/lambda)) / (t/lambda)`. The four
prices do not lie on one curve, so the minimum sum of squared pricing errors is not zero; the script finds it by Gauss-Newton
at 50 digits (60 steps; the last moves nothing at that precision) and prints the minimiser, its `Double` bit patterns, the
singular values of the Jacobian there, and the exact sum of squares at three `Double` parameter sets: the ones two
platforms returned before the fix (arm64 macOS and Linux agree with the minimiser to 3e-14; x86_64 macOS was 1.2e-7 off).

Nothing is drawn.
"""

import struct

import mpmath
from mpmath import mp, mpf, matrix, lu_solve, exp, expm1

mp.dps = 50

BONDS = [(mpf(1.0), mpf(0.050), mpf(98.8)), (mpf(2.0), mpf(0.052), mpf(98.0)),
         (mpf(5.0), mpf(0.058), mpf(96.8)), (mpf(10.0), mpf(0.062), mpf(95.5))]
LAMBDA = mpf(2.5)


def double(bits):
    return mpf(struct.unpack(">d", struct.pack(">Q", int(bits, 16)))[0])


def loadings(t):
    s = t / LAMBDA
    f1 = -expm1(-s) / s
    return [mpf(1), f1, f1 - exp(-s)]


def price_and_slopes(bond, theta):
    maturity, coupon, _ = bond
    periods = int(maturity * 2)
    payment = 100 * coupon / 2
    flows = [(payment, mpf(k) / 2) for k in range(1, periods + 1)] + [(mpf(100), maturity)]
    value = mpf(0)
    slopes = [mpf(0)] * 3
    for cash, t in flows:
        weights = loadings(t)
        y = sum(theta[i] * weights[i] for i in range(3))
        present = cash * exp(-y * t)
        value += present
        for i in range(3):
            slopes[i] -= present * t * weights[i]
    return value, slopes


def sum_of_squares(theta):
    return sum((bond[2] - price_and_slopes(bond, theta)[0]) ** 2 for bond in BONDS)


def jacobian_and_residual(theta):
    jac = matrix(len(BONDS), 3)
    res = matrix(len(BONDS), 1)
    for i, bond in enumerate(BONDS):
        value, slopes = price_and_slopes(bond, theta)
        res[i] = bond[2] - value
        for k in range(3):
            jac[i, k] = slopes[k]
    return jac, res


def main():
    theta = [mpf("0.073"), mpf("-0.0126"), mpf("-0.00995")]
    for _ in range(60):
        jac, res = jacobian_and_residual(theta)
        step = lu_solve(jac.T * jac, jac.T * res)
        theta = [theta[k] + step[k] for k in range(3)]
    print("minimiser:", [mp.nstr(x, 30) for x in theta])
    print("as Double bit patterns:", ["0x" + struct.pack(">d", float(x)).hex() for x in theta])
    print("minimum sum of squares:", mp.nstr(sum_of_squares(theta), 30))
    jac, _ = jacobian_and_residual(theta)
    singular = mpmath.svd_r(jac, compute_uv=False)
    print("singular values of the Jacobian:", [mp.nstr(s, 6) for s in singular], "condition", mp.nstr(singular[0] / singular[-1], 6))
    for name, bits in [("arm64 macOS before", ["3fb2bab66c3aaa69", "bf89ea94157c7b4e", "bf8462062ed5639e"]),
                       ("Linux x86_64 before", ["3fb2bab66c3aaa6b", "bf89ea94157c7b4b", "bf8462062ed563eb"]),
                       ("x86_64 macOS before", ["3fb2bab66da1fa2f", "bf89ea9416ab4f99", "bf846206596bfd57"])]:
        fitted = [double(b) for b in bits]
        relative = [mp.nstr(abs(fitted[k] - theta[k]) / abs(theta[k]), 3) for k in range(3)]
        excess = sum_of_squares(fitted) - sum_of_squares(theta)
        print(f"{name}: relative error per beta {relative}, sum of squares above the minimum by {mp.nstr(excess, 5)}")


if __name__ == "__main__":
    main()
