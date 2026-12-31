#!/usr/bin/env python3
"""Old-vs-new result classes on the review's enumerated edge grid. Draws nothing.

    python3 edge_transitions.py EDGE.tsv OLD.tsv NEW.tsv OUT.txt

EDGE.tsv is the review's `edge_grid.py` output; OLD and NEW are `ReviewTVM` results (index, decimal, double). Each
result is classed as nan, inf, -inf, zero, finite or throw (the harness writes `throw`), and every change of class from
old to new is counted per function and type, with up to three examples.
"""
import sys


def cls(text):
    t = text.strip().lower()
    if t in ("throw", "error"):
        return "throw"
    if t in ("nan", "-nan"):
        return "nan"
    if t in ("inf", "+inf", "infinity"):
        return "inf"
    if t in ("-inf", "-infinity"):
        return "-inf"
    try:
        v = float(t)
    except ValueError:
        return t
    if v == 0:
        return "zero"
    return "finite"


def read(path):
    out = {}
    for line in open(path):
        f = line.rstrip("\n").split("\t")
        if len(f) >= 3:
            out[int(f[0])] = f[1:3]
    return out


def main(edge, old_path, new_path, out_path):
    cases = {}
    for line in open(edge):
        f = line.rstrip("\n").split("\t")
        cases[int(f[0])] = (f[1], f[2])
    old, new = read(old_path), read(new_path)
    groups = {}
    for i, (fn, args) in cases.items():
        if i not in old or i not in new:
            continue
        for col, kind in ((0, "decimal"), (1, "binary")):
            a, b = cls(old[i][col]), cls(new[i][col])
            if a != b:
                g = groups.setdefault((fn, kind, a, b), [])
                g.append(f"{args} | old {old[i][col]} | new {new[i][col]}")
    with open(out_path, "w") as out:
        for key in sorted(groups):
            fn, kind, a, b = key
            out.write(f"{len(groups[key]):6d}  {fn:20s} {kind:8s} {a:>7s} -> {b}\n")
            for ex in groups[key][:3]:
                out.write(f"           {ex}\n")


if __name__ == "__main__":
    main(*sys.argv[1:5])
