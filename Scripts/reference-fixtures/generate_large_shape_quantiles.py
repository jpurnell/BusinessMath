#!/usr/bin/env python3
"""Reference quantiles at large shapes, from mpmath's exact root of the distribution function (2026-12-19).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 generate_large_shape_quantiles.py        # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/largeShapeQuantiles.json. This script draws **nothing**. A round trip `cdf(quantile(p))` is not an
oracle (a quantile and a cdf that are wrong together agree), so each value is the root of `F(x) - p` found by `mpmath.findroot` (secant, 50
digits, started at the normal approximation) with `F` computed at 50 digits: the gamma by `mpmath.gammainc` and the beta by the continued
fraction of `sweep_decimal_families.fast_beta_cdf`. `p` is a `Double` and the root is for exactly that `p`.

    Gamma, ChiSquared   a = 500, 5000, 50000 (df = 2a, x = 2y)
    Beta                (500, 700), (5000, 3000), (50000, 50000), (50000, 100)
    StudentT            df 1e3, 1e5, 1e6
    F                   (1000, 2000), (1e5, 1e5)
    Pearson6            alpha1 = alpha2 = 5000, beta 1

at p = 1e-10, 1e-3, 0.3, 0.5, 0.9, 0.999 and 0.9999999999.
"""

import json
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import sweep_decimal_families as families  # noqa: E402

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "largeShapeQuantiles.json"
PROBABILITIES = [1e-10, 1e-3, 0.3, 0.5, 0.9, 0.999, 0.9999999999]
mp.dps = 50


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def normal(p):
    return mp.sqrt(2) * mpmath.erfinv(2 * mpf(p) - 1)


def root(cdf, p, guess, low=None, high=None):
    """The root of `cdf(x) = p` by bisection to 50 digits on a bracket found by doubling the distance from `guess`.

    Bisection, not a secant: the gamma and beta are skewed enough in the tails that a normal-approximation start is far from the root
    (a secant from it did not converge at p = 1e-10), and the cdf here costs milliseconds.
    """
    p = mpf(p)
    step = abs(guess) / 100 + mpf(1) / 100
    lo, hi = guess - step, guess + step
    while cdf(lo) > p:
        lo = lo - step
        step *= 2
        if low is not None and lo < low:
            lo = low
            break
    step = abs(guess) / 100 + mpf(1) / 100
    while cdf(hi) < p:
        hi = hi + step
        step *= 2
        if high is not None and hi > high:
            hi = high
            break
    for _ in range(200):
        mid = (lo + hi) / 2
        if cdf(mid) < p:
            lo = mid
        else:
            hi = mid
    return (lo + hi) / 2


def main():
    cases = []

    def add(family, names, values, function_cdf, p, guess, low=None, high=None):
        value = root(function_cdf, p, guess, low, high)
        cases.append({"family": family, "parameters": dict(zip(names, values)), "p": repr(p), "value": forty(value)})

    for a in (500, 5000, 50000):
        mp_a = mpf(a)
        for p in PROBABILITIES:
            z = normal(p)
            guess = mp_a + z * mp.sqrt(mp_a)
            cdf = lambda y, a=mp_a: mpmath.gammainc(a, 0, y, regularized=True)
            y = root(cdf, p, guess, mpf(0), None)
            cases.append({"family": "Gamma", "parameters": {"shape": str(a), "scale": "1"}, "p": repr(p), "value": forty(y)})
            cases.append({"family": "ChiSquared", "parameters": {"degreesOfFreedom": str(2 * a)}, "p": repr(p), "value": forty(2 * y)})
    for a, b in ((500, 700), (5000, 3000), (50000, 50000), (50000, 100)):
        mean = mpf(a) / (a + b)
        sd = mp.sqrt(mpf(a) * b / ((a + b) ** 2 * (a + b + 1)))
        for p in PROBABILITIES:
            guess = mean + normal(p) * sd
            add("Beta", ["alpha", "beta"], [str(a), str(b)], lambda x, a=a, b=b: families.fast_beta_cdf(mpf(a), mpf(b), x), p, guess, mpf(0), mpf(1))
    for df in (1000, 100000, 1000000):
        nu = mpf(df)

        def student(t, nu=nu):
            tail = families.fast_beta_cdf(nu / 2, mpf(1) / 2, nu / (nu + t * t)) / 2
            return tail if t < 0 else 1 - tail

        for p in PROBABILITIES:
            if p == 0.5:
                continue  # the median of a symmetric law is exactly zero
            add("StudentT", ["degreesOfFreedom"], [str(df)], student, p, normal(p))
    for d1, d2 in ((1000, 2000), (100000, 100000)):
        mean = mpf(d2) / (d2 - 2)
        sd = mp.sqrt(2 * mpf(d2) ** 2 * (d1 + d2 - 2) / (d1 * (d2 - 2) ** 2 * (d2 - 4)))
        for p in PROBABILITIES:
            add("F", ["df1", "df2"], [str(d1), str(d2)], lambda x, d1=d1, d2=d2: families.fast_beta_cdf(mpf(d1) / 2, mpf(d2) / 2, d1 * x / (d1 * x + d2)), p, mean + normal(p) * sd, mpf(0), None)
    a = mpf(5000)
    for p in PROBABILITIES:
        add("Pearson6", ["alpha1", "alpha2", "beta"], ["5000", "5000", "1"], lambda x: families.fast_beta_cdf(a, a, x / (1 + x)), p, 1 + normal(p) / mp.sqrt(a), mpf(0), None)
    document = {"reference": f"mpmath {mpmath.__version__}, root of F(x) - p at {mp.dps} digits", "cases": cases}
    OUTPUT.write_text(json.dumps(document, indent=1, sort_keys=True) + "\n")
    print(f"wrote {len(cases)} cases to {OUTPUT}")


if __name__ == "__main__":
    main()
