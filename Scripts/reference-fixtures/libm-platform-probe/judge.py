"""For each function, count where platforms differ and how far each is from the correctly rounded value (mpmath, 60 digits).

usage: judge.py name1=file1 name2=file2 ...
"""
import struct
import sys
from collections import defaultdict

import mpmath
from mpmath import mp, mpf

mp.dps = 60


def d(h):
    return struct.unpack(">d", struct.pack(">Q", int(h, 16)))[0]


def exact(fn, arg):
    if fn == "pow":
        x, y = arg.split(",")
        return mpmath.power(mpf(d(x)), mpf(d(y)))
    x = mpf(d(arg))
    return {"exp": mpmath.exp, "log": mpmath.log, "log1p": mpmath.log1p, "expm1": mpmath.expm1,
            "lgamma": lambda v: mpmath.log(abs(mpmath.gamma(v))), "tan": mpmath.tan, "sin": mpmath.sin,
            "cos": mpmath.cos, "sqrt": mpmath.sqrt}[fn](x)


def ulps(value, ex):
    if ex == 0:
        return mpf(0) if value == 0 else mpf("inf")
    spacing = mpf(2) ** (mpmath.floor(mpmath.log(abs(ex), 2)) - 52)
    return abs(mpf(value) - ex) / spacing


names, files = [], []
for a in sys.argv[1:]:
    n, f = a.split("=")
    names.append(n)
    files.append(open(f).read().split("\n"))
stats = defaultdict(lambda: {"diff": 0, "total": 0, "cr": defaultdict(int), "worst": defaultdict(lambda: mpf(0))})
for rows in zip(*files):
    if not rows[0]:
        continue
    parts = [r.split() for r in rows]
    fn, arg = parts[0][0], parts[0][1]
    s = stats[fn]
    s["total"] += 1
    values = [p[2] for p in parts]
    if len(set(values)) == 1:
        continue
    s["diff"] += 1
    ex = exact(fn, arg)
    cr = mpf(float(ex))
    for name, v in zip(names, values):
        u = ulps(d(v), ex)
        if mpf(d(v)) == cr:
            s["cr"][name] += 1
        if u > s["worst"][name]:
            s["worst"][name] = u
for fn in sorted(stats):
    s = stats[fn]
    line = f"{fn}: {s['diff']} of {s['total']} differ;"
    for name in names:
        line += f" {name} correctly rounded at {s['cr'][name]} of them, worst {float(s['worst'][name]):.3f} ulp;"
    print(line)
