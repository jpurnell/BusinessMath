#!/usr/bin/env python3
"""Reference values for the non-central F cdf at non-centralities of 600 to 4,000 (2026-12-22).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath> python3 generate_noncentral_large_lambda.py        # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/nonCentralLargeLambda.json. This script draws **nothing**; every argument is chosen here.
The first case, `f = 6, df1 = 3, df2 = 9, lambda = 3000`, is the case of `decimalDistributions.json` that measured a relative error
of 2.5e-12 on Linux (glibc) and 7.0e-13 on macOS against a ceiling of 1e-12: the Poisson weight at the mode was formed as
`exp(m ln h - h - lnΓ(m + 1))`, three numbers of size 1e4 whose rounding (and whose C library `lgamma`) is amplified into the
answer. The others put the same mode weight under arguments from the lower tail to the upper part of the body, at
non-centralities where the old form's exponent is 2e3 to 3e4 in size. Every argument is a decimal numeral that is exactly a
`Double`, so one value serves both `Double` and `RealDecimal128`.

The oracle is the defining Poisson mixture, as in `generate_decimal_distributions.py`:

    P(F <= f) = sum_j e^(-h) h^j / j!  I_x(d1/2 + j, d2/2),  h = lambda / 2,  x = d1 f / (d1 f + d2)

summed from j = 0 (every term is positive, so nothing cancels) until past the mode a weight is under 1e-140 of the sum, each
weight and each incomplete beta mpmath's own at 120 digits. Each value is computed again at 80 digits and the two must agree to
45 significant digits, and the first case must reproduce `decimalDistributions.json` to its 40 digits, or the script stops.
"""

import hashlib
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "Tests" / "BusinessMathTests" / "Fixtures" / "nonCentralLargeLambda.json"
EXISTING = ROOT / "Tests" / "BusinessMathTests" / "Fixtures" / "decimalDistributions.json"

# f, df1, df2, lambda: the failing case first.
CASES = [
    ["6", "3", "9", "3000"],
    ["4", "10", "40", "2000"],
    ["1000", "3", "9", "3000"],
    ["1300", "3", "30", "3000"],
    ["700", "5", "60", "3000"],
    ["400", "5", "20", "2000"],
    ["150", "8", "50", "1200"],
    ["120", "4", "100", "600"],
    ["90", "2", "200", "800"],
    ["500", "6", "40", "4000"],
    ["640", "6", "40", "4000"],
    ["300", "12", "12", "2500"],
]


def mixture(arguments, digits):
    mp.dps = digits
    f, d1, d2, lam = mpf(arguments[0]), int(arguments[1]), int(arguments[2]), mpf(arguments[3])
    h = lam / 2
    x = d1 * f / (d1 * f + d2)
    total = mpf(0)
    mode = int(h)
    j = 0
    while True:
        weight = mpmath.exp(-h + j * mpmath.log(h) - mpmath.loggamma(j + 1))
        total += weight * mpmath.betainc(mpf(d1) / 2 + j, mpf(d2) / 2, 0, x, regularized=True)
        if j > mode and weight < mpf(10) ** -140 * total:
            return total
        j += 1


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def main():
    existing = json.loads(EXISTING.read_text())
    recorded = {tuple(c["arguments"]): c["value"] for c in existing["cases"] if c["function"] == "nonCentralF"}
    cases = []
    for arguments in CASES:
        for text in (arguments[0], arguments[3]):
            if float(text) != float(mpf(text)) or mpf(float(text)) != mpf(text):
                raise SystemExit(f"{text} is not exactly a Double")
        fine = mixture(arguments, 120)
        coarse = mixture(arguments, 80)
        mp.dps = 120
        agreement = abs(fine - coarse) / fine
        if agreement > mpf(10) ** -45:
            raise SystemExit(f"{arguments}: 120 and 80 digits disagree by {mpmath.nstr(agreement, 3)}")
        value = forty(fine)
        if tuple(arguments) in recorded and recorded[tuple(arguments)] != value:
            raise SystemExit(f"{arguments}: {value} is not decimalDistributions.json's {recorded[tuple(arguments)]}")
        cases.append({"arguments": arguments, "value": value})
        print(arguments, value)
    payload = {
        "reference": f"mpmath {mpmath.__version__}: the defining Poisson mixture of regularized incomplete betas at 120 digits, "
                     "checked at 80; arguments chosen, nothing drawn",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
