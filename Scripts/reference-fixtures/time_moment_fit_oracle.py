"""Time the sweep's independent MomentFit oracle (the shape solve in `moment_fit`), parameter set by parameter set.

The family's sweep did not finish in `Double`. The executable alone takes under a second there (`time_moment_fit_cases.py`),
so this measures the other half: how long `build_oracle` takes for each distinct parameter set the sweep draws. Each set runs
in its own child process that is killed after SET_SECONDS, so nothing here waits without a bound; a set that is killed is
printed as TIMEOUT. At most `--jobs` run at once.

Usage: time_moment_fit_oracle.py [--double] [--bin PATH] [--set-seconds N] [--jobs N] [--only-region R]
"""

import argparse
import multiprocessing
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import sweep_decimal_families as sweep  # noqa: E402

REPOSITORY = Path(__file__).resolve().parents[2]


def build(raw, in_double, queue):
    sweep.mp.dps = sweep.DPS
    mark = time.monotonic()
    try:
        sweep.build_oracle("MomentFit", raw, in_double)
        queue.put(("ok", time.monotonic() - mark, ""))
    except Exception as problem:  # noqa: BLE001 - reported, not hidden
        queue.put(("raised", time.monotonic() - mark, f"{type(problem).__name__}: {str(problem)[:80]}"))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--double", action="store_true")
    parser.add_argument("--bin", default=str(REPOSITORY / ".build" / "release" / "decimal-sweep"))
    parser.add_argument("--set-seconds", type=int, default=120)
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--only-region", type=int, default=None)
    options = parser.parse_args()
    name = "MomentFitDouble" if options.double else "MomentFit"
    sets = {}
    for line in sweep.argument_lines(Path(options.bin), name, sweep.PER_REGION):
        words = line.split(" ")
        region = int(words[1])
        raw = dict(word.split("=", 1) for word in words[3:7])
        if options.only_region is None or options.only_region == region:
            sets.setdefault((region, tuple(sorted(raw.items()))), int(words[2]))
    pending = sorted(sets.items(), key=lambda item: item[1])
    running, rows = [], []
    context = multiprocessing.get_context("fork")
    while pending or running:
        while pending and len(running) < options.jobs:
            (region, items), first_case = pending.pop(0)
            queue = context.Queue()
            process = context.Process(target=build, args=(dict(items), options.double, queue))
            process.start()
            running.append((process, queue, region, first_case, items, time.monotonic()))
        time.sleep(0.2)
        for entry in list(running):
            process, queue, region, first_case, items, began = entry
            if not queue.empty():
                status, seconds, note = queue.get()
                rows.append((first_case, region, status, seconds, note, items))
            elif time.monotonic() - began > options.set_seconds:
                rows.append((first_case, region, "TIMEOUT", float(options.set_seconds), "", items))
            elif process.is_alive():
                continue
            else:
                rows.append((first_case, region, "died", time.monotonic() - began, f"exit {process.exitcode}", items))
            if process.is_alive():
                process.kill()
            process.join()
            running.remove(entry)
    for first_case, region, status, seconds, note, items in sorted(rows):
        values = dict(items)
        print(first_case, region, status, f"{seconds:.2f}", note,
              " ".join(f"{key}={values[key][:12]}" for key in ("skewness", "kurtosis")))
    seconds = [row[3] for row in rows]
    statuses = [row[2] for row in rows]
    print(f"{name} oracle: {len(rows)} parameter sets, {statuses.count('raised')} raised, {statuses.count('TIMEOUT')} timed out "
          f"(>{options.set_seconds}s), {statuses.count('died')} died, slowest {max(seconds):.1f}s, total {sum(seconds):.1f}s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
