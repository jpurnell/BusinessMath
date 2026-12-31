#!/usr/bin/env python3
"""The fixtures of the correctly rounded pow (2026-12-31). Computes from mpmath and exact rationals; draws nothing.

    PYTHONPATH=<mpmath> python3 generate_pow_fixtures.py RUN_DIR FUNCTIONS_ROWS_OUT POW_FIXTURE_OUT

RUN_DIR is a directory written by `evidence/2026-12-29_decimal_measure/scripts/stageB_check.sh` (the inputs were drawn
there by SwiftDeterminism or enumerated by `pow_cases.py`; this script only selects among them and computes values):

- FUNCTIONS_ROWS_OUT: JSON rows to insert into `Tests/BusinessMathTests/Fixtures/decimalFunctions.json` (insertion
  only), `pow` and `wholePower`, each value the correctly rounded power: per drawn class the six inputs where the old
  pow was furthest from it, the old pow's worst whole and fractional ties, exact 35-digit powers, and negative bases
  with an odd whole exponent past `Int`.
- POW_FIXTURE_OUT: `Tests/BusinessMathTests/Fixtures/decimalPow.json`, for `DecimalPowerTests`:
  `bounds`: per estimate kind (W, the whole-n powering; G, e^(y ln x)) the 120 estimates closest to their declared
  bound and 80 spread through the rest, each with the exact value scaled by 10^-shift as a 192-bit significand
  (rounded to nearest) and the bound it declared; `exact`: inputs whose correctly rounded result is pinned bit for bit
  (ties, exact powers, the encodings the old pow returned for exact squaring, sign cases).
"""
import csv
import importlib.util
import json
import os
import sys
from fractions import Fraction

import mpmath
from mpmath import mp, mpf

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location(
    "pow_oracle", os.path.join(HERE, "evidence/2026-12-29_decimal_measure/scripts/pow_oracle.py"))
oracle = importlib.util.module_from_spec(spec)
spec.loader.exec_module(oracle)



import decimal

CONTEXT = decimal.Context(prec=34, Emax=6144, Emin=-6143, rounding=decimal.ROUND_HALF_EVEN, clamp=1, traps=[])


def to_decimal(p):
    neg, c, e = p
    return decimal.Decimal((1 if neg else 0, tuple(int(ch) for ch in str(c)), e))


def from_decimal(v):
    sign, digits, exponent = v.as_tuple()
    return (sign == 1, int("".join(str(ch) for ch in digits)), exponent)


def squaring(xp, n):
    """The old repeated squaring at 34 digits, emulated in Python's decimal module (IEEE 754's preferred exponents),
    and whether every step was exact."""
    CONTEXT.clear_flags()
    result = decimal.Decimal(1)
    square = to_decimal(xp)
    remaining = abs(n)
    while remaining > 0:
        if remaining & 1:
            result = CONTEXT.multiply(result, square)
        remaining >>= 1
        if remaining > 0:
            square = CONTEXT.multiply(square, square)
    if n < 0:
        result = CONTEXT.divide(decimal.Decimal(1), result)
    return from_decimal(result), not CONTEXT.flags[decimal.Inexact]


def expected_encoding(xp, yp, cr):
    """The encoding the new pow promises (POW_CORRECTLY_ROUNDED.md, section 6) for the correctly rounded value cr."""
    y = oracle.frac(yp)
    if y == Fraction(1, 2) and not xp[0]:
        CONTEXT.clear_flags()
        return from_decimal(CONTEXT.sqrt(to_decimal(xp)))
    n = whole_int(yp)
    if n is not None:
        value, exact = squaring(xp, n)
        if exact or n in (1, 2, -1):
            assert value == cr or oracle.normal(value) == oracle.normal(cr), (xp, yp, value, cr)
            return value
    neg, c, e = cr
    while c < 10 ** 33 and e > -6176:
        c *= 10
        e -= 1
    return (neg, c, e)


def numeral(p):
    neg, c, e = p
    return f"{'-' if neg else ''}{c}e{e}"


def enc(p):
    neg, c, e = p
    return f"{'-' if neg else '+'}:{c}:{e}"


def read_tsv(path):
    with open(path) as f:
        return [line.rstrip("\n").split("\t") for line in f if line.strip()]


def whole_int(yp):
    y = oracle.frac(yp)
    if y.denominator != 1 or abs(y.numerator) >= 2 ** 63:
        return None
    return int(y.numerator)


def functions_rows(run):
    rows = []
    seen = set()

    def add(xt, yt, function):
        xp, yp = oracle.parse(xt), oracle.parse(yt)
        if isinstance(xp, str) or isinstance(yp, str) or (xt, yt, function) in seen:
            return
        cr = oracle.correctly_rounded(xp, yp)
        if isinstance(cr, str):
            return
        seen.add((xt, yt, function))
        if function == "wholePower":
            n = whole_int(yp)
            if n is None:
                return
            rows.append({"function": "wholePower", "value": numeral(cr), "x": numeral(xp), "y": str(n)})
        else:
            rows.append({"function": "pow", "value": numeral(cr), "x": numeral(xp), "y": numeral(yp)})

    for cls in ("tvmWhole", "tvmReal", "general", "nearOne", "extreme", "wholeAll", "hugeWhole", "fraction",
                "powersTwoTen", "edges", "tieWhole", "tieFraction", "exactWhole35", "exactFraction", "small"):
        source = "cases" if cls in ("powersTwoTen", "edges", "tieWhole", "tieFraction", "exactWhole35",
                                    "exactFraction", "small") else cls
        changes = [r for r in read_tsv(os.path.join(run, f"chk-{source}-changes.tsv"))[1:] if r[0] == cls]
        numeric = []
        for r in changes:
            try:
                numeric.append((float(r[5]), r))
            except ValueError:
                continue
        numeric.sort(key=lambda t: -t[0])
        take = 8 if cls in ("tieWhole", "tieFraction") else 6
        for _, r in numeric[:take]:
            yp = oracle.parse(r[2])
            add(r[1], r[2], "pow")
            if whole_int(yp) is not None:
                add(r[1], r[2], "wholePower")
    return rows


def significand(value):
    """A positive mpf as (exponent, high, middle, low): value ≈ (words / 2^192)·2^exponent, rounded to nearest."""
    with mp.workdps(400):
        e = int(mpmath.floor(mpmath.log(value, 2))) + 1
        if mpf(2) ** (e - 1) > value:
            e -= 1
        if mpf(2) ** e <= value:
            e += 1
        words = int(mpmath.nint(value * mpf(2) ** (192 - e)))
        if words == 2 ** 192:
            words //= 2
            e += 1
    return e, words >> 128, (words >> 64) & (2 ** 64 - 1), words & (2 ** 64 - 1)


def bounds(run):
    rows = []
    for name in sorted(os.listdir(run)):
        if name.startswith("r-estc-") and name.endswith("-rows.tsv"):
            rows.extend(read_tsv(os.path.join(run, name)))
    out = []
    for kind in ("W", "G"):
        mine = [r for r in rows if r[2] == kind]
        mine.sort(key=lambda r: -float(r[6]))
        chosen = mine[:120]
        rest = mine[120:]
        step = max(1, len(rest) // 80)
        chosen += rest[::step][:80]
        for r in chosen:
            xp, yp = oracle.parse(r[0]), oracle.parse(r[1])
            bits, shift = int(r[3]), int(r[4])
            x = abs(oracle.frac(xp))
            y = oracle.frac(yp)
            with mp.workdps(400):
                f = (mpf(x.numerator) / mpf(x.denominator)) ** (mpf(y.numerator) / mpf(y.denominator)) / mpf(10) ** shift
            e, hi, mid, lo = significand(f)
            out.append({"kind": kind, "x": r[0], "y": r[1], "shift": shift, "bits": bits, "exponent": e,
                        "high": str(hi), "middle": str(mid), "low": str(lo), "ratio": float(r[6])})
    return out


def exact_rows(run):
    """Bit-pinned results: ties, exact powers, the old exact-squaring encodings, sign cases."""
    out = []
    cases = read_tsv(os.path.join(run, "cases.txt").replace("cases.txt", "s9-cases.tsv"))
    new_cases = read_tsv(os.path.join(run, "s10-cases.tsv"))
    by_class = {}
    for old, new in zip(cases, new_cases):
        by_class.setdefault(new[0], []).append((old, new))
    picks = {"tieWhole": 24, "tieFraction": 24, "exactWhole35": 12, "exactFraction": 12, "powersTwoTen": 0, "edges": 12}
    for cls, count in picks.items():
        items = by_class.get(cls, [])
        step = max(1, len(items) // max(count, 1))
        for old, new in items[::step][:count]:
            xp, yp = oracle.parse(new[1]), oracle.parse(new[2])
            cr = oracle.correctly_rounded(xp, yp)
            if isinstance(cr, str):
                continue
            out.append({"class": cls, "x": new[1], "y": new[2], "expected": enc(expected_encoding(xp, yp, cr))})
    # The old encodings of exact squaring, which the new pow keeps: whole n with an exact power.
    # Their encodings are IEEE 754's preferred exponents for the products and the quotient (``squaring``); a case is kept
    # only if no step rounded.
    for x, y in (("+:105:-2", "+:2:0"), ("+:150:-2", "+:2:0"), ("+:103:-2", "+:10:0"), ("+:10:0", "-:400:0"),
                 ("+:1:-1", "+:6144:0"), ("+:2:0", "+:100:0"), ("-:3:0", "+:3:0"), ("+:5:0", "-:3:0"),
                 ("+:1000:-3", "+:7:0"), ("+:25:-1", "-:4:0"), ("+:110:-2", "+:20:0")):
        xp, yp = oracle.parse(x), oracle.parse(y)
        value, exact = squaring(xp, whole_int(yp))
        if not exact:
            continue
        assert oracle.frac(value) == oracle.frac(xp) ** whole_int(yp)
        out.append({"class": "exactSquaring", "x": x, "y": y, "expected": enc(value)})
    # Negative bases with an odd whole exponent past Int: the result is negative.
    for x, y in (("-:1000000000000000000001:-21", "+:100000000000000000001:0"),
                 ("-:9999999999999999999999:-22", "+:12345678901234567890123:0"),
                 ("-:1000000000000000000001:-21", "+:100000000000000000002:0")):
        xp, yp = oracle.parse(x), oracle.parse(y)
        cr = oracle.correctly_rounded(xp, yp)
        out.append({"class": "hugeWholeSign", "x": x, "y": y, "expected": enc(expected_encoding(xp, yp, cr))})
    return out


def main(run, functions_out, pow_out):
    rows = functions_rows(run)
    with open(functions_out, "w") as f:
        json.dump(rows, f, indent=1, sort_keys=True)
    fixture = {"reference": "mpmath " + mpmath.__version__ + " at 400 digits and exact rationals "
                            "(Scripts/reference-fixtures/generate_pow_fixtures.py)",
               "bounds": bounds(run), "exact": exact_rows(run)}
    with open(pow_out, "w") as f:
        json.dump(fixture, f, indent=1, sort_keys=True)
    print(f"{len(rows)} function rows ({sum(1 for r in rows if r['function'] == 'pow')} pow, "
          f"{sum(1 for r in rows if r['function'] == 'wholePower')} wholePower); "
          f"{len(fixture['bounds'])} bound rows; {len(fixture['exact'])} exact rows")


def review_rows(run, adversarial):
    """Rows added after the review of 2026-12-31, for insertion into decimalPow.json: the subnormal ties and exact
    subnormal powers enumerated by pow_cases.py, and bound rows from the adversarial SwiftDeterminism draws (every G
    estimate at or above 0.5 of its declared bound, up to 80, and the 30 W estimates closest to theirs), plus the
    review's worst G point, an input it published."""
    exact = []
    new_cases = read_tsv(os.path.join(run, "s11-cases.tsv"))
    picks = {"subnormalTieWhole": 40, "subnormalTieFraction": 30, "subnormalTieReciprocal": 17, "subnormalExact": 18}
    by_class = {}
    for row in new_cases:
        by_class.setdefault(row[0], []).append(row)
    for cls, count in picks.items():
        items = by_class.get(cls, [])
        step = max(1, len(items) // count)
        for row in items[::step][:count]:
            xp, yp = oracle.parse(row[1]), oracle.parse(row[2])
            cr = oracle.correctly_rounded(xp, yp)
            if isinstance(cr, str):
                if cr in ("zero+", "zero-"):
                    exact.append({"class": cls, "x": row[1], "y": row[2],
                                  "expected": ("-" if cr == "zero-" else "+") + ":0:-6176"})
                continue
            exact.append({"class": cls, "x": row[1], "y": row[2], "expected": enc(expected_encoding(xp, yp, cr))})
    rows = []
    for name in sorted(os.listdir(adversarial)):
        if name.startswith("r-estc-") and name.endswith("-rows.tsv"):
            rows.extend(read_tsv(os.path.join(adversarial, name)))
    chosen = []
    g = sorted((r for r in rows if r[2] == "G"), key=lambda r: -float(r[6]))
    chosen += [r for r in g if float(r[6]) >= 0.5][:80]
    w = sorted((r for r in rows if r[2] == "W"), key=lambda r: -float(r[6]))
    chosen += w[:30]
    bounds = []
    for r in chosen:
        xp, yp = oracle.parse(r[0]), oracle.parse(r[1])
        bits, shift = int(r[3]), int(r[4])
        x = abs(oracle.frac(xp))
        y = oracle.frac(yp)
        with mp.workdps(400):
            f = (mpf(x.numerator) / mpf(x.denominator)) ** (mpf(y.numerator) / mpf(y.denominator)) / mpf(10) ** shift
        e, hi, mid, lo = significand(f)
        bounds.append({"kind": r[2], "x": r[0], "y": r[1], "shift": shift, "bits": bits, "exponent": e,
                       "high": str(hi), "middle": str(mid), "low": str(lo), "ratio": float(r[6])})
    return exact, bounds


def trap_rows():
    """Inputs that trapped before 2026-12-31 (a coefficient 2^k, 56 <= k <= 112, to a whole n <= -2), with their correctly
    rounded results: the re-review's two examples and a grid over k, n and the exponent. Enumerated; nothing drawn."""
    out = []
    cases = [("+:72057594037927936:0", "-:2:0"), ("+:5192296858534827628530496329220096:-33", "-:2:0")]
    for k in (56, 57, 60, 64, 80, 100, 111, 112):
        for n in (2, 3, 7, 29):
            for e in (0, -20, 100, -2000):
                cases.append((f"+:{2 ** k}:{e}", f"-:{n}:0"))
        cases.append((f"-:{2 ** k}:0", "-:3:0"))
    for x, y in cases:
        xp, yp = oracle.parse(x), oracle.parse(y)
        cr = oracle.correctly_rounded(xp, yp)
        if isinstance(cr, str):
            if cr in ("zero+", "zero-"):
                out.append({"class": "reciprocalNoTrap", "x": x, "y": y, "expected": ("-" if cr == "zero-" else "+") + ":0:-6176"})
            continue
        out.append({"class": "reciprocalNoTrap", "x": x, "y": y, "expected": enc(expected_encoding(xp, yp, cr))})
    return out


def special_rows():
    """The special cases of pow (x or y zero, infinite or NaN; and x = ±1 with y infinite or NaN) with IEEE 754's result
    (§9.2.1, as C's pow and libm give it), from pow_oracle.ieee_special: written from the standard's text, sharing no
    code with the library. Enumerated. A whole y in Int range is also run through pow(x, n) by the test."""
    xs = ["+:0:0", "-:0:0", "+:0:-5", "-:0:7", "inf", "-inf", "nan", "+:1:0", "-:1:0", "+:1000:-3", "-:100:-2",
          "+:5:-1", "-:5:-1", "+:2:0", "-:2:0", "+:3:6111", "-:7:-6176"]
    ys = ["+:0:0", "-:0:0", "+:0:3", "+:1:0", "-:1:0", "+:2:0", "-:2:0", "+:3:0", "-:3:0", "+:5:-1", "-:5:-1",
          "+:25:-1", "-:25:-1", "inf", "-inf", "nan", "+:1234567890123456789012345678901233:0",
          "-:1234567890123456789012345678901233:0", "+:1234567890123456789012345678901234:0",
          "-:1234567890123456789012345678901234:0", "+:9223372036854775807:0", "-:9223372036854775808:0",
          "+:12345678901234567890123:2", "+:7:4"]
    out = []
    for x in xs:
        for y in ys:
            xp, yp = oracle.parse(x), oracle.parse(y)
            special = isinstance(xp, str) or isinstance(yp, str) or xp[1] == 0 or yp[1] == 0
            one = not isinstance(xp, str) and xp[1] != 0 and abs(oracle.frac(xp)) == 1
            if not special and not one:
                continue
            if one and not special:
                continue  # ±1 with a finite nonzero y is an ordinary case, correctly rounded elsewhere
            out.append({"x": x, "y": y, "expected": oracle.ieee_special(xp, yp)})
    return out


if __name__ == "__main__":
    if sys.argv[1] == "specials":
        rows = special_rows()
        with open(sys.argv[2], "w") as f:
            json.dump({"reference": "IEEE 754-2019 9.2.1 pow, from pow_oracle.ieee_special "
                                    "(Scripts/reference-fixtures/generate_pow_fixtures.py specials)",
                       "cases": rows}, f, indent=1, sort_keys=True)
        print(f"{len(rows)} special rows")
    elif sys.argv[1] == "traps":
        with open(sys.argv[2], "w") as f:
            json.dump(trap_rows(), f, indent=1, sort_keys=True)
        print("trap rows written")
    elif sys.argv[1] == "review":
        exact, bounds = review_rows(sys.argv[2], sys.argv[3])
        with open(sys.argv[4], "w") as f:
            json.dump({"exact": exact, "bounds": bounds}, f, indent=1, sort_keys=True)
        print(f"{len(exact)} exact rows, {len(bounds)} bound rows")
    else:
        main(sys.argv[1], sys.argv[2], sys.argv[3])
