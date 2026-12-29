#!/usr/bin/env python3
"""Near-tie rows for gamma in decimalFastPath.json, appended at the end (insertion-only). 2026-12-29, after review.

Computes; draws nothing. Beside the minimum x0 of gamma (x0 = 1.4616...), Gamma(x0 + d) = Gmin + G2 d^2/2 + ..., so
a target tie T = (k + 1/2) 10^-34 is reached at d ~ sqrt(2 (T - Gmin)/G2), and one unit of x (10^-33) moves gamma by
only about G2 d 10^-33, around 1e-50: the 34-digit x on either side of the exact solution has a gamma a tiny fraction
of a last place from the tie. This is the construction of the review's gen_inputs.py `near_ties`, written again here.

For k = k0 .. k0 + K - 1 on both sides, both grid neighbours are kept with their distance from the tie in last places.
The rows kept are those with distance below 1e-12 of a last place, spread over the decades from 1e-21 up: at most
PER_DECADE per decade, the closest first. Each row is gamma, the argument, and mpmath's correctly rounded value at
110 digits (rounded half to even; the distance is at least 1e-22 of a last place, far above the 1e-60 the rounding is
refused at).

    python -I gamma_tie_rows.py FIXTURE_IN FIXTURE_OUT REPORT
"""
import json
import sys

import mpmath
from mpmath import mp, mpf

K = 3000
PER_DECADE = 250


def rounded_text(value):
    exponent = int(mpmath.floor(mpmath.log10(abs(value)))) - 33
    scaled = abs(value) / mpf(10) ** exponent
    whole = int(mpmath.floor(scaled))
    fraction = scaled - whole
    assert abs(fraction - mpf("0.5")) > mpf(10) ** -60
    coefficient = whole + 1 if fraction > mpf("0.5") else whole
    if coefficient == 10 ** 34:
        coefficient, exponent = 10 ** 33, exponent + 1
    return ("-" if value < 0 else "") + f"{coefficient}e{exponent}"


def main(source, target, report):
    mp.dps = 110
    x0 = mpmath.findroot(mpmath.digamma, mpf("1.4616321449683623412626595423257213"))
    gmin = mpmath.gamma(x0)
    g2 = mpmath.diff(mpmath.gamma, x0, 2)
    ulp = mpf(10) ** -34
    k0 = int(mpmath.floor(gmin / ulp - mpf("0.5"))) + 1
    candidates = {}
    for k in range(k0, k0 + K):
        tie = (mpf(k) + mpf("0.5")) * ulp
        for side in (1, -1):
            x = x0 + side * mpmath.sqrt(2 * (tie - gmin) / g2)
            for _ in range(6):
                x = x - (mpmath.gamma(x) - tie) / (mpmath.gamma(x) * mpmath.digamma(x))
            grid = int(mpmath.floor(x * mpf(10) ** 33))
            for c in (grid, grid + 1):
                if c in candidates:
                    continue
                value = mpmath.gamma(mpf(c) * mpf(10) ** -33)
                scaled = value / ulp
                distance = abs(scaled - mpmath.floor(scaled) - mpf("0.5"))
                candidates[c] = (distance, value)
    by_decade = {}
    for c, (distance, value) in candidates.items():
        if distance >= mpf(10) ** -12:
            continue
        decade = int(mpmath.floor(mpmath.log10(distance)))
        by_decade.setdefault(decade, []).append((distance, c, value))
    rows = []
    lines = []
    for decade in sorted(by_decade):
        chosen = sorted(by_decade[decade])[:PER_DECADE]
        lines.append(f"decade 1e{decade}: {len(by_decade[decade])} candidates, {len(chosen)} kept")
        for distance, c, value in chosen:
            rows.append({"function": "gamma", "x": f"{c}e-33", "value": rounded_text(value)})
    with open(source) as f:
        fixture = json.load(f)
    before = len(fixture["cases"])
    fixture["cases"].extend(rows)
    with open(target, "w") as f:
        f.write(json.dumps(fixture, indent=1, sort_keys=True) + "\n")
    with open(report, "w") as f:
        f.write(f"mpmath {mpmath.__version__} at {mp.dps} digits; x0 = {mpmath.nstr(x0, 40)}; K = {K}\n")
        f.write("\n".join(lines) + "\n")
        f.write(f"{len(rows)} rows appended to {before} existing cases\n")
    print(f"{len(rows)} rows appended to {before}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3])
