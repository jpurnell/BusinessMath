#!/usr/bin/env python3
"""How far `(1 + r)^n` is from exact by each way of forming it, for the exponents the time-value functions use (2026-12-25).

Run by hand. Reads the dump a probe test wrote (`pow_dump.tsv`: for 52 rates from 0.001 to 0.5 and every `n` from 1 to 360, in
`Double` and in `RealDecimal128`, the base `1 + r` as the type holds it and its power by `pow(T, T)`, by `pow(T, Int)`, by
one-word binary powering, by two-word binary powering, and `pow(T, T)` at `-n`) and prints, per type and method, the worst and
mean distance from the exact power of that base in units in the last place of the exact value, and how many are not the exact
value correctly rounded. The oracle is mpmath at 60 digits; nothing is drawn.

    PYTHONPATH=<mpmath> python3 measure_whole_powers.py pow_dump.tsv
"""
import struct
import sys
from mpmath import mp, mpf, floor, log

mp.dps = 60
METHODS = ["pow(T, T)", "pow(T, Int)", "one-word squaring", "two-word squaring", "pow(T, T(-n))"]


def from_bits(text):
    return mpf(struct.unpack(">d", struct.pack(">Q", int(text, 16)))[0])


def binary_ulp(exact):
    return mpf(2) ** (int(floor(log(abs(exact), 2))) - 52)


def decimal_ulp(exact):
    return mpf(10) ** (int(floor(log(abs(exact), 10))) - 33)


def main():
    stats = {}
    for line in open(sys.argv[1]):
        kind, rate, n, base, *values = line.rstrip("\n").split("\t")
        n = int(n)
        if kind == "D":
            b = from_bits(base)
            got = [from_bits(v) for v in values]
            ulp = binary_ulp
        else:
            b = mpf(base)
            got = [mpf(v) for v in values]
            ulp = decimal_ulp
        for index, value in enumerate(got):
            exact = b ** (-n if index == 4 else n)
            distance = abs(value - exact) / ulp(exact)
            entry = stats.setdefault((kind, index), {"worst": mpf(0), "at": None, "sum": mpf(0), "count": 0, "misrounded": 0,
                                                     "bands": {}})
            entry["sum"] += distance
            entry["count"] += 1
            if distance > mpf("0.5"):
                entry["misrounded"] += 1
            if distance > entry["worst"]:
                entry["worst"], entry["at"] = distance, (rate, n)
            band = "1-12" if n <= 12 else "13-120" if n <= 120 else "121-360"
            entry["bands"][band] = max(entry["bands"].get(band, mpf(0)), distance)
    for kind in ("D", "Q"):
        print("Double" if kind == "D" else "RealDecimal128")
        for index, name in enumerate(METHODS):
            e = stats[(kind, index)]
            bands = "  ".join(f"n {k}: {float(v):.2f}" for k, v in e["bands"].items())
            print(f"  {name:18s} worst {float(e['worst']):8.3f} at r={e['at'][0]} n={e['at'][1]:3d}  mean {float(e['sum'] / e['count']):.3f}  "
                  f"not correctly rounded {e['misrounded']:5d} of {e['count']}  | {bands}")


if __name__ == "__main__":
    main()
