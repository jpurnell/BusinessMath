#!/usr/bin/env python3
"""Cross-check the oracle of `generate_subnormal_noncentral.py` at normal-range points against independent code (2026-12-19).

    python3 crosscheck_subnormal_noncentral.py        # mpmath 1.4.1; no arguments, draws nothing

The generator's oracle sums Poisson-weighted central cdfs (`mp.gammainc`, `mp.betainc`) at 200 digits. Here, at 54 points
(f or x in 0.3, 0.7, 1, 2, 5, 12; the three (d1, d2) or four df and the three lambdas of the generator), it is compared with

1. for the non-central F: `ncf_oracle` of `sweep_decimal_families.py` (the family sweep's own oracle: a mode-first Poisson sum with a
   recurrence for the central beta, at 160 digits), a different summation order and a different way of forming the central terms;
2. for the non-central chi-squared: the integral of its density `1/2 exp(-(s + lambda)/2) (s/lambda)^(k/4 - 1/2) I_{k/2 - 1}(sqrt(lambda s))`
   over (0, x) by quadrature at 40 digits, which shares no code with the Poisson sum.

Prints the worst relative disagreement for each and exits 1 if the F exceeds 1e-30 or the chi-squared exceeds 1e-20. The chi-squared bound
is the quadrature's, not the oracle's: the integrand has an `s^(k/4 - 1/2)` singularity at 0 for k = 1 and mpmath's tanh-sinh at 40 digits
reaches 1.3e-22 there (measured 2026-12-19: 126 points, F 2.0e-129, chi-squared 1.26e-22).
"""

import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_subnormal_noncentral as generator  # noqa: E402
import sweep_decimal_families as families  # noqa: E402

POINTS = ["0.3", "0.7", "1", "2", "5", "12"]


def chi_quadrature(k, lam):
    def density(s):
        return mpf(1) / 2 * mp.exp(-(s + lam) / 2) * (s / lam) ** (mpf(k) / 4 - mpf(1) / 2) * mp.besseli(mpf(k) / 2 - 1, mp.sqrt(lam * s))

    return lambda x: mp.quad(density, [0, x / 4, x / 2, x])


def main():
    worst_f = mpf(0)
    worst_chi = mpf(0)
    count = 0
    for lam_text in generator.LAMBDAS:
        lam = mpf(lam_text)
        for numerals in generator.F:
            d1, d2 = int(numerals[0]), int(numerals[1])
            mine = generator.ncf(mpf(d1), mpf(d2), lam)
            for point in POINTS:
                x = mpf(point)
                mp.dps = 200
                first = mine(x)
                second = families.ncf_oracle(x, d1, d2, lam)
                worst_f = max(worst_f, abs(first - second) / abs(second))
                count += 1
        for numerals in generator.CHI:
            k = int(numerals[0])
            mine = generator.ncx2(mpf(k), lam)
            for point in POINTS:
                x = mpf(point)
                mp.dps = 200
                first = mine(x)
                mp.dps = 40
                second = chi_quadrature(k, lam)(x)
                mp.dps = 200
                worst_chi = max(worst_chi, abs(first - second) / abs(second))
                count += 1
    print(f"{count} points; worst relative disagreement: non-central F {mpmath.nstr(worst_f, 3)}, "
          f"non-central chi-squared {mpmath.nstr(worst_chi, 3)}")
    return 0 if worst_f < mpf("1e-30") and worst_chi < mpf("1e-20") else 1


if __name__ == "__main__":
    sys.exit(main())
