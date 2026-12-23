#!/usr/bin/env python3
"""Johnson members next to the lognormal line, on both sides, from an independent solve (2026-12-21).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    ../../scratchpad/venv/bin/python generate_moment_fit_line.py --bin PATH   # a built decimal-sweep

Draws nothing. The sets are a fixed grid: skewness 0.037, 0.2, 0.75, 2 and 5, and a gap to the lognormal line of 1e-5, 1e-6, 1e-7,
1e-8 and 3e-9, above it (Johnson SU) and below it (Johnson SB): 50 sets. 3e-9 is the smallest gap that `Double` does not take for
the lognormal itself (its tolerance is 9.3e-10 in kurtosis; see `selectFamily`).

Writes Tests/BusinessMathTests/Fixtures/momentFitLine.json: the kurtosis of each set (the line's, from mpmath, plus or minus the gap,
30 digits) and the member's `(gamma, delta)` to 40 digits. **The member is certified, not believed:** mpmath's Newton at 100 digits
from a start (the library's decimal answer where it has one, `generate_moment_fit_bands.shape_start`'s ladder otherwise), accepted
only if it reproduces the skewness and kurtosis to 1e-40. The unbounded member's moments are Johnson's raw sums of exponentials, which
cancel next to the line (`(sigma/m1)^4`), hence the 100 digits; the bounded member's are `generate_moment_fit_margins.moments`, a
Gauss-Legendre quadrature split at the logistic's scale, whose range (18.6 at 60 digits, 23 at 100) is past the point where the
fourth power of the variate times the density is below 1e-40 of its peak for every set here (checked: the largest `gamma` is 27 and
the integrand's peak is at `4/delta`).
"""

import argparse
import json
import subprocess
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

import generate_moment_fit_bands as bands
import generate_moment_fit_margins as margins

mp.dps = 100

REPOSITORY = Path(__file__).resolve().parents[2]
OUTPUT = REPOSITORY / "Tests" / "BusinessMathTests" / "Fixtures" / "momentFitLine.json"
CERTIFIED = mpf(10) ** -40
SKEWNESSES = ["0.037", "0.2", "0.75", "2", "5"]
GAPS = ["1e-5", "1e-6", "1e-7", "1e-8", "3e-9"]


def member_moments(family, gamma, delta):
    if family == "unbounded":
        return bands.moments("unbounded", gamma, delta)[2:]
    return margins.moments(gamma, delta)


def solve(binary, skewness, kurtosis, family):
    target = mpf(skewness)
    wanted = mpf(kurtosis)

    def residual(g, ld):
        s, k = member_moments(family, g, mpmath.exp(ld))
        return (s - target, k - wanted)

    starts = []
    work = subprocess.run([str(binary), "moment-fit-work", "decimal", skewness, kurtosis], capture_output=True, text=True).stdout.strip().split("\t")
    if len(work) >= 6 and work[2] == "true":
        starts.append((mpf(work[-2]), mpmath.mpf(work[-1])))
    starts.extend(bands.shape_start(target, wanted, family))
    for gamma0, delta0 in starts:
        try:
            root = mpmath.findroot(residual, (gamma0, mpmath.log(delta0)), tol=mpf(10) ** -80, maxsteps=40)
        except (ValueError, ZeroDivisionError, OverflowError):
            continue
        gamma, delta = root[0], mpmath.exp(root[1])
        s, k = member_moments(family, gamma, delta)
        if delta > 0 and abs(s - target) < CERTIFIED and abs(k - wanted) < CERTIFIED:
            return gamma, delta
    raise AssertionError("no start reached the moments to 1e-40: %s %s" % (skewness, kurtosis))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--bin", required=True, help="a built decimal-sweep")
    options = parser.parse_args()
    out = []
    for skewness in SKEWNESSES:
        line = bands.line_of(mpf(skewness) ** 2)
        for gap in GAPS:
            for side, family in ((1, "unbounded"), (-1, "bounded")):
                kurtosis = mpmath.nstr(line + side * mpf(gap), 30)
                gamma, delta = solve(options.bin, skewness, kurtosis, family)
                out.append({"skewness": skewness, "gap": gap, "family": family, "kurtosis": kurtosis,
                            "gamma": margins.forty(gamma), "delta": margins.forty(delta)})
                print(skewness, gap, family, "gamma", mpmath.nstr(gamma, 12), "delta", mpmath.nstr(delta, 12), flush=True)
    document = {"reference": "mpmath %s at 100 digits; a member is written only if it reproduces the skewness and kurtosis to 1e-40"
                             % mpmath.__version__, "sets": out}
    OUTPUT.write_text(json.dumps(document, indent=1, sort_keys=True) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
