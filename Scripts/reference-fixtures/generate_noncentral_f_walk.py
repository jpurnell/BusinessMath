#!/usr/bin/env python3
"""Reference values for the non-central F cdf across non-centralities from 1/2 to 5,000 and degrees of freedom from 1 to 600
(2026-12-24).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath> python3 generate_noncentral_f_walk.py            # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/nonCentralFWalk.json, in the schema of `nonCentralChi2TLarge.json` (`function`,
`arguments` = `[f, df1, df2, lambda]`, `value`, and `doubleArguments`/`doubleValue` where the value is at least 1e-290). This script
draws **nothing**: every argument is chosen below. Most are exactly a `Double`; five use all 34 digits of a decimal, with odd last
digits, and are evaluated a second time at the `Double`s they parse to.

The oracle is the defining mixture `sum_j e^(-h) h^j / j! I_x(df1/2 + j, df2/2)`, `h = lambda / 2`, `x = df1 f / (df1 f + df2)`,
every incomplete beta mpmath's own, summed outward from the mode until the weights still to come are under 1e-140 of the sum, at
120 digits and again at 80: the two must agree to 45 significant digits.
"""

import hashlib
import importlib.util
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUTPUT = ROOT / "Tests" / "BusinessMathTests" / "Fixtures" / "nonCentralFWalk.json"

_spec = importlib.util.spec_from_file_location("large", HERE / "generate_noncentral_chi2_t_large.py")
large = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(large)

LAMBDAS = ["0.5", "20", "300", "3000", "5000"]
DEGREES = [(1, 1), (2, 5), (3, 9), (6, 40), (10, 300), (100, 100), (600, 7), (1, 600)]
# f as a multiple of (df1 + lambda) / df1, about where the distribution sits: both tails and the middle.
MULTIPLES = ["0.03125", "0.25", "0.75", "1", "1.5", "4", "32"]
LONG = [
    ["1.234567890123456789012345678901235", "3", "9", "987.6543210987654321098765432109877"],
    ["27.18281828459045235360287471352663", "6", "40", "314.1592653589793238462643383279503"],
    ["0.9999999999999999999999999999999999", "100", "100", "99.99999999999999999999999999999999"],
    ["301.0000000000000000000000000000001", "1", "1", "300.0000000000000000000000000000001"],
    ["7.000000000000000000000000000000001", "2", "5", "0.3333333333333333333333333333333333"],
]


def ncf(f, df1, df2, lam):
    """The mixture at the current precision."""
    h = lam / 2
    a, b = mpf(df1) / 2, mpf(df2) / 2
    x = df1 * f / (df1 * f + df2)
    mode = int(mpmath.floor(h))
    tolerance = mpf(10) ** -140

    def term(j):
        return large.poisson(h, j) * mpmath.betainc(a + j, b, 0, x, regularized=True)

    total = term(mode)
    j = mode
    while j > 0:
        j -= 1
        total += term(j)
        if j == 0:
            break
        if large.poisson(h, j - 1) / (1 - mpf(j - 1) / h) < tolerance * total:
            break
    j = mode
    while True:
        j += 1
        total += term(j)
        ratio = h / (j + 2)
        if ratio < 1 and large.poisson(h, j + 1) / (1 - ratio) < tolerance * total:
            break
    return total


def evaluate(arguments, in_double=False):
    f, lam = large.number(arguments[0], in_double), large.number(arguments[3], in_double)
    mp.dps = 120
    fine = ncf(f, int(arguments[1]), int(arguments[2]), lam)
    mp.dps = 80
    coarse = ncf(f, int(arguments[1]), int(arguments[2]), lam)
    mp.dps = 120
    if abs(fine - coarse) > mpf(10) ** -45 * abs(fine):
        raise SystemExit(f"{arguments}: 120 and 80 digits disagree by {mpmath.nstr(abs(fine - coarse) / abs(fine), 3)}")
    return fine


def main():
    todo = []
    for lam in LAMBDAS:
        for df1, df2 in DEGREES:
            for multiple in MULTIPLES:
                mp.dps = 50
                f = (mpf(df1) + mpf(lam)) / df1 * mpf(multiple)
                if f * 1024 < 1:
                    continue
                count = int(mpmath.nint(f * 1024))
                text = mpmath.nstr(mpf(count) / 1024, 40, strip_zeros=True).rstrip(".").removesuffix(".0")
                todo.append([text, str(df1), str(df2), lam])
    todo += LONG
    cases = []
    for arguments in todo:
        value = evaluate(arguments)
        entry = {"function": "nonCentralF", "arguments": arguments, "value": large.forty(value)}
        mp.dps = 120
        if value >= mpf("1e-290"):
            entry["doubleArguments"] = arguments
            entry["doubleValue"] = large.forty(evaluate(arguments, in_double=True))
        cases.append(entry)
        print(arguments, entry["value"], entry.get("doubleValue", "-"), flush=True)
    payload = {
        "reference": f"mpmath {mpmath.__version__}: the defining Poisson mixture of mpmath's incomplete betas at 120 digits, "
                     "checked at 80; arguments chosen, nothing drawn",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
