#!/usr/bin/env python3
"""Reference quantiles whose root is a tiny *normal* number: 1e-300, 1e-3000 and 1e-6000 (2026-12-20).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath 1.4.1> python3 generate_tiny_normal_roots.py

Writes Tests/BusinessMathTests/Fixtures/tinyNormalRoots.json. This script draws **nothing**: every case is a fixed parameter set and a
fixed probability, so a second run writes the same bytes.

The inverse incomplete gamma and beta used to reach a root like these by bisection from the distribution's mean, one halving per bit
of the distance, so a `RealDecimal128` root of 1e-3000 took minutes (and `Beta(2, 3).quantile(1e-6176)`, root 1e-3089, about a
minute and a half). The cases here are the ones that pinned it: a shape of `3 / decade` at `p = 1e-3` puts the root near
`10^-decade`, and the `p` below the smallest normal number's decade reaches the same depth with an order-one shape.

The roots are found at 50 digits by `solve_log` of `generate_quantile_range.py` (the secant on `log F(e^L) = log p` from the leading
term), with `F` from `mpmath.gammainc` and `mpmath.betainc`. Parameters and `p` are read as the library reads them: the decimal
string itself, because only `RealDecimal128` is exercised (a `Double` root of 1e-3000 does not exist).
"""

import json
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_quantile_range as base  # noqa: E402  (its module-level state is only an empty case list)

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "tinyNormalRoots.json"
mp.dps = 50

cases = []


def add(family, parameters, p_text, log_root):
    root = mpmath.exp(log_root)
    cases.append({"family": family, "parameters": parameters, "p": p_text,
                  "value": base.forty(root), "log10": mpmath.nstr(log_root / mpmath.log(10), 12)})


def main():
    for decade in (300, 3000, 6000):
        shape = f"{3 / decade:.6g}"
        a = mpf(shape)
        p = mpf("0.001")
        add("Gamma", {"shape": shape, "scale": "1"}, "0.001", base.gamma_root_log(a, p))
        df = f"{6 / decade:.6g}"
        add("ChiSquared", {"degreesOfFreedom": df}, "0.001", base.gamma_root_log(mpf(df) / 2, p) + mpmath.log(2))
        add("Beta", {"alpha": shape, "beta": "1"}, "0.001", base.beta_root_log(a, mpf(1), p))
        add("Beta", {"alpha": shape, "beta": "3"}, "0.001", base.beta_root_log(a, mpf(3), p))
    # An order-one shape reached by a probability far down: the root is p^(1/a) times a constant.
    for p_text in ("1e-600", "1e-6000", "1e-6176"):
        p = mpf(p_text)
        add("Gamma", {"shape": "2", "scale": "1"}, p_text, base.gamma_root_log(mpf(2), p))
        add("ChiSquared", {"degreesOfFreedom": "4"}, p_text, base.gamma_root_log(mpf(2), p) + mpmath.log(2))
        add("Beta", {"alpha": "2", "beta": "3"}, p_text, base.beta_root_log(mpf(2), mpf(3), p))
    document = {"reference": f"mpmath {mpmath.__version__}, roots at {mp.dps} digits", "cases": cases}
    OUTPUT.write_text(json.dumps(document, indent=1, sort_keys=True) + "\n")
    print(f"wrote {len(cases)} cases to {OUTPUT}")
    for case in cases:
        print(case["family"], case["parameters"], case["p"], "1e" + case["log10"])


if __name__ == "__main__":
    main()
