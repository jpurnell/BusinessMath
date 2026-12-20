#!/usr/bin/env python3
"""Reference values for densities at large shapes, and decimal rows for the incomplete gamma at large shapes (2026-12-19).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 generate_large_shape_pdf.py        # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/largeShapePdf.json. This script draws **nothing**. Every density that forms a sum of log
gamma functions (or a logarithm times a large shape) is measured where those terms are of size `a ln a`; `LargeShapeGammaTests`
measured that size as the error of the incomplete gamma's prefix, and this fixture asks the same of the densities.

Double rows, arguments `y = mean + z sd` for z in -8, -4, -2, -1, 0, 1, 2, 4, 8 (rounded to the nearest `Double`, which is then the
exact argument; the oracle is mpmath at 120 digits, evaluated there):

    ChiSquared   df 1000, 5000, 30000, 100000; mean df, sd sqrt(2 df)
    Gamma, Erlang  shape 500, 2500, 15000, 50000 (scale 1); mean a, sd sqrt(a)
    Pearson5     alpha 500 ... 50000, beta = alpha; mean beta/(alpha - 1), sd mean/sqrt(alpha - 2)
    Pearson6     alpha1 = alpha2 = 500 ... 50000, beta 1; the arguments 1 + z / sqrt(alpha)
    Beta         (a, b) = (500, 700), (5000, 3000), (50000, 50000), (50000, 100); mean a/(a+b), sd from the variance
    StudentT, T  df 1000, 10000, 100000, 1000000; t = 0, +-1, +-3, +-6
    F            (d1, d2) = (1000, 2000), (100000, 50000), (100000, 100000), (1000, 100000); mean d2/(d2 - 2), sd from the variance

Decimal rows (`RealDecimal128`), for the chi-squared, gamma and Erlang cdf and pdf and for the regularized lower and upper gamma
(family `IncompleteGamma`): shapes 500 and 3000 (below the saddle-point branch's threshold, about 4,900 in decimal) and 20000,
300000 and 1000000 (above it), at z in -4, 0, 4. The argument is the 12-digit numeral of `a + z sqrt(a)`.
"""

import json
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_decimal_distribution_families as gen  # noqa: E402

mp.dps = 120

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "largeShapePdf.json"
Z = [-8, -4, -2, -1, 0, 1, 2, 4, 8]
LOW, HIGH = mpf("1e-300"), mpf("1e300")


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def gamma_pdf(a):
    return lambda x: mp.exp((a - 1) * mp.log(x) - x - mp.loggamma(a))


def student(nu):
    return lambda x: mp.exp(mp.loggamma((nu + 1) / 2) - mp.loggamma(nu / 2)) / mp.sqrt(nu * mp.pi) * (1 + x * x / nu) ** (-(nu + 1) / 2)


def beta_pdf(a, b):
    return lambda x: mp.exp((a - 1) * mp.log(x) + (b - 1) * mp.log(1 - x) - (mp.loggamma(a) + mp.loggamma(b) - mp.loggamma(a + b)))


def f_pdf(d1, d2):
    return lambda x: mp.exp(d1 / 2 * mp.log(d1) + d2 / 2 * mp.log(d2) + (d1 / 2 - 1) * mp.log(x)
                            - (d1 + d2) / 2 * mp.log(d1 * x + d2) - (mp.loggamma(d1 / 2) + mp.loggamma(d2 / 2) - mp.loggamma((d1 + d2) / 2)))


def double_rows():
    rows = []

    def add(family, names, values, pdf, mean, sd, cdf=None, grid=Z):
        for z in grid:
            x = float(mean + z * sd)
            if x <= 0 and family not in ("StudentT", "T"):
                continue
            if family == "Beta" and x >= 1:
                continue  # outside the support
            exact = mpf(x)
            value = pdf(exact)
            if not (LOW <= abs(value) <= HIGH):
                continue
            rows.append({"family": family, "precision": "double", "parameters": dict(zip(names, values)), "function": "pdf",
                         "argument": repr(x), "value": forty(value)})

    for df in (1000, 5000, 30000, 100000):
        a = mpf(df) / 2
        add("ChiSquared", ["degreesOfFreedom"], [str(df)], lambda x, a=a: gamma_pdf(a)(x / 2) / 2, mpf(df), mp.sqrt(2 * df))
    for shape in (500, 2500, 15000, 50000):
        a = mpf(shape)
        add("Gamma", ["shape", "scale"], [str(shape), "1"], gamma_pdf(a), a, mp.sqrt(a))
        add("Erlang", ["stages", "scale"], [str(shape), "1"], gamma_pdf(a), a, mp.sqrt(a))
        mean = a / (a - 1)
        add("Pearson5", ["alpha", "beta"], [str(shape), str(shape)], lambda x, a=a: gamma_pdf_inverse(a, a, x), mean, mean / mp.sqrt(a - 2))
        add("Pearson6", ["alpha1", "alpha2", "beta"], [str(shape), str(shape), "1"],
            lambda x, a=a: gen.pearson6((a, a, mpf(1)))[0](x), mpf(1), 1 / mp.sqrt(a))
    for a, b in ((500, 700), (5000, 3000), (50000, 50000), (50000, 100)):
        mean = mpf(a) / (a + b)
        sd = mp.sqrt(mpf(a) * b / ((a + b) ** 2 * (a + b + 1)))
        add("Beta", ["alpha", "beta"], [str(a), str(b)], beta_pdf(mpf(a), mpf(b)), mean, sd)
    for df in (1000, 10000, 100000, 1000000):
        for family in ("StudentT", "T"):
            add(family, ["degreesOfFreedom"], [str(df)], student(mpf(df)), mpf(0), mpf(1), grid=[-6, -3, -1, 0, 1, 3, 6])
    for d1, d2 in ((1000, 2000), (100000, 50000), (100000, 100000), (1000, 100000)):
        mean = mpf(d2) / (d2 - 2)
        var = 2 * mpf(d2) ** 2 * (d1 + d2 - 2) / (d1 * (d2 - 2) ** 2 * (d2 - 4))
        add("F", ["df1", "df2"], [str(d1), str(d2)], f_pdf(mpf(d1), mpf(d2)), mean, mp.sqrt(var))
    return rows


def gamma_pdf_inverse(alpha, beta, x):
    return mp.exp(alpha * mp.log(beta) - (alpha + 1) * mp.log(x) - beta / x - mp.loggamma(alpha))


def decimal_rows():
    rows = []
    for shape in (500, 3000, 20000, 300000, 1000000):
        a = mpf(shape)
        for z in (-4, 0, 4):
            text = mpmath.nstr(a + z * mp.sqrt(a), 12, min_fixed=-20, max_fixed=40)
            y = mpf(text)
            lower = mp.gammainc(a, 0, y, regularized=True)
            upper = mp.gammainc(a, y, mp.inf, regularized=True)
            density = gamma_pdf(a)(y)
            chi_text = mpmath.nstr(2 * y, 12, min_fixed=-20, max_fixed=40)
            chi_y = mpf(chi_text)
            entries = [("IncompleteGamma", {"a": str(shape)}, "lower", text, lower), ("IncompleteGamma", {"a": str(shape)}, "upper", text, upper),
                       ("Gamma", {"shape": str(shape), "scale": "1"}, "pdf", text, density),
                       ("Gamma", {"shape": str(shape), "scale": "1"}, "cdf", text, lower),
                       ("ChiSquared", {"degreesOfFreedom": str(2 * shape)}, "pdf", chi_text, gamma_pdf(a)(chi_y / 2) / 2),
                       ("ChiSquared", {"degreesOfFreedom": str(2 * shape)}, "cdf", chi_text, mp.gammainc(a, 0, chi_y / 2, regularized=True))]
            if shape <= 20000:
                entries.append(("Erlang", {"stages": str(shape), "scale": "1"}, "cdf", text, lower))
                entries.append(("Erlang", {"stages": str(shape), "scale": "1"}, "pdf", text, density))
            for family, parameters, function, argument, value in entries:
                rows.append({"family": family, "precision": "decimal", "parameters": parameters, "function": function,
                             "argument": argument, "value": forty(value)})
    return rows


def main():
    cases = double_rows() + decimal_rows()
    document = {"reference": f"mpmath {mpmath.__version__} at {mp.dps} digits, at the exact arguments", "cases": cases}
    OUTPUT.write_text(json.dumps(document, indent=1, sort_keys=True) + "\n")
    print(f"wrote {len(cases)} cases to {OUTPUT}")


if __name__ == "__main__":
    main()
