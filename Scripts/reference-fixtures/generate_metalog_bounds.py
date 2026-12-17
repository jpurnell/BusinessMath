#!/usr/bin/env python3
"""Reference values for the metalog's density and distribution function beside a support bound and far in a tail, from mpmath.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    PATH="$HOME/.swiftly/bin:$PATH"         # a Swift 6.4 toolchain first on PATH (the draw server is built)
    .venv/bin/python generate_metalog_bounds.py

Writes Tests/BusinessMathTests/Fixtures/metalogBounds.json.

Why: the seeded family sweep (`sweep_decimal_families.py`, seed 20261212) found the bounded `DistributionMetalog` losing its
density and distribution function within about 1e-26 of a bound (pdf 0.9 digits, cdf 3.9 digits in decimal). The metalog's
distribution function is a bisection, and a bisection on the probability `p` compared with `quantile(p)` cannot resolve a
distance from a bound finer than the type's grid at the bound, nor a probability finer than its grid at one.
`Fixtures/decimalDistributionFamilies.json` (which this file does not touch) cannot reach those arguments: it holds seven
parameter sets at arguments inside the support. This fixture is the committed generator that does.

Nothing is drawn by this script. Every random number comes from `decimal-sweep draws` (SwiftDeterminism's
Xoshiro256StarStar, stream labelled `fixture`, seed SEED below): the four leading digits of each distance or probability.
The decade of each case is not random: every decade from 1e-3 to 1e-30 appears once per kind, so the spacing is geometric.

Five parameter sets (unbounded, bounded below at 0, above at 0, bounded on (0, 8) and on (-8, 0)). The zero bounds are the ones
a `Double` can sit 1e-30 beside; the other bound of each bounded set is within a `Double`'s reach only to about 1e-16, and a
case whose `Double` argument rounds onto the bound is not written (counted in the output document as `doubleCollapsed`).

Kinds of argument, per set:
- `nearLower`, `nearUpper`: `x = bound +/- d * range` (range is `upper - lower` for a bounded set and `1` for a one-sided one),
  with `d = m * 10^-k`, `m` in [1, 10) and `k` = 3 to 30.
- `lowerTail`, `upperTail`: `x = quantile(p)` for `p = m * 10^-k` and for `1 - p`.
  (An argument is the exact quantile rounded to 34 significant digits for decimal, to the nearest `Double` for `Double`;
  the oracle is evaluated at the argument actually used, so the rounding costs nothing.)

Oracle, mpmath at 120 digits. With `w = ln(p / (1 - p))`, `p = expit(w)` and `1 - p = expit(-w)` are both exact to full
precision, `L = w` and `c = p - 1/2 = tanh(w / 2) / 2`, so the unbounded quantile is
`M(w) = sum_k a_k B_k(w)` with no rounding of `p` anywhere. The distribution function at `x` is `expit(w)` for the `w` with
`T(M(w)) = x` (found by bisection on `w`, 420 halvings, `M` checked increasing), and the density is `p (1 - p) / (dx/dw)`,
with `dx/dw` from mpmath's numerical derivative of `T(M(w))` and checked against the analytic chain rule to 1e-50.
Values are written to 40 significant digits.
"""

import decimal
import json
import math
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import decimal_sweep_tool  # noqa: E402

mp.dps = 120

SEED = 20261216
"""The draw seed. The stream is `decimal-sweep draws`'s, labelled `fixture`."""

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "metalogBounds.json"

DECADES = range(3, 31)

# (name, coefficients, boundedness text as `generate_decimal_distribution_families.py` writes it)
SETS = [
    ("unbounded", "3,1.5,0.4,0.1", "unbounded"),
    ("below0", "0.5,0.9,0.3,0.1", "below:0"),
    ("above0", "0,1.1,0.2,0.05", "above:0"),
    ("bounded0to8", "0.2,1.2,0.35", "bounded:0:8"),
    ("boundedMinus8to0", "-0.3,0.8,0.25,0.1,0.02", "bounded:-8:0"),
]


def parse_bounds(text):
    parts = text.split(":")
    if parts[0] == "unbounded":
        return None, None
    if parts[0] == "below":
        return mpf(parts[1]), None
    if parts[0] == "above":
        return None, mpf(parts[1])
    return mpf(parts[1]), mpf(parts[2])


def expit(value):
    return 1 / (1 + mpmath.exp(-value))


class Metalog:
    """The metalog at exact numerals, in the variable `w` = logit(p)."""

    def __init__(self, coefficients, boundedness):
        self.a = [mpf(c) for c in coefficients.split(",")]
        self.lower, self.upper = parse_bounds(boundedness)

    def basis(self, w):
        c = mpmath.tanh(w / 2) / 2
        out = []
        for index in range(len(self.a)):
            k = index + 1
            if k == 1:
                out.append(mpf(1))
            elif k == 2:
                out.append(w)
            elif k == 3:
                out.append(c * w)
            elif k == 4:
                out.append(c)
            elif k % 2 == 1:
                out.append(c ** ((k - 1) // 2))
            else:
                out.append(c ** (k // 2 - 1) * w)
        return out

    def unbounded(self, w):
        return sum(a * b for a, b in zip(self.a, self.basis(w)))

    def x_of_z(self, z):
        if self.lower is None and self.upper is None:
            return z
        if self.upper is None:
            return self.lower + mpmath.exp(z)
        if self.lower is None:
            return self.upper - mpmath.exp(-z)
        return self.lower + (self.upper - self.lower) * expit(z)

    def z_of_x(self, x):
        if self.lower is None and self.upper is None:
            return x
        if self.upper is None:
            return mpmath.log(x - self.lower)
        if self.lower is None:
            return -mpmath.log(self.upper - x)
        return mpmath.log((x - self.lower) / (self.upper - x))

    def x_of_w(self, w):
        return self.x_of_z(self.unbounded(w))

    def solve_w(self, x):
        """The w with x(w) = x: bisection, with the unbounded quantile checked increasing along the way."""
        z = self.z_of_x(x)
        low, high = mpf(-4000), mpf(4000)
        assert self.unbounded(low) < z < self.unbounded(high), "argument beyond w = +/-4000"
        for _ in range(420):
            middle = (low + high) / 2
            if self.unbounded(middle) < z:
                low = middle
            else:
                high = middle
        return (low + high) / 2

    def cdf_pdf(self, x):
        w = self.solve_w(x)
        p, s = expit(w), expit(-w)
        slope = mpmath.diff(self.x_of_w, w)
        analytic = self.analytic_slope(w)
        assert abs(slope - analytic) <= mpf(10) ** -50 * abs(analytic), "numerical and analytic dx/dw disagree"
        return p, p * s / analytic

    def analytic_slope(self, w):
        """dx/dw by the chain rule; the check on mpmath's numerical derivative."""
        dz = mpmath.diff(self.unbounded, w)
        z = self.unbounded(w)
        if self.lower is None and self.upper is None:
            outer = mpf(1)
        elif self.upper is None:
            outer = mpmath.exp(z)
        elif self.lower is None:
            outer = mpmath.exp(-z)
        else:
            outer = (self.upper - self.lower) * expit(z) * expit(-z)
        return outer * dz


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-45, max_fixed=45)


def thirty_four(value):
    return mpmath.nstr(value, 34, min_fixed=-45, max_fixed=45)


def exact_decimal_text(number):
    return str(decimal.Decimal(number))


def main():
    binary = decimal_sweep_tool.build_tool()
    draws = decimal_sweep_tool.DrawServer(binary, SEED)
    try:
        out = []
        collapsed = 0
        onBound = 0
        for name, coefficients, boundedness in SETS:
            lower, upper = parse_bounds(boundedness)
            span = (upper - lower) if (lower is not None and upper is not None) else mpf(1)
            kinds = []
            if lower is not None:
                kinds.append("nearLower")
            if upper is not None:
                kinds.append("nearUpper")
            kinds += ["lowerTail", "upperTail"]
            decimal_metalog = Metalog(coefficients, boundedness)
            double_coefficients = ",".join(exact_decimal_text(float(c)) for c in coefficients.split(","))
            double_bounds = boundedness
            if lower is not None or upper is not None:
                kept = boundedness.split(":")
                double_bounds = ":".join([kept[0]] + [exact_decimal_text(float(v)) for v in kept[1:]])
            double_metalog = Metalog(double_coefficients, double_bounds)
            for kind in kinds:
                for decade in DECADES:
                    mantissa = mpf(int(draws.digits(4))) / 1000
                    magnitude = mantissa * mpf(10) ** (-decade)
                    case_id = f"{name}.{kind}.1e-{decade}"
                    for type_name, metalog, text_coefficients, text_bounds in (
                            ("decimal", decimal_metalog, coefficients, boundedness),
                            ("double", double_metalog, double_coefficients, double_bounds)):
                        if kind == "nearLower":
                            x = metalog.lower + magnitude * (metalog.upper - metalog.lower if metalog.upper is not None else 1)
                        elif kind == "nearUpper":
                            x = metalog.upper - magnitude * (metalog.upper - metalog.lower if metalog.lower is not None else 1)
                        else:
                            p = magnitude if kind == "lowerTail" else 1 - magnitude
                            w = mpmath.log(magnitude / (1 - magnitude)) if kind == "lowerTail" else -mpmath.log(magnitude / (1 - magnitude))
                            x = metalog.x_of_w(w)
                        if type_name == "decimal":
                            argument = thirty_four(x)
                            exact = mpf(argument)
                            if any(b is not None and exact == b for b in (metalog.lower, metalog.upper)):
                                # The quantile of a tail probability, rounded to 34 digits, is the bound itself.
                                onBound += 1
                                continue
                        else:
                            as_float = float(x)
                            on_bound = any(b is not None and as_float == float(b) for b in (metalog.lower, metalog.upper))
                            if on_bound or not math.isfinite(as_float):
                                collapsed += 1
                                continue
                            argument = repr(as_float)
                            exact = mpf(decimal.Decimal(as_float))
                        try:
                            cdf, pdf = metalog.cdf_pdf(exact)
                        except AssertionError as error:
                            print("no oracle for", case_id, type_name, error, file=sys.stderr)
                            collapsed += 1
                            continue
                        if type_name == "double" and not (mpf("1e-300") < pdf < mpf("1e300") and cdf > mpf("1e-300")):
                            collapsed += 1
                            continue
                        out.append(dict(type=type_name, set=name, kind=kind, id=case_id, coefficients=text_coefficients,
                                        boundedness=text_bounds, argument=argument, pdf=forty(pdf), cdf=forty(cdf)))
    finally:
        draws.close()
    document = {"reference": "mpmath " + mpmath.__version__ + " at 120 digits, " + Path(__file__).name + ", seed " + str(SEED),
                "doubleCollapsed": collapsed, "decimalOnBound": onBound, "cases": out}
    OUTPUT.write_text(json.dumps(document, indent=1) + "\n")
    print("wrote", OUTPUT, len(out), "cases;", onBound, "decimal arguments rounded onto a bound;", collapsed, "Double cases dropped (argument on the bound, or value outside Double's range)")


if __name__ == "__main__":
    main()
