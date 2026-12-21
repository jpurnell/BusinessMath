#!/usr/bin/env python3
"""Reference values for the non-central chi-squared and non-central F cdfs at subnormal and near-overflow arguments (2026-12-19).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 generate_subnormal_noncentral.py        # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/subnormalNonCentral.json. This script draws **nothing**; the arguments are the lists of
`generate_subnormal_arguments.py` (subnormal units, the normal range's edge, 1e-300, then 1e100 to 1.7e308 for near-overflow).
`nonCentralChiSquaredCDF` formed `x / 2` and `nonCentralFCDF` formed `d1 f / (d1 f + d2)`, both of which round below the smallest
normal number; the central versions had the same defect (see that script). The package has no non-central density.

    ncx2 cdf(x; k, lambda) = sum_j e^(-lambda/2) (lambda/2)^j / j!  P(k/2 + j, x/2)
    ncf cdf(f; d1, d2, lambda) = sum_j e^(-lambda/2) (lambda/2)^j / j!  I_x(d1/2 + j, d2/2),  x = d1 f / (d1 f + d2)

evaluated at 200 digits at the exact `Double` arguments (every term is positive, so nothing cancels), summing until a term is
under 1e-180 of the sum, past the mode (lambda is at most 40, so that is under 150 terms). A case is `exact` when the value is at least 1e-300
and `underflow` below that, as in the central script.
"""

import json
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_subnormal_arguments as central  # noqa: E402

mp.dps = 200  # a sum of positive terms: no cancellation, so far fewer digits than the central script's 800 are enough

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "subnormalNonCentral.json"

LAMBDAS = ["0.5", "3", "40"]
CHI = [("1",), ("2",), ("3",), ("7",)]
F = [("1", "2"), ("3", "5"), ("2", "10")]


def poisson_mixture(h, term):
    total = mpf(0)
    weight = mp.exp(-h)
    for j in range(300):
        piece = weight * term(j)
        total += piece
        if j > 2 * h and total > 0 and piece < total * mpf("1e-180"):
            break
        weight = weight * h / (j + 1)
    return total


def ncx2(df, lam):
    h = lam / 2
    a = df / 2
    return lambda x: poisson_mixture(h, lambda j: mp.gammainc(a + j, 0, x / 2, regularized=True))


def ncf(d1, d2, lam):
    h = lam / 2

    def cdf(f):
        x = d1 * f / (d1 * f + d2)
        return poisson_mixture(h, lambda j: mp.betainc(d1 / 2 + j, d2 / 2, 0, x, regularized=True))

    return cdf


def main():
    cases = []
    for precision in ("double", "decimal"):
        arguments = [central.numeral(a) for a in central.DOUBLE_ARGUMENTS] if precision == "double" else central.DECIMAL_ARGUMENTS
        low, high = central.RANGE[precision]
        for lam_text in LAMBDAS:
            lam = mpf(float(lam_text)) if precision == "double" else mpf(lam_text)
            sets = [("NonCentralChiSquared", ["df"], numerals, (lambda n: ncx2(n[0], lam))) for numerals in CHI]
            sets += [("NonCentralF", ["df1", "df2"], numerals, (lambda n: ncf(n[0], n[1], lam))) for numerals in F]
            for family, names, numerals, build in sets:
                cdf = build(tuple(mpf(t) for t in numerals))
                for text in arguments:
                    x = mpf(float(text)) if precision == "double" else mpf(text)
                    try:
                        value = cdf(x)
                    except OverflowError:
                        continue
                    if abs(value) > high:
                        continue
                    kind = "exact" if abs(value) >= low else "underflow"
                    parameters = dict(zip(names, numerals))
                    parameters["lambda"] = central.numeral(lam) if precision == "double" else lam_text
                    cases.append({"family": family, "precision": precision, "parameters": parameters, "function": "cdf",
                                  "argument": text, "kind": kind, "value": central.forty(value)})
    document = {"reference": f"mpmath {mpmath.__version__} at {mp.dps} digits, at the exact arguments", "cases": cases}
    OUTPUT.write_text(json.dumps(document, indent=1, sort_keys=True) + "\n")
    print(f"wrote {len(cases)} cases to {OUTPUT}")


if __name__ == "__main__":
    main()
