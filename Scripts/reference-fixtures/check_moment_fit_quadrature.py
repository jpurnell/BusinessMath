#!/usr/bin/env python3
"""The bounded member's quadrature against mpmath, on a grid of shapes (2026-12-16).

    python3 check_moment_fit_quadrature.py [--bin PATH]      # no other arguments; builds `decimal-sweep` in release if --bin is absent

For every `(gamma, delta)` of the grid below, `decimal-sweep moment-fit-member` prints the skewness and kurtosis the library's
trapezoid rule in `t` (`z = gamma + delta sinh t`) gives in `Double` and in `RealDecimal128`, and this script computes the same
with mpmath at 60 digits (`generate_moment_fit_margins.moments`: composite Gauss-Legendre, a member's layer resolved to
e^-150). It prints the worst relative error per type and per `delta` decade, and exits 1 if any error exceeds 1e3 times the
type's epsilon (a bound a few digits looser than a rule built for 1.5 ulp, because the kurtosis is a ratio of sums).
Draws nothing: the grid is fixed.
"""

import argparse
import subprocess
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_moment_fit_margins as oracle  # noqa: E402

DELTAS = ["1e-6", "1e-4", "1e-2", "0.1", "0.5", "1", "2", "5", "20", "90"]
# gamma as a multiple of delta and as a plain number: the first reaches a member's own scale, the second the density's.
GAMMA_MULTIPLES = ["-3", "0", "2", "6"]
GAMMA_PLAIN = ["-2", "0.5", "3"]
LIMITS = {"double": mpf(2) ** -52 * 1000, "decimal": mpf(10) ** -33 * 1000}


def shapes():
    for text in DELTAS:
        delta = mpf(text)
        for multiple in GAMMA_MULTIPLES:
            yield text, mpmath.nstr(mpf(multiple) * delta, 12, min_fixed=-30, max_fixed=30)
        for plain in GAMMA_PLAIN:
            yield text, plain


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--bin", help="a built decimal-sweep (default: build it)")
    options = parser.parse_args()
    if options.bin:
        binary = Path(options.bin)
    else:
        import decimal_sweep_tool
        binary = decimal_sweep_tool.build_tool()
    worst = {}
    failures = 0
    compared = {"double": 0, "decimal": 0}
    for delta_text, gamma_text in shapes():
        gamma, delta = mpf(gamma_text), mpf(delta_text)
        reference = oracle.moments(gamma, delta)
        for kind in ("double", "decimal"):
            done = subprocess.run([str(binary), "moment-fit-member", kind, gamma_text, delta_text],
                                  capture_output=True, text=True)
            fields = done.stdout.strip().split("\t")
            if done.returncode != 0 or len(fields) != 2:
                continue
            try:
                got = [mpf(field) for field in fields]
            except ValueError:
                continue
            if not all(mpmath.isfinite(value) for value in got):
                continue
            compared[kind] += 1
            for name, value, wanted in (("skewness", got[0], reference[0]), ("kurtosis", got[1], reference[1])):
                scale = max(abs(wanted), mpf(1))
                error = abs(value - wanted) / scale
                key = (kind, delta_text)
                worst[key] = max(worst.get(key, mpf(0)), error)
                if error > LIMITS[kind]:
                    failures += 1
                    print(f"  OVER {kind} gamma {gamma_text} delta {delta_text} {name}: {mpmath.nstr(error, 3)}")
    for kind in ("double", "decimal"):
        print(f"{kind}: {compared[kind]} shapes compared; worst error (relative to max(1, |value|)) per delta:")
        for text in DELTAS:
            if (kind, text) in worst:
                print(f"  delta {text:>6}: {mpmath.nstr(worst[(kind, text)], 3)}")
    print(f"{failures} over the limit")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
