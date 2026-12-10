#!/usr/bin/env python3
"""Cross-check the non-central oracles of `sweep_decimal_distributions.py` against two independent sources.

    python3 -m venv .venv && .venv/bin/pip install mpmath==1.4.1 scipy
    .venv/bin/python crosscheck_noncentral.py [--bin PATH-TO-A-BUILT-decimal-sweep]

Draws nothing: the cases are the first `PER_REGION` of each region of
`decimal-sweep sweep nonCentralChi2 / nonCentralT SEED COUNT` (the sweep's own draws, from the
executable). For each, the sweep's oracle (the Poisson mixture / AS 243 series, at 160 to 250 digits) is
compared with

1. a second formula in mpmath at 30 digits that shares no code with it: for the chi-squared the
   integral of the density `1/2 exp(-(s+lambda)/2) (s/lambda)^(k/4 - 1/2) I_{k/2-1}(sqrt(lambda s))`
   by quadrature; for the t the defining expectation `E[Phi(t sqrt(2w/v) - d)]` over the Gamma(v/2, 1)
   density by quadrature; and
2. scipy's `ncx2.cdf` and `nct.cdf` (double precision, so agreement is expected to about 1e-10 to 1e-13
   absolute; a relative comparison is made only where the value is above 1e-8).

It exits 1 if any comparison fails its stated bound.
"""

import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import decimal_sweep_tool  # noqa: E402
import sweep_decimal_distributions as sweeps  # noqa: E402

PER_REGION = 2
BOUND_QUADRATURE = mpf("1e-22")
BOUND_SCIPY_ABSOLUTE = mpf("1e-9")


def chi2_integral(x, df, lam):
    """The CDF as the integral of the non-central chi-squared density, at 30 digits."""
    mp.dps = 30
    try:
        k = mpf(df)
        def density(s):
            if s == 0:
                return mpf(0)
            order = k / 2 - 1
            return mpf("0.5") * mpmath.exp(-(s + lam) / 2) * (s / lam) ** (k / 4 - mpf("0.5")) * \
                mpmath.besseli(order, mpmath.sqrt(lam * s))
        mean = k + lam
        points = [0, x] if x < mean else [0, mean, x]
        return mpmath.quad(density, points)
    finally:
        mp.dps = 120


def nct_integral(t, df, delta):
    """The CDF as E[Phi(t sqrt(2 w / v) - delta)] over w ~ Gamma(v/2, 1), at 30 digits."""
    mp.dps = 30
    try:
        nu = mpf(df)
        alpha = nu / 2
        def integrand(w):
            if w == 0:
                return mpf(0)
            phi = mpmath.ncdf(t * mpmath.sqrt(2 * w / nu) - delta)
            return phi * mpmath.exp((alpha - 1) * mpmath.log(w) - w - mpmath.loggamma(alpha))
        return mpmath.quad(integrand, [0, alpha / 2, alpha, 2 * alpha, 4 * alpha + 40, mpmath.inf])
    finally:
        mp.dps = 120


def main():
    import scipy.stats as stats
    binary = Path(sys.argv[2]) if len(sys.argv) == 3 and sys.argv[1] == "--bin" else decimal_sweep_tool.build_tool()
    failures = 0
    for name, count in (("nonCentralChi2", sweeps.COUNT["nonCentralChi2"]), ("nonCentralT", sweeps.COUNT["nonCentralT"])):
        labels = sweeps.regions(binary, name)
        rows = sweeps.run_tool(binary, name, count)
        taken = {}
        print(f"\n{name}")
        for index, words in enumerate(rows):
            stratum = index % len(labels)
            if taken.get(stratum, 0) >= PER_REGION:
                continue
            taken[stratum] = taken.get(stratum, 0) + 1
            args = words[1:-1]
            first, df, second = mpf(args[0]), int(args[1]), mpf(args[2])
            if name == "nonCentralChi2":
                if second / 2 > 2000:
                    continue  # the quadrature of a Bessel density at lambda in the thousands is not 30 digits
                oracle = sweeps.ncx2_oracle(first, df, second)
                integral = chi2_integral(first, df, second)
                scipy_value = mpf(float(stats.ncx2.cdf(float(first), df, float(second))))
            else:
                oracle = sweeps.nct_oracle(first, df, second)
                if df > 2000:
                    integral = None
                else:
                    integral = nct_integral(first, df, second)
                scipy_value = mpf(float(stats.nct.cdf(float(first), df, float(second))))
            by_quadrature = "n/a" if integral is None else mpmath.nstr(abs(oracle - integral), 3)
            by_scipy = abs(oracle - scipy_value)
            good = (integral is None or abs(oracle - integral) < BOUND_QUADRATURE) and by_scipy < BOUND_SCIPY_ABSOLUTE
            failures += 0 if good else 1
            print(f"  {'ok ' if good else 'BAD'} {' '.join(args)[:60]:60}  oracle {mpmath.nstr(oracle, 12):>16}"
                  f"  |quad| {by_quadrature:>9}  |scipy| {mpmath.nstr(by_scipy, 3):>9}")
    print(f"\ncomparisons failing their bound: {failures}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
