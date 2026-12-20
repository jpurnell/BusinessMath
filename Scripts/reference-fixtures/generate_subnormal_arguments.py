#!/usr/bin/env python3
"""Reference values for distribution `pdf` and `cdf` at arguments in and just above the subnormal range (2026-12-19).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 generate_subnormal_arguments.py        # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/subnormalArguments.json. This script draws **nothing**. The arguments are the
two lists below, chosen by a rule you can read: the subnormal `Double`s of 1, 2, 3, 77, 1000 and 2^52 - 1 units of
2^-1074, then the numerals 1e-320, 5e-310, the smallest normal, 2.4e-308, 1e-305 and 1e-300, then 1e100, 1e200, 1e300 and 1.7e308 (near
overflow: where a reciprocal, a square or a continued fraction can overflow while the answer is an ordinary 0 or 1).

Why these arguments. `DistributionChiSquared.cdf` formed `x / 2`, which rounds (ties to even) once `x` has fewer than 53
significant bits; the result, a subnormal, is wrong by a relative error of up to one half, and the cdf by `shape` times
that. Seeded family sweep (seed 20261212), case 301 of region 3: degrees of freedom 0x3fae553d5cfc04f2, x = 77 units,
cdf 2.998637e-10 against 2.999798e-10. Every other family that scales, squares, halves or inverts its argument is
measured at the same points, so that a family that does not lose digits has a row that says so.

Each case has a `precision`. For `double` the parameters and the argument are the exact `Double`s that the numerals read as
(`repr(float)` round-trips), and the oracle is evaluated at those exact values. For `decimal` the oracle is evaluated at
the numerals themselves. A case is kept only where the value and the oracle are both representable as normal numbers in
the type (at least 1e-300 and at most 1e300 in `Double`, 1e-6000 and 1e6000 in `RealDecimal128`, so a relative error is defined) and are `kind` `exact`. A case whose
true value is below 1e-300 is `kind` `underflow`: the type cannot hold it as a normal number, so the test asks only that the
answer be finite, non-negative and below 1e-300 (zero, or a subnormal), never `nan` and never a plausible number. A case above
1e300 is dropped: infinity is the right answer and there is no ratio to measure.

The oracle runs at 800 digits: `1 - (1 + (x / s)^c)^(-k)` at `x` = 1e-300 is a number near 1e-300 formed from a
difference of two numbers near one, and `c` of 3 makes `(x / s)^c` 1e-900.

Each family's formulas are written from its textbook definition (or taken from `generate_decimal_distribution_families.py`),
not from the Swift code under test.
"""

import json
import struct
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_decimal_distribution_families as gen  # noqa: E402

mp.dps = 800

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "subnormalArguments.json"


def subnormal(units):
    return struct.unpack("<d", struct.pack("<Q", units))[0]


DOUBLE_ARGUMENTS = [
    subnormal(1), subnormal(2), subnormal(3), subnormal(77), subnormal(1000), subnormal(2 ** 52 - 1),
    2.2250738585072014e-308, 2.4e-308, 1e-320, 5e-310, 1e-305, 1e-300,
    1e100, 1e200, 1e300, 1.7e308,
]
DECIMAL_ARGUMENTS = ["4e-324", "1.2e-321", "3.804e-322", "1e-320", "5e-310", "2.4e-308", "1e-300", "1e-100"]


def gamma_cdf(shape, x):
    return mp.gammainc(shape, 0, x, regularized=True)


def gamma_family(p):
    k, theta = p
    return (lambda x: x ** (k - 1) * mp.exp(-x / theta) / (mp.gamma(k) * theta ** k),
            lambda x: gamma_cdf(k, x / theta), None)


def exponential(p):
    (lam,) = p
    return (lambda x: lam * mp.exp(-lam * x), lambda x: -mp.expm1(-lam * x), None)


def weibull(p):
    k, lam = p
    return (lambda x: (k / lam) * (x / lam) ** (k - 1) * mp.exp(-((x / lam) ** k)),
            lambda x: -mp.expm1(-((x / lam) ** k)), None)


def rayleigh(p):
    (sigma,) = p
    return (lambda x: x / sigma ** 2 * mp.exp(-x * x / (2 * sigma ** 2)),
            lambda x: -mp.expm1(-x * x / (2 * sigma ** 2)), None)


def log_normal(p):
    m, sd = p
    return (lambda x: mp.npdf((mp.log(x) - m) / sd) / (x * sd), lambda x: mp.ncdf((mp.log(x) - m) / sd), None)


def beta_family(p):
    a, b = p
    return (lambda x: x ** (a - 1) * (1 - x) ** (b - 1) / mp.beta(a, b),
            lambda x: mp.betainc(a, b, 0, x, regularized=True), None)


def kumaraswamy(p):
    a, b, lo, hi = p
    w = hi - lo
    return (lambda x: a * b * ((x - lo) / w) ** (a - 1) * (1 - ((x - lo) / w) ** a) ** (b - 1) / w,
            lambda x: 1 - (1 - ((x - lo) / w) ** a) ** b, None)


def erlang_family(p):
    k, s = p
    return (lambda x: x ** (k - 1) * mp.exp(-x / s) / (s ** k * mp.gamma(k)), lambda x: gamma_cdf(k, x / s), None)


def pearson5_family(p):
    a, b = p
    return (lambda x: b ** a * x ** (-a - 1) * mp.exp(-b / x) / mp.gamma(a), lambda x: mp.gammainc(a, b / x, mp.inf, regularized=True), None)


def pareto2_family(p):
    s, a = p
    return (lambda x: (a / s) * (1 + x / s) ** (-a - 1), lambda x: -mp.expm1(-a * mp.log1p(x / s)), None)


def burr12_family(p):
    loc, s, c, k = p
    return (lambda x: c * k * ((x - loc) / s) ** (c - 1) * (1 + ((x - loc) / s) ** c) ** (-k - 1) / s,
            lambda x: -mp.expm1(-k * mp.log1p(((x - loc) / s) ** c)), None)


def from_gen(name):
    names, _, builder = gen.CONTINUOUS[name]
    return names, builder


# family -> (parameter names, parameter sets as numerals, builder(mpf tuple) -> (pdf, cdf, _)). Names are the Swift labels.
FAMILIES = {
    "ChiSquared": (["degreesOfFreedom"], [("0.01",), ("0.059244077301636625",), ("0.5",), ("1",), ("2",), ("5",)], gen.chi_squared),
    "Gamma": (["shape", "scale"], [("0.01", "1"), ("0.03", "2"), ("0.5", "3"), ("1", "1"), ("2.5", "0.7")], gamma_family),
    "Erlang": (["stages", "scale"], [("1", "1"), ("1", "3"), ("2", "0.7")], erlang_family),
    "Exponential": (["lambda"], [("1",), ("3",), ("0.01",)], exponential),
    "Weibull": (["shape", "scale"], [("0.5", "1"), ("1", "3"), ("2", "1"), ("0.1", "0.7")], weibull),
    "Rayleigh": (["scale"], [("1",), ("3",), ("0.001",)], rayleigh),
    "LogNormal": (["logMean", "logStdDev"], [("0", "1"), ("2", "0.5"), ("-5", "3")], log_normal),
    "Pareto2": (["scale", "shape"], [("2", "3"), ("0.3", "1.7")], pareto2_family),
    "Levy": (["location", "scale"], [("0", "2"), ("0", "0.25")], gen.levy),
    "Pearson5": (["alpha", "beta"], [("3", "2"), ("0.8", "5")], pearson5_family),
    "Pearson6": (["alpha1", "alpha2", "beta"], [("3", "4", "2"), ("0.9", "2.5", "0.3"), ("0.05", "1.5", "1")], gen.pearson6),
    "F": (["df1", "df2"], [("4", "7"), ("1", "2")], gen.f_family),
    "StudentT": (["degreesOfFreedom"], [("5.5",), ("0.05",)], gen.student_t),
    "Burr12": (["location", "scale", "shape1", "shape2"], [("0", "2", "3", "1.5"), ("0", "0.7", "0.4", "4")], burr12_family),
    "Dagum": (["location", "scale", "shape1", "shape2"], [("0", "2", "3", "1.5"), ("0", "0.7", "1.2", "4"), ("0", "0.7", "0.3", "2")], gen.dagum),
    "LogLogistic": (["location", "scale", "shape"], [("0", "2", "3"), ("0", "5", "1.5"), ("0", "5", "0.2")], gen.log_logistic),
    "Frechet": (["location", "scale", "shape"], [("0", "2", "3"), ("0", "0.5", "1.4")], gen.frechet),
    "FatigueLife": (["location", "scale", "shape"], [("0", "2", "0.7"), ("0", "5", "1.8")], gen.fatigue_life),
    "InverseGaussian": (["mu", "lambda"], [("2", "3"), ("0.5", "10")], gen.inverse_gaussian),
    "Beta": (["alpha", "beta"], [("0.5", "2"), ("3", "1.5")], beta_family),
    "Kumaraswamy": (["shape1", "shape2", "min", "max"], [("0.5", "2", "0", "1"), ("2", "3", "0", "4")], kumaraswamy),
}

DECIMAL_FAMILIES = {"ChiSquared", "Gamma", "Erlang", "Exponential", "Weibull", "Rayleigh", "Pareto2", "Burr12", "StudentT"}
"""Families also run in `RealDecimal128`. Decimal has no subnormals, so these must already pass; the rows prove that a fix
that touches the shared incomplete gamma does not harm the type."""

BOUNDED = {"Beta", "Kumaraswamy"}
"""Families whose support ends at 1 or above 1 (the parameter sets here): an argument above 1 is outside the support, not an overflow test."""

INTEGERS = {"stages", "df1", "df2"}
"""Parameters that are counts, not reals: kept as integer numerals so that the Swift side reads them with `Int`."""

RANGE = {"double": (mpf("1e-300"), mpf("1e300")), "decimal": (mpf("1e-6000"), mpf("1e6000"))}
"""The magnitudes at which a value is held as a normal number: `Double` from 1e-300, `RealDecimal128` from 1e-6000."""


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def numeral(value):
    return repr(float(value))


def main():
    cases = []
    for name, (names, sets, builder) in FAMILIES.items():
        for precision in ("double", "decimal"):
            if precision == "decimal" and name not in DECIMAL_FAMILIES:
                continue
            for numerals in sets:
                if precision == "double":
                    shown = tuple(t if n in INTEGERS else numeral(t) for n, t in zip(names, numerals))
                    values = tuple(mpf(float(t)) for t in shown)
                else:
                    shown = numerals
                    values = tuple(mpf(t) for t in numerals)
                pdf, cdf, _ = builder(values)
                arguments = [numeral(a) for a in DOUBLE_ARGUMENTS] if precision == "double" else DECIMAL_ARGUMENTS
                for text in arguments:
                    x = mpf(float(text)) if precision == "double" else mpf(text)
                    if name in BOUNDED and x > 1:
                        continue
                    for function, evaluate in (("pdf", pdf), ("cdf", cdf)):
                        try:
                            value = evaluate(x)
                        except OverflowError:
                            continue  # the value is far below 1e-300 (erfc of a huge argument)
                        low, high = RANGE[precision]
                        if abs(value) > high:
                            continue  # beyond the range of the type: infinity is the right answer and there is no ratio to measure
                        kind = "exact" if abs(value) >= low else "underflow"
                        cases.append({"family": name, "precision": precision, "parameters": dict(zip(names, shown)),
                                      "function": function, "argument": text, "kind": kind, "value": forty(value)})
    document = {"reference": f"mpmath {mpmath.__version__} at {mp.dps} digits, at the exact arguments", "cases": cases}
    OUTPUT.write_text(json.dumps(document, indent=1, sort_keys=True) + "\n")
    print(f"wrote {len(cases)} cases to {OUTPUT}")


if __name__ == "__main__":
    main()
