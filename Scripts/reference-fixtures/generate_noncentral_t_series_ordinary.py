#!/usr/bin/env python3
"""Reference values for the non-central t cdf at ordinary arguments where its series has terms of one sign (2026-12-24).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath> python3 generate_noncentral_t_series_ordinary.py            # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/nonCentralTSeriesOrdinary.json, in the schema of `nonCentralChi2TLarge.json`. This script
draws **nothing**: every argument is chosen below and is exactly a `Double`.

The grid is `nonCentralTLeftTailOrdinary.json`'s with the non-centrality negated: `t < 0` and `delta < 0`, the upper-tail series
with every term positive. `nonCentralChi2TLarge.json` and `nonCentralChi2TResiduals.json` did not reach small non-centralities
at 100 and 1,000 degrees of freedom, where the series measured 3.0 units in the last place in `Double` and 8.7 in
`RealDecimal128` on 2026-12-24 against 1.3 and 2.2 on those two fixtures.

The series of `generate_noncentral_chi2_t_large.py` at 50 digits, checked against the integral (`nct_integral`, which shares
nothing with it and is a check of the series' signs and size, not of its last digits) to a relative 1e-25.
"""

import hashlib
import importlib.util
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUTPUT = ROOT / "Tests" / "BusinessMathTests" / "Fixtures" / "nonCentralTSeriesOrdinary.json"

_spec = importlib.util.spec_from_file_location("large", HERE / "generate_noncentral_chi2_t_large.py")
large = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(large)

STATISTICS = ["-3", "-2.25", "-1.5", "-1", "-0.75", "-0.5", "-0.25", "-0.125", "-0.03125", "-0.001953125"]
DEGREES = [1, 2, 5, 20, 100, 1000]
DELTAS = ["-0.03125", "-0.125", "-0.25", "-0.5", "-0.75", "-1", "-1.5", "-2", "-2.5", "-3"]


def main():
    cases = []
    for t in STATISTICS:
        for nu in DEGREES:
            for delta in DELTAS:
                arguments = [t, str(nu), delta]
                for text in (t, delta):
                    if not large.exact_double(text):
                        raise SystemExit(f"{text} is not exactly a Double")
                series = large.t_at(arguments, 50)
                integral = large.nct_integral(arguments)
                mp.dps = 60
                if abs(series - integral) > mpf(10) ** -25 * abs(series):
                    raise SystemExit(f"{arguments}: series and integral disagree by "
                                     f"{mpmath.nstr(abs(series - integral) / abs(series), 3)}")
                mp.dps = 120
                text = large.forty(series)
                cases.append({"function": "nonCentralT", "arguments": arguments, "value": text,
                              "doubleArguments": arguments, "doubleValue": text})
                print(arguments, text, flush=True)
    payload = {
        "reference": f"mpmath {mpmath.__version__}: the series of generate_noncentral_chi2_t_large.py at 50 digits checked against "
                     "the integral to 1e-25; arguments chosen, each exactly a Double, nothing drawn",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
