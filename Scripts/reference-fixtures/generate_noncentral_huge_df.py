#!/usr/bin/env python3
"""Reference values for the non-central t and F at degrees of freedom of 2^42 and above (2026-12-24).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath> python3 generate_noncentral_huge_df.py            # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/nonCentralHugeDF.json, in the schema of `nonCentralChi2TLarge.json`. This script draws
**nothing**: every argument is chosen below and is exactly a `Double`.

A shape of 2^41 or more (degrees of freedom of 2^42, 4.4e12) is past what the step terms' whole-number powers take, and the
functions fall back to a one-word form there. No fixture reached it before this file.

- t: the series of `generate_noncentral_chi2_t_large.py` at 45 digits, checked against the integral over the chi-squared density
  (`nct_integral`, which shares nothing with it) to a relative 1e-33.
- F: the mixture of `generate_noncentral_f_walk.py` at 120 digits, checked at 80.

The non-central chi-squared is not here: within forty deviations of its mean at these degrees of freedom the central function
needs more terms than its budget allows and refuses, and outside them the value is 0 or 1. No test asserts that refusal: it
is reached only after the whole budget of ten million terms, 12 to 65 seconds in a debug build.
"""

import hashlib
import importlib.util
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUTPUT = ROOT / "Tests" / "BusinessMathTests" / "Fixtures" / "nonCentralHugeDF.json"


def load(name):
    spec = importlib.util.spec_from_file_location(name, HERE / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


large = load("generate_noncentral_chi2_t_large")
fwalk = load("generate_noncentral_f_walk")

# 2^42, the first degrees of freedom whose half is past 2^41; then 5e12, 1e13 and 1e15.
DEGREES = ["4398046511104", "5000000000000", "10000000000000", "1000000000000000"]
T_POINTS = [("-3", "-2"), ("0.5", "0.5"), ("2", "3"), ("-1", "1"), ("6", "-1"), ("-2", "4"), ("40", "38")]
CASES = (
    [["nonCentralT", [t, df, delta]] for df in DEGREES for t, delta in T_POINTS]
    + [["nonCentralF", [f, df1, df, lam]] for df in DEGREES for f, df1, lam in (("1.5", "4", "10"), ("0.25", "9", "3"), ("3", "2", "40"))]
    + [["nonCentralF", [f, df, df2, lam]] for df in DEGREES
       for f, df2, lam in (("1.00000095367431640625", "7", "10"), ("0.99999904632568359375", "30", "2"))]
)


def evaluate(function, arguments):
    if function == "nonCentralF":
        return fwalk.evaluate(arguments)
    series = large.t_at(arguments, 45)
    integral = large.nct_integral(arguments)
    mp.dps = 60
    if abs(series - integral) > mpf(10) ** -33 * abs(series):
        raise SystemExit(f"{arguments}: series and integral disagree by {mpmath.nstr(abs(series - integral) / abs(series), 3)}")
    return series


def main():
    cases = []
    for function, arguments in CASES:
        for text in (arguments[0], arguments[-1]):
            if not large.exact_double(text):
                raise SystemExit(f"{text} is not exactly a Double")
        value = evaluate(function, arguments)
        mp.dps = 120
        text = mpmath.nstr(value, 40)
        cases.append({"function": function, "arguments": arguments, "value": text,
                      "doubleArguments": arguments, "doubleValue": text})
        print(function, arguments, text, flush=True)
    payload = {
        "reference": f"mpmath {mpmath.__version__}: t by the series of generate_noncentral_chi2_t_large.py checked against the "
                     "integral, F by the mixture of generate_noncentral_f_walk.py at 120 and 80 digits; arguments chosen, each "
                     "exactly a Double, nothing drawn",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
