#!/usr/bin/env python3
"""Reference values for the non-central t cdf in its alternating region, `t < 0 < delta` (2026-12-24).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath> python3 generate_noncentral_t_left_tail.py            # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/nonCentralTLeftTail.json, in the schema of `nonCentralChi2TLarge.json`. This script draws
**nothing**: every argument is chosen below and is exactly a `Double`, so one value serves both types; a value under 1e-290 has no
`Double` half.

Two oracles that share nothing, which must agree to 40 significant digits:

- the series of AS 243 as `generate_noncentral_chi2_t_large.py` sums it (imported), `1 - P(T <= -t; -delta)`, with as many extra
  working digits as the result is small, so that the subtraction costs nothing;
- the integral `P(T <= t) = ∫ Φ(-delta - |t| sqrt(v / nu)) f_nu(v) dv` over the chi-squared density, by `mpmath.quad` at 70
  digits, in panels that double in length away from the integrand's peak, with its own error estimate under 1e-45.

In this region the function's value is the small difference of two sums of order one, and until 2026-12-24 it was held only to an
absolute error.
"""

import hashlib
import importlib.util
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUTPUT = ROOT / "Tests" / "BusinessMathTests" / "Fixtures" / "nonCentralTLeftTail.json"

_spec = importlib.util.spec_from_file_location("large", HERE / "generate_noncentral_chi2_t_large.py")
large = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(large)

STATISTICS = ["-0.0000152587890625", "-0.5", "-2", "-8", "-30", "-1000"]
DEGREES = [1, 3, 10, 50, 300, 4000]
DELTAS = ["0.0009765625", "0.5", "2", "5", "20"]


def by_integral(t, nu, delta):
    """The integral over w = ln v, whose integrand is log-concave: one peak, found by bisection on its logarithm's slope."""
    mp.dps = 70
    a = mpf(nu) / 2
    scale = abs(t) / mpmath.sqrt(nu)

    def log_integrand(w):
        v = mpmath.exp(w)
        z = delta + scale * mpmath.sqrt(v)
        return mpmath.log(mpmath.ncdf(-z)) + a * w - v / 2 - a * mpmath.log(2) - mpmath.loggamma(a)

    def slope(w):
        step = mpf(10) ** -20
        return (log_integrand(w + step) - log_integrand(w - step)) / (2 * step)

    high = mpmath.log(2 * a)
    low = high - 1
    while slope(low) <= 0:
        low -= 2
    for _ in range(200):
        middle = (low + high) / 2
        if slope(middle) > 0:
            low = middle
        else:
            high = middle
    peak = (low + high) / 2
    step = mpf(10) ** -10
    curvature = -(log_integrand(peak + step) - 2 * log_integrand(peak) + log_integrand(peak - step)) / step ** 2
    width = 1 / mpmath.sqrt(curvature)
    # Panels that double in length away from the peak, out to where the integrand is under 1e-150 of its peak on the left (where it
    # falls like e^(a w)) and 80 widths on the right (where it falls like a Gaussian or faster).
    left_reach = 80 * width + 350 / a
    left = []
    offset = width
    while offset < left_reach:
        left.append(peak - offset)
        offset *= 2
    left.append(peak - left_reach)
    right = [peak + width * factor for factor in (1, 2, 4, 8, 16, 32, 80)]
    points = sorted(left) + [peak] + right
    # mpmath.quad stops on an absolute tolerance, and this integrand may be 1e-500 at its peak: it is integrated relative to its
    # peak value, which is put back afterwards.
    top = log_integrand(peak)
    value, error = mpmath.quad(lambda w: mpmath.exp(log_integrand(w) - top), points, error=True, maxdegree=10)
    if error > mpf(10) ** -45 * value:
        raise SystemExit(f"quadrature at t = {t}, nu = {nu}, delta = {delta}: estimated error {mpmath.nstr(error / value, 3)}")
    return value * mpmath.exp(top)


def main():
    cases = []
    for t in STATISTICS:
        for nu in DEGREES:
            for delta in DELTAS:
                # At |t| of 1,000 and 4,000 degrees of freedom the value is under 1e-6000 and the series would need thousands of
                # working digits to say so.
                if t == "-1000" and nu == 4000:
                    continue
                arguments = [t, str(nu), delta]
                for text in (t, delta):
                    if not large.exact_double(text):
                        raise SystemExit(f"{text} is not exactly a Double")
                mp.dps = 200
                series = large.t_at(arguments, 50)
                integral = by_integral(mpf(t), nu, mpf(delta))
                mp.dps = 70
                if series <= 0 or series < mpf("1e-6000"):
                    continue
                agreement = abs(series - integral) / series
                if agreement > mpf(10) ** -40:
                    raise SystemExit(f"{arguments}: series {mpmath.nstr(series, 45)} and integral {mpmath.nstr(integral, 45)} "
                                     f"disagree by {mpmath.nstr(agreement, 3)}")
                text = large.forty(series)
                entry = {"function": "nonCentralT", "arguments": arguments, "value": text}
                if series >= mpf("1e-290"):
                    entry["doubleArguments"] = arguments
                    entry["doubleValue"] = text
                cases.append(entry)
                print(arguments, text, flush=True)
    payload = {
        "reference": f"mpmath {mpmath.__version__}: the series of AS 243 with extra working digits for the cancellation, and the "
                     "integral over the chi-squared density by quadrature at 70 digits, agreeing to 40; arguments chosen, each "
                     "exactly a Double, nothing drawn",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
