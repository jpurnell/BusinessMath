#!/usr/bin/env python3
"""The list of every input class where the new pow differs from the old (2026-12-31; POW_CORRECTLY_ROUNDED.md 11).

    python3 pow_changes.py RUN_DIR OUT_PREFIX

Reads `chk-*-changes.tsv` (pow_oracle.py check) and writes OUT_PREFIX.md (a table per class: how many results moved,
by how many units of the old result's error against the correctly rounded value, and the kinds of change that are not
a number of units) and OUT_PREFIX.tsv (every changed result, all classes).
"""
import collections
import glob
import os
import sys


def bucket(u):
    if u <= 1:
        return "1"
    if u <= 2:
        return "2"
    if u <= 5:
        return "3-5"
    if u <= 25:
        return "6-25"
    return ">25"


def main(run, prefix):
    rows = []
    for path in sorted(glob.glob(os.path.join(run, "chk-*-changes.tsv"))):
        with open(path) as f:
            next(f)
            rows.extend(line.rstrip("\n").split("\t") for line in f if line.strip())
    by_class = collections.defaultdict(collections.Counter)
    for r in rows:
        cls, note = r[0], r[5]
        try:
            u = float(note)
            by_class[cls]["units " + bucket(u)] += 1
            by_class[cls]["value"] += 1
        except ValueError:
            old, new = r[3], r[4]
            if note.startswith("old and new"):
                by_class[cls]["special (unchanged, differs from IEEE 754)"] += 1
                continue
            if old.lstrip("+-") == new.lstrip("+-") or (old in ("inf", "-inf") and new in ("inf", "-inf")) or \
                    (old.split(":")[1:2] == new.split(":")[1:2] == ["0"]):
                by_class[cls]["sign (negative base, odd whole exponent past Int)"] += 1
            else:
                by_class[cls]["other: " + note[:40]] += 1
            by_class[cls]["value"] += 1
    keys = ["units 1", "units 2", "units 3-5", "units 6-25", "units >25"]
    with open(prefix + ".md", "w") as f:
        f.write("| class | results changed | old off by 1 unit | 2 | 3-5 | 6-25 | >25 | other changes |\n")
        f.write("|---|---|---|---|---|---|---|---|\n")
        for cls in sorted(by_class):
            c = by_class[cls]
            other = "; ".join(f"{k}: {v}" for k, v in sorted(c.items()) if not k.startswith("units") and k != "value")
            f.write(f"| {cls} | {c['value']} | " + " | ".join(str(c[k]) for k in keys) + f" | {other} |\n")
    with open(prefix + ".tsv", "w") as f:
        f.write("class\tx\ty\told\tnew\told_error_units_or_note\n")
        for r in rows:
            f.write("\t".join(r) + "\n")
    print(open(prefix + ".md").read())


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
