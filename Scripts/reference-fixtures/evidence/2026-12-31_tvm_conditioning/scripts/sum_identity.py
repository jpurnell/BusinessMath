#!/usr/bin/env python3
"""Compare SumIdentity output from two trees; check every changed result against the exact value. Draws nothing.

    python3 sum_identity.py OLD.tsv NEW.tsv OUT.txt

Per array and function (kahanSum, mean, sumOfSquaredAvgDiff) and type: identical, or changed. A change must be where
the old result was not finite; there the new result is checked against the exact value (Python fractions over the
exact Double bit patterns; Decimal at 200 digits over the numerals): finite exactly when the exact value is within the
type's range, and then within Kahan's bound with room for second-order terms: 4u·Σ|terms| (sum), that over n plus one
rounding (mean), and 8u·Σ(x − m)² + n·d² with d the mean's bound (sum of squares).
"""
import struct
import sys
from decimal import Decimal, getcontext
from fractions import Fraction

getcontext().prec = 200
DMAX = Fraction(2) ** 1024 - Fraction(2) ** 971
DECMAX = Fraction(9999999999999999999999999999999999) * Fraction(10) ** 6111
U = {"binary": Fraction(1, 2 ** 53), "decimal": Fraction(5, 10 ** 34)}


def from_hex(h):
    return struct.unpack("<d", struct.pack("<Q", int(h, 16)))[0]


def finite_text(t):
    return t.lower() not in ("nan", "-nan", "inf", "-inf", "+inf", "infinity", "-infinity")


def exact_values(terms):
    n = len(terms)
    total = sum(terms, Fraction(0))
    mean = total / n
    squares = sum(((x - mean) ** 2 for x in terms), Fraction(0))
    absum = sum((abs(x) for x in terms), Fraction(0))
    abssq = squares
    return total, mean, squares, absum, abssq, n


def check(kind, fn, got, terms):
    total, mean, squares, absum, abssq, n = exact_values(terms)
    limit = DMAX if kind == "binary" else DECMAX
    exact = {"kahanSum": total, "mean": mean, "sumOfSquaredAvgDiff": squares}[fn]
    if abs(exact) > limit:
        return "ok-overflow" if got is None or got in ("inf", "-inf") else f"BAD finite {got} for an overflowing {float(exact):.3e}"
    if got is None:
        return f"BAD non-finite for a representable {float(exact):.6e}"
    g = Fraction(got) if kind == "binary" else Fraction(Decimal(got))
    u = U[kind]
    if fn == "kahanSum":
        bound = 4 * u * absum
    elif fn == "mean":
        bound = 4 * u * absum / n + u * abs(mean)
    else:
        # Each squared deviation carries the mean's error d and two roundings; Σ(x − m) = 0 removes d's first order.
        d = 4 * u * absum / n + u * abs(mean)
        bound = 8 * u * abssq + n * d * d
    bound += Fraction(1, 10 ** 300) if kind == "binary" else Fraction(1, 10 ** 6000)
    return "ok" if abs(g - exact) <= bound else f"BAD error {float(abs(g - exact)):.3e} > bound {float(bound):.3e}"


def main(old_path, new_path, out_path):
    old = [l.rstrip("\n").split("\t") for l in open(old_path) if l.strip()]
    new = [l.rstrip("\n").split("\t") for l in open(new_path) if l.strip()]
    fns = ["kahanSum", "mean", "sumOfSquaredAvgDiff"]
    stats = {}
    report = []
    for o, w in zip(old, new):
        assert o[0] == w[0] and o[8] == w[8] and o[9] == w[9]
        label = o[1]
        dterms = [Fraction(from_hex(h)) for h in o[8].split(",")]
        decterms = [Fraction(Decimal(t)) for t in o[9].split(",")]
        for col, fn in enumerate(fns):
            for kind, ov, nv, terms in (("binary", o[2 + col], w[2 + col], dterms), ("decimal", o[5 + col], w[5 + col], decterms)):
                key = (label, fn, kind)
                s = stats.setdefault(key, {"n": 0, "same": 0, "changed": 0, "changedFromFinite": 0, "bad": 0})
                s["n"] += 1
                if ov == nv:
                    s["same"] += 1
                    continue
                s["changed"] += 1
                if kind == "binary":
                    of = from_hex(ov)
                    nf = from_hex(nv)
                    old_finite = of == of and abs(of) != float("inf")
                    got = nf if (nf == nf and abs(nf) != float("inf")) else ("inf" if nf == float("inf") else ("-inf" if nf == -float("inf") else None))
                else:
                    old_finite = finite_text(ov)
                    got = nv if finite_text(nv) else (nv.lower().replace("infinity", "inf") if "inf" in nv.lower() else None)
                if old_finite:
                    s["changedFromFinite"] += 1
                    report.append(f"CHANGED FROM FINITE {key} index {o[0]}: old {ov} new {nv}")
                verdict = check(kind, fn, got, terms)
                if verdict.startswith("BAD"):
                    s["bad"] += 1
                    report.append(f"{verdict} {key} index {o[0]}")
    with open(out_path, "w") as out:
        out.write("class\tfunction\ttype\tarrays\tidentical\tchanged\tchanged from a finite old result\tchanged and wrong\n")
        for key in sorted(stats):
            s = stats[key]
            out.write("\t".join(list(key) + [str(s[k]) for k in ("n", "same", "changed", "changedFromFinite", "bad")]) + "\n")
        out.write("\n".join(report[:200]) + "\n")
    print(open(out_path).read()[:3000])


if __name__ == "__main__":
    main(*sys.argv[1:4])
