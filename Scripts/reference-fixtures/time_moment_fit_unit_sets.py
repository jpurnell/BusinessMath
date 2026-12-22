"""Time `DistributionMomentFit.init` on every moment set the unit tests use, per type, one process per fit.

The sets are the 72 draws of `MomentFitTerminationTests` (printed by `decimal-sweep moment-fit-draws`), the eight sets of
`Fixtures/momentFitBands.json`, the 40 margin sets and 4 line sets of `Fixtures/momentFitMargins.json`, and the 50 sets of `Fixtures/momentFitLine.json`. Each is fitted in `Double` and in `RealDecimal128` by `decimal-sweep moment-fit-time`, which
applies the termination test's assertions (a fit reproduces the moments to 1e-8; a refusal is `impossibleMoments` at or below
`skewness^2 + 1`, or `didNotConverge` only where a fit is not required). A fit that takes longer than --case-seconds is killed
and counted TIMEOUT, so the run is bounded by twice the number of sets times --case-seconds. Exit status is 1 if any set violates an assertion.

Until 2026-12-16 the termination test skipped the eight draws within 1e-3 of the boundary (22 to 57 s each in `Double`, past
120 s in decimal, each refused with `didNotConverge`) and this was where they ran. They now fit in milliseconds in both types
and the test runs all 72; this script remains the per-type timing of every set the unit tests use, in `RealDecimal128` too.

Usage: time_moment_fit_unit_sets.py [--release] [--no-build] [--case-seconds N]
Debug build by default (the unit tests' build); --release for the optimised one. No other arguments.
"""

import argparse
import json
import statistics
import subprocess
import sys
import time
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parents[2]
FIXTURE = REPOSITORY / "Tests" / "BusinessMathTests" / "Fixtures" / "momentFitBands.json"


def run(binary, arguments, seconds):
    """Return (wall seconds, stdout line or None on timeout)."""
    start = time.monotonic()
    try:
        done = subprocess.run([str(binary)] + arguments, capture_output=True, text=True, timeout=seconds)
    except subprocess.TimeoutExpired:
        return float(seconds), None
    return time.monotonic() - start, done.stdout.strip()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--release", action="store_true")
    parser.add_argument("--no-build", action="store_true")
    parser.add_argument("--case-seconds", type=int, default=120)
    options = parser.parse_args()
    configuration = "release" if options.release else "debug"
    if not options.no_build:
        built = subprocess.run(["swift", "build", "-c", configuration, "--product", "decimal-sweep"], cwd=REPOSITORY)
        if built.returncode != 0:
            return 2
    binary = REPOSITORY / ".build" / configuration / "decimal-sweep"

    sets = []
    drawn = subprocess.run([str(binary), "moment-fit-draws"], capture_output=True, text=True, check=True).stdout.splitlines()
    for line in drawn:
        index, band, must, skewness, kurtosis = line.split("\t")
        margin = float(kurtosis) - (float(skewness) ** 2 + 1)
        sets.append((f"draw {index} {band} (margin {margin:.2e})", must, skewness, kurtosis))
    fixture = json.loads(FIXTURE.read_text())
    seen = set()
    for case in fixture["cases"]:
        parameters = case["parameters"]
        key = (parameters["skewness"], parameters["kurtosis"])
        if key not in seen:
            seen.add(key)
            sets.append((f"fixture {case['label']}", "1", key[0], key[1]))

    margins = subprocess.run([str(binary), "moment-fit-margins"], capture_output=True, text=True, check=True).stdout.splitlines()
    for line in margins:
        band, skewness, margin, kurtosis = line.split("\t")
        sets.append((f"margin {band} ({float(margin):.2e})", "1", skewness, kurtosis))
    margin_fixture = json.loads((FIXTURE.parent / "momentFitMargins.json").read_text())
    for row in margin_fixture["lineSets"]:
        sets.append((f"line set, {row['gap']} below the line", "1", row["skewness"], row["kurtosis"]))

    line_fixture = json.loads((FIXTURE.parent / "momentFitLine.json").read_text())
    for row in line_fixture["sets"]:
        sets.append((f"line fixture, skewness {row['skewness']}, {row['gap']} {'above' if row['family'] == 'unbounded' else 'below'} the line",
                     "1", row["skewness"], row["kurtosis"]))

    rows = []
    for label, must, skewness, kurtosis in sets:
        for kind in ("double", "decimal"):
            seconds, line = run(binary, ["moment-fit-time", kind, must, skewness, kurtosis], options.case_seconds)
            status = "TIMEOUT" if line is None else (line.split("\t") + ["?"])[1]
            rows.append((kind, seconds, status, label, skewness, kurtosis))

    print(f"build: {configuration}; {len(sets)} moment sets, {options.case_seconds} s per fit")
    for kind in ("double", "decimal"):
        times = sorted(row[1] for row in rows if row[0] == kind)
        p90 = times[min(len(times) - 1, int(0.9 * len(times)))]
        print(f"{kind}: {len(times)} fits, median {statistics.median(times):.3f} s, 90th percentile {p90:.3f} s, "
              f"total {sum(times):.1f} s")
        for row in sorted((row for row in rows if row[0] == kind), key=lambda row: -row[1])[:10]:
            print(f"  {row[1]:9.3f} s  {row[2]:28s} {row[3]}  skewness {row[4]} kurtosis {row[5]}")
    violations = [row for row in rows if row[2].startswith("VIOLATION") or row[2] == "?"]
    timeouts = [row for row in rows if row[2] == "TIMEOUT"]
    print(f"{len(violations)} violations, {len(timeouts)} timeouts")
    for row in violations:
        print("  VIOLATION", row)
    return 1 if violations else 0


if __name__ == "__main__":
    sys.exit(main())
