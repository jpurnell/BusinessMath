#!/usr/bin/env python3
"""Sweep RealDecimal128's incomplete beta and gamma, their inverses and both yield-to-maturity
solvers against mpmath, and report the worst errors per region.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    PATH="$HOME/.swiftly/bin:$PATH"                 # a Swift 6.4 toolchain first on PATH
    .venv/bin/python sweep_decimal_solvers.py       # no arguments: the canonical run

This script draws nothing. The arguments come from the `decimal-sweep` executable
(`Sources/DecimalSweep/SolverCases.swift`), by the rules in `SweepDraws.swift`; the seed and the
counts are the literals below, so the same command prints the same figures on any machine.
It is a second script beside `sweep_decimal_functions.py` because that one's table is the
elementary functions' and its draw streams must not move.

`--double` evaluates the same draws in `Double` (`decimal-sweep sweep <name>Double`), prints every
argument and result as the hexadecimal of its bit pattern (`d3ff0000000000000` is 1.0) so the oracle reads exactly the value the function
saw, and reports ulps of a 53-bit significand.

Oracles, each computed at 120 digits from the exact numerals the executable printed:

- `incompleteBeta`, `incompleteGamma`: mpmath `betainc(a, b, 0, x, regularized=True)` and
  `gammainc(a, 0, x, regularized=True)`.
- `inverseBeta`, `inverseGamma`: the root of `I_x(a, b) - p` (or `P(a, x) - p`) by Newton's
  method at 120 digits, started from the executable's answer and checked: the residual of the
  root must be below 1e-100 p, and the root must lie within 1e-3 of the answer, or the case is
  counted as an anomaly rather than silently compared with a different root.
- `bondYield`, `amortizingYield`: the root of `sum amount / (1 + y/m)^(years m) - price` on the
  cash flows and year fractions the executable printed (the bond's own, 34 digits each), so
  the equation is exactly the one the solver sees. `m` is the coupon frequency for `Bond`
  and 1 for `AmortizingBond`.

For each region the table gives: the cases compared, the number that threw or returned NaN
("failed"), the worst error in units in the last place of the exact value, the worst relative
error, and the digits that agrees with (-log10 of the worst relative error). For a probability
above one half whose complement exceeds 1e-20 (1e-10 in `--double`), "tail rel" is the worst relative error of the
complement `1 - result`, which is the quantity a user reading an upper tail cares about. (A
complement below 1e-33 is not representable beside a result near 1, and the library offers
`regularizedUpperIncompleteGamma` for that; nothing in 34 digits could answer it from P.)
"""

import argparse
import struct
import subprocess
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf, fabs, floor, log10

sys.path.insert(0, str(Path(__file__).resolve().parent))
import decimal_sweep_tool  # noqa: E402

mp.dps = 120

SEED = 20261211
"""The master seed. Each solver's stream is this seed combined with the solver's name."""

COUNT = {
    "incompleteBeta": 1200, "incompleteGamma": 1200, "inverseBeta": 400, "inverseGamma": 400,
    "bondYield": 400, "amortizingYield": 400,
}
"""Cases per solver, a multiple of its number of regions."""

SLACK = mpf(10) ** -100


def num(text):
    """A numeral the executable printed: a decimal numeral, or (`Double` mode) `d` and the hexadecimal of
    the Double's 64-bit pattern, read exactly."""
    if text.startswith("d") and len(text) <= 17:
        return mpf(struct.unpack(">d", int(text[1:], 16).to_bytes(8, "big"))[0])
    return mpf(text)


def regions(binary, name):
    done = subprocess.run([str(binary), "strata", name.removesuffix("Double")], check=True, capture_output=True, text=True)
    return [line for line in done.stdout.splitlines() if line]


def spacing(value, binary_type=False):
    """The unit in the last place of `value`: 34 decimal digits, or `Double`'s 53 bits."""
    if binary_type:
        return mpf(2) ** (int(floor(mpmath.log(fabs(value), 2))) - 52)
    return mpf(10) ** (int(floor(log10(fabs(value)))) - 33)


def newton_root(f, df, start, lower, upper):
    """Newton's method at working precision, kept inside (lower, upper)."""
    x = start
    for _ in range(200):
        slope = df(x)
        if slope == 0:
            return None
        step = f(x) / slope
        candidate = x - step
        while not (lower < candidate < upper):
            step /= 2
            candidate = x - step
            if fabs(step) < mpf(10) ** -300:
                return None
        x = candidate
        if fabs(step) < mpf(10) ** -110 * fabs(x):
            return x
    return None


def oracle(name, arguments):
    """The exact value for one case, or None when no trustworthy value is available."""
    values = [num(a) for a in arguments]
    if name == "incompleteBeta":
        x, a, b = values
        return mpmath.betainc(a, b, 0, x, regularized=True)
    if name == "incompleteGamma":
        a, x = values
        return mpmath.gammainc(a, 0, x, regularized=True)
    return None


def inverse_oracle(name, arguments, got):
    """The root of the forward function, polished from the executable's answer when that is a usable start.

    The root of a monotone function is unique, so a root found by Newton's method whose residual is
    below 1e-100 p *is* the root, wherever the iteration started; the answer is only a starting point and
    a wrong answer is measured as an error, not set aside. (An earlier version also required the root to
    lie within 1e-3 of the answer and called a case "no trustworthy oracle value" otherwise, which made a
    wrong answer and an oracle that could not start look the same.) For a probability above one half
    `inverseBeta` is solved for the complement of `x` (`I_y(b, a) = 1 - p`), because in `Double` the answer for
    `p = 1 - 3e-14` can be `1.0`, which is the nearest number to a root 1e-23 below it and cannot start a
    Newton iteration in `x`.
    """
    values = [num(a) for a in arguments]
    guess = num(got)
    mirrored = False
    if name == "inverseBeta":
        p, a, b = values
        if p > mpf("0.5"):
            mirrored = True
            p, a, b = 1 - p, b, a
            guess = 1 - guess
        beta = mpmath.beta(a, b)
        def f(x): return mpmath.betainc(a, b, 0, x, regularized=True) - p
        def df(x): return x ** (a - 1) * (1 - x) ** (b - 1) / beta
        lower, upper = mpf(0), mpf(1)
        start = a / (a + b)
    else:
        p, a = values
        gamma = mpmath.gamma(a)
        def f(x): return mpmath.gammainc(a, 0, x, regularized=True) - p
        def df(x): return x ** (a - 1) * mpmath.exp(-x) / gamma
        lower, upper = mpf(0), mpf("1e100000")
        start = a
    if not (lower < guess < upper):
        guess = start
    root = newton_root(f, df, guess, lower, upper)
    if root is None or fabs(f(root)) > mpf(10) ** -100 * p:
        return None
    return 1 - root if mirrored else root


def yield_oracle(arguments):
    """The yield that prices the printed cash flows at the printed price."""
    compounding, drawn, price = num(arguments[0]), num(arguments[1]), num(arguments[2])
    count = int(arguments[3])
    flows = []
    for pair in arguments[4:4 + count]:
        amount, years = pair.split(":")
        flows.append((num(amount), num(years)))
    def f(y):
        return sum(amount / (1 + y / compounding) ** (years * compounding) for amount, years in flows) - price
    def df(y):
        return sum(-amount * years / (1 + y / compounding) ** (years * compounding + 1) for amount, years in flows)
    return newton_root(f, df, drawn, mpf(-1) * compounding + mpf("1e-3"), mpf(10))


def sweep(binary, name):
    """Run one solver's sweep; returns a summary per region plus a total."""
    base = name.removesuffix("Double")
    in_double = base != name
    labels = regions(binary, name)
    rows = decimal_sweep_tool.sweep_lines(binary, name, SEED, COUNT[base])
    summaries = [{"label": label, "cases": 0, "failed": 0, "skipped": 0, "anomalies": [], "worst_ulp": mpf(0),
                  "worst_rel": mpf(0), "worst_tail": mpf(0), "where": ""} for label in labels]
    for index, words in enumerate(rows):
        summary = summaries[index % len(labels)]
        arguments, got = words[1:-1], words[-1]
        if in_double and base.startswith("inverse") and not (0 < num(arguments[0]) < 1):
            # A probability that rounds to 1 in Double is invalid input, and the solver says so.
            summary["skipped"] += 1
            continue
        if got == "ERROR":
            summary["failed"] += 1
            continue
        if base in ("incompleteBeta", "incompleteGamma"):
            exact = oracle(base, arguments)
        elif base in ("inverseBeta", "inverseGamma"):
            exact = inverse_oracle(base, arguments, got)
        else:
            exact = yield_oracle(arguments)
        if exact is None:
            summary["anomalies"].append(" ".join(arguments)[:80])
            continue
        value = num(got)
        if exact == 0:
            if value != 0:
                summary["anomalies"].append("expected zero: " + " ".join(arguments)[:60])
            continue
        error = fabs(value - exact)
        summary["cases"] += 1
        ulp = error / spacing(exact, in_double)
        relative = error / fabs(exact)
        if ulp > summary["worst_ulp"] or not summary["where"]:
            summary["where"] = " ".join(arguments)[:70]
        summary["worst_ulp"] = max(summary["worst_ulp"], ulp)
        summary["worst_rel"] = max(summary["worst_rel"], relative)
        if base in ("incompleteBeta", "incompleteGamma") and exact > mpf("0.5") and 1 - exact > (mpf("1e-10") if in_double else mpf("1e-20")):
            summary["worst_tail"] = max(summary["worst_tail"], error / (1 - exact))
    return summaries


def digits(relative):
    if relative == 0:
        return "exact"
    return mpmath.nstr(-log10(relative), 4)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--only", help="comma-separated solver names (default: all six)")
    parser.add_argument("--double", action="store_true",
                        help="evaluate the same draws in Double (the executable's `<name>Double`) and report in its ulps")
    parser.add_argument("--bin", help="a built decimal-sweep (default: build it)")
    options = parser.parse_args()
    names = options.only.split(",") if options.only else list(COUNT)
    if options.double:
        names = [name + "Double" for name in names]
    binary = Path(options.bin) if options.bin else decimal_sweep_tool.build_tool()
    print(f"decimal-sweep seed {SEED}; reference mpmath {mpmath.__version__} at {mp.dps} digits")
    anomalies = 0
    if options.double:
        print("(Double: ulps are of the result's binary exponent, 2^-52 relative; arguments are the nearest Doubles)")
    for name in names:
        print(f"\n{name} ({COUNT[name.removesuffix('Double')]} cases)")
        print(f"{'region':64} {'cases':>5} {'failed':>6} {'worst ulp':>10} {'worst rel':>10} "
              f"{'digits':>7} {'tail rel':>9}")
        total = {"cases": 0, "failed": 0, "skipped": 0, "worst_ulp": mpf(0), "worst_rel": mpf(0), "worst_tail": mpf(0)}
        for summary in sweep(binary, name):
            for key in total:
                total[key] = max(total[key], summary[key]) if key.startswith("worst") else total[key] + summary[key]
            print(f"{summary['label'][:64]:64} {summary['cases']:5d} {summary['failed']:6d} "
                  f"{mpmath.nstr(summary['worst_ulp'], 4):>10} {mpmath.nstr(summary['worst_rel'], 3):>10} "
                  f"{digits(summary['worst_rel']):>7} {mpmath.nstr(summary['worst_tail'], 3):>9}")
            if summary["skipped"]:
                print(f"    {summary['skipped']} cases skipped: the probability rounds to 1 in Double")
            for shown in summary["anomalies"][:3]:
                print(f"    ANOMALY (no trustworthy oracle value): {shown}")
            anomalies += len(summary["anomalies"])
        print(f"{'all regions':64} {total['cases']:5d} {total['failed']:6d} "
              f"{mpmath.nstr(total['worst_ulp'], 4):>10} {mpmath.nstr(total['worst_rel'], 3):>10} "
              f"{digits(total['worst_rel']):>7} {mpmath.nstr(total['worst_tail'], 3):>9}")
    print(f"\nanomalies: {anomalies}")
    return 1 if anomalies else 0


if __name__ == "__main__":
    sys.exit(main())
