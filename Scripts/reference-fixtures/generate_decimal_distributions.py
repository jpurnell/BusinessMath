#!/usr/bin/env python3
"""Reference values for the inverse normal CDF, the non-central chi-squared and t CDFs, the
hypergeometric and binomial mass functions and the Double inverse beta's lower tail, from mpmath
and exact integers.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    PATH="$HOME/.swiftly/bin:$PATH" .venv/bin/python generate_decimal_distributions.py

Writes Tests/BusinessMathTests/Fixtures/decimalDistributions.json. Each case is a function name, its
arguments as decimal numerals, and the exact value rounded to 40 significant digits (so a test measures
error against a value 6 digits finer than the type). For `Double` each case also carries the arguments
rounded to the nearest `Double` (printed so that they parse back to the same number) and the exact value
*at those arguments*, so the comparison does not charge the function for the rounding of its input.

This script draws nothing. The arguments are the first `PER_REGION` cases of each region of
`decimal-sweep sweep <name> SEED <count>` (the regions are `Sources/DecimalSweep/DistributionCases.swift`,
the draws the rules in `SweepDraws.swift`), plus the named arguments in `EXTRA` below, each chosen
here, not drawn. The oracles are those of `sweep_decimal_distributions.py`.
"""

import hashlib
import json
import struct
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import decimal_sweep_tool  # noqa: E402
import sweep_decimal_distributions as sweeps  # noqa: E402
import sweep_decimal_solvers as solvers  # noqa: E402

mp.dps = 120

SEED = sweeps.SEED
PER_REGION = 5
SWEPT = {"inverseNormal": 6, "nonCentralChi2": 6, "nonCentralT": 7, "hypergeometric": 5, "binomial": 5}

EXTRA = {
    "inverseNormal": [["1e-300"], ["1e-3000"], ["0.4999999999999999999999999999999999"], ["1e-20"],
                      ["0.9999999999999999999999999999999999"], ["0.25"], ["0.975"], ["0.4999999999999995"], ["0.5000000000000005"],
                      ["0.499999999999"], ["1e-310"], ["1e-16"]],
    "nonCentralChi2": [["12000", "10", "10000"], ["9000", "10", "10000"], ["1000", "5", "400"], ["30", "20", "1"],
                       ["101", "3", "100.000001"], ["5e-2", "4", "250"], ["200", "1000", "50"]],
    "nonCentralT": [["2", "201", "1.5"], ["2", "200", "1.5"], ["-30", "10000", "-3"], ["0.5", "5", "40"],
                    ["1", "3", "-8"], ["-2", "50", "-20"], ["12", "1000000", "11"], ["3", "7", "0.001"]],
    "hypergeometric": [["50", "20", "20", "8"], ["3000", "1000", "1000", "1000"], ["1000000", "400000", "300000", "120000"],
                       ["100", "50", "50", "25"], ["200000", "100000", "100000", "50000"]],
    "binomial": [["100", "50", "0.5"], ["1000", "500", "0.5"], ["2000", "1000", "0.5"], ["100000", "50000", "0.5"],
                 ["67", "33", "0.3"], ["64", "32", "0.5"], ["1000", "3", "0.001"], ["5000", "0", "0.2"]],
    "nonCentralF": [["3", "5", "20", "10"], ["0.5", "3", "10", "2"], ["30", "8", "15", "100"], ["1", "4", "50", "300"],
                    ["8", "2", "100", "40"], ["0.05", "6", "12", "5"], ["200", "5", "30", "20"], ["12", "20", "1000", "60"],
                    ["4", "10", "40", "2000"], ["6", "3", "9", "3000"], ["1", "1", "1", "0.001"], ["2.5", "7", "13", "800"]],
    "inverseBeta": [["1e-25", "2", "3"], ["1e-20", "0.5", "7"], ["1e-12", "10", "10"], ["1e-10", "1", "1"],
                    ["3e-15", "5", "0.5"], ["1e-8", "20", "2"], ["0.9999999999999", "2.8", "0.61"],
                    ["1e-25", "0.3", "0.3"], ["1e-18", "100", "100"], ["9e-21", "0.73", "5.089"], ["1e-16", "1.5", "30"],
                    ["1e-14", "0.4", "9"]],
}
"""Named arguments: the median's neighbour and the tails of the inverse normal; a lambda just under and just over the old 100
threshold and degrees of freedom around the old 200 threshold for the non-central laws; the sizes where `binomialPMF`
overflowed (n = 67 and up) and the largest this fixture reaches; the `Double` inverse beta's lower tail."""

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "decimalDistributions.json"
INTEGER_COLUMNS = {"nonCentralChi2": {1}, "nonCentralF": {1, 2}, "nonCentralT": {1}, "hypergeometric": {0, 1, 2, 3}, "binomial": {0, 1}}


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def non_central_f_oracle(arguments):
    """The defining Poisson mixture, summed from j = 0 to where the weights are 1e-140 of the sum, at 120 digits.

    P(F <= f) = sum_j e^-h h^j / j! * I_x(d1/2 + j, d2/2), h = lambda/2, x = d1 f / (d1 f + d2). Independent of the
    Swift code: no mode-first walk, no recurrence; every incomplete beta is mpmath's own.
    """
    f, lam = sweeps.NUMBER(arguments[0]), sweeps.NUMBER(arguments[3])
    d1, d2 = int(arguments[1]), int(arguments[2])
    h = lam / 2
    x = d1 * f / (d1 * f + d2)
    total = mpf(0)
    mode = int(h)
    j = 0
    while True:
        weight = mpmath.exp(-h + j * mpmath.log(h) - mpmath.loggamma(j + 1))
        total += weight * mpmath.betainc(mpf(d1) / 2 + j, mpf(d2) / 2, 0, x, regularized=True)
        if j > mode and weight < mpf(10) ** -140:
            return total
        j += 1


def exact(name, arguments):
    """The oracle at `arguments` (numerals, `d...` hex for a Double, plain integers for counts)."""
    if name == "inverseNormal":
        p = sweeps.NUMBER(arguments[0])
        q = 1 - p if p > mpf("0.5") else p
        start = -mpmath.sqrt(2 * mpmath.log(1 / q)) if q < mpf("0.4") else mpf("-0.3")
        # The oracle mirrors an upper tail, so the start it is given has the sign of the answer.
        return sweeps.inverse_normal_oracle(p, mpmath.nstr(-start if p > mpf("0.5") else start, 30))
    if name == "nonCentralF":
        return non_central_f_oracle(arguments)
    if name == "inverseBeta":
        return solvers.inverse_oracle("inverseBeta", arguments, "0.5")
    return sweeps.exact_value(name, arguments, None)


def as_double(name, arguments):
    """The arguments with each non-integer numeral replaced by the nearest Double, and the same as hex for the oracle."""
    integers = INTEGER_COLUMNS.get(name, set())
    shown, exact_form = [], []
    for index, text in enumerate(arguments):
        if index in integers:
            shown.append(text)
            exact_form.append(text)
        else:
            number = float(text)
            shown.append(repr(number))
            exact_form.append("d" + format(struct.unpack(">Q", struct.pack(">d", number))[0], "x"))
    return shown, exact_form


def absolute_only(name, arguments):
    """The non-central t with the statistic and the non-centrality of opposite signs below the median: the series alternates there
    (`q_j < 0` after the reflection), so a small result keeps the absolute accuracy of the type and not its relative accuracy.
    The test measures those cases against `max(|expected|, scale)`, with the scale 1."""
    return name == "nonCentralT" and float(arguments[0]) < 0 < float(arguments[2])


def main():
    binary = decimal_sweep_tool.build_tool()
    cases = []
    for name, regions in SWEPT.items():
        count = sweeps.COUNT[name]
        rows = decimal_sweep_tool.argument_lines(binary, name, SEED, count)
        taken = {}
        pool = []
        for index, words in enumerate(rows):
            region = index % regions
            if taken.get(region, 0) >= PER_REGION:
                continue
            taken[region] = taken.get(region, 0) + 1
            pool.append(words[1:])
        pool += EXTRA[name]
        for arguments in pool:
            value = exact(name, arguments)
            if value is None or value == 0 or (name in ("hypergeometric", "binomial") and value < sweeps.SMALLEST_NORMAL[False]):
                continue
            item = {"function": name, "arguments": arguments, "value": forty(value)}
            if absolute_only(name, arguments):
                item["scale"] = "1"
            shown, hexed = as_double(name, arguments)
            double_value = None if name == "inverseNormal" and not 0 < sweeps.NUMBER(hexed[0]) < 1 else exact(name, hexed)
            if double_value is not None and double_value != 0 and double_value >= sweeps.SMALLEST_NORMAL[True]:
                item["doubleArguments"] = shown
                item["doubleValue"] = forty(double_value)
            cases.append(item)
    for arguments in EXTRA["nonCentralF"]:
        item = {"function": "nonCentralF", "arguments": arguments, "value": forty(exact("nonCentralF", arguments))}
        shown, hexed = as_double("nonCentralF", arguments)
        item["doubleArguments"] = shown
        item["doubleValue"] = forty(exact("nonCentralF", hexed))
        cases.append(item)
    for arguments in EXTRA["inverseBeta"]:
        value = exact("inverseBeta", arguments)
        item = {"function": "inverseBeta", "arguments": arguments, "value": forty(value)}
        shown, hexed = as_double("inverseBeta", arguments)
        item["doubleArguments"] = shown
        item["doubleValue"] = forty(exact("inverseBeta", hexed))
        cases.append(item)
    payload = {
        "reference": f"mpmath {mpmath.__version__} at {mp.dps}+ digits and exact integers; arguments from decimal-sweep seed {SEED}",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
