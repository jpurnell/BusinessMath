#!/usr/bin/env python3
"""How Double results move if the money core's formulas change (2026-12-31). Computes; draws nothing.

    PYTHONPATH=<mpmath 1.4.1> python3 double_variants.py ../2026-12-29_decimal_measure/inputs/stress-20261231.tsv.gz OUT.csv

Reads the large-notional stress inputs (drawn by MoneyStress from SwiftDeterminism, seed 20261231; STRESS.md) and,
for `payment`, `interestPayment` and `npv`, evaluates in IEEE binary64 (Python floats):

  today      a transcription of the library's Double code at db3b76c5 (Payment.swift:95-99, :241-261; NPV.swift:86-90),
             with the power from Python's `**` (the host C library's pow)
  stable     the expm1/log1p forms of ClosedFormMoneyCore.md section 6.3 (math.log1p, math.expm1, math.exp)
  horner     npv only: Horner's rule in v = 1/(1 + r)
  recurrence npv only: discount factor d_t = d_{t-1} * (1 + r), term = flow / d_t

and the exact value from the decimal inputs in mpmath at 120 digits. It reports, per function and variant, the error in
units in the last place of the exact value (2^(floor(log2|x|) - 52)), and how often the variant's bits equal the
library's recorded Double result (the last column of the input, produced on Linux by glibc) and today's
transcription's bits.

Caveat, stated in the README: `**`, log1p, expm1 and exp come from the host's libm. On macOS that is not glibc, so
`today` agrees with the recorded Linux result only where the two libms agree; the agreement rate is reported.
"""
import csv
import gzip
import math
import sys

from mpmath import mp, mpf

mp.dps = 120


def parse(field):
    out = {}
    for item in field.split(" "):
        key, value = item.split("=", 1)
        out[key] = value
    return out


def ulps(x, exact):
    if exact == 0:
        return None
    e = int(mp.floor(mp.log(abs(exact), 2)))
    return float(abs(mpf(x) - exact) / mpf(2) ** (e - 52))


def payment_today(pv, r, n):
    one_plus = 1.0 + r
    factor = one_plus ** float(n)
    numerator = pv * r * factor - 0.0 * r
    return numerator / (factor - 1.0)


def payment_stable(pv, r, n):
    big_l = float(n) * math.log1p(r)
    return pv * r * math.exp(big_l) / math.expm1(big_l)


def interest_today(pv, r, n, k):
    if k == 1:
        return pv * r
    pmt = payment_today(pv, r, n)
    factor = (1.0 + r) ** float(k - 1)
    growth = pv * factor
    annuity = (factor - 1.0) / r
    remaining = growth - pmt * 1.0 * annuity
    return remaining * r


def interest_stable(pv, r, n, k):
    ell = math.log1p(r)
    balance = pv * math.exp((k - 1) * ell) * math.expm1((n - k + 1) * ell) / math.expm1(n * ell)
    return balance * r


def npv_today(r, flows):
    total = 0.0
    for t, flow in enumerate(flows):
        total = total + flow / ((1.0 + r) ** float(t))
    return total


def npv_horner(r, flows):
    v = 1.0 / (1.0 + r)
    total = 0.0
    for flow in reversed(flows):
        total = total * v + flow
    return total


def npv_recurrence(r, flows):
    total = 0.0
    d = 1.0
    step = 1.0 + r
    for t, flow in enumerate(flows):
        if t > 0:
            d = d * step
        total = total + flow / d
    return total


def exact_payment(pv, r, n):
    g = (1 + r) ** n
    return pv * r * g / (g - 1)


def exact_interest(pv, r, n, k):
    if k == 1:
        return pv * r
    g = lambda j: (1 + r) ** j
    return pv * g(k - 1) * (g(n - k + 1) - 1) / (g(n) - 1) * r


def exact_npv(r, flows):
    return sum(f / (1 + r) ** t for t, f in enumerate(flows))


def main():
    source, out_path = sys.argv[1], sys.argv[2]
    rows = []
    with gzip.open(source, "rt") as handle:
        for line in handle:
            parts = line.rstrip("\n").split("\t")
            function = parts[0]
            if function not in ("payment", "interestPayment", "npv"):
                continue
            inputs = parse(parts[2])
            recorded = float(parts[4])
            if function == "npv":
                r_text = inputs["r"]
                flows_text = inputs["flows"].split(",")
                r_d = float(r_text)
                flows_d = [float(f) for f in flows_text]
                exact = exact_npv(mpf(r_text), [mpf(f) for f in flows_text])
                variants = {"today": npv_today(r_d, flows_d), "horner": npv_horner(r_d, flows_d),
                            "recurrence": npv_recurrence(r_d, flows_d)}
            else:
                pv_d, r_d, n = float(inputs["pv"]), float(inputs["r"]), int(inputs["n"])
                pv_m, r_m = mpf(inputs["pv"]), mpf(inputs["r"])
                if function == "payment":
                    exact = exact_payment(pv_m, r_m, n)
                    variants = {"today": payment_today(pv_d, r_d, n), "stable": payment_stable(pv_d, r_d, n)}
                else:
                    k = int(inputs["k"])
                    exact = exact_interest(pv_m, r_m, n, k)
                    variants = {"today": interest_today(pv_d, r_d, n, k), "stable": interest_stable(pv_d, r_d, n, k)}
            for name, value in variants.items():
                rows.append((function, parts[1], name, ulps(value, exact), value == recorded, value == variants["today"],
                             recorded == variants["today"]))
    with open(out_path, "w", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(["function", "notional_exp", "variant", "ulps", "equals_recorded", "equals_today_transcription",
                         "today_transcription_equals_recorded"])
        writer.writerows(rows)
    summary = {}
    for function, _, name, err, eq_rec, eq_today, today_rec in rows:
        key = (function, name)
        s = summary.setdefault(key, {"n": 0, "max": 0.0, "sum": 0.0, "over1": 0, "eq_rec": 0, "eq_today": 0,
                                      "today_rec": 0, "undefined": 0})
        s["n"] += 1
        if err is None or math.isnan(err):
            s["undefined"] += 1
        else:
            s["max"] = max(s["max"], err)
            s["sum"] += err
            s["over1"] += err > 1.0
        s["eq_rec"] += eq_rec
        s["eq_today"] += eq_today
        s["today_rec"] += today_rec
    print("function,variant,cases,max_ulps,mean_ulps,over_1_ulp,bits_equal_recorded_linux,bits_equal_today_transcription,"
          "today_transcription_equals_recorded,undefined")
    for (function, name), s in sorted(summary.items()):
        defined = s["n"] - s["undefined"]
        mean = s["sum"] / defined if defined else float("nan")
        print(f"{function},{name},{s['n']},{s['max']:.4g},{mean:.4g},{s['over1']},{s['eq_rec']},{s['eq_today']},"
              f"{s['today_rec']},{s['undefined']}")


if __name__ == "__main__":
    main()
