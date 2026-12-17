#!/usr/bin/env python3
"""Classify the `Double` quantile cases the family sweep reports as failed (2026-12-10).

Run with no arguments (or the path of a built `decimal-sweep`), from a checkout with a Swift 6.4 toolchain on PATH and `mpmath==1.4.1`:

    PATH="$HOME/.swiftly/bin:$PATH" .venv/bin/python Scripts/reference-fixtures/classify_double_quantile_failures.py

For each of the families below it runs the sweep's own cases in `Double` (`decimal-sweep family <Name>Double 20261212
100`, the seed of `sweep_decimal_families.py`), picks the cases whose quantile came back as an error, infinity or NaN,
and computes the true quantile with mpmath at the exact `Double` arguments. Then it says whether that true value is
inside the range of `Double` (smallest subnormal 4.9e-324, largest 1.8e308): a failure whose true value is outside it
is a range limit; one whose true value is inside is a defect, or a limit of an intermediate (the line says which
quantity underflowed or overflowed when the script can tell).

Since 2026-12-16 it also prints, for every case it classifies or that the sweep reported as failed before the fix of the shared
inverse gamma and beta (`BEFORE_THE_FIX`: 8 chi-squared, 2 gamma, 5 Student t), the value the library now returns beside the
true quantile rounded correctly to a `Double` (`float` of the exact value, so 0 below the smallest subnormal and a subnormal
where one is nearest), and says whether they agree: a case that is no longer a failure is listed as `now returned`.

This script draws nothing; the arguments are the sweep's.
"""

import struct
import subprocess
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

mp.dps = 60

SEED = "20261212"
PER_REGION = "100"
REPOSITORY = Path(__file__).resolve().parents[2]
SMALLEST = mpf(2) ** -1074
SMALLEST_NORMAL = mpf(2) ** -1022
LARGEST = mpf(2) ** 1024

FAMILIES = ["ChiSquared", "Gamma", "Pearson5", "StudentT", "Levy"]

# The sweep cases that returned NaN (chi-squared, gamma) or infinity (Student t) before the shared inverses were fixed.
BEFORE_THE_FIX = {
    "ChiSquared": [301, 306, 312, 320, 343, 358, 373, 392],
    "Gamma": [308, 364],
    "StudentT": [311, 322, 386, 388, 392],
}


def build_tool():
    subprocess.run(["swift", "build", "-c", "release", "--product", "decimal-sweep"], cwd=REPOSITORY, check=True)
    shown = subprocess.run(["swift", "build", "-c", "release", "--show-bin-path"], cwd=REPOSITORY, check=True,
                           capture_output=True, text=True)
    return Path(shown.stdout.strip()) / "decimal-sweep"


def number(token):
    """A sweep token as an exact number: `d` and sixteen hex digits are a `Double`'s bit pattern."""
    if token.startswith("d") and 1 < len(token) <= 17 and all(c in "0123456789abcdef" for c in token[1:]):
        # The sweep prints a bit pattern without leading zeros (`d4d` is 0x4d, a subnormal), so pad it to 16 digits.
        return mpf(struct.unpack(">d", bytes.fromhex(token[1:].rjust(16, "0")))[0])
    return mpf(token)


def solve_log(f, target, low, high):
    """The `log x` in [low, high] where the increasing `f(exp(log x)) = target`, by bisection to 1e-37 of the range.
    The ranges are the families' own: a lower bound a few thousand below zero (an answer below 1e-2000 is a range
    limit however far below), an upper bound where a large argument would make mpmath slow (and an answer there is
    not one of the failures)."""
    low, high = mpf(low), mpf(high)
    for _ in range(130):
        middle = (low + high) / 2
        if f(mp.exp(middle)) < target:
            low = middle
        else:
            high = middle
    return (low + high) / 2


def exact_quantile(family, params, p):
    """The true quantile as `(log10 magnitude, sign)`, or None if the family is not handled."""
    if family == "ChiSquared":
        a = params["degreesOfFreedom"] / 2
        log = solve_log(lambda x: mpmath.gammainc(a, 0, x, regularized=True), p, -5000, 60)
        return (log + mp.log(2)) / mp.log(10), 1
    if family == "Gamma":
        a = params["shape"]
        log = solve_log(lambda x: mpmath.gammainc(a, 0, x, regularized=True), p, -5000, 60)
        return (log + mp.log(params["scale"])) / mp.log(10), 1
    if family == "Pearson5":
        # F(x) = Q(alpha, beta/x) = p, so the upper regularized gamma at u = beta/x equals p; u falls as x rises.
        a = params["alpha"]
        log = solve_log(lambda u: -mpmath.gammainc(a, u, mp.inf, regularized=True), -p, -60, 10)
        return (mp.log(params["beta"]) - log) / mp.log(10), 1
    if family == "StudentT":
        nu = params["degreesOfFreedom"]
        upper = p > mpf(1) / 2
        tail = 1 - p if upper else p
        log = solve_log(lambda t: -mpmath.betainc(nu / 2, mpf(1) / 2, 0, nu / (nu + t * t), regularized=True) / 2, -tail, -30, 3000)
        return log / mp.log(10), 1 if upper else -1
    if family == "Levy":
        z = mp.sqrt(2) * mpmath.erfinv(1 - p)
        return (mp.log(params["scale"]) - 2 * mp.log(z)) / mp.log(10), 1
    return None


def report_now_returned(family, words, named, rest, result):
    """A case that failed before the fix and returns a number now: the number beside the correctly rounded true quantile."""
    params = {k: number(v) for k, v in named.items()}
    p = number(rest[0])
    exact = exact_quantile(family, params, p)
    log10, sign = exact
    true_value = float(sign * mp.mpf(10) ** log10)  # correctly rounded: 0.0 below the smallest subnormal
    got = float(number(result))
    agree = got == true_value or (true_value != 0 and abs(got - true_value) <= 1e-11 * abs(true_value))
    print(f"  case {words[2]}: now returned {got!r}, true quantile 1e{mpmath.nstr(log10, 6)} rounds to {true_value!r}: "
          f"{'agrees' if agree else 'DISAGREES'}")


def verdict(log10):
    if log10 < mp.log10(SMALLEST):
        return "below the smallest Double: a range limit (the answer is 0 to the type)"
    if log10 < mp.log10(SMALLEST_NORMAL):
        return "a subnormal Double (fewer than 53 significant bits): a range limit"
    if log10 > mp.log10(LARGEST):
        return "above the largest Double: a range limit"
    return "inside the range of Double: the library should have returned it"


def main():
    binary = Path(sys.argv[1]) if len(sys.argv) > 1 else build_tool()  # an optional built `decimal-sweep`
    for family in FAMILIES:
        done = subprocess.run([str(binary), "family", family + "Double", SEED, PER_REGION], check=True,
                              capture_output=True, text=True)
        total = failed = 0
        print(f"== {family}", flush=True)
        for line in done.stdout.splitlines():
            words = line.split(" ")
            if len(words) < 6:
                continue
            result = words[-1]
            named = {w.split("=")[0]: w.split("=")[1] for w in words if "=" in w}
            rest = [w for w in words[4:] if "=" not in w]
            if not rest or rest[0] in ("SKIP", "NOARG", "NA"):
                continue
            total += 1
            if result not in ("ERROR", "INF", "NAN", "-INF"):
                if int(words[2]) in BEFORE_THE_FIX.get(family, []):
                    report_now_returned(family, words, named, rest, result)
                continue
            failed += 1
            params = {k: number(v) for k, v in named.items()}
            p = number(rest[0])
            exact = exact_quantile(family, params, p)
            if exact is None:
                print(f"  case {words[2]}: {result}, not classified")
                continue
            log10, sign = exact
            shown = f"{'-' if sign < 0 else '+'}1e{mpmath.nstr(log10, 6)}"
            print(f"  case {words[2]}: {result:5s} p={mpmath.nstr(p, 8)} true quantile {shown}: {verdict(log10)}")
        print(f"  {failed} failed of {total} cases with a quantile")


if __name__ == "__main__":
    sys.exit(main())
