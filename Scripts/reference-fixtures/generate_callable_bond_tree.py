#!/usr/bin/env python3
"""Callable-bond tree oracle (2026-12-24): the model `CallableBond` documents, written out independently in mpmath.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath 1.4.1> python3 generate_callable_bond_tree.py

Writes Tests/BusinessMathTests/Fixtures/callableBondTree.json. Nothing is drawn: every case is a fixed bond, call schedule,
rate, spread, volatility and step count.

The model (the one `CallableBond.price` implements, stated on its doc comment):

- Times are year fractions from the valuation date under the bond's day count (ACT/365 here: whole days / 365, every date a
  UTC midnight). `T` is the time to maturity, `N` the number of steps, `D = T / N`, `t_k = k D`.
- The short rate at step `j` after `i` down-moves is `r0 + sigma sqrt(D) (j - 2 i)`, `r0` = risk-free rate + spread, each move
  with probability 1/2. Additive (normal) volatility, no floor: a rate may be negative.
- Each remaining flow at time `tau` is counted once, at the step `j` with `t_j < tau <= t_{j+1}`, discounted from `tau` back to
  `t_j` at that node's rate. So the value at a node is the value of the flows strictly after `t_j`.
- `V_N = 0`; `V_{j,i} = exp(-r_{j,i} D) (V_{j+1,i} + V_{j+1,i+1}) / 2 + sum of CF exp(-r_{j,i} (tau - t_j))`.
- A call provision at time `tau_c` with `0 <= tau_c < T` is exercisable at the nearest step (ties to the earlier one);
  there `V = min(V, call price)`. A provision before the valuation date or at or after maturity is not exercisable.
- `callOptionValue` = the same tree without calls minus the tree with them. `effectiveDuration` =
  `(P(r - h) - P(r + h)) / (2 P(r) h)` with `h = 0.01`. The OAS is the spread at which the callable tree prices at the market
  price; the market price here is the oracle's price at a known spread, rounded to a `Double`, and the root is solved for that
  `Double` at 50 digits.

The coupon schedule is generated here as the library generates it (months added to the issue date, a coupon strictly after the
valuation date and on or before maturity, the face at maturity), and is written into the fixture so the test can check the
library's schedule against it before comparing prices. Every issue date is on day 15, so no month-end clamping arises.
"""
import calendar
import datetime as dt
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "callableBondTree.json"
mp.dps = 50
REF = dt.datetime(2001, 1, 1, tzinfo=dt.timezone.utc)


def day(y, m, d):
    return dt.datetime(y, m, d, tzinfo=dt.timezone.utc)


def seconds(x):
    return int((x - REF).total_seconds())


def add_months(x, n):
    k = x.month - 1 + n
    y = x.year + k // 12
    m = k % 12 + 1
    return x.replace(year=y, month=m, day=min(x.day, calendar.monthrange(y, m)[1]))


def schedule(issue, maturity, as_of, face, rate, per_year):
    flows, current = [], issue
    coupon = mpf(face) * mpf(rate) / per_year
    while current < maturity:
        current = add_months(current, 12 // per_year)
        if as_of < current <= maturity:
            flows.append((current, coupon))
    if maturity > as_of:
        flows.append((maturity, mpf(face)))
    return flows


def years(a, b):
    return mpf((b - a).days) / 365


def tree_price(case, spread, rate_shift=0, with_calls=True):
    as_of, maturity, steps = case["asOf"], case["maturity"], case["steps"]
    big_t = years(as_of, maturity)
    if big_t <= 0:
        return mpf(0)
    delta = big_t / steps
    r0 = mpf(case["riskFree"]) + mpf(rate_shift) + mpf(spread)
    shift = mpf(case["sigma"]) * mpmath.sqrt(delta)
    by_step = {}
    for when, amount in case["flowsMp"]:
        tau = years(as_of, when)
        j = 0
        while j + 1 < steps and (j + 1) * delta < tau:
            j += 1
        # A flow on a grid point may fall in either neighbouring interval under rounding; the value is the same
        # either way (discounted to t_j over D, or counted at t_{j+1} and discounted over D by the step), so no check.
        by_step.setdefault(j, []).append((tau, amount))
    calls = {}
    if with_calls:
        for when, price in case["calls"]:
            tau = years(as_of, when)
            if tau < 0 or tau >= big_t:
                continue
            k = 0
            while k < steps and (tau - k * delta) > ((k + 1) * delta - tau):
                k += 1
            assert abs((tau - k * delta) - ((k + 1) * delta - tau)) > mpf("1e-12"), "call on a tie"
            calls[k] = min(calls.get(k, mpf(price)), mpf(price))
    values = [mpf(0)] * (steps + 1)
    for j in reversed(range(steps)):
        t_j = j * delta
        new = []
        for i in range(j + 1):
            r = r0 + shift * (j - 2 * i)
            v = mpmath.exp(-r * delta) * (values[i] + values[i + 1]) / 2
            for tau, amount in by_step.get(j, []):
                v += amount * mpmath.exp(-r * (tau - t_j))
            if j in calls:
                v = min(v, calls[j])
            new.append(v)
        values = new
    return values[0]


def solve_oas(case, market):
    lo, hi = mpf("-0.5"), mpf("0.5")
    assert tree_price(case, lo) > market > tree_price(case, hi), case["name"]
    for _ in range(220):
        mid = (lo + hi) / 2
        if tree_price(case, mid) > market:
            lo = mid
        else:
            hi = mid
    return (lo + hi) / 2


def case(name, issue, maturity, as_of, rate, per_year, calls, risk_free, spread, sigma, steps, oas_spread):
    return {"name": name, "issue": issue, "maturity": maturity, "asOf": as_of, "rate": rate, "perYear": per_year,
            "calls": calls, "riskFree": risk_free, "spread": spread, "sigma": sigma, "steps": steps,
            "oasSpread": oas_spread}


CASES = [
    case("10y 6% semiannual, no call, sigma 1%", day(2025, 1, 15), day(2035, 1, 15), day(2025, 1, 15), "0.06", 2, [],
         "0.03", "0.02", "0.01", 50, "0.025"),
    case("10y 6% semiannual, call 3y at 1050, sigma 1%", day(2025, 1, 15), day(2035, 1, 15), day(2025, 1, 15), "0.06", 2,
         [(day(2028, 1, 15), "1050")], "0.03", "0.02", "0.01", 50, "0.025"),
    case("10y 6% semiannual, declining calls, sigma 1%", day(2025, 1, 15), day(2035, 1, 15), day(2025, 1, 15), "0.06", 2,
         [(day(2028, 1, 15), "1050"), (day(2030, 1, 15), "1030"), (day(2032, 1, 15), "1010")],
         "0.03", "0.02", "0.01", 50, "0.025"),
    case("10y 6% semiannual, call 3y at 1050, sigma 0", day(2025, 1, 15), day(2035, 1, 15), day(2025, 1, 15), "0.06", 2,
         [(day(2028, 1, 15), "1050")], "0.03", "0.02", "0", 50, "0.025"),
    case("10y 6% semiannual, call 3y at 1050, sigma 2%, 200 steps", day(2025, 1, 15), day(2035, 1, 15), day(2025, 1, 15),
         "0.06", 2, [(day(2028, 1, 15), "1050")], "0.03", "0.02", "0.02", 200, "0.025"),
    case("10y 6% semiannual, call 3y at 1050, sigma 1%, 7 steps", day(2025, 1, 15), day(2035, 1, 15), day(2025, 1, 15),
         "0.06", 2, [(day(2028, 1, 15), "1050")], "0.03", "0.02", "0.01", 7, "0.025"),
    case("valued mid-period, quarterly 5%, calls", day(2024, 6, 15), day(2031, 6, 15), day(2026, 3, 1), "0.05", 4,
         [(day(2027, 6, 15), "1020"), (day(2029, 6, 15), "1000")], "0.035", "0.01", "0.008", 60, "0.015"),
    case("call due now (within half a step of the valuation date), binding", day(2025, 1, 15), day(2030, 1, 15),
         day(2026, 1, 10), "0.07", 2, [(day(2026, 1, 15), "1120")], "0.02", "0", "0.01", 40, "0.05"),
    case("negative rates, annual 0.5%, call at par", day(2020, 3, 15), day(2027, 3, 15), day(2021, 3, 15), "0.005", 1,
         [(day(2023, 3, 15), "1000")], "-0.01", "0.004", "0.005", 50, "0.003"),
    case("monthly 4%, a past call and one after maturity", day(2025, 2, 15), day(2028, 2, 15), day(2025, 8, 1), "0.04", 12,
         [(day(2025, 5, 15), "990"), (day(2029, 2, 15), "990"), (day(2026, 8, 15), "1005")], "0.03", "0.005", "0.012", 36,
         "0.008"),
]


def main():
    out = []
    for c in CASES:
        c["flowsMp"] = schedule(c["issue"], c["maturity"], c["asOf"], 1000, c["rate"], c["perYear"])
        price = tree_price(c, c["spread"])
        plain = tree_price(c, c["spread"], with_calls=False)
        up = tree_price(c, c["spread"], rate_shift="-0.01")
        down = tree_price(c, c["spread"], rate_shift="0.01")
        duration = (up - down) / (2 * price * mpf("0.01"))
        market = float(tree_price(c, c["oasSpread"]))
        oas = solve_oas(c, mpf(market))
        out.append({
            "name": c["name"], "issue": seconds(c["issue"]), "maturity": seconds(c["maturity"]),
            "asOf": seconds(c["asOf"]), "couponRate": c["rate"], "periodsPerYear": c["perYear"], "face": "1000",
            "calls": [{"date": seconds(w), "price": p} for w, p in c["calls"]],
            "riskFreeRate": c["riskFree"], "spread": c["spread"], "volatility": c["sigma"], "steps": c["steps"],
            "flows": [{"date": seconds(w), "amount": mpmath.nstr(a, 40)} for w, a in c["flowsMp"]],
            "price": mpmath.nstr(price, 40), "noCallPrice": mpmath.nstr(plain, 40),
            "callOptionValue": mpmath.nstr(plain - price, 40), "effectiveDuration": mpmath.nstr(duration, 40),
            "marketPrice": repr(market), "optionAdjustedSpread": mpmath.nstr(oas, 40),
        })
    OUTPUT.write_text(json.dumps({"generator": "Scripts/reference-fixtures/generate_callable_bond_tree.py",
                                  "mpmathDigits": mp.dps, "cases": out}, indent=1) + "\n")
    print(f"wrote {len(out)} cases to {OUTPUT}")


if __name__ == "__main__":
    main()
