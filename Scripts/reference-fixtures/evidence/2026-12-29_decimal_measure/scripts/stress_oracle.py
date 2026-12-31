#!/usr/bin/env python3
"""The large-notional stress test's oracle (2026-12-31; STRESS.md). Computes; draws nothing.

    PYTHONPATH=<mpmath> python3 stress_oracle.py IN.tsv OUT_PREFIX            (rows, and the portfolio if present)
    PYTHONPATH=<mpmath> python3 stress_oracle.py summarize OUT_PREFIX ROWS...   (the summary over chunks)

IN.tsv is MoneyStress's output: function, notional exponent, the exact decimal inputs, the RealDecimal128 result, the
Double result. For each line the exact value is computed from the decimal inputs at 160 digits (raised for large
exponents), by the textbook definition the library's function implements:

  payment          P = pv r g / (g - 1), g = (1 + r)^n                      (ordinary annuity, fv = 0)
  interestPayment  period 1: pv r; else B r with B = pv g_{k-1} - P (g_{k-1} - 1)/r
  principalPayment P - interestPayment
  futureValue      pv g;  presentValue  pv / g  (pv is the future value there)
  cumulativeInterest (1..n)  n P - pv           (the interest of a fully amortised loan)
  scheduleFinalBalance  0 (the exact recurrence with the exact payment ends at zero)
  scheduleInterest      n P - pv
  npv              sum c_t / (1 + r)^t, t = 0..
  irr              the root near the decimal result; also the exact npv at the decimal result, in cents
  mirr             (FV+ / -PV-)^(1/n) - 1
  bondPrice        per 100 face, Excel PRICE: sum c/(1+y/f)^(k-1+DSC/E) + 100/(1+y/f)^(N-1+DSC/E) - c A/E, c = 100 coupon/f
  bondDuration     sum (k-1+u) d_k / sum d_k / f, flows c and c + 100 at the last
  pow(1+r,y), pow(x,y)  exact

Errors: in units of the last place of the result (Decimal128: 10^(floor(log10|v|) - 33); Double: 2^(e - 52)), and,
for amounts, in cents (the currency error times 100; bond prices are scaled to the drawn face value).
"""
import csv
import sys

import mpmath
from mpmath import mp, mpf

mp.dps = 160

CURRENCY = {"payment", "interestPayment", "principalPayment", "futureValue", "presentValue", "cumulativeInterest",
            "scheduleFinalBalance", "scheduleInterest", "npv", "bondPrice", "portfolioPayment", "portfolioPaymentSum"}


def parse(inputs):
    out = {}
    for item in inputs.split(" "):
        key, value = item.split("=", 1)
        out[key] = value
    return out


def num(text):
    text = text.strip()
    if text.lower() in ("nan", "-nan", "inf", "-inf", "+inf"):
        return None
    return mpf(text)


def dec_ulp(v):
    if v == 0:
        return None
    return mpf(10) ** (int(mpmath.floor(mpmath.log10(abs(v)))) - 33)


def dbl_ulp(v):
    if v == 0:
        return None
    m, e = mpmath.frexp(abs(v))  # v = m 2^e, m in [0.5, 1)
    return mpf(2) ** (e - 53)


def payment_exact(pv, r, n):
    g = (1 + r) ** n
    return pv * r * g / (g - 1)


def interest_exact(pv, r, n, k):
    p = payment_exact(pv, r, n)
    if k == 1:
        return pv * r
    g = (1 + r) ** (k - 1)
    balance = pv * g - p * (g - 1) / r
    return balance * r


def npv_exact(rate, flows):
    return mpmath.fsum(c / (1 + rate) ** t for t, c in enumerate(flows))


def exact(function, a):
    if function in ("payment", "portfolioPayment"):
        return payment_exact(mpf(a["pv"]), mpf(a["r"]), int(a["n"]))
    if function == "interestPayment":
        return interest_exact(mpf(a["pv"]), mpf(a["r"]), int(a["n"]), int(a["k"]))
    if function == "principalPayment":
        pv, r, n, k = mpf(a["pv"]), mpf(a["r"]), int(a["n"]), int(a["k"])
        return payment_exact(pv, r, n) - interest_exact(pv, r, n, k)
    if function == "futureValue":
        return mpf(a["pv"]) * (1 + mpf(a["r"])) ** int(a["n"])
    if function in ("futureValue1", "powInt"):
        return (1 + mpf(a["r"])) ** int(a["n"])
    if function == "presentValue1":
        return 1 / (1 + mpf(a["r"])) ** int(a["n"])
    if function == "presentValue":
        return mpf(a["pv"]) / (1 + mpf(a["r"])) ** int(a["n"])
    if function in ("cumulativeInterest", "scheduleInterest"):
        pv, r, n = mpf(a["pv"]), mpf(a["r"]), int(a["n"])
        return n * payment_exact(pv, r, n) - pv
    if function == "scheduleFinalBalance":
        return mpf(0)
    flows = [mpf(c) for c in a["flows"].split(",")] if "flows" in a else None
    if function == "npv":
        return npv_exact(mpf(a["r"]), flows)
    if function == "mirr":
        n = len(flows) - 1
        fr, rr = mpf(a["fr"]), mpf(a["rr"])
        neg = mpmath.fsum(c / (1 + fr) ** t for t, c in enumerate(flows) if c < 0)
        pos = mpmath.fsum(c * (1 + rr) ** (n - t) for t, c in enumerate(flows) if c > 0)
        return (pos / -neg) ** (mpf(1) / n) - 1
    if function in ("bondPrice", "bondDuration"):
        f, coupon, y = int(a["f"]), mpf(a["coupon"]), mpf(a["yield"])
        N, A, DSC, E = int(a["N"]), mpf(a["A"]), mpf(a["DSC"]), mpf(a["E"])
        c = 100 * coupon / f
        u = DSC / E
        g = 1 + y / f
        if function == "bondPrice":
            total = mpmath.fsum(c / g ** (k - 1 + u) for k in range(1, N + 1)) + 100 / g ** (N - 1 + u)
            return total - c * A / E
        n = max(1, N)
        discounted = [(c + (100 if k == n else 0)) / g ** (k - 1 + u) for k in range(1, n + 1)]
        weighted = mpmath.fsum((k - 1 + u) * d for k, d in zip(range(1, n + 1), discounted))
        return weighted / mpmath.fsum(discounted) / f
    if function == "pow(1+r,y)":
        return (1 + mpf(a["r"])) ** mpf(a["y"])
    if function == "pow(x,y)":
        return mpf(a["x"]) ** mpf(a["y"])
    if function == "irr":
        return None  # the root is found in main, from the decimal result
    raise ValueError(function)


def main(path, prefix):
    rows = []
    portfolio = {"exact": [], "dec": [], "dbl": []}
    sums = None
    with open(path) as f:
        for line in f:
            fields = line.rstrip("\n").split("\t")
            if len(fields) != 5:
                continue
            function, notional, inputs, dec_text, dbl_text = fields
            a = parse(inputs)
            if function == "portfolioPaymentSum":
                sums = (num(dec_text), num(dbl_text))
                continue
            value = exact(function, a)
            d, b = num(dec_text), num(dbl_text)
            scale = mpf(1)
            if function == "bondPrice":
                scale = mpf(a["face"]) / 100
            row = {"function": function, "notional": notional, "inputs": inputs, "exact": value, "dec": d, "dbl": b,
                   "scale": scale}
            if function == "irr":
                flows = [mpf(c) for c in a["flows"].split(",")]
                row["exact"] = None
                if d is not None:
                    try:
                        root = mpmath.findroot(lambda t: npv_exact(t, flows), d, tol=mpf(10) ** -120)
                        row["exact"] = root
                        row["residual_dec"] = npv_exact(d, flows)
                        row["residual_dbl"] = npv_exact(mpf(b), flows) if b is not None else None
                    except (ZeroDivisionError, ValueError):
                        row["exact"] = None
            if function == "portfolioPayment":
                portfolio["exact"].append(value)
                portfolio["dec"].append(d)
                portfolio["dbl"].append(b)
            rows.append(row)
    out = []
    for row in rows:
        v, d, b = row["exact"], row["dec"], row["dbl"]
        rec = {"function": row["function"], "notional": row["notional"], "inputs": row["inputs"]}
        rec["exact"] = mpmath.nstr(v, 40) if v is not None else "nan"
        rec["dec"] = mpmath.nstr(d, 40) if d is not None else "nan"
        rec["dbl"] = mpmath.nstr(b, 20) if b is not None else "nan"
        for name, got, ulp in (("dec", d, dec_ulp), ("dbl", b, dbl_ulp)):
            if v is None or got is None:
                rec[name + "_ulps"] = ""
                rec[name + "_cents"] = ""
                continue
            err = abs(got - v)
            u = ulp(got) if got != 0 else (ulp(v) if v != 0 else None)
            rec[name + "_ulps"] = mpmath.nstr(err / u, 6) if u else ("0" if err == 0 else "inf")
            if row["function"] in CURRENCY:
                rec[name + "_cents"] = mpmath.nstr(err * row["scale"] * 100, 6)
            elif row["function"] == "irr" and ("residual_" + name) in row and row["residual_" + name] is not None:
                rec[name + "_cents"] = mpmath.nstr(abs(row["residual_" + name]) * 100, 6)
            else:
                rec[name + "_cents"] = ""
        # Whether 34 digits resolve a cent of this result: its last place is at most 0.01 (currency results only).
        if row["function"] in CURRENCY and d is not None and d != 0:
            rec["dec_resolves_cents"] = "yes" if dec_ulp(d) * row["scale"] <= mpf("0.01") else "no"
        else:
            rec["dec_resolves_cents"] = ""
        out.append(rec)
    keys = ["function", "notional", "dec_ulps", "dbl_ulps", "dec_cents", "dbl_cents", "dec_resolves_cents", "exact", "dec",
            "dbl", "inputs"]
    with open(prefix + "-rows.csv", "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=keys)
        w.writeheader()
        for rec in out:
            w.writerow(rec)
    write_portfolio(prefix, portfolio, sums)
    print(f"{len(out)} rows")


def summarize(prefix, row_files):
    """The per-function, per-notional summary over one or more rows files (the chunks of a parallel run)."""
    out = []
    for name in row_files:
        with open(name) as f:
            out.extend(csv.DictReader(f))
    groups = {}
    for rec in out:
        groups.setdefault((rec["function"], rec["notional"]), []).append(rec)
    with open(prefix + "-summary.csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["function", "notional_exp", "cases", "dec_max_ulps", "dec_mean_ulps", "dbl_max_ulps", "dbl_mean_ulps",
                    "dec_max_cents", "dec_mean_cents", "dbl_max_cents", "dbl_mean_cents", "dec_over_1ulp",
                    "dec_cent_errors_where_resolved"])
        for (function, notional), recs in sorted(groups.items()):
            def stats(key):
                values = [mpf(r[key]) for r in recs if r[key] not in ("", "inf")]
                if not values:
                    return "", ""
                return mpmath.nstr(max(values), 4), mpmath.nstr(mpmath.fsum(values) / len(values), 4)
            dmax, dmean = stats("dec_ulps")
            bmax, bmean = stats("dbl_ulps")
            cmax, cmean = stats("dec_cents")
            emax, emean = stats("dbl_cents")
            over = sum(1 for r in recs if r["dec_ulps"] not in ("", "inf") and mpf(r["dec_ulps"]) > 1)
            cent = sum(1 for r in recs if r["dec_resolves_cents"] == "yes" and r["dec_cents"] != ""
                       and mpf(r["dec_cents"]) >= mpf("0.5"))
            w.writerow([function, notional, len(recs), dmax, dmean, bmax, bmean, cmax, cmean, emax, emean, over, cent])


def write_portfolio(prefix, portfolio, sums):
    if portfolio["exact"]:
        true_aggregate = mpmath.fsum(portfolio["exact"])
        dec_results_exact_sum = mpmath.fsum(portfolio["dec"])
        dbl_results_exact_sum = mpmath.fsum(portfolio["dbl"])
        with open(prefix + "-portfolio.txt", "w") as f:
            f.write(f"10,000 payments at notionals of 1e9 to 1e10\n")
            f.write(f"true aggregate (exact sum of exact payments): {mpmath.nstr(true_aggregate, 45)}\n")
            for label, results_sum, computed in (("RealDecimal128", dec_results_exact_sum, sums[0] if sums else None),
                                                 ("Double", dbl_results_exact_sum, sums[1] if sums else None)):
                f.write(f"{label}: exact sum of the {label} results {mpmath.nstr(results_sum, 45)}; "
                        f"error {mpmath.nstr((results_sum - true_aggregate) * 100, 8)} cents\n")
                if computed is not None:
                    f.write(f"{label}: the sum computed in {label}, in draw order, {mpmath.nstr(computed, 45)}; "
                            f"error {mpmath.nstr((computed - true_aggregate) * 100, 8)} cents against the true aggregate, "
                            f"{mpmath.nstr((computed - results_sum) * 100, 8)} cents from its own results' exact sum\n")
                per = [abs(r - e) for r, e in zip(portfolio["dec" if label == "RealDecimal128" else "dbl"], portfolio["exact"])]
                f.write(f"{label}: sum of the absolute per-instrument errors {mpmath.nstr(mpmath.fsum(per) * 100, 8)} cents "
                        f"(the aggregate error if nothing cancelled)\n")


if __name__ == "__main__":
    if sys.argv[1] == "summarize":
        summarize(sys.argv[2], sys.argv[3:])
    else:
        main(sys.argv[1], sys.argv[2])
