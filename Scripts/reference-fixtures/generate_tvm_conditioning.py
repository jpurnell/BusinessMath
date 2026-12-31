#!/usr/bin/env python3
"""Reference values and proven error bounds for the time-value functions whose formulas cancelled.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    PATH="$HOME/.swiftly/bin:$PATH" .venv/bin/python generate_tvm_conditioning.py [--binary PATH] [--measure OUT.tsv]

Writes Tests/BusinessMathTests/Fixtures/tvmConditioning.json. With `--measure`, also writes every drawn
case (not only the fixture's share) as a TSV of inputs for the measurement harness in
`evidence/2026-12-31_tvm_conditioning/`.

## What it holds

Each case is a function, its arguments as decimal numerals (and whole numbers), an input class, and,
for each of `RealDecimal128` ("decimal") and `Double` ("binary"):

- `value`: the exact value of the function at those inputs, from mpmath at 120 digits, to 40
  significant digits. For `Double` the inputs are the `Double`s nearest the numerals (Python's `float`
  and Swift's `Double(String)` both round to nearest), taken exactly, so the reference is the exact
  value at the inputs the `Double` code actually receives; nothing in it is input rounding.
- `bound`: the largest error the stable formulas can make there, `K·u·scale`, from the derivation in
  `evidence/2026-12-31_tvm_conditioning/README.md` ("Error bounds"). `u` is the unit roundoff, 2^-53 or
  5e-34. `scale` is the size of the terms the formula adds, computed here exactly, so a case whose
  answer is small only because large terms cancel (a payment near zero, a balloon nearly equal to the
  grown principal) is allowed the error that cancellation inherently brings and no more. Half a unit in
  the last place of the reference is added, because the test reads the reference into the type.

The bound is not a tolerance chosen to pass: it is computed from the elementary functions' documented
bounds (one unit in the last place for `Double`'s `log1p`, `expm1`, `log` and `pow`; for
`RealDecimal128`, `log1p` 1 unit, `expm1` and `log` 0.5, `pow` 5 units, the measured figure in the
2026-12-31 stress test rather than the documented 2) and the count of roundings in each formula.

## Where the arguments come from

This script draws nothing. Every random choice is a request to `decimal-sweep draws SEED`, which draws
from SwiftDeterminism's `Xoshiro256StarStar` by the rules in `Sources/DecimalSweep/SweepDraws.swift`.
The cases from the 2026-12-31 stress test (`evidence/2026-12-31_tvm_conditioning/inputs/stress-tvm.tsv`,
drawn by its own harness from seed 20261231) are taken by position, every `STRESS_STRIDE`-th one.

A payment for `numberOfPeriods` and `annuityResidual` is the exact payment of a drawn loan rounded to
twelve significant digits here; that is a computation, not a draw.
"""

import argparse
import hashlib
import json
import math
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import decimal_sweep_tool  # noqa: E402

mp.dps = 120

SEED = 20261231
HERE = Path(__file__).resolve().parent
OUTPUT = HERE.parents[1] / "Tests" / "BusinessMathTests" / "Fixtures" / "tvmConditioning.json"
EVIDENCE = HERE / "evidence" / "2026-12-31_tvm_conditioning"
STRESS_INPUTS = EVIDENCE / "inputs" / "stress-tvm.tsv"
STRESS_STRIDE = 100

TERMS = [1, 2, 12, 24, 36, 60, 120, 180, 240, 360, 480, 1200]

# Unit roundoff and the elementary functions' bounds, in units of u (one ulp is at most 2u).
TYPES = {
    "binary": {"u": mpf(2) ** -53, "log1p": 2, "expm1": 2, "log": 2, "pow": 2},
    "decimal": {"u": mpf(5) * mpf(10) ** -34, "log1p": 2, "expm1": 1, "log": 1, "pow": 10},
}


def derived(t):
    """The primitives' bounds, in units of u, for one type (README, "Error bounds")."""
    c = dict(TYPES[t])
    x = c["log1p"] + 1                      # x = m·log1p(r)
    c["P"] = c["pow"] + 2                    # power(m), with its correction
    # (1+r)^m − 1 with the power in (1/2, 1]: expm1 of a non-positive argument; from 1/2 down: power − 1.
    c["E-"] = max(x + c["expm1"], c["P"] + 1)
    small = 1.39 * x + c["expm1"]            # expm1 on (0, ln 2)
    big = 2 * c["P"] + 1                     # power − 1 from 2 up
    c["E+"] = max(small, big)
    c["E"] = max(c["E-"], c["E+"])
    c["D"] = c["E-"]                         # 1 − (1+r)^−m, r > 0
    return c


C = {t: derived(t) for t in TYPES}


# ---------------------------------------------------------------- numerals and inputs

def numeral(mantissa, exponent):
    return f"{mantissa}E{exponent}"


def as_input(text, kind):
    """The exact value a type receives for a numeral."""
    if kind == "decimal":
        return mpf(text)
    return mpf(float(text))


def ulp(v, kind):
    v = abs(v)
    if v == 0:
        return mpf(0)
    if kind == "decimal":
        return mpf(10) ** (int(mpmath.floor(mpmath.log10(v))) - 33)
    _, e = mpmath.frexp(v)
    return mpf(2) ** (e - 53)


def fits(v, kind):
    if kind == "decimal":
        return v == 0 or mpf("1e-6000") < abs(v) < mpf("1e6000")
    return v == 0 or mpf(2) ** -1000 < abs(v) < mpf(2) ** 1020


def forty(v):
    return mpmath.nstr(v, 40, min_fixed=-30, max_fixed=40) if v != 0 else "0"


def up(v):
    """A bound rounded up, so that reading it into the type cannot make it smaller than derived."""
    return mpmath.nstr(v * (1 + mpf("1e-6")), 12) if v != 0 else "0"


def log2ceil(n):
    return max(0, math.ceil(math.log2(n))) if n > 1 else 0


# ---------------------------------------------------------------- the exact functions

def g(r, m):
    return (1 + r) ** m


def payment(pv, r, n, fv, due):
    if r == 0:
        return (pv - fv) / n
    gn = g(r, n)
    p = r * (pv * gn - fv) / (gn - 1)
    return p / (1 + r) if due else p


def payment_scale(pv, r, n, fv, due):
    gn = g(r, n)
    s = abs(r) * (abs(pv * gn) + abs(fv)) / abs(gn - 1)
    return s / (1 + r) if due else s


def balance_terms(pv, r, n, fv, j):
    """B_j = [pv(g_n − g_j) + fv(g_j − 1)]/(g_n − 1), as its two terms."""
    gn, gj = g(r, n), g(r, j)
    return pv * (gn - gj) / (gn - 1), fv * (gj - 1) / (gn - 1)


def interest(pv, r, n, fv, due, k):
    if due and k == 1:
        return mpf(0), mpf(0)
    if k == 1:
        return pv * r, abs(pv * r)
    a, b = balance_terms(pv, r, n, fv, k - 1)
    value, scale = r * (a + b), abs(r) * (abs(a) + abs(b))
    if due:
        return value / (1 + r), scale / (1 + r)
    return value, scale


def principal(pv, r, n, fv, due, k):
    if due and k == 1:
        return payment(pv, r, n, fv, True)
    p = r * (pv - fv) * g(r, k - 1) / (g(r, n) - 1)
    return p / (1 + r) if due else p


def mirr_value(flows, fr, rr):
    n = len(flows) - 1
    neg = mpmath.fsum(c / (1 + fr) ** t for t, c in enumerate(flows) if c < 0)
    pos = mpmath.fsum(c * (1 + rr) ** (n - t) for t, c in enumerate(flows) if c > 0)
    return (pos / -neg) ** (mpf(1) / n) - 1


def residual(r, n, pmt, pv, fv, due):
    gn = g(r, n)
    adj = 1 + r if due else mpf(1)
    legs = [pv * gn, pmt * adj * (gn - 1) / r, fv]
    return mpmath.fsum(legs), mpmath.fsum(abs(x) for x in legs)


# ---------------------------------------------------------------- the bounds

def bound(function, a, value, kind):
    """K·u·scale for one case and type; None when the case is outside the bounded domain."""
    c, u = C[kind], C[kind]["u"]
    if function == "payment":
        k = c["P"] + 1 + 1 + 1 + c["D"] + 1 + (2 if a["due"] else 0)
        if a["r"] < 0:
            k = c["P"] + 1 + 1 + 1 + c["E-"] + 1 + (2 if a["due"] else 0)
        return k * u * payment_scale(a["pv"], a["r"], a["n"], a["fv"], a["due"])
    if function == "interestPayment":
        _, scale = interest(a["pv"], a["r"], a["n"], a["fv"], a["due"], a["k"])
        k = (c["P"] + c["E-"] + 2) + 1 + (c["E-"] + 1) + 1 + (2 if a["due"] else 0)
        return k * u * scale
    if function == "principalPayment":
        if a["due"] and a["k"] == 1:
            return bound("payment", a, value, kind)
        k = 1 + 1 + (c["P"] + 1) + (c["E-"] + 1) + (2 if a["due"] else 0)
        return k * u * abs(value)
    if function in ("cumulativeInterest", "cumulativePrincipal"):
        # Each term's own bound, plus pairwise summation: ceil(log2 N) roundings on the computed terms.
        terms = mpf(0)
        sizes = mpf(0)
        count = a["e"] - a["s"] + 1
        for k in range(a["s"], a["e"] + 1):
            b = dict(a, k=k)
            if function == "cumulativeInterest":
                v, _ = interest(b["pv"], b["r"], b["n"], b["fv"], b["due"], k)
                each = bound("interestPayment", b, v, kind)
            else:
                v = principal(b["pv"], b["r"], b["n"], b["fv"], b["due"], k)
                each = bound("principalPayment", b, v, kind)
            terms += each
            sizes += abs(v) + each
        return terms + u * (log2ceil(count) + 1) * sizes
    if function in ("futureValueAnnuity", "presentValueAnnuity"):
        k = c["E"] + 2 + (2 if a["due"] else 0)
        return k * u * abs(value)
    if function == "mirr":
        flows = a["flows"]
        n = len(flows) - 1
        npos = sum(1 for x in flows if x > 0)
        nneg = sum(1 for x in flows if x < 0)
        # Each term (P + 1); pairwise sums (log2 count); the ratio (1); then x^(1/n) − 1.
        ratio = (c["P"] + 1) * 2 + log2ceil(npos) + log2ceil(nneg) + 1
        one = 1 + value
        z = abs(mpmath.log(one))
        inside = mpf(1) / 2 < one < 2
        own = (1.39 * (c["log"] + 1) + c["expm1"]) * abs(value) if inside else (z + c["pow"]) * one + abs(value)
        return u * (ratio * one / n + own)
    if function in ("equivalentRate", "cagr"):
        n = a["periods"]
        one = 1 + value
        z = abs(mpmath.log(one))
        if n == 1:
            own = abs(value)
        elif mpf(1) / 2 < one < 2:
            own = (1.39 * (c["log"] + 1) + c["expm1"]) * abs(value)
        else:
            own = (z + c["pow"]) * one + abs(value)
        return u * (one / n + own)
    if function == "nominalRate":
        kk = a["periodsPerYear"]
        x = abs(mpmath.log(1 + a["rate"]) / kk)
        small = 1.39 * (c["log1p"] + 2) + c["expm1"]
        big = 2 * (c["P"] + x) + 1
        return (max(small, big, c["E-"] + 1) + 1) * u * abs(value)
    if function == "effectiveRate":
        kk = a["periodsPerYear"]
        per = a["rate"] / kk
        grown = (1 + per) ** kk
        kappa = abs(kk * per * grown / (1 + per) / (grown - 1))
        return (kappa + c["E"] + 1) * u * abs(value)
    if function == "periodsToGrow":
        ratio = a["fv"] / a["pv"]
        return u * abs(value) * (1 / abs(mpmath.log(ratio)) + c["log"] + c["log1p"] + 1)
    if function == "numberOfPeriods":
        r, pmt, pv, fv = a["r"], a["pmt"], a["pv"], a["fv"]
        adj = 1 + r if a["due"] else mpf(1)
        kv = pmt * adj / r
        kappa = abs(kv) / abs(pv + kv)
        q = -(pv + fv) / (pv + kv)
        if (3 * kappa + 3) * u >= 1:
            # The rounding of pmt/r alone can move pv + pmt/r through zero: the type cannot tell whether
            # a term exists, and the function may rightly throw. Not a case with an answer to check.
            return None
        phi = abs(q / ((1 + q) * mpmath.log1p(q)))
        return u * abs(value) * (phi * (3 * kappa + 3) + 2 * c["log1p"] + 1)
    if function == "annuityResidual":
        _, scale = residual(a["r"], a["n"], a["pmt"], a["pv"], a["fv"], a["due"])
        k = max(c["P"] + 1, c["E"] + 4) + 2
        return k * u * scale
    raise ValueError(function)


# ---------------------------------------------------------------- the bounds, second derivation (2026-12-31, review)
#
# Used only for the classes in NEW_CLASSES, so every case of the first fixture keeps its entry byte for byte
# (insertion-only). Each of these is at most the first derivation's bound wherever both apply.

NEW_CLASSES = {"bullet", "bulletTinyRate", "bulletNegativeRate", "nperNegativeRate", "nperNegativeTerm",
               "nperExtreme", "wholeLife", "earlyBalance"}

# The code chooses between two exact forms by Double's weights (Compounding.swift); the bound is the chosen
# form's, or, where the choice is within TIE of the other, the larger of the two.
TIE = mpf("1e-6")


def chosen(cost_first, cost_second, bound_first, bound_second):
    if abs(cost_first - cost_second) <= TIE * max(cost_first, cost_second):
        return max(bound_first, bound_second)
    return bound_second if cost_second < cost_first else bound_first


def payment_bound2(pv, r, n, fv, due, kind):
    c, u = C[kind], C[kind]["u"]
    kp = c["P"] + c["E-"] + 4
    if r > 0:
        d = g(r, -n)
        big = 1 - d
        size = abs(pv) + abs(fv) * d
        net_value = abs(pv - fv * d)
        tail = abs(pv - fv) * d / big
    else:
        gn = g(r, n)
        big = abs(gn - 1)
        size = abs(pv) * gn + abs(fv)
        net_value = abs(pv * gn - fv)
        tail = abs(pv - fv) / big
    s1 = size / big
    b1 = kp * s1
    b2 = 2 * abs(pv) + (kp + 1) * tail
    # The code takes F2 only where F1's numerator cancels (size > 2·|numerator|) and F2's weighted bound is
    # smaller; near either boundary the larger bound is used.
    cost1, cost2 = 13 * s1, 2 * abs(pv) + 14 * tail
    if abs(size - 2 * net_value) <= TIE * size:
        b = abs(r) * u * max(b1, b2)
    elif size > 2 * net_value:
        b = abs(r) * u * chosen(cost1, cost2, b1, b2)
    else:
        b = abs(r) * u * b1
    if due:
        value = payment(pv, r, n, fv, True)
        return b / abs(1 + r) + 2 * u * abs(value)
    return b


def interest_bound2(pv, r, n, fv, due, k, kind):
    c, u = C[kind], C[kind]["u"]
    if due and k == 1:
        return mpf(0)
    if k == 1:
        return u * abs(pv * r)
    j = k - 1
    m = n - j
    if r > 0:
        dm = g(r, -m)
        s1 = (abs(pv) * (1 - dm) + abs(fv) * dm * (1 - g(r, -j))) / (1 - g(r, -n))
    else:
        s1 = (abs(pv) * g(r, j) * abs(g(r, m) - 1) + abs(fv) * abs(g(r, j) - 1)) / abs(g(r, n) - 1)
    x = (g(r, j) - 1) / (g(r, n) - 1)
    kb = c["P"] + 2 * c["E-"] + 4
    b1 = kb * s1
    b2 = abs(pv) + (kb + 1) * abs(pv - fv) * x
    a1, a2 = balance_terms(pv, r, n, fv, j)
    balance = a1 + a2
    b = abs(r) * (u * chosen(18 * s1, abs(pv) + 19 * abs(pv - fv) * x, b1, b2) + u * abs(balance))
    if due:
        return b / abs(1 + r) + 2 * u * abs(r * balance / (1 + r))
    return b


def nper_bound2(a, value, kind):
    c, u = C[kind], C[kind]["u"]
    r, pmt, pv, fv = a["r"], a["pmt"], a["pv"], a["fv"]
    adj = 1 + r if a["due"] else mpf(1)
    kv = pmt * adj / r
    limit = mpf(2) ** 1024 if kind == "binary" else mpf(10) ** 6145
    if abs(kv) >= limit:
        # pmt/r overflows: the linear term, returned only within a quarter ulp of the exact term.
        return 3 * u * abs(value)
    k1 = abs(kv) / abs(pv + kv)
    k2 = (abs(kv) + abs(fv)) / abs(kv - fv)
    if (3 * k1 + 3 * k2 + 3) * u >= 1:
        return None
    growth = (kv - fv) / (pv + kv)
    tail = 2 * c["log1p"] + 1
    log_branch = u * abs(value) * ((3 * k1 + 3 * k2 + 3) / abs(mpmath.log(growth)) + tail)
    q = growth - 1
    phi = abs(q / ((1 + q) * mpmath.log1p(q))) if q != 0 else mpf(1)
    shift_branch = u * abs(value) * (phi * (3 * k1 + 3) + tail)
    half = mpf(1) / 2
    if abs(growth - half) <= TIE:
        return max(log_branch, shift_branch)
    return log_branch if growth <= half else shift_branch


def bound2(function, a, value, kind):
    """The second derivation's bound, for the classes in NEW_CLASSES."""
    c, u = C[kind], C[kind]["u"]
    if function == "payment":
        return payment_bound2(a["pv"], a["r"], a["n"], a["fv"], a["due"], kind)
    if function == "interestPayment":
        return interest_bound2(a["pv"], a["r"], a["n"], a["fv"], a["due"], a["k"], kind)
    if function == "principalPayment":
        if a["due"] and a["k"] == 1:
            return payment_bound2(a["pv"], a["r"], a["n"], a["fv"], True, kind)
        return bound("principalPayment", a, value, kind)
    if function in ("cumulativeInterest", "cumulativePrincipal"):
        terms = mpf(0)
        sizes = mpf(0)
        count = a["e"] - a["s"] + 1
        for k in range(a["s"], a["e"] + 1):
            if function == "cumulativeInterest":
                v, _ = interest(a["pv"], a["r"], a["n"], a["fv"], a["due"], k)
                each = interest_bound2(a["pv"], a["r"], a["n"], a["fv"], a["due"], k, kind)
            else:
                v = principal(a["pv"], a["r"], a["n"], a["fv"], a["due"], k)
                b = dict(a, k=k)
                each = bound2("principalPayment", b, v, kind)
            terms += each
            sizes += abs(v) + each
        return terms + u * (log2ceil(count) + 1) * sizes
    if function == "numberOfPeriods":
        return nper_bound2(a, value, kind)
    if function == "logGrowth":
        return mpf(0)  # correctly rounded: the reference read into the type must be the result itself
    return bound(function, a, value, kind)


def exact(function, a):
    if function == "payment":
        return payment(a["pv"], a["r"], a["n"], a["fv"], a["due"])
    if function == "interestPayment":
        return interest(a["pv"], a["r"], a["n"], a["fv"], a["due"], a["k"])[0]
    if function == "principalPayment":
        return principal(a["pv"], a["r"], a["n"], a["fv"], a["due"], a["k"])
    if function == "cumulativeInterest":
        return mpmath.fsum(interest(a["pv"], a["r"], a["n"], a["fv"], a["due"], k)[0] for k in range(a["s"], a["e"] + 1))
    if function == "cumulativePrincipal":
        return mpmath.fsum(principal(a["pv"], a["r"], a["n"], a["fv"], a["due"], k) for k in range(a["s"], a["e"] + 1))
    if function == "futureValueAnnuity":
        v = a["pmt"] * (g(a["r"], a["n"]) - 1) / a["r"]
        return v * (1 + a["r"]) if a["due"] else v
    if function == "presentValueAnnuity":
        v = a["pmt"] * (1 - g(a["r"], -a["n"])) / a["r"]
        return v * (1 + a["r"]) if a["due"] else v
    if function == "mirr":
        return mirr_value(a["flows"], a["fr"], a["rr"])
    if function in ("equivalentRate", "cagr"):
        return (a["fv"] / a["pv"]) ** (1 / a["periods"]) - 1
    if function == "nominalRate":
        kk = a["periodsPerYear"]
        return kk * ((1 + a["rate"]) ** (1 / kk) - 1)
    if function == "effectiveRate":
        kk = a["periodsPerYear"]
        return (1 + a["rate"] / kk) ** kk - 1
    if function == "periodsToGrow":
        return mpmath.log(a["fv"] / a["pv"]) / mpmath.log1p(a["r"])
    if function == "numberOfPeriods":
        r, pmt, pv, fv = a["r"], a["pmt"], a["pv"], a["fv"]
        adj = 1 + r if a["due"] else mpf(1)
        kv = pmt * adj / r
        growth = (kv - fv) / (pv + kv)
        # log1p of the shift where G is near one, log of G where it is small: either is exact at this precision
        # where the other could lose G entirely (G = 1 − 2.5e-323 at r = 5e-324, G = 1e-301 at r = 1e300).
        if growth < mpf(1) / 2:
            return mpmath.log(growth) / mpmath.log1p(r)
        return mpmath.log1p(-(pv + fv) / (pv + kv)) / mpmath.log1p(r)
    if function == "annuityResidual":
        return residual(a["r"], a["n"], a["pmt"], a["pv"], a["fv"], a["due"])[0]
    if function == "logGrowth":
        return mpmath.log1p(a["r"])
    raise ValueError(function)


# ---------------------------------------------------------------- arguments

NUMERIC = {"pv", "fv", "r", "pmt", "fr", "rr", "rate", "periodsPerYear", "periods"}
WHOLE = {"n", "k", "s", "e"}


def parsed(raw, kind):
    """A case's arguments as the exact numbers `kind` receives."""
    out = {}
    for key, value in raw.items():
        if key in NUMERIC:
            out[key] = as_input(value, kind)
        elif key in WHOLE:
            out[key] = int(value)
        elif key == "type":
            out["due"] = value == "due"
        elif key == "flows":
            out["flows"] = [as_input(x, kind) for x in value.split(",")]
    return out


class Drawer:
    def __init__(self, server):
        self.d = server

    def rate(self, low_exp, high_exp, negative=False):
        e = self.d.integer(low_exp, high_exp)
        text = numeral(self.d.digits(8), e - 7)
        return ("-" + text) if negative else text

    def money(self, low_exp=0, high_exp=12):
        return numeral(self.d.digits(3), self.d.integer(low_exp, high_exp))

    def term(self):
        return TERMS[self.d.integer(0, len(TERMS) - 1)]

    def balloon(self):
        choice = self.d.integer(0, 3)
        if choice <= 1:
            return "0"
        text = self.money()
        return ("-" + text) if choice == 3 else text

    def annuity_type(self):
        return "due" if self.d.coin() else "ordinary"


# Annuity classes: (label, rate exponents, negative, term rule).
ANNUITY_CLASSES = [
    ("realistic", (-5, -3), False, "realistic"),
    ("smallRateTimesTerm", (-9, -6), False, "short"),
    ("largeGrowth", (-2, -1), False, "long"),
    ("negativeRate", (-6, -1), True, "any"),
    ("deepNegativeRate", (-1, -1), True, "any"),
    ("largeRate", (0, 0), False, "any"),
]


def annuity_args(dr, rates, negative, rule, with_k=False, with_range=False):
    r = dr.rate(rates[0], rates[1], negative)
    if negative and rates == (-1, -1):
        # −0.5 > r > −0.95: a mantissa of 8 digits scaled into that span.
        r = "-" + numeral(5000 + dr.d.integer(0, 4499), -4)
    if rule == "realistic":
        n = [12, 24, 36, 60, 120, 180, 240, 360, 480][dr.d.integer(0, 8)]
    elif rule == "short":
        n = dr.d.integer(1, 120)
    elif rule == "long":
        n = dr.d.integer(120, 1200)
    else:
        n = dr.term()
    if with_range:
        n = min(n, 480)
    a = {"pv": dr.money(), "r": r, "n": str(n), "fv": dr.balloon(), "type": dr.annuity_type()}
    if with_k:
        a["k"] = str(dr.d.integer(1, n))
    if with_range:
        s = dr.d.integer(1, n)
        a["s"], a["e"] = str(s), str(dr.d.integer(s, n))
    return a


def draw_cases(server, per_class):
    dr = Drawer(server)
    cases = []
    for label, rates, negative, rule in ANNUITY_CLASSES:
        for _ in range(per_class):
            cases.append(("payment", label, annuity_args(dr, rates, negative, rule)))
            a = annuity_args(dr, rates, negative, rule, with_k=True)
            cases.append(("interestPayment", label, a))
            cases.append(("principalPayment", label, a))
            a = annuity_args(dr, rates, negative, rule, with_range=True)
            cases.append(("cumulativeInterest", label, a))
            cases.append(("cumulativePrincipal", label, a))
            a = annuity_args(dr, rates, negative, rule)
            fva = {"pmt": a["pv"], "r": a["r"], "n": a["n"], "type": a["type"]}
            cases.append(("futureValueAnnuity", label, fva))
            cases.append(("presentValueAnnuity", label, fva))
            a = annuity_args(dr, rates, negative, rule)
            cases.append(("annuityResidual", label, residual_args(a)))
            if not negative:
                cases.append(("numberOfPeriods", label, residual_args(annuity_args(dr, rates, negative, rule), drop_n=True)))
                cases.append(("periodsToGrow", label, {"r": a["r"], "pv": a["pv"], "fv": dr.money(13, 15)}))
    for label, near in (("nearZero", True), ("ordinary", False)):
        for _ in range(per_class):
            cases.append(("mirr", label, mirr_args(dr, near)))
    for label, exps, negative in (("small", (-12, -4), False), ("ordinary", (-3, -1), False),
                                  ("negative", (-12, -1), True), ("large", (0, 0), False)):
        for _ in range(per_class):
            k = ["1", "2", "4", "12", "52", "365", "5E-1", "37E-1"][dr.d.integer(0, 7)]
            rate = dr.rate(exps[0], exps[1], negative)
            if negative and rate.startswith("-") and mpf(rate) <= -1:
                rate = "-5E-1"
            cases.append(("nominalRate", label, {"rate": rate, "periodsPerYear": k}))
            nominal = dr.rate(exps[0], exps[1], negative)
            if mpf(nominal) / mpf(k) > mpf("-0.9"):
                cases.append(("effectiveRate", label, {"rate": nominal, "periodsPerYear": k}))
    for label in ("nearOne", "ordinary"):
        for _ in range(per_class):
            for function in ("equivalentRate", "cagr"):
                pv = dr.d.digits(12)
                if label == "nearOne":
                    step = numeral(dr.d.digits(3), -dr.d.integer(1, 8))
                    fv = str(mpf(pv) + mpf(step) * (1 if dr.d.coin() else -1))
                    fv = mpmath.nstr(mpf(fv), 30, min_fixed=-40, max_fixed=40)
                else:
                    fv = numeral(dr.d.digits(6), dr.d.integer(0, 16))
                if function == "equivalentRate":
                    periods = str(dr.d.integer(1, 600))
                else:
                    periods = numeral(dr.d.digits(4), -2)
                cases.append((function, label, {"periods": periods, "pv": pv, "fv": fv}))
    return cases


def residual_args(a, drop_n=False):
    """A loan's exact payment, rounded to twelve digits and negated: an input that nearly balances."""
    pv, r, n, fv = mpf(a["pv"]), mpf(a["r"]), int(a["n"]), mpf(a["fv"])
    p = payment(pv, r, n, fv, a["type"] == "due")
    pmt = mpmath.nstr(-p, 12, min_fixed=-40, max_fixed=40)
    fv_signed = "-" + a["fv"] if a["fv"] != "0" and not a["fv"].startswith("-") else a["fv"].lstrip("-")
    # Signed by direction: received pv, paid pmt, and the balloon paid at the end.
    out = {"r": a["r"], "pmt": pmt, "pv": a["pv"], "fv": fv_signed if a["fv"] != "0" else "0", "type": a["type"]}
    if not drop_n:
        out["n"] = a["n"]
    return out


def mirr_args(dr, near):
    count = [5, 10, 20, 60][dr.d.integer(0, 3)]
    e = dr.d.integer(0, 9)
    if near:
        base = int(dr.d.digits(6))
        flows = [f"-{base * count}E{e}"]
        for _ in range(count):
            flows.append(f"{base + dr.d.integer(-9, 9)}E{e}")
        fr = dr.rate(-9, -5)
        rr = dr.rate(-9, -5)
    else:
        flows = [f"-{dr.d.digits(6)}E{e}"]
        for _ in range(count):
            sign = "-" if dr.d.integer(0, 9) == 0 else ""
            flows.append(f"{sign}{dr.d.digits(5)}E{e - 1}")
        fr = dr.rate(-4, -1)
        rr = dr.rate(-4, -1)
    return {"flows": ",".join(flows), "fr": fr, "rr": rr}


def bullet_fv(dr, pv):
    """A balloon equal to the principal, or within a relative 1e-3 .. 1e-12 of it: an exact decimal numeral."""
    if dr.d.coin():
        return pv
    from decimal import Decimal, getcontext
    getcontext().prec = 60
    step = Decimal(int(dr.d.digits(2))) * Decimal(10) ** (-dr.d.integer(3, 12))
    sign = 1 if dr.d.coin() else -1
    value = Decimal(pv) * (1 + sign * step)
    return format(value.normalize(), "E").replace("E+", "E")


BULLET_CLASSES = [("bullet", (-5, -3), False), ("bulletTinyRate", (-9, -6), False),
                  ("bulletNegativeRate", (-6, -1), True)]


def draw_new_cases(server, per_class):
    """The classes added after the 2026-12-31 review, drawn after every earlier class so those draws are
    unchanged: bullet loans (fv ~ pv), negative-rate and negative-term NPER, and exact-base logarithms."""
    dr = Drawer(server)
    cases = []
    for label, rates, negative in BULLET_CLASSES:
        for _ in range(per_class):
            r = dr.rate(rates[0], rates[1], negative)
            n = [12, 24, 36, 60, 120, 180, 240, 360, 480][dr.d.integer(0, 8)]
            pv = dr.money()
            a = {"pv": pv, "r": r, "n": str(n), "fv": bullet_fv(dr, pv), "type": dr.annuity_type()}
            cases.append(("payment", label, a))
            withk = dict(a, k=str(dr.d.integer(1, n)))
            cases.append(("interestPayment", label, withk))
            cases.append(("principalPayment", label, withk))
            start = dr.d.integer(1, n)
            cases.append(("cumulativeInterest", label, dict(a, s=str(start), e=str(dr.d.integer(start, n)))))
    for _ in range(per_class):
        r = dr.rate(-6, -1, True)
        n = dr.d.integer(1, 2400)
        a = {"pv": dr.money(), "r": r, "n": str(n), "fv": dr.balloon(), "type": dr.annuity_type()}
        cases.append(("numberOfPeriods", "nperNegativeRate", residual_args(a, drop_n=True)))
        r = dr.rate(-5, -1)
        n = -dr.d.integer(1, 480)
        a = {"pv": dr.money(), "r": r, "n": str(n), "fv": dr.balloon(), "type": dr.annuity_type()}
        cases.append(("numberOfPeriods", "nperNegativeTerm", residual_args(a, drop_n=True)))
        # Five exact-base rates were drawn here for a log(1 + r) class that was later dropped (the exact-base
        # refinement it tested was removed); they are still drawn, and discarded, so later draws do not move.
        for _ in range(5):
            dr.d.digits(6)
            dr.d.integer(-7, 0)
            dr.d.coin()

    return cases


def fixed_cases():
    """Cases chosen, not drawn: the NPER extremes the review found, and whole-life sums long enough that a
    left-to-right sum exceeds the bound a pairwise one keeps."""
    out = []
    for r, pmt, pv, fv, kind in (("1E300", "100", "1000", "0", "ordinary"),
                                 ("1E300", "-100", "-1000", "0", "ordinary"),
                                 ("5E-324", "-200", "1000", "0", "ordinary"),
                                 ("-0.037746778", "-5.64590114744033E-26", "3.7966E9", "0", "due")):
        out.append(("numberOfPeriods", "nperExtreme", {"r": r, "pmt": pmt, "pv": pv, "fv": fv, "type": kind}))
    for function in ("cumulativeInterest", "cumulativePrincipal"):
        out.append((function, "wholeLife", {"pv": "1E6", "r": "4E-4", "n": "30000", "fv": "0", "type": "ordinary",
                                            "s": "1", "e": "30000"}))
    out.append(("cumulativeInterest", "wholeLife", {"pv": "25E4", "r": "3E-3", "n": "3600", "fv": "0", "type": "due",
                                                    "s": "1", "e": "3600"}))
    # Early balances where the closed form carries a few u that pv − (pv − fv)·X does not (the review's
    # stress instruments; the closed form was up to 7.96 ulps off in RealDecimal128 where the old code was exact).
    for pv, r, n, k in (("632E10", "92039403E-11", "120", "2"), ("479E4", "57280276E-11", "240", "170"),
                        ("508E4", "79891742E-12", "180", "2")):
        out.append(("interestPayment", "earlyBalance", {"pv": pv, "r": r, "n": n, "fv": "0", "type": "ordinary", "k": k}))
    return out


def stress_cases(stride=STRESS_STRIDE):
    """Every STRESS_STRIDE-th instrument of the 2026-12-31 stress test, as payment, interest, principal and
    cumulative interest over the whole term (the stress test's own four TVM rows)."""
    out = []
    if not STRESS_INPUTS.exists():
        return out
    lines = [line.rstrip("\n").split("\t") for line in STRESS_INPUTS.read_text().splitlines() if line]
    for index, fields in enumerate(lines):
        if index % stride:
            continue
        a = dict(item.split("=", 1) for item in fields[1].split(" "))
        base = {"pv": a["pv"], "r": a["r"], "n": a["n"], "fv": "0", "type": "ordinary"}
        out.append(("payment", "stress", base))
        withk = dict(base, k=a["k"])
        out.append(("interestPayment", "stress", withk))
        out.append(("principalPayment", "stress", withk))
        if int(a["n"]) <= 480:
            out.append(("cumulativeInterest", "stress", dict(base, s="1", e=a["n"])))
    return out


def evaluate(function, label, raw):
    entry = {"function": function, "class": label, "arguments": raw}
    for kind in ("decimal", "binary"):
        a = parsed(raw, kind)
        if function == "logGrowth":
            # Decimal only: for an exact 1 + r, log(1 + r) must be the correctly rounded value, bound 0.
            entry[kind] = {"value": forty(exact(function, a)), "bound": "0"} if kind == "decimal" else None
            continue
        try:
            v = exact(function, a)
            b = bound2(function, a, v, kind) if label in NEW_CLASSES else bound(function, a, v, kind)
        except (ZeroDivisionError, ValueError):
            entry[kind] = None
            continue
        if b is None or isinstance(v, mpmath.mpc) or isinstance(b, mpmath.mpc):
            entry[kind] = None
            continue
        if not (fits(v, kind) and mpmath.isfinite(b) and b > 0):
            entry[kind] = None
            continue
        entry[kind] = {"value": forty(v), "bound": up(b + ulp(v, kind) / 2)}
    return entry


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--binary", help="a built decimal-sweep (otherwise built here)")
    parser.add_argument("--per-class", type=int, default=6)
    parser.add_argument("--measure", help="also write every drawn case's inputs here (TSV)")
    parser.add_argument("--measure-per-class", type=int, default=200)
    args = parser.parse_args()
    binary = args.binary or decimal_sweep_tool.build_tool()

    server = decimal_sweep_tool.DrawServer(binary, SEED)
    count = args.measure_per_class if args.measure else args.per_class
    drawn = draw_cases(server, count)
    drawn_new = draw_new_cases(server, count)
    server.close()

    if args.measure:
        with open(args.measure, "w") as out:
            for function, label, raw in stress_cases(1) + drawn + drawn_new + fixed_cases():
                out.write("\t".join([function, label, json.dumps(raw, sort_keys=True)]) + "\n")
        # The fixture is the first `per_class` of each (function, class) of this draw. A run without
        # `--measure` draws a different (shorter) stream, so the committed fixture is made with `--measure`.
        def prefix(rows):
            seen = {}
            kept = []
            for function, label, raw in rows:
                key = (function, label)
                seen[key] = seen.get(key, 0) + 1
                limit = args.per_class * (5 if function == "logGrowth" else 1)
                if seen[key] <= limit:
                    kept.append((function, label, raw))
            return kept
        drawn = prefix(drawn)
        drawn_new = prefix(drawn_new)

    # The first fixture's cases, then the review's: insertion-only.
    cases = [evaluate(f, label, raw) for f, label, raw in stress_cases() + drawn + drawn_new + fixed_cases()]
    payload = {
        "reference": f"mpmath {mpmath.__version__} at {mp.dps} digits; draws from decimal-sweep seed {SEED}; "
                     f"stress instruments every {STRESS_STRIDE}th of stress-tvm.tsv (seed 20261231)",
        "unitRoundoff": {"binary": "2^-53", "decimal": "5e-34"},
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
