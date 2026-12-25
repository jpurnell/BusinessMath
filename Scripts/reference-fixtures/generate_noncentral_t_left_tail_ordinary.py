#!/usr/bin/env python3
"""Reference values for the non-central t cdf at ordinary arguments of its alternating region, `t < 0 < delta` (2026-12-24).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath> python3 generate_noncentral_t_left_tail_ordinary.py            # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/nonCentralTLeftTailOrdinary.json, in the schema of `nonCentralTLeftTail.json`, by the same
two oracles (imported from `generate_noncentral_t_left_tail.py`: the series of AS 243 with extra working digits and the integral
over the chi-squared density, which must agree to 40 significant digits). This script draws **nothing**: every argument is chosen
below and is exactly a `Double`.

`nonCentralTLeftTail.json` reaches the deep tail. This grid is the region a caller is most often in, statistics from -3 to just
under zero against non-centralities up to 3, where the function chooses between the alternating series and the integral by the
series' measured cancellation: the grid is what that choice's threshold is verified against.
"""

import hashlib
import importlib.util
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUTPUT = ROOT / "Tests" / "BusinessMathTests" / "Fixtures" / "nonCentralTLeftTailOrdinary.json"

_spec = importlib.util.spec_from_file_location("left", HERE / "generate_noncentral_t_left_tail.py")
left = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(left)
large = left.large

STATISTICS = ["-3", "-2.25", "-1.5", "-1", "-0.75", "-0.5", "-0.25", "-0.125", "-0.03125", "-0.001953125"]
DEGREES = [1, 2, 5, 20, 100, 1000]
DELTAS = ["0.03125", "0.125", "0.25", "0.5", "0.75", "1", "1.5", "2", "2.5", "3"]


def main():
    cases = []
    for t in STATISTICS:
        for nu in DEGREES:
            for delta in DELTAS:
                arguments = [t, str(nu), delta]
                for text in (t, delta):
                    if not large.exact_double(text):
                        raise SystemExit(f"{text} is not exactly a Double")
                mp.dps = 200
                series = large.t_at(arguments, 50)
                integral = left.by_integral(mpf(t), nu, mpf(delta))
                mp.dps = 70
                agreement = abs(series - integral) / series
                if agreement > mpf(10) ** -40:
                    raise SystemExit(f"{arguments}: series {mpmath.nstr(series, 45)} and integral {mpmath.nstr(integral, 45)} "
                                     f"disagree by {mpmath.nstr(agreement, 3)}")
                text = large.forty(series)
                cases.append({"function": "nonCentralT", "arguments": arguments, "value": text,
                              "doubleArguments": arguments, "doubleValue": text})
                print(arguments, text, flush=True)
    payload = {
        "reference": f"mpmath {mpmath.__version__}: the series of AS 243 with extra working digits for the cancellation, and the "
                     "integral over the chi-squared density by quadrature at 70 digits, agreeing to 40; arguments chosen, each "
                     "exactly a Double, nothing drawn",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
