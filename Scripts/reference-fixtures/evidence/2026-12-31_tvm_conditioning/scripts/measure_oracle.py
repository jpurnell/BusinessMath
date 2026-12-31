#!/usr/bin/env python3
"""Errors of the time-value functions before and after the 2026-12-31 change, against mpmath. Draws nothing.

    PYTHONPATH=<mpmath> python3 measure_oracle.py INPUTS.tsv OLD.tsv NEW.tsv OUT_PREFIX [--jobs N]

INPUTS.tsv is `generate_tvm_conditioning.py --measure`'s output (function, class, JSON arguments); OLD and NEW
are `TVMMeasure`'s output on the same inputs built against main (45a6ae7d) and against this branch (index,
RealDecimal128 result, Double result). The exact value of each case is `generate_tvm_conditioning.exact` at
120 digits, from the exact inputs each type receives (the numeral for RealDecimal128, the nearest Double for
Double), so input rounding is never counted as error.

Errors are in units in the last place of the exact value (RealDecimal128: 10^(floor(log10|v|) − 33); Double:
2^(e − 53)). Writes:

- OUT_PREFIX-summary.csv: per function, input class and type: count, old and new max and mean ulps, the
  number of cases where new is worse than old by more than one ulp, the largest such excess, and the number
  of results that changed at all, with the largest change in ulps.
- OUT_PREFIX-band.csv: the same over the realistic band (0 < r <= 1% per period, n <= 480, |pv|, |fv| <= 1e15)
  and over the stress instruments, per function and type.
- OUT_PREFIX-worse.txt: every case where new is worse than old by more than one ulp, worst first.
- OUT_PREFIX-bound.txt: every case where the new result exceeds the generator's proven bound (should be none).
"""
import csv
import json
import multiprocessing
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[2]))
import generate_tvm_conditioning as gen  # noqa: E402

mp.dps = 120
KINDS = ("decimal", "binary")


def parse_result(text, kind):
    """A result as the exact number the type returned. A Double is printed as its shortest round-trip numeral,
    which can be up to half an ulp from the Double itself: read it back into a Double and take that exactly
    (until 2026-12-31, evening, the numeral was read as a decimal, which the re-review showed moved 322 corpus
    results across the one-ulp line)."""
    t = text.strip()
    if t.lower() in ("nan", "-nan", "inf", "-inf", "+inf", ""):
        return None
    return mpf(float(t)) if kind == "binary" else mpf(t)


def one(job):
    index, function, label, raw, old, new = job
    row = {"index": index, "function": function, "class": label, "raw": raw}
    for kind, column in (("decimal", 0), ("binary", 1)):
        a = gen.parsed(raw, kind)
        try:
            v = gen.exact(function, a)
            b = gen.bound2(function, a, v, kind) if label in gen.NEW_CLASSES else gen.bound(function, a, v, kind)
        except (ZeroDivisionError, ValueError):
            row[kind] = None
            continue
        if b is None or isinstance(v, mpmath.mpc) or not gen.fits(v, kind) or v == 0:
            row[kind] = None
            continue
        unit = gen.ulp(v, kind)
        o, n = parse_result(old[column], kind), parse_result(new[column], kind)
        oe = None if o is None else float(abs(o - v) / unit)
        ne = None if n is None else float(abs(n - v) / unit)
        changed = None if (o is None or n is None) else float(abs(o - n) / unit)
        over = None if (n is None or isinstance(b, mpmath.mpc)) else bool(abs(n - v) > b + unit / 2)
        row[kind] = {"old": oe, "new": ne, "changed": changed, "overBound": over, "exact": mpmath.nstr(v, 20)}
    return row


def in_band(raw):
    try:
        r = float(raw.get("r", "nan"))
        n = int(raw.get("n", "0"))
        pv = abs(float(raw.get("pv", raw.get("pmt", "0"))))
        fv = abs(float(raw.get("fv", "0")))
    except ValueError:
        return False
    return 0 < r <= 0.01 and 0 < n <= 480 and pv <= 1e15 and fv <= 1e15


def summarize(rows, key):
    groups = {}
    for row in rows:
        for kind in KINDS:
            side = row.get(kind)
            if not side or side["old"] is None or side["new"] is None:
                continue
            g = groups.setdefault(key(row) + (kind,), {"n": 0, "omax": 0.0, "osum": 0.0, "nmax": 0.0, "nsum": 0.0,
                                                       "worse": 0, "worseMax": 0.0, "changed": 0, "changeMax": 0.0})
            g["n"] += 1
            g["omax"] = max(g["omax"], side["old"])
            g["osum"] += side["old"]
            g["nmax"] = max(g["nmax"], side["new"])
            g["nsum"] += side["new"]
            if side["new"] > side["old"] + 1:
                g["worse"] += 1
                g["worseMax"] = max(g["worseMax"], side["new"] - side["old"])
            if side["changed"]:
                g["changed"] += 1
                g["changeMax"] = max(g["changeMax"], side["changed"])
    return groups


def write_groups(path, groups, names):
    with open(path, "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(list(names) + ["type", "count", "old max ulps", "old mean ulps", "new max ulps", "new mean ulps",
                                  "new worse by >1 ulp", "largest excess ulps", "results changed",
                                  "largest change ulps"])
        for key in sorted(groups):
            g = groups[key]
            w.writerow(list(key) + [g["n"], f"{g['omax']:.4g}", f"{g['osum'] / g['n']:.4g}", f"{g['nmax']:.4g}",
                                    f"{g['nsum'] / g['n']:.4g}", g["worse"], f"{g['worseMax']:.4g}", g["changed"],
                                    f"{g['changeMax']:.4g}"])


def main():
    args = sys.argv[1:]
    jobs_n = 4
    if "--jobs" in args:
        i = args.index("--jobs")
        jobs_n = int(args[i + 1])
        del args[i:i + 2]
    inputs, old_path, new_path, prefix = args
    cases = [line.rstrip("\n").split("\t") for line in open(inputs) if line.strip()]

    def results(path):
        out = {}
        for line in open(path):
            fields = line.rstrip("\n").split("\t")
            if len(fields) == 3:
                out[int(fields[0])] = fields[1:]
        return out

    old, new = results(old_path), results(new_path)
    jobs = [(i, c[0], c[1], json.loads(c[2]), old[i], new[i]) for i, c in enumerate(cases) if i in old and i in new]
    with multiprocessing.Pool(jobs_n) as pool:
        rows = pool.map(one, jobs, chunksize=50)

    write_groups(prefix + "-summary.csv", summarize(rows, lambda r: (r["function"], r["class"])), ["function", "class"])
    band = [r for r in rows if in_band(r["raw"])]
    stress = [r for r in rows if r["class"] == "stress"]
    groups = summarize(band, lambda r: ("realistic band", r["function"]))
    groups.update(summarize(stress, lambda r: ("stress", r["function"])))
    groups.update(summarize(rows, lambda r: ("all", r["function"])))
    write_groups(prefix + "-band.csv", groups, ["set", "function"])

    worse = []
    over = []
    for r in rows:
        for kind in KINDS:
            s = r.get(kind)
            if not s:
                continue
            # A new result outside the bound counts whatever the old code returned (until 2026-12-31 this was
            # checked only where the old result was finite, which hid one case behind an old NaN).
            if s["overBound"]:
                over.append((s["new"], kind, r))
            if s["old"] is None or s["new"] is None:
                continue
            if s["new"] > s["old"] + 1:
                worse.append((s["new"] - s["old"], kind, r))
    worse.sort(key=lambda x: -x[0])
    with open(prefix + "-worse.txt", "w") as f:
        f.write(f"{len(worse)} results where the new code is worse than the old by more than one ulp\n")
        for excess, kind, r in worse:
            s = r[kind]
            f.write(f"{excess:.3f}\t{kind}\t{r['function']}\t{r['class']}\told {s['old']:.3f}\tnew {s['new']:.3f}\t"
                    f"exact {s['exact']}\t{json.dumps(r['raw'], sort_keys=True)}\n")
    with open(prefix + "-bound.txt", "w") as f:
        f.write(f"{len(over)} new results outside the proven bound\n")
        for ulps, kind, r in over:
            f.write(f"{ulps:.3f}\t{kind}\t{r['function']}\t{r['class']}\t{json.dumps(r['raw'], sort_keys=True)}\n")
    print(f"{len(rows)} cases; {len(worse)} worse by >1 ulp; {len(over)} outside the bound")


if __name__ == "__main__":
    main()
