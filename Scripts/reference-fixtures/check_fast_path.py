#!/usr/bin/env python3
"""Check RealDecimal128's fast paths against mpmath, line by line, and write the committed fixture.

    swift build -c release --product decimal-sweep
    PYTHONPATH=<mpmath> python3 check_fast_path.py --bin .build/release/decimal-sweep            # the canonical run
    PYTHONPATH=<mpmath> python3 check_fast_path.py --bin ... --only exp,log --count 20000
    PYTHONPATH=<mpmath> python3 check_fast_path.py --bin ... --widen 60                          # the seam
    PYTHONPATH=<mpmath> python3 check_fast_path.py --bin ... --fixture                           # rewrite the fixture

This script draws nothing. The arguments come from `decimal-sweep ziv <function> <seed> <count>`
(`Sources/DecimalSweep/ZivDifferential.swift`): a fixed list of structured points, then draws from
SwiftDeterminism's generator by the documented rules of `SweepDraws.swift`. The seed and count are the
literals below, so the same command checks the same arguments on any machine.

For every argument the executable prints the fast path's raw 192-bit estimate with the error bound it
claims, the rounding that bound proved (if it proved one), the reference value (`Wide`, 100 digits) and
what the public function returned before the fast paths. This script computes the exact value at 120
digits and reports, per function:

- estimated / decided: arguments the fast path computed, and those whose rounding its bound proved;
- range: estimated arguments whose result the rounding test does not handle (a subnormal or overflowing
  result, or one outside the table of powers of ten); the reference path answers those by design;
- undecided: the measured share of the remaining estimated arguments that the bound did not decide (the
  fallback rate), beside the share the window widths predict (the executable's own figure, a mean over
  every estimated argument);
- bound: the largest observed error of an estimate as a fraction of its claimed bound. Above 1 the bound
  is FALSE and the exit status is 1;
- fast wrong: decided results that are not the correctly rounded value. Any makes the exit status 1;
- public wrong: results of the public function (the fast result, or the reference where the bound did
  not decide) that are not correctly rounded, among results that are finite, nonzero and not subnormal;
- previous wrong: the same count for the function as it was before, which is the list of last digits
  that change. `--changes FILE` writes them, one per line.

`--widen N` weakens every bound by N bits. The decided results must still be correct, and the undecided
share must follow the wider window: that exercises the undecided branch, which the true bounds reach
about once in 10^17 random arguments.

`--tighten N` judges each estimate against a bound N bits tighter than the one it claims. It exists to
show that the bound check can fail: the true errors are within a few bits of the claims, so a handful of
bits must make it report BOUND FALSE (recorded in DECIMAL_READINESS.md).

`--fixture` writes Tests/BusinessMathTests/Fixtures/decimalFastPath.json: every structured point and the
first 1,200 draws of the canonical run, each with the correctly rounded value from mpmath (never from the library).
"""

import argparse
import json
import subprocess
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf, fabs, floor, log10

sys.path.insert(0, str(Path(__file__).resolve().parent))
import decimal_sweep_tool  # noqa: E402

mp.dps = 120

SEED = 20261221
COUNT = 200000
FIXTURE_DRAWS = 1200
"""Draws per function in the fixture, after the structured points: `--fixture` runs with this count, and
the first draws of a longer run are the same draws, so the fixture is a subset of the canonical run."""

FUNCTIONS = {
    "exp": mpmath.exp,
    "log": mpmath.log,
    "logGamma": lambda x: mpmath.loggamma(x),
    "erf": mpmath.erf,
    "erfc": mpmath.erfc,
}

LARGEST = (mpf(10) ** 34 - 1) * mpf(10) ** 6111
OVERFLOW_EDGE = LARGEST + mpf(10) ** 6111 / 2
SMALLEST_NORMAL = mpf(10) ** -6143
FIXTURE = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "decimalFastPath.json"


def exact(name, argument):
    """The exact value as an mpf, or None where the function has none (a pole, a non-real result, or a
    non-finite argument)."""
    try:
        x = mpf(argument)
        if not mpmath.isfinite(x):
            return None
        if name == "log" and x <= 0:
            return None
        if name == "logGamma" and x <= 0:
            return None
        value = FUNCTIONS[name](x)
    except (ValueError, ZeroDivisionError):
        return None
    if isinstance(value, mpmath.mpc):
        if value.imag != 0:
            return None
        value = value.real
    return value if mpmath.isfinite(value) else None


def last_place(value):
    """The spacing of 34-digit decimals at `value`."""
    return mpf(10) ** (int(floor(log10(fabs(value)))) - 33)


def error_in_last_places(text, value):
    """|text - value| in units of the last place of `value`, or None if `text` is not a finite number."""
    lowered = text.lower()
    if "nan" in lowered or "inf" in lowered:
        return None
    return fabs(mpf(text) - value) / last_place(value)


def estimate_error(words, value):
    """(error / claimed bound) for an estimate line `sign exponent high middle low shift kind bound`."""
    sign, exponent, high, middle, low, shift, kind, bound = words
    significand = (int(high, 16) << 128) | (int(middle, 16) << 64) | int(low, 16)
    with mp.workdps(260):
        magnitude = mpmath.ldexp(mpf(significand), int(exponent) - 192) * mpf(10) ** int(shift)
        estimate = -magnitude if sign == "-" else magnitude
        error = fabs(estimate - value)
        if kind == "R":
            claimed = fabs(value) * mpf(2) ** -int(bound)
        else:
            claimed = mpf(2) ** int(bound) * mpf(10) ** int(shift)
        return error / claimed


def rounded_text(value):
    """`value` rounded half to even to 34 significant digits, as `coefficient` `e` `exponent` with a
    34-digit whole coefficient. Refuses a value within 1e-60 of a last place of a rounding boundary, which
    120 digits would not settle."""
    exponent = int(floor(log10(fabs(value)))) - 33
    scaled = fabs(value) / mpf(10) ** exponent
    whole = int(floor(scaled))
    fraction = scaled - whole
    if fabs(fraction - mpf("0.5")) < mpf(10) ** -60:
        raise ValueError("too close to a rounding boundary for a fixture")
    coefficient = whole + 1 if fraction > mpf("0.5") else whole
    if coefficient == 10 ** 34:
        coefficient, exponent = 10 ** 33, exponent + 1
    return ("-" if value < 0 else "") + f"{coefficient}e{exponent}"


def check(binary, name, count, widen, changes, fixture_cases, tighten=0):
    command = [str(binary), "ziv", name, str(SEED), str(count)] + ([str(widen)] if widen else [])
    done = subprocess.run(command, capture_output=True, text=True)
    if done.returncode not in (0, 1):
        raise RuntimeError(f"decimal-sweep ziv {name} failed: {done.stderr}")
    lines = [line for line in done.stdout.splitlines() if line]
    summary_line = lines[-1]
    rows = [line.split("\t") for line in lines if not line.startswith("#")]
    regions = [line[len("# region "):] for line in lines if line.startswith("# region ")]
    predicted = float(summary_line.split()[-1])

    result = {"rows": len(rows), "estimated": 0, "decided": 0, "bound": mpf(0), "bound_at": "",
              "fast_wrong": [], "public_wrong": [], "previous_wrong": 0, "compared": 0, "bound_false": [],
              "predicted": predicted, "reference_mismatch": 0, "range": 0, "undecided": 0, "regions": regions}
    for index, (function, argument, estimate, fast, units, reference, previous) in enumerate(rows):
        value = exact(name, argument)
        if estimate != "-":
            result["estimated"] += 1
            if value is None or value == 0:
                result["bound_false"].append((argument, "an estimate where the exact value is not a nonzero number"))
            else:
                ratio = estimate_error(estimate.split(" "), value) * mpf(2) ** tighten
                if ratio > result["bound"]:
                    result["bound"], result["bound_at"] = ratio, argument
                if ratio > 1:
                    result["bound_false"].append((argument, mpmath.nstr(ratio, 6)))
        if estimate != "-" and fast == "-":
            result["range" if units == "0" else "undecided"] += 1
        if fast != "-":
            result["decided"] += 1
            error = error_in_last_places(fast, value) if value is not None and value != 0 else None
            if error is None or error >= mpf("0.5"):
                result["fast_wrong"].append((argument, fast))
            if fast != reference:
                result["reference_mismatch"] += 1
        public = fast if fast != "-" else reference
        ordinary = value is not None and value != 0 and SMALLEST_NORMAL <= fabs(value) < OVERFLOW_EDGE
        if ordinary:
            result["compared"] += 1
            error = error_in_last_places(public, value)
            if error is None or error >= mpf("0.5"):
                result["public_wrong"].append((argument, public))
            before = error_in_last_places(previous, value)
            if before is None or before >= mpf("0.5"):
                result["previous_wrong"] += 1
                if changes is not None:
                    changes.write(f"{name}\t{argument}\t{previous}\t{public}\n")
            if fixture_cases is not None:
                try:
                    fixture_cases.append({"function": name, "x": argument, "value": rounded_text(value)})
                except ValueError:
                    pass
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--only", help="comma-separated function names (default: all five)")
    parser.add_argument("--bin", help="a built decimal-sweep (default: build it)")
    parser.add_argument("--count", type=int, default=COUNT, help=f"draws per function (default {COUNT})")
    parser.add_argument("--widen", type=int, default=0, help="weaken every bound by this many bits")
    parser.add_argument("--tighten", type=int, default=0,
                        help="judge every estimate against a bound this many bits tighter than it claims")
    parser.add_argument("--regions", action="store_true",
                        help="also print each region's counts (the executable's own, no reference needed)")
    parser.add_argument("--changes", help="write the arguments whose last digit changes to this file")
    parser.add_argument("--fixture", action="store_true", help="rewrite decimalFastPath.json")
    options = parser.parse_args()
    binary = Path(options.bin) if options.bin else decimal_sweep_tool.build_tool()
    names = options.only.split(",") if options.only else list(FUNCTIONS)
    changes = open(options.changes, "w") if options.changes else None
    fixture_cases = [] if options.fixture else None

    draws = FIXTURE_DRAWS if options.fixture else options.count
    print(f"mpmath {mpmath.__version__} at {mp.dps} digits, seed {SEED}, {draws} draws per function"
          + (f", every bound weakened by {options.widen} bits" if options.widen else ""))
    print(f"{'function':10}{'arguments':>10}{'estimated':>10}{'decided':>9}{'range':>7}{'undecided':>11}{'predicted':>11}"
          f"{'bound':>10}{'fast wrong':>11}{'public wrong':>13}{'previous wrong':>15}")
    failed = False
    for name in names:
        result = check(binary, name, draws, options.widen, changes, fixture_cases, options.tighten)
        in_range = result["estimated"] - result["range"]
        share = result["undecided"] / in_range if in_range else 0.0
        print(f"{name:10}{result['rows']:>10}{result['estimated']:>10}{result['decided']:>9}{result['range']:>7}{share:>11.3g}"
              f"{result['predicted']:>11.3g}{mpmath.nstr(result['bound'], 4):>10}{len(result['fast_wrong']):>11}"
              f"{len(result['public_wrong']):>13}{result['previous_wrong']:>15}")
        print(f"  largest error over bound at {result['bound_at']}; {result['compared']} results compared; "
              f"{result['reference_mismatch']} decided results differ from the reference")
        if options.regions:
            for region in result["regions"]:
                print(f"    {region}")
        for argument, detail in result["bound_false"][:10]:
            print(f"  BOUND FALSE at {argument}: {detail}")
        for argument, got in result["fast_wrong"][:10]:
            print(f"  FAST WRONG at {argument}: {got}")
        for argument, got in result["public_wrong"][:10]:
            print(f"  public wrong at {argument}: {got}")
        if result["bound_false"] or result["fast_wrong"]:
            failed = True
    if changes is not None:
        changes.close()
    if fixture_cases is not None:
        FIXTURE.write_text(json.dumps({"cases": fixture_cases}, indent=1, sort_keys=True) + "\n")
        print(f"wrote {len(fixture_cases)} cases to {FIXTURE}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
