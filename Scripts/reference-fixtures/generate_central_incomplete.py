#!/usr/bin/env python3
"""Reference values for the central incomplete gamma (P and Q) and incomplete beta across shapes from 5/16 to 20,000 (2026-12-24).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath> python3 generate_central_incomplete.py            # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/centralIncomplete.json. This script draws **nothing**: every argument is chosen below and is
a decimal numeral that is exactly a `Double` (shapes are multiples of 1/16, gamma arguments multiples of 1/16 or powers of two, beta
arguments multiples of 2^-12 or `2^-k` and `1 - 2^-k`), so one value serves `Double` and `RealDecimal128`.

The oracles, at 100 digits and again at 70 (the two must agree to 45 significant digits): for the incomplete gamma, the series
`P = x^a e^-x / Γ(a) Σ x^n / (a … (a + n))` below `a + 1` and Legendre's continued fraction for `Q` above it, summed here in
mpmath's arithmetic and checked against `mpmath.gammainc` at every shape up to 1,500.25 (its own series gives up at 20,000); for the
incomplete beta, `mpmath.betainc(a, b, 0, x, regularized=True)`. Each case is
`function` (`gammaP`, `gammaQ`, `betaI`), `arguments` (`[a, x]` or `[a, b, x]`) and `value` to 40 digits; a value under 1e-290
carries `"belowDouble": true` and is compared in `RealDecimal128` only.

Why: `regularizedLowerIncompleteGamma` and `regularizedIncompleteBeta` formed their prefactors `x^a e^-x / Γ(a)` and
`x^a (1-x)^b / B(a, b)` as `exp` of a sum of logarithms below the saddle-point threshold of the type (shapes under 32 in `Double`,
under about 1,200 in `RealDecimal128`), numbers of size `a ln a`, and as `exp` of a one-word deviance above it. Measured
2026-12-23 at the window ends of two non-central cases: 1,418 units in the last place of `RealDecimal128` at `P(693.5, 692.01…)`
and 2,669 at `I_x(400.5, 1.5)`, `x` = 529/532.
"""

import hashlib
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "Tests" / "BusinessMathTests" / "Fixtures" / "centralIncomplete.json"

GAMMA_SHAPES = ["0.3125", "0.5", "1", "2.75", "3", "5", "12.5", "31.5", "37.25", "100", "320.5", "693.5", "1157", "1500.25",
                "5000", "20000"]
GAMMA_ZS = [-12, -8, -4, -1, 0, 1, 4, 8, 16, 40]
GAMMA_SMALL = ["0.0000152587890625", "0.015625", "0.25"]  # 2^-16, 2^-6, 2^-2
GAMMA_RATIOS = ["0.03125", "0.5", "2", "12", "30"]  # x as a multiple of the shape: both sides of where a deviance's series applies

BETA_SHAPES = ["0.5", "1.5", "2.75", "5", "12.5", "37.25", "150", "400.5", "1500"]
BETA_ZS = [-12, -6, -2, 0, 2, 6, 12]
BETA_ENDS = ["0.000000059604644775390625", "0.000244140625", "0.999755859375", "0.999999940395355224609375"]  # 2^-24, 2^-12, 1 - those


def exact(value, scale):
    """`value` rounded to a multiple of `1/scale`, as a numeral that is exactly a Double."""
    mp.dps = 60
    count = int(mpmath.nint(mpf(value) * scale))
    return count, mpmath.nstr(mpf(count) / scale, 40, strip_zeros=True).rstrip(".").removesuffix(".0")


def gamma_arguments():
    out = []
    for shape in GAMMA_SHAPES:
        mp.dps = 60
        a = mpf(shape)
        seen = set()
        candidates = [a + z * mpmath.sqrt(a) for z in GAMMA_ZS] + [a * mpf(r) for r in GAMMA_RATIOS]
        for x in candidates:
            if x * 16 < 1:
                continue
            count, text = exact(x, 16)
            if count not in seen:
                seen.add(count)
                out.append([shape, text])
        for text in GAMMA_SMALL:
            out.append([shape, text])
    return out


def beta_arguments():
    out = []
    for a_text in BETA_SHAPES:
        for b_text in BETA_SHAPES:
            mp.dps = 60
            a, b = mpf(a_text), mpf(b_text)
            mean = a / (a + b)
            sd = mpmath.sqrt(a * b / ((a + b) ** 2 * (a + b + 1)))
            seen = set()
            for z in BETA_ZS:
                x = mean + z * sd
                count, text = exact(x, 4096)
                if 0 < count < 4096 and count not in seen:
                    seen.add(count)
                    out.append([a_text, b_text, text])
            for text in BETA_ENDS:
                out.append([a_text, b_text, text])
    return out


def gamma_prefactor(a, x):
    """`x^a e^-x / Γ(a)` at the working precision."""
    return mpmath.exp(a * mpmath.log(x) - x - mpmath.loggamma(a))


def lower_by_series(a, x):
    """P(a, x) = x^a e^-x / Γ(a) · Σ x^n / (a (a+1) … (a+n)), every term positive; for x < a + 1."""
    term = 1 / a
    total = term
    n = 0
    floor = mpf(10) ** -(mp.dps + 5)
    while True:
        n += 1
        term *= x / (a + n)
        total += term
        # Past n = x - a the terms fall at least geometrically by x / (a + n).
        if a + n > x and term / (1 - x / (a + n + 1)) < floor * total:
            return gamma_prefactor(a, x) * total


def upper_by_fraction(a, x):
    """Q(a, x) by Legendre's continued fraction (modified Lentz), for x >= a + 1."""
    tiny = mpf(10) ** -(2 * mp.dps)
    b = x + 1 - a
    c = 1 / tiny
    d = 1 / b
    h = d
    i = 0
    floor = mpf(10) ** -(mp.dps + 5)
    while True:
        i += 1
        numerator = -i * (i - a)
        b += 2
        d = numerator * d + b
        if d == 0:
            d = tiny
        c = b + numerator / c
        if c == 0:
            c = tiny
        d = 1 / d
        delta = d * c
        h *= delta
        if abs(delta - 1) < floor:
            return gamma_prefactor(a, x) * h


def evaluate(function, arguments, digits):
    """The value at `digits` digits. The incomplete gamma is the series below `a + 1` and the continued fraction above (mpmath's own
    `gammainc` gives up at a shape of 20,000); `main` checks both against `gammainc` at shapes up to 1,500.25."""
    mp.dps = digits
    values = [mpf(text) for text in arguments]
    if function == "betaI":
        return mpmath.betainc(values[0], values[1], 0, values[2], regularized=True)
    a, x = values
    if x < a + 1:
        lower = lower_by_series(a, x)
        return lower if function == "gammaP" else 1 - lower
    upper = upper_by_fraction(a, x)
    return upper if function == "gammaQ" else 1 - upper


def library_value(function, arguments, digits):
    """mpmath's own incomplete gamma, for the cross-check."""
    mp.dps = digits
    a, x = [mpf(text) for text in arguments]
    if function == "gammaP":
        return mpmath.gammainc(a, 0, x, regularized=True)
    return mpmath.gammainc(a, x, mpmath.inf, regularized=True)


def main():
    todo = [("gammaP", a) for a in gamma_arguments()] + [("gammaQ", a) for a in gamma_arguments()]
    todo += [("betaI", a) for a in beta_arguments()]
    cases = []
    skipped = 0
    for function, arguments in todo:
        for text in arguments:
            if float(text) != float(mpf(text)) or mpf(float(text)) != mpf(text):
                raise SystemExit(f"{text} is not exactly a Double")
        fine = evaluate(function, arguments, 100)
        coarse = evaluate(function, arguments, 70)
        mp.dps = 100
        if fine == 0 or fine < mpf("1e-6000"):
            skipped += 1
            continue
        if abs(fine - coarse) > mpf(10) ** -45 * abs(fine):
            raise SystemExit(f"{function} {arguments}: 100 and 70 digits disagree by {mpmath.nstr(abs(fine - coarse) / abs(fine), 3)}")
        if function != "betaI" and mpf(arguments[0]) <= 1501:
            theirs = library_value(function, arguments, 100)
            mp.dps = 100
            if abs(fine - theirs) > mpf(10) ** -45 * abs(fine):
                raise SystemExit(f"{function} {arguments}: differs from mpmath.gammainc by {mpmath.nstr(abs(fine - theirs) / abs(fine), 3)}")
        entry = {"function": function, "arguments": arguments, "value": mpmath.nstr(fine, 40, min_fixed=-20, max_fixed=40)}
        if fine < mpf("1e-290"):
            entry["belowDouble"] = True
        cases.append(entry)
        print(function, arguments, entry["value"], flush=True)
    payload = {
        "reference": f"mpmath {mpmath.__version__}: the incomplete gamma's series and continued fraction (checked against gammainc "
                     "to a shape of 1,500.25) and betainc, at 100 digits, checked at 70; arguments chosen, each exactly a Double, "
                     "nothing drawn",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases ({skipped} under 1e-6000 left out), sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
