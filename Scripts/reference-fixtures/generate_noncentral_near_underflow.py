#!/usr/bin/env python3
"""Reference values for the three non-central cdfs where the result is within a few hundred binades of the smallest normal number,
or below it (2026-12-24).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath> python3 generate_noncentral_near_underflow.py            # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/nonCentralNearUnderflow.json, in the schema of `nonCentralChi2TLarge.json`. This script draws
**nothing**: every argument is chosen below and is exactly a `Double`. The oracles are those of
`generate_noncentral_chi2_t_large.py` and `generate_noncentral_f_walk.py`, imported. A case carries a `Double` half where its value
is at least 1e-323 (two units of `Double`'s smallest subnormal); the cases built for `RealDecimal128`'s floor (values near 1e-6143)
carry none.

The other fixtures stop at 1e-290 in `Double`. Below it the walks form a term afresh at every step (a product would carry
the bits a subnormal has lost into every later term), and a result there was not measured before this file.
"""

import hashlib
import importlib.util
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUTPUT = ROOT / "Tests" / "BusinessMathTests" / "Fixtures" / "nonCentralNearUnderflow.json"


def load(name):
    spec = importlib.util.spec_from_file_location(name, HERE / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


large = load("generate_noncentral_chi2_t_large")
fwalk = load("generate_noncentral_f_walk")

CASES = (
    # Chi-squared at x = 1 and 2 degrees of freedom, from 1e-291 down through the smallest normal Double (2.2e-308) into the
    # subnormals.
    [["nonCentralChi2", ["1", "2", lam]] for lam in ["1400", "1420", "1440", "1460", "1480", "1490", "1500", "1510", "1520"]]
    + [["nonCentralChi2", ["30", "7", lam]] for lam in ["1780", "1820", "1840", "1860"]]
    # The same at the decimal type's floor, 1e-6143.
    + [["nonCentralChi2", ["1", "2", lam]] for lam in ["28580", "28606", "28612"]]
    # t, lower tail: about Phi(-delta).
    + [["nonCentralT", ["0.5", "10", delta]] for delta in ["37", "37.5", "38", "38.25", "38.5"]]
    + [["nonCentralT", ["0.5", "300", delta]] for delta in ["37.5", "38.25"]]
    # t, left tail against a positive non-centrality.
    + [["nonCentralT", ["-2", "10", delta]] for delta in ["34", "36.5", "37", "37.25"]]
    # t, the upper tail's polynomial decay, about |t|^-nu.
    + [["nonCentralT", [t, "50", "-3"]] for t in ["-4194304", "-8388608", "-16777216"]]
    # F at a small f.
    + [["nonCentralF", ["1", "2", "5", lam]] for lam in ["1960", "2000", "2040", "2060"]]
    + [["nonCentralF", ["0.125", "6", "40", lam]] for lam in ["1360", "1440", "1460", "1480"]]
)


def evaluate(function, arguments):
    if function == "nonCentralF":
        return fwalk.evaluate(arguments)
    return large.evaluate(function, arguments)


def main():
    cases = []
    for function, arguments in CASES:
        for index in (0, len(arguments) - 1):
            if not large.exact_double(arguments[index]):
                raise SystemExit(f"{arguments[index]} is not exactly a Double")
        value = evaluate(function, arguments)
        text = mpmath.nstr(value, 40)
        entry = {"function": function, "arguments": arguments, "value": text}
        mp.dps = 120
        if value >= mpf("1e-323"):
            entry["doubleArguments"] = arguments
            entry["doubleValue"] = text
        cases.append(entry)
        print(function, arguments, text, flush=True)
    payload = {
        "reference": f"mpmath {mpmath.__version__}: the oracles of generate_noncentral_chi2_t_large.py and "
                     "generate_noncentral_f_walk.py; arguments chosen, each exactly a Double, nothing drawn",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
