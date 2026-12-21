#!/usr/bin/env python3
"""Reference values for the incomplete beta and the distributions built on it, at large shapes (2026-12-19).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 generate_large_shape_beta.py        # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/largeShapeBeta.json. This script draws **nothing**. The oracle is the continued fraction of
`sweep_decimal_families.fast_beta_cdf` (checked against `mpmath.betainc` there at moderate shapes, and mpmath's own `betainc` takes
minutes at a = b = 5e4) at 120 digits, evaluated at the exact arguments.

Double rows. Arguments are `mean + z sd` for z in -8, -4, -2, -1, 0, 1, 2, 4, 8, rounded to the nearest `Double`:

    IncompleteBeta, Beta cdf   (a, b) in {500, 5000, 50000}^2 and (50000, 100), (100, 50000), (500, 50000), (50000, 500)
    BetaGeneralised cdf        the same shapes on [-1, 3]
    F cdf                      (d1, d2) = (1000, 2000), (1e5, 5e4), (1e5, 1e5), (1000, 1e5), (1e5, 1e6), (1e6, 1e5)
    Pearson6 cdf               alpha1 = alpha2 = 500, 5000, 50000, beta 1, arguments 1 + z / sqrt(alpha)
    StudentT, T cdf            df 1e3, 1e4, 1e5, 1e6; t = +-1, +-3, +-6

Decimal rows (`RealDecimal128`), z in -4, 0, 4, the argument the 12-digit numeral of `mean + z sd`: Beta, F, Pearson VI and Student t
(densities and cdfs) at shapes below the saddle-point threshold (about 1,200) and above it. The decimal F rows run from degrees of freedom
10 to 1e6 (added 2026-12-21: the density lost five digits below the threshold).
"""

import json
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_large_shape_pdf as pdfs  # noqa: E402
import sweep_decimal_families as families  # noqa: E402

mp.dps = 120

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "largeShapeBeta.json"
Z = [-8, -4, -2, -1, 0, 1, 2, 4, 8]
LOW, HIGH = mpf("1e-300"), mpf(1)
BETA_SHAPES = [(a, b) for a in (500, 5000, 50000) for b in (500, 5000, 50000)] + [(50000, 100), (100, 50000), (500, 50000), (50000, 500)]


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def beta_moments(a, b):
    mean = mpf(a) / (a + b)
    sd = mp.sqrt(mpf(a) * b / ((a + b) ** 2 * (a + b + 1)))
    return mean, sd


def double_rows():
    rows = []

    def add(family, names, values, function, exact, grid, mean, sd, transform=None):
        for z in grid:
            x = float(mean + z * sd)
            value = exact(mpf(x))
            if value is None or not (LOW <= abs(value) <= HIGH):
                continue
            rows.append({"family": family, "precision": "double", "parameters": dict(zip(names, values)), "function": function,
                         "argument": repr(x), "value": forty(value)})

    for a, b in BETA_SHAPES:
        mean, sd = beta_moments(a, b)
        inside = lambda x, a=a, b=b: families.fast_beta_cdf(mpf(a), mpf(b), x) if 0 < x < 1 else None
        add("IncompleteBeta", ["a", "b"], [str(a), str(b)], "lower", inside, Z, mean, sd)
        add("Beta", ["alpha", "beta"], [str(a), str(b)], "cdf", inside, Z, mean, sd)
        general = lambda x, a=a, b=b: families.fast_beta_cdf(mpf(a), mpf(b), (x + 1) / 4) if -1 < x < 3 else None
        add("BetaGeneralised", ["shape1", "shape2", "min", "max"], [str(a), str(b), "-1", "3"], "cdf", general, Z, -1 + 4 * mean, 4 * sd)
    for d1, d2 in ((1000, 2000), (100000, 50000), (100000, 100000), (1000, 100000), (100000, 1000000), (1000000, 100000)):
        mean = mpf(d2) / (d2 - 2)
        var = 2 * mpf(d2) ** 2 * (d1 + d2 - 2) / (d1 * (d2 - 2) ** 2 * (d2 - 4))
        fcdf = lambda x, d1=d1, d2=d2: families.fast_beta_cdf(mpf(d1) / 2, mpf(d2) / 2, d1 * x / (d1 * x + d2)) if x > 0 else None
        add("F", ["df1", "df2"], [str(d1), str(d2)], "cdf", fcdf, Z, mean, mp.sqrt(var))
    for alpha in (500, 5000, 50000):
        a = mpf(alpha)
        cdf = lambda x, a=a: families.fast_beta_cdf(a, a, x / (1 + x)) if x > 0 else None
        add("Pearson6", ["alpha1", "alpha2", "beta"], [str(alpha), str(alpha), "1"], "cdf", cdf, Z, mpf(1), 1 / mp.sqrt(a))
    for df in (1000, 10000, 100000, 1000000):
        nu = mpf(df)

        def student(t, nu=nu):
            tail = families.fast_beta_cdf(nu / 2, mpf(1) / 2, nu / (nu + t * t)) / 2
            return tail if t < 0 else 1 - tail

        for family in ("StudentT", "T"):
            add(family, ["degreesOfFreedom"], [str(df)], "cdf", student, [-6, -3, -1, 1, 3, 6], mpf(0), mpf(1))
    return rows


def decimal_rows():
    rows = []

    def numeral(value):
        return mpmath.nstr(value, 12, min_fixed=-20, max_fixed=40)

    def add(family, parameters, mean, sd, pdf, cdf):
        for z in (-4, 0, 4):
            text = numeral(mean + z * sd)
            x = mpf(text)
            if x <= 0:
                continue
            for function, evaluate in (("pdf", pdf), ("cdf", cdf)):
                value = evaluate(x)
                if value is None or not (mpf("1e-300") <= abs(value) <= 1):
                    if not (function == "pdf" and value is not None and abs(value) > 1 and abs(value) < mpf("1e300")):
                        continue
                rows.append({"family": family, "precision": "decimal", "parameters": parameters, "function": function,
                             "argument": text, "value": forty(value)})

    for a, b in ((500, 700), (3000, 2000), (20000, 30000)):
        mean, sd = beta_moments(a, b)
        add("Beta", {"alpha": str(a), "beta": str(b)}, mean, sd, pdfs.beta_pdf(mpf(a), mpf(b)),
            lambda x, a=a, b=b: families.fast_beta_cdf(mpf(a), mpf(b), x) if 0 < x < 1 else None)
    for d1, d2 in ((10, 20), (30, 30), (100, 300), (300, 100), (600, 900), (1000, 2000), (10000, 20000), (50000, 100000),
                   (10, 1000000), (1000000, 10), (1000000, 1000000)):
        mean = mpf(d2) / (d2 - 2)
        var = 2 * mpf(d2) ** 2 * (d1 + d2 - 2) / (d1 * (d2 - 2) ** 2 * (d2 - 4))
        add("F", {"df1": str(d1), "df2": str(d2)}, mean, mp.sqrt(var), pdfs.f_pdf(mpf(d1), mpf(d2)),
            lambda x, d1=d1, d2=d2: families.fast_beta_cdf(mpf(d1) / 2, mpf(d2) / 2, d1 * x / (d1 * x + d2)))
    for alpha in (500, 5000, 20000):
        a = mpf(alpha)
        add("Pearson6", {"alpha1": str(alpha), "alpha2": str(alpha), "beta": "1"}, mpf(1), 1 / mp.sqrt(a),
            lambda x, a=a: pdfs.gen.pearson6((a, a, mpf(1)))[0](x), lambda x, a=a: families.fast_beta_cdf(a, a, x / (1 + x)))
    for df in (1000, 10000, 100000):
        nu = mpf(df)

        def student_cdf(t, nu=nu):
            tail = families.fast_beta_cdf(nu / 2, mpf(1) / 2, nu / (nu + t * t)) / 2
            return tail if t < 0 else 1 - tail

        for z in (-4, -1, 1, 4):
            text = str(z)
            t = mpf(text)
            for function, value in (("pdf", pdfs.student(nu)(t)), ("cdf", student_cdf(t))):
                for family in ("StudentT", "T"):
                    rows.append({"family": family, "precision": "decimal", "parameters": {"degreesOfFreedom": str(df)},
                                 "function": function, "argument": text, "value": forty(value)})
    return rows


def main():
    cases = double_rows() + decimal_rows()
    document = {"reference": f"mpmath {mpmath.__version__} at {mp.dps} digits; I_x(a, b) by the continued fraction of sweep_decimal_families.fast_beta_cdf",
                "cases": cases}
    OUTPUT.write_text(json.dumps(document, indent=1, sort_keys=True) + "\n")
    print(f"wrote {len(cases)} cases to {OUTPUT}")


if __name__ == "__main__":
    main()
