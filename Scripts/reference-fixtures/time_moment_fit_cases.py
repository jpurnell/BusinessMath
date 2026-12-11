"""Time the Swift `decimal-sweep family MomentFit[Double]` executable alone, case by case, with no oracle.

The library's cost and the Python oracle's cost were mixed in one sweep, and the Double sweep never finished.
This separates them: it runs the executable, stamps each output line, and prints the seconds each case took.
A case that prints nothing for CASE_SECONDS is killed and recorded TIMEOUT, and the run restarts at the next case,
so no wait is unbounded (the whole run is bounded by cases * CASE_SECONDS). Draws only come from the executable.

Usage: time_moment_fit_cases.py [--double] [--bin PATH] [--seed N] [--per-region N] [--case-seconds N]
Prints `case seconds status` and a summary (cases, refused, timeouts, slowest, total).
"""

import argparse
import queue
import subprocess
import sys
import threading
import time
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parents[2]


def run_from(binary, name, seed, per_region, start, case_seconds):
    """Yield (case index, seconds, refused) for each case from `start`; returns the index of a timed-out case or None."""
    process = subprocess.Popen([str(binary), "family", name, str(seed), str(per_region), str(start)],
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    lines = queue.Queue()

    def read():
        for line in process.stdout:
            lines.put(line.rstrip("\n"))
        lines.put(None)

    threading.Thread(target=read, daemon=True).start()
    rows = []
    mark = time.monotonic()
    next_case = start
    while True:
        try:
            line = lines.get(timeout=case_seconds)
        except queue.Empty:
            process.kill()
            process.wait()
            return rows, next_case
        now = time.monotonic()
        if line is None:
            process.wait()
            return rows, None
        words = line.split(" ")
        rows.append((int(words[2]), now - mark, "REFUSED" in words[4:] or "INIT_FAILED" in words))
        mark = now
        next_case = int(words[2]) + 1


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--double", action="store_true")
    parser.add_argument("--bin", default=str(REPOSITORY / ".build" / "release" / "decimal-sweep"))
    parser.add_argument("--seed", type=int, default=20261212)
    parser.add_argument("--per-region", type=int, default=100)
    parser.add_argument("--case-seconds", type=int, default=60)
    options = parser.parse_args()
    name = "MomentFitDouble" if options.double else "MomentFit"
    total = 5 * options.per_region
    start, results = 0, {}
    while start < total:
        rows, stuck = run_from(Path(options.bin), name, options.seed, options.per_region, start, options.case_seconds)
        for index, seconds, refused in rows:
            results[index] = (seconds, "REFUSED" if refused else "ok")
        if stuck is None:
            break
        results[stuck] = (float(options.case_seconds), "TIMEOUT")
        start = stuck + 1
    for index in sorted(results):
        print(index, f"{results[index][0]:.3f}", results[index][1])
    seconds = [value[0] for value in results.values()]
    statuses = [value[1] for value in results.values()]
    print(f"{name}: {len(results)} of {total} cases, {statuses.count('REFUSED')} refused, {statuses.count('TIMEOUT')} timed out "
          f"(>{options.case_seconds}s), slowest {max(seconds):.3f}s, total {sum(seconds):.1f}s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
