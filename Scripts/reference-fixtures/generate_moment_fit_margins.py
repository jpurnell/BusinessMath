#!/usr/bin/env python3
"""Which moment sets just above `skewness^2 + 1` have a Johnson SB member, decided without the library (2026-12-16).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    ../../scratchpad/venv/bin/python generate_moment_fit_margins.py            # the sets come from `decimal-sweep moment-fit-margins`
    ../../scratchpad/venv/bin/python generate_moment_fit_margins.py --bin PATH # a built decimal-sweep

Draws nothing: the moment sets are drawn by `decimal-sweep moment-fit-margins` (SwiftDeterminism's Xoshiro256StarStar, the seed
and the bands are in `MomentFitTimes.swift`), which prints `band<TAB>skewness<TAB>margin<TAB>kurtosis`. This script reads them and
writes Tests/BusinessMathTests/Fixtures/momentFitMargins.json: for each set, whether a bounded member exists and, if so, its
shape `(gamma, delta)` to 40 digits.

**The decision is a certified solve, not a belief.** The bounded member's moments are mpmath quadrature at 60 digits, split at
the logistic's own scale (`z = gamma + delta u` for `u` in steps of 5 out to `|u| = 150`, past which the logistic is 0 or 1 to
`e^-150`), because for `delta` near the margin (`1e-6`) the transition is a layer a millionth wide that a quadrature over
`[-reach, reach]` cannot see. A set is *feasible* if Newton from a start built from the two-point distribution the boundary is
the limit of (`P(W = 1) = p`, `p = (1 - S / sqrt(S^2 + 4)) / 2`; see `two_point_start`) reaches a `(gamma, delta)` whose skewness and
kurtosis match the request to 1e-40. A set for which no start does so is written `feasible: false` with the reason, and the
test treats it as one the library must refuse; that is a statement about this solve, and the file records how many starts were
tried. The expected outcome, from the shape of the problem, is that every margin above zero is feasible: the boundary is the
`delta -> 0` limit of the family, and the margin is about `1.06 delta` at skewness zero.
"""

import argparse
import json
import subprocess
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

mp.dps = 60

REPOSITORY = Path(__file__).resolve().parents[2]
OUTPUT = REPOSITORY / "Tests" / "BusinessMathTests" / "Fixtures" / "momentFitMargins.json"
CERTIFIED = mpf(10) ** -40
LAYER = 150  # in units of delta; the logistic is within e^-150 of 0 or 1 beyond it
STEP = 5


RULE = mpmath.calculus.quadrature.GaussLegendre(mp)


def rule_nodes(a, b):
    """Gauss-Legendre nodes and weights of degree 96 on [a, b] (mpmath's rule of order 6: 3 * 2^5 nodes), the rule built once."""
    return RULE.get_nodes(a, b, 6, mp.prec)


def nodes_of(gamma, delta):
    """(value of the logistic, weight) pairs: the density times the quadrature weight at each node.

    The logistic is `1/(1 + exp(-(z - gamma)/delta))`; beyond `LAYER` widths of delta from gamma it is 0 or 1 to e^-150, so those
    stretches of the range of the density are one pseudo-node each, weighted by the normal probability they cover. In between, a
    composite Gauss-Legendre rule of degree 96 on pieces `STEP` widths of delta long (at most 2 units of z, the density's scale): the nearest pole of the logistic is at
    distance pi from the real axis in units of delta, so the rule's error is of order (2.86)^-192 on a piece of 5."""
    reach = mpmath.sqrt(2 * mp.dps * mpmath.log(10)) + 2
    low = max(-reach, gamma - LAYER * delta)
    high = min(reach, gamma + LAYER * delta)
    out = []
    if gamma - LAYER * delta > -reach:
        out.append((mpf(0), mpmath.ncdf(gamma - LAYER * delta) - mpmath.ncdf(-reach)))
    if gamma + LAYER * delta < reach:
        out.append((mpf(1), mpmath.ncdf(reach) - mpmath.ncdf(gamma + LAYER * delta)))
    if low < high:
        width = min(STEP * delta, mpf(2))  # the density's own scale also limits a piece: degree 96 is not enough across 37 units of z
        count = max(1, int(mpmath.ceil((high - low) / width)))
        edges = mpmath.linspace(low, high, count + 1)
        for a, b in zip(edges[:-1], edges[1:]):
            for z, weight in rule_nodes(a, b):
                out.append((1 / (1 + mpmath.exp(-(z - gamma) / delta)), weight * mpmath.npdf(z)))
    return out


def moments(gamma, delta):
    """Skewness and kurtosis of the bounded member, centred in two passes."""
    nodes = nodes_of(gamma, delta)
    mass = mpmath.fsum(weight for _, weight in nodes)
    m1 = mpmath.fsum(value * weight for value, weight in nodes) / mass
    central = {k: mpmath.fsum((value - m1) ** k * weight for value, weight in nodes) / mass for k in (2, 3, 4)}
    return central[3] / central[2] ** mpf("1.5"), central[4] / central[2] ** 2


def two_point_start(skewness):
    """The boundary's limit: a two-point distribution with P(1) = p. Its skewness is (1 - 2p)/sqrt(p(1 - p)), so
    p = (1 - s/sqrt(s^2 + 4))/2 for skewness s >= 0, and `gamma` is the point with `P(z > gamma) = p`."""
    p = (1 - skewness / mpmath.sqrt(skewness ** 2 + 4)) / 2
    return mpmath.sqrt(2) * mpmath.erfinv(2 * (1 - p) - 1)


def solve(skewness, kurtosis):
    """(feasible, gamma, delta, starts tried, note). The margin sets `delta`: about 1.06 margin at skewness zero."""
    target = abs(skewness)
    margin = kurtosis - (target ** 2 + 1)
    gamma0 = two_point_start(target)

    def residual(g, ld):
        s, k = moments(g, mpmath.exp(ld))
        return (s - target, k - kurtosis)

    tried = 0
    for factor in ("1", "0.5", "2", "0.25", "4", "0.1", "10"):
        for shift in ("0", "0.25", "-0.25", "1", "-1"):
            tried += 1
            start = (gamma0 + mpf(shift), mpmath.log(margin * mpf(factor)))
            try:
                root = mpmath.findroot(residual, start, tol=mpf(10) ** -50, maxsteps=40)
            except (ValueError, ZeroDivisionError, OverflowError):
                continue
            gamma, delta = root[0], mpmath.exp(root[1])
            s, k = moments(gamma, delta)
            if delta > 0 and abs(s - target) < CERTIFIED and abs(k - kurtosis) < CERTIFIED:
                return True, gamma, delta, tried, "certified to 1e-40"
    return False, None, None, tried, "no start reached the moments to 1e-40"


# Bounded sets just below the lognormal line, where `delta` and `gamma` are large (hundreds): the two the previous fix left refused
# (gaps of 7e-7 and 3.5e-6 at skewness 0.75 and 0.037) and two closer. The solve is mpmath's Newton at 60 digits from a start that
# `decimal-sweep moment-fit-work double` prints (the library's own answer, used only as a starting point: the member is
# accepted only if it reproduces the skewness and kurtosis to 1e-40, which the library's answer is not asked to).
LINE_SETS = [("0.037", "3.5e-6"), ("0.75", "7e-7"), ("0.75", "1e-7"), ("0.2", "1e-7")]


def line_sets(binary):
    import generate_moment_fit_bands as bands
    out = []
    for skewness, gap in LINE_SETS:
        kurtosis = bands.line_of(mpf(skewness) ** 2) - mpf(gap)
        text = mpmath.nstr(kurtosis, 30)
        fields = subprocess.run([str(binary), "moment-fit-work", "double", skewness, text], check=True,
                                capture_output=True, text=True).stdout.strip().split("\t")
        assert fields[0] == "bounded" and fields[2] == "true", (skewness, gap, fields)
        start = (mpf(fields[-2]), mpmath.log(mpf(fields[-1])))

        def residual(g, ld):
            s, k = moments(g, mpmath.exp(ld))
            return (s - mpf(skewness), k - kurtosis)

        root = mpmath.findroot(residual, start, tol=mpf(10) ** -50, maxsteps=40)
        gamma, delta = root[0], mpmath.exp(root[1])
        s, k = moments(gamma, delta)
        assert abs(s - mpf(skewness)) < CERTIFIED and abs(k - kurtosis) < CERTIFIED, (skewness, gap)
        out.append({"skewness": skewness, "gap": gap, "kurtosis": text, "gamma": forty(gamma), "delta": forty(delta)})
        print("line set", skewness, gap, "gamma", mpmath.nstr(gamma, 12), "delta", mpmath.nstr(delta, 12), flush=True)
    return out


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--bin", help="a built decimal-sweep (default: build it)")
    options = parser.parse_args()
    if options.bin:
        binary = Path(options.bin)
    else:
        import decimal_sweep_tool
        binary = decimal_sweep_tool.build_tool()
    lines = subprocess.run([str(binary), "moment-fit-margins"], check=True, capture_output=True, text=True).stdout.splitlines()
    sets = []
    for line in lines:
        band, skewness, margin, kurtosis = line.split("\t")
        feasible, gamma, delta, tried, note = solve(mpf(skewness), mpf(kurtosis))
        row = {"band": band, "skewness": skewness, "margin": margin, "kurtosis": kurtosis, "feasible": feasible,
               "startsTried": tried, "note": note}
        if feasible:
            row["gamma"] = forty(gamma)
            row["delta"] = forty(delta)
        sets.append(row)
        print(band, skewness, margin, "feasible" if feasible else "NOT FEASIBLE", row.get("delta", ""), flush=True)
    document = {"reference": "mpmath %s at 60 digits; a set is feasible only if its member reproduces the skewness and "
                             "kurtosis to 1e-40; the sets are drawn by `decimal-sweep moment-fit-margins`" % mpmath.__version__,
                "sets": sets, "lineSets": line_sets(binary)}
    OUTPUT.write_text(json.dumps(document, indent=1, sort_keys=True) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
