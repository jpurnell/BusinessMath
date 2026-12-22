#!/usr/bin/env python3
"""Reference values at large shapes for the families `largeShapePdf.json` and `largeShapeBeta.json` did not reach: the non-central F,
`BetaSubjective`, `Pert` and `Kumaraswamy` (2026-12-21).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath> python3 generate_large_shape_families.py        # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/largeShapeFamilies.json. This script draws **nothing**. Every parameter and argument is a
numeral printed here: a `Double` row's parameters are the `repr` of a `Double` (so the oracle reads the same number the library
does), a decimal row's are numerals of at most 15 digits, and an argument of a decimal row is the 12-digit numeral of its position.
The oracle is mpmath at 120 digits (80 for the non-central F's Poisson mixture, truncated where a weight is under 1e-55); the incomplete beta is the continued fraction
of `sweep_decimal_families.fast_beta_cdf`, which `betainc` at a = 5e5 would take minutes to match.

    Pert            (min, likely, max) = (0, 3, 10) and (-2, 1, 4), lambda 1e3, 1e5, 1e6: the beta shapes `1 + lambda (likely - min)/(max - min)`
                    and `1 + lambda (max - likely)/(max - min)`, 301 to 7e5
    BetaSubjective  min 0, max 10, shapes (alpha, beta) of (5000, 3000), (1e5, 1.2e5), (1e6, 3e5) and (500, 1e6), given as the mode and
                    the mean they imply (the shapes are `(mean - min)(2 likely - min - max) / ((likely - mean)(max - min))` and its partner)
    Kumaraswamy     (shape1, shape2) of (500, 700), (5000, 3000), (1e5, 1e5), (1e6, 2e5) and (1e3, 1e6) on [0, 1] and [-1, 3]
    NonCentralF     (d1, d2, lambda) of (1000, 2000, 100), (1e5, 5e4, 500), (1e5, 1e5, 1000), (1e6, 1e5, 2000); the distribution function only
                    (the library has no density)

Positions are `mean + z sd` for z in -8 ... 8 (Double) and -4, 0, 4 (decimal) of the underlying beta or F, except the Kumaraswamy,
whose positions are the oracle's quantiles at p = 1e-8 ... 1 - 1e-8.
"""

import json
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import sweep_decimal_families as families  # noqa: E402

mp.dps = 120

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "largeShapeFamilies.json"
Z_DOUBLE = [-8, -4, -2, -1, 0, 1, 2, 4, 8]
Z_DECIMAL = [-4, 0, 4]
PROBABILITIES = [mpf("1e-8"), mpf("1e-4"), mpf("0.01"), mpf("0.1"), mpf("0.5"), mpf("0.9"), mpf("0.99"), 1 - mpf("1e-4"), 1 - mpf("1e-8")]
LOW, HIGH = mpf("1e-300"), mpf("1e300")


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def numeral(value, digits=12):
    return mpmath.nstr(value, digits, min_fixed=-20, max_fixed=40)


def beta_pdf(a, b, x):
    return mp.exp((a - 1) * mp.log(x) + (b - 1) * mp.log1p(-x) - (mp.loggamma(a) + mp.loggamma(b) - mp.loggamma(a + b)))


def beta_cdf(a, b, x):
    return families.fast_beta_cdf(a, b, x)


def beta_moments(a, b):
    mean = a / (a + b)
    sd = mp.sqrt(a * b / ((a + b) ** 2 * (a + b + 1)))
    return mean, sd


class Rows:
    def __init__(self):
        self.cases = []

    def add(self, family, precision, parameters, function, argument, value):
        if value is None or not (LOW <= abs(value) <= HIGH):
            return
        self.cases.append({"family": family, "precision": precision, "parameters": parameters, "function": function,
                           "argument": argument, "value": forty(value)})


def scalar_text(value, precision):
    """A parameter as the numeral the Swift test reads: the exact `repr` of a Double, or at most 15 digits for a decimal."""
    if precision == "double":
        return repr(float(value))
    return numeral(value, 15)


def pert_rows(rows):
    for low, likely, high in ((0, 3, 10), (-2, 1, 4)):
        for lam in (1000, 100000, 1000000):
            lo, mid, hi, lm = mpf(low), mpf(likely), mpf(high), mpf(lam)
            width = hi - lo
            a, b = 1 + lm * (mid - lo) / width, 1 + lm * (hi - mid) / width
            mean, sd = beta_moments(a, b)
            parameters = {"min": str(low), "likely": str(likely), "max": str(high), "lambda": str(lam)}
            for precision, grid in (("double", Z_DOUBLE), ("decimal", Z_DECIMAL)):
                for z in grid:
                    position = mean + z * sd
                    x = float(lo + width * position) if precision == "double" else mpf(numeral(lo + width * position))
                    text = repr(x) if precision == "double" else numeral(x)
                    exact = mpf(x)
                    u = (exact - lo) / width
                    if not 0 < u < 1:
                        continue
                    rows.add("Pert", precision, parameters, "pdf", text, beta_pdf(a, b, u) / width)
                    rows.add("Pert", precision, parameters, "cdf", text, beta_cdf(a, b, u))


def subjective_rows(rows):
    low, high = mpf(0), mpf(10)
    width = high - low
    for alpha, beta in ((5000, 3000), (100000, 120000), (1000000, 300000), (500, 1000000)):
        a, b = mpf(alpha), mpf(beta)
        mode = low + width * (a - 1) / (a + b - 2)
        mean_value = low + width * a / (a + b)
        for precision, grid in (("double", Z_DOUBLE), ("decimal", Z_DECIMAL)):
            likely_text = repr(float(mode)) if precision == "double" else numeral(mode, 15)
            mean_text = repr(float(mean_value)) if precision == "double" else numeral(mean_value, 15)
            # The exact binary value of each number the library reads (`Double(text)`), not the decimal numeral: the shapes divide by
            # `likely - mean`, and a unit in the 17th digit of either moves them by 1e-10.
            likely, mean = (mpf(float(likely_text)), mpf(float(mean_text))) if precision == "double" else (mpf(likely_text), mpf(mean_text))
            # The library's shapes, from the numerals themselves.
            shape_a = (mean - low) * (2 * likely - low - high) / ((likely - mean) * width)
            shape_b = shape_a * (high - mean) / (mean - low)
            if shape_a <= 0 or shape_b <= 0:
                continue
            centre, sd = beta_moments(shape_a, shape_b)
            parameters = {"min": "0", "likely": likely_text, "mean": mean_text, "max": "10"}
            for z in grid:
                position = low + width * (centre + z * sd)
                x = float(position) if precision == "double" else mpf(numeral(position))
                text = repr(x) if precision == "double" else numeral(x)
                u = (mpf(x) - low) / width
                if not 0 < u < 1:
                    continue
                rows.add("BetaSubjective", precision, parameters, "pdf", text, beta_pdf(shape_a, shape_b, u) / width)
                rows.add("BetaSubjective", precision, parameters, "cdf", text, beta_cdf(shape_a, shape_b, u))


def kumaraswamy_rows(rows):
    for first, second in ((500, 700), (5000, 3000), (100000, 100000), (1000000, 200000), (1000, 1000000)):
        a, b = mpf(first), mpf(second)
        for low, high in ((0, 1), (-1, 3)):
            lo, hi = mpf(low), mpf(high)
            width = hi - lo
            parameters = {"shape1": str(first), "shape2": str(second), "min": str(low), "max": str(high)}
            for precision, count in (("double", 9), ("decimal", 3)):
                probabilities = PROBABILITIES if precision == "double" else [mpf("1e-4"), mpf("0.5"), 1 - mpf("1e-4")]
                for p in probabilities:
                    u = (1 - (1 - p) ** (1 / b)) ** (1 / a)
                    position = lo + width * u
                    x = float(position) if precision == "double" else mpf(numeral(position))
                    text = repr(x) if precision == "double" else numeral(x)
                    v = (mpf(x) - lo) / width
                    if not 0 < v < 1:
                        continue
                    pdf = a * b * v ** (a - 1) * (1 - v ** a) ** (b - 1) / width
                    cdf = 1 - (1 - v ** a) ** b
                    rows.add("Kumaraswamy", precision, parameters, "pdf", text, pdf)
                    rows.add("Kumaraswamy", precision, parameters, "cdf", text, cdf)


def noncentral_f_cdf(x, d1, d2, lam):
    """P(F' <= x): the Poisson mixture of central beta cdfs at 80 digits, `I` by the continued fraction."""
    previous = mp.dps
    mp.dps = 80
    try:
        h, a0, b = mpf(lam) / 2, mpf(d1) / 2, mpf(d2) / 2
        z = d1 * x / (d1 * x + d2)

        def weight(j):
            return mpmath.exp(-h + j * mpmath.log(h) - mpmath.loggamma(j + 1))

        mode = int(mpmath.floor(h))
        spread = int(mpmath.sqrt(h)) + 1
        low, high = max(mode - 40 * spread, 0), mode + 40 * spread
        total = mpf(0)
        for j in range(low, high + 1):
            w = weight(j)
            if w < mpf(10) ** -55:
                continue
            total += w * families.fast_beta_cdf(a0 + j, b, z)
        return +total
    finally:
        mp.dps = previous


def noncentral_f_rows(rows):
    for d1, d2, lam in ((1000, 2000, 100), (100000, 50000, 500), (100000, 100000, 1000), (1000000, 100000, 2000)):
        mean = mpf(d2) / (d2 - 2) * (d1 + lam) / d1
        var = 2 * (mpf(d2) / (d2 - 2)) ** 2 * ((d1 + lam) ** 2 + (d1 + 2 * lam) * (d2 - 2)) / (mpf(d1) ** 2 * (d2 - 4))
        sd = mp.sqrt(var)
        parameters = {"df1": str(d1), "df2": str(d2), "lambda": str(lam)}
        for precision, grid in (("double", [-4, -2, -1, 0, 1, 2, 4]), ("decimal", Z_DECIMAL)):
            for z in grid:
                position = mean + z * sd
                x = float(position) if precision == "double" else mpf(numeral(position))
                text = repr(x) if precision == "double" else numeral(x)
                if mpf(x) <= 0:
                    continue
                rows.add("NonCentralF", precision, parameters, "cdf", text, noncentral_f_cdf(mpf(x), d1, d2, lam))


def main():
    rows = Rows()
    pert_rows(rows)
    subjective_rows(rows)
    kumaraswamy_rows(rows)
    noncentral_f_rows(rows)
    document = {"reference": f"mpmath {mpmath.__version__} at {mp.dps} digits; I_x(a, b) by the continued fraction of sweep_decimal_families.fast_beta_cdf",
                "cases": rows.cases}
    OUTPUT.write_text(json.dumps(document, indent=1, sort_keys=True) + "\n")
    print(f"wrote {len(rows.cases)} cases to {OUTPUT}")


if __name__ == "__main__":
    main()
