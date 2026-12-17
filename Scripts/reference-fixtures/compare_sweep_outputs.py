#!/usr/bin/env python3
"""Compare two saved runs of the decimal sweeps and list every row that moved (2026-12-16).

    python3 compare_sweep_outputs.py BEFORE_DIR AFTER_DIR [THRESHOLD]

Each directory holds the outputs of one acceptance run, under the names

    functions.txt     sweep_decimal_functions.py
    solvers_dec.txt   sweep_decimal_solvers.py
    solvers_dbl.txt   sweep_decimal_solvers.py --double
    families_dec.txt  sweep_decimal_families.py
    families_dbl.txt  sweep_decimal_families.py --double

and a missing file is skipped. The output is one line per row that moved by more than `THRESHOLD` (default 0.1) digits,
in either direction, with the digits before and after and the change (negative is a loss). The family tables are the
final summary (`Family  function  cases  failed  ...  worst rel  digits`), the solver tables are the per-region rows
(keyed by function and region), and the function table's `worst ulp` is converted to a change in digits as
`-log10(after / before)`, since a larger worst error is a loss. A row present in only one run is listed as such. The
exit status is 1 when any row lost more than 0.5 digit, so the acceptance rule can be read off it. This script draws
nothing and reads no oracle: it only reads the two sets of printed tables.
"""

import math
import re
import sys
from pathlib import Path

FAMILY_ROW = re.compile(r"^(\S+)\s+(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\S+)\s+(\S+)$")
SOLVER_SECTION = re.compile(r"^(\w+) \((\d+) cases\)$")
SOLVER_ROW = re.compile(r"^(.*?)\s+(\d+)\s+(\d+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)$")
FUNCTION_ROW = re.compile(r"^(\w+)\s+(\d+)\s+(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)")


def number(text):
    try:
        return float(text)
    except ValueError:
        return math.nan


def read_families(path):
    rows = {}
    for line in path.read_text().splitlines():
        match = FAMILY_ROW.match(line)
        if match and match.group(2) in ("pdf", "cdf", "quantile", "pmf", "mean", "variance", "sample"):
            rows[f"{match.group(1)} {match.group(2)}"] = (number(match.group(7)), int(match.group(4)))
    return rows


def read_solvers(path):
    rows, section = {}, None
    for line in path.read_text().splitlines():
        header = SOLVER_SECTION.match(line)
        if header:
            section = header.group(1)
            continue
        match = SOLVER_ROW.match(line)
        if section and match and not line.startswith("region"):
            rows[f"{section} | {match.group(1).strip()}"] = (number(match.group(6)), int(match.group(3)))
    return rows


def read_functions(path):
    rows = {}
    for line in path.read_text().splitlines():
        match = FUNCTION_ROW.match(line)
        if match and match.group(1) not in ("function", "anomalies"):
            rows[match.group(1)] = (number(match.group(3)), 0)
    return rows


def compare(label, before, after, threshold, higher_is_worse):
    """Print the moved rows; returns the number that lost more than half a digit."""
    lost = 0
    for key in sorted(set(before) | set(after)):
        if key not in before or key not in after:
            print(f"  {label} {key}: only in {'before' if key in before else 'after'}")
            continue
        (was, was_failed), (now, now_failed) = before[key], after[key]
        if math.isnan(was) or math.isnan(now):
            change = 0.0 if (math.isnan(was) and math.isnan(now)) else math.nan
        elif higher_is_worse:
            change = -math.log10(now / was) if now > 0 and was > 0 else 0.0
        else:
            change = now - was
        moved = math.isnan(change) or abs(change) > threshold or was_failed != now_failed
        if moved:
            flag = "  LOSS > 0.5" if (math.isnan(change) or change < -0.5) else ""
            print(f"  {label} {key}: {was} -> {now} ({change:+.2f} digits), failed {was_failed} -> {now_failed}{flag}")
        if math.isnan(change) or change < -0.5:
            lost += 1
    return lost


def main():
    before_dir, after_dir = Path(sys.argv[1]), Path(sys.argv[2])
    threshold = float(sys.argv[3]) if len(sys.argv) > 3 else 0.1
    lost = 0
    for name, reader, higher_is_worse in (("functions.txt", read_functions, True), ("solvers_dec.txt", read_solvers, False),
                                          ("solvers_dbl.txt", read_solvers, False), ("families_dec.txt", read_families, False),
                                          ("families_dbl.txt", read_families, False)):
        before_path, after_path = before_dir / name, after_dir / name
        if not before_path.exists() or not after_path.exists():
            print(f"{name}: skipped (missing)")
            continue
        print(f"{name}:")
        lost += compare(name.split(".")[0], reader(before_path), reader(after_path), threshold, higher_is_worse)
    print(f"{lost} rows lost more than 0.5 digit")
    return 1 if lost else 0


if __name__ == "__main__":
    sys.exit(main())
