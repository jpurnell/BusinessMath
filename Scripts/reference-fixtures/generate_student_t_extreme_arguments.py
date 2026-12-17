#!/usr/bin/env python3
"""Reference values for `DistributionStudentT.pdf` and `.cdf` at arguments whose square overflows a `Double` (2026-12-16).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 generate_student_t_extreme_arguments.py        # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/studentTExtremeArguments.json. This script draws **nothing**. For a `t` beyond
1.3e154 the square `t * t` is infinite (and `nu / (nu + t^2)` is zero below 1e-308), so the density came back 0 and the lower
tail 0 where the true values are 1e-250 and 1e-12 (`nu` near 0.05). The arguments are chosen by a rule: `t` at -1e150,
-1e155, -1e200, -1e235 and -1e300 for four degrees of freedom (0.0529, the sweep's `nu` of case 386; 0.2; 1; 5.5), and each
case is kept only where both the density and the tail are at least 1e-300 (a `Double` holds them as normal numbers).

    pdf(t) = Gamma((nu + 1)/2) / (sqrt(nu pi) Gamma(nu/2)) (1 + t^2/nu)^(-(nu + 1)/2)
    cdf(t) = I_x(nu/2, 1/2) / 2,  x = nu / (nu + t^2),  for t < 0

evaluated at 120 digits at the exact `Double` arguments.
"""

import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

mp.dps = 120

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "studentTExtremeArguments.json"

DEGREES = ["0.0529", "0.2", "1", "5.5"]
ARGUMENTS = ["-1e150", "-1e155", "-1e200", "-1e235", "-1e300"]


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def main():
    cases = []
    for nu_text in DEGREES:
        nu = mpf(float(nu_text))
        for t_text in ARGUMENTS:
            t = mpf(float(t_text))
            pdf = (mpmath.gamma((nu + 1) / 2) / (mpmath.sqrt(nu * mp.pi) * mpmath.gamma(nu / 2))
                   * (1 + t * t / nu) ** (-(nu + 1) / 2))
            x = nu / (nu + t * t)
            cdf = mpmath.betainc(nu / 2, mpf(1) / 2, 0, x, regularized=True) / 2
            if pdf < mpf("1e-300") or cdf < mpf("1e-300"):
                continue
            cases.append({"degreesOfFreedom": nu_text, "t": t_text, "pdf": forty(pdf), "cdf": forty(cdf)})
    document = {"reference": f"mpmath {mpmath.__version__} at {mp.dps} digits, at the exact Double arguments", "cases": cases}
    OUTPUT.write_text(json.dumps(document, indent=1) + "\n")
    print(f"wrote {len(cases)} cases to {OUTPUT}")


if __name__ == "__main__":
    main()
