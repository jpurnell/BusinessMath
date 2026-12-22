#!/usr/bin/env python3
"""Reference values and condition numbers for `DistributionMyerson` near its bounded end, from mpmath at 120 digits.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath> python3 generate_myerson_conditioning.py

Writes Tests/BusinessMathTests/Fixtures/myersonConditioning.json. This script draws **nothing**.

Why it exists. The seeded family sweep reports `DistributionMyerson` cdf and pdf at 23.4 to 23.5 digits near the
bounded end, and DECIMAL_READINESS attributed that to conditioning without an experiment. This is the experiment. For
each case it records the oracle value `F(x)` and `f(x)` at the exact numerals, and the **condition number** of each
with respect to every input the type holds as a 34-digit number: the elasticity `|d ln F / d ln theta|` for `theta` in
`x, low, mode, high, probability`, by a central difference at 120 digits (step 1e-45 relative), summed. A computation that
rounds each input (or an intermediate that is a function of them) to the type's precision `u` carries a relative error
of about `kappa * u`, `u` between 5e-35 and 5e-34 for a 34-digit decimal. The test sets each ceiling from `kappa`.

The cases are the sweep's case 382 (the worst cdf row, 3.8e-24; parameters copied from the sweep) with the argument
placed so `1 + d` (`inner`) is 1.8e-10 (the sweep's own argument, copied as printed), 1e-8, 1e-6, 1e-4, 1e-2 and 0.5; case 407's parameters
at 1e-10 (a second, less skewed shape); and a left-skewed elicitation (`b < 1`, the bound above the mode, where the
cdf tends to one, so only the density is compared), chosen here, at 1e-10. The argument is `bound + inner * scale` rounded to 34 significant digits, as numerals; the oracle is
evaluated at the rounded numeral.

Each case also carries a `double` block (added 2026-12-21 with the two-word `1 + d`): the same five numerals rounded to the
nearest `Double` (Python's `float`, correctly rounded; `repr` round-trips), and the oracle `F` and `f` at those **exact binary
values**, so a `Double` evaluation is compared at the inputs it actually holds. Both carry `standardScore`, the `s = z ln(1 + d)/ln b`
at which the normal cdf and density are taken: once `1 + d` is exact, the error left is the rounding of `s` times the normal
cdf's condition number `|s phi(s)/Phi(s)|`, about `1 + s^2`, and the test sets its ceilings from it.
"""

import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

mp.dps = 120

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "myersonConditioning.json"

NAMES = ("x", "low", "mode", "high", "probability")


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def round34(value):
    return mpmath.nstr(value, 34, min_fixed=-40, max_fixed=40, strip_zeros=False)


def parts(low, mode, high, probability):
    b = (high - mode) / (mode - low)
    z = mp.sqrt(2) * mpmath.erfinv(probability)
    return b, z


def standard_score(x, low, mode, high, probability):
    """`s = z ln(1 + d)/ln b`, the argument of the normal cdf and density."""
    b, z = parts(low, mode, high, probability)
    d = (x - mode) * (b - 1) / (high - mode)
    return z * mp.log(1 + d) / mp.log(b)


def cdf(x, low, mode, high, probability):
    b, z = parts(low, mode, high, probability)
    d = (x - mode) * (b - 1) / (high - mode)
    return mpmath.ncdf(z * mp.log(1 + d) / mp.log(b))


def pdf(x, low, mode, high, probability):
    b, z = parts(low, mode, high, probability)
    d = (x - mode) * (b - 1) / (high - mode)
    standard = z * mp.log(1 + d) / mp.log(b)
    slope = z / mp.log(b) / (1 + d) * (b - 1) / (high - mode)
    return mp.exp(-standard ** 2 / 2) / mp.sqrt(2 * mp.pi) * abs(slope)


def elasticities(function, point):
    """`|d ln f / d ln theta|` for each input, by a central difference."""
    base = function(*point)
    result = []
    for i in range(len(point)):
        h = abs(point[i]) * mpf(10) ** -45
        up, down = list(point), list(point)
        up[i] += h
        down[i] -= h
        derivative = (function(*up) - function(*down)) / (2 * h)
        result.append(abs(derivative * point[i] / base))
    return result


SWEEP_382 = ("-4.149722955542298890313789052447800", "-2.938206020790789726782321716612373",
             "3.659206499089570759784686188984751", "0.5280229215561883874686617580381923")
SWEEP_407 = ("0.802399046320981590834798413793710", "2.650036538396539782802558679643958",
             "8.454731054630598052825568682762202", "0.992")
SWEEP_382_X = "-4.422244629705663527365425073131204"
LEFT_SKEWED = ("1", "5", "6", "0.9")


def double_block(argument, numerals):
    """The case at the nearest `Double` of each numeral, with the oracle at those exact binary values."""
    rounded = [float(t) for t in (argument,) + tuple(numerals)]
    point = tuple(mpf(v) for v in rounded)
    return {"argument": repr(rounded[0]),
            "parameters": dict(zip(("low", "mode", "high", "probability"), (repr(v) for v in rounded[1:]))),
            "cdf": forty(cdf(*point)), "pdf": forty(pdf(*point)), "standardScore": forty(standard_score(*point))}


def main():
    cases = []
    plan = [("sweep case 382", SWEEP_382, ("sweep", "1e-8", "1e-6", "1e-4", "1e-2", "0.5")),
            ("sweep case 407 parameters", SWEEP_407, ("1e-10",)),
            ("chosen: left-skewed, b < 1", LEFT_SKEWED, ("1e-10",))]
    for note, numerals, inners in plan:
        low, mode, high, probability = (mpf(t) for t in numerals)
        b, _ = parts(low, mode, high, probability)
        for inner in inners:
            # inner = 1 + d, d = (x - mode)(b - 1)/(high - mode)
            x = mode + (mpf("1.8282572938523017e-10" if inner == "sweep" else inner) - 1) * (high - mode) / (b - 1)
            text = SWEEP_382_X if inner == "sweep" else round34(x)
            point = (mpf(text), low, mode, high, probability)
            kc, kp = elasticities(cdf, point), elasticities(pdf, point)
            cases.append({
                "note": note, "inner": inner,
                "parameters": dict(zip(("low", "mode", "high", "probability"), numerals)),
                "argument": text, "cdf": forty(cdf(*point)), "pdf": forty(pdf(*point)),
                "kappaCDF": forty(sum(kc)), "kappaPDF": forty(sum(kp)),
                "kappaCDFByInput": {n: mpmath.nstr(v, 6) for n, v in zip(NAMES, kc)},
                "standardScore": forty(standard_score(*point)),
                "double": double_block(text, numerals),
            })
    document = {"reference": f"mpmath {mpmath.__version__} at {mp.dps} digits", "cases": cases}
    OUTPUT.write_text(json.dumps(document, indent=1) + "\n")
    print(f"wrote {len(cases)} cases to {OUTPUT}")


if __name__ == "__main__":
    main()
