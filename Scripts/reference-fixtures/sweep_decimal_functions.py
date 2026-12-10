#!/usr/bin/env python3
"""Sweep RealDecimal128's twenty-eight math functions against mpmath, and report the worst errors.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    source ~/.swiftly/env.sh                        # a Swift 6.4 toolchain on PATH
    .venv/bin/python sweep_decimal_functions.py     # no arguments: the canonical run

This script draws nothing. The arguments come from the `decimal-sweep` executable
(`Sources/DecimalSweep`), which draws from SwiftDeterminism's `Xoshiro256StarStar` by rules
written down in `SweepDraws.swift`, and the seed and the counts are the literals below. So the
same command prints the same arguments and the same worst-error figures, on any machine.

For each function the executable prints `function argument... result` for `COUNT` arguments
drawn across the function's regions (`SweepCases.swift`): the ranges of the earlier throwaway
sweeps, the points where the implementation changes method, and the neighbourhoods of the
negative integers, of 1 and 2 and of the zeros of log |gamma|. This script computes each
reference at 120 digits and reports, in units in the last place of the exact value (the
decade's 34th digit, or 1e-6176 where that is coarser):

- cases: arguments whose exact value is finite and is compared;
- worst: the largest error, and the argument that produced it;
- above 0.5 and above 1: how many cases exceed half and a whole unit (a correctly rounded
  function has none above 0.5).

An exact value too large for the type must come back as infinity, one too small to round to a
nonzero value must come back as zero, and a pole of `gamma` or a result that is not real must
come back as NaN (at a pole, `logGamma` is infinity); those are counted separately and any other
result is an anomaly, which makes the exit status 1.

`--worst N` also prints the N arguments with the largest errors for each function, in the form
`generate_decimal_functions.py` keeps its `WORST` table in, so the fixtures hold them.
"""

import argparse
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf, fabs, floor, log10

sys.path.insert(0, str(Path(__file__).resolve().parent))
import decimal_sweep_tool  # noqa: E402

mp.dps = 120

SEED = 20261209
"""The master seed. Each function's stream is this seed combined with the function's name."""

COUNT = {
    "exp": 10000, "expMinusOne": 10000, "log": 10000, "logOnePlus": 10000,
    "log10": 10000, "log2": 10000, "exp10": 10000, "pow": 10000, "wholePower": 10000,
    "root": 10000, "sinh": 10000, "cosh": 10000, "tanh": 10000, "asinh": 10000,
    "acosh": 10000, "atanh": 10000, "erf": 10000, "erfc": 10000, "gamma": 10000,
    "logGamma": 10000, "exp2": 10000, "sin": 10000, "cos": 10000, "tan": 10000,
    "asin": 10000, "acos": 10000, "atan": 10000, "atan2": 10000,
}
"""Arguments per function."""

FUNCTIONS = {
    "exp": mpmath.exp,
    "expMinusOne": mpmath.expm1,
    "log": mpmath.log,
    "logOnePlus": mpmath.log1p,
    "log10": mpmath.log10,
    "log2": lambda x: mpmath.log(x, 2),
    "exp10": lambda x: mpf(10) ** x,
    "pow": lambda x, y: x ** y,
    "wholePower": lambda x, n: x ** int(n),
    "root": lambda x, n: mpmath.root(x, int(n)),
    "sinh": mpmath.sinh,
    "cosh": mpmath.cosh,
    "tanh": mpmath.tanh,
    "asinh": mpmath.asinh,
    "acosh": mpmath.acosh,
    "atanh": mpmath.atanh,
    "erf": mpmath.erf,
    "erfc": mpmath.erfc,
    "gamma": mpmath.gamma,
    "logGamma": lambda x: mpmath.loggamma(x) if x > 0 else mpmath.log(fabs(mpmath.gamma(x))),
    "exp2": lambda x: mpf(2) ** x,
    "sin": mpmath.sin,
    "cos": mpmath.cos,
    "tan": mpmath.tan,
    "asin": mpmath.asin,
    "acos": mpmath.acos,
    "atan": mpmath.atan,
    "atan2": mpmath.atan2,
}

CIRCULAR = ("sin", "cos", "tan")
"""Functions whose argument has to be read exactly at a precision that grows with its exponent."""

MAXIMUM = mpf("9.999999999999999999999999999999999e6144")
OVERFLOW_EDGE = MAXIMUM + mpf("0.5e6111")   # at or above this the correctly rounded result is infinity
SMALLEST = mpf(10) ** -6176                 # the spacing of the subnormals
SLACK = mpf(10) ** -30                      # a tie is a tie despite the reference's own rounding


def parse(text):
    """`text` as ('nan',), ('inf', sign) or ('finite', value)."""
    lowered = text.lower()
    if "nan" in lowered:
        return ("nan",)
    if "inf" in lowered:
        return ("inf", -1 if lowered.startswith("-") else 1)
    return ("finite", mpf(text))


def digits_before_point(numeral):
    """How many digits the numeral has before its decimal point (0 if it is below 1)."""
    text = numeral.lower().lstrip("-")
    if "e" in text:
        mantissa, exponent = text.split("e")
        return max(int(exponent) + 1, 0)
    return max(len(text.split(".")[0].lstrip("0")), 0)


def reference(name, arguments):
    """The exact value as ('nan',), ('inf', sign), ('zero',) or ('finite', value).

    The argument of a sine, cosine or tangent is read at a precision that grows with its size:
    `mpf("9.99e6144")` at 120 digits is the nearest binary number of 400 bits, which is off from
    the decimal by about 10^6024, and every digit of `sin` of it is wrong. Read at its own size
    plus 130 digits it is exact to 10^-130 absolute, and mpmath's reduction then needs no help
    (measured: sin, cos and tan agree to better than 10^-130 relative between precisions of size+130,
    size+330 and size+700 for eight arguments up to 9.99e6144, and sin² + cos² − 1 is below 10^-6800).
    """
    extra = max(digits_before_point(a) for a in arguments) if name in CIRCULAR else 0
    with mp.workdps(mp.dps + extra):
        return reference_at_precision(name, arguments)


def reference_at_precision(name, arguments):
    try:
        value = FUNCTIONS[name](*[mpf(a) for a in arguments])
    except (ValueError, ZeroDivisionError):
        # mpmath refuses `gamma` at a pole, which the type reports as NaN. `log |gamma|` there
        # is the logarithm of infinity, and the type reports that as infinity.
        return ("inf", 1) if name == "logGamma" else ("nan",)
    if isinstance(value, mpmath.mpc):
        return ("nan",) if value.imag != 0 else reference_real(value.real)
    return reference_real(value)


def reference_real(value):
    if not mpmath.isfinite(value):
        return ("nan",) if mpmath.isnan(value) else ("inf", 1 if value > 0 else -1)
    if fabs(value) >= OVERFLOW_EDGE:
        return ("inf", 1 if value > 0 else -1)
    if fabs(value) < SMALLEST / 2:
        return ("zero",)
    return ("finite", value)


def sweep(binary, name):
    """Run one function's sweep; returns its summary."""
    rows = decimal_sweep_tool.sweep_lines(binary, name, SEED, COUNT[name])
    summary = {"cases": 0, "worst": mpf(0), "where": "", "above_half": 0, "above_one": 0,
               "overflow": 0, "zero": 0, "nan": 0, "anomalies": [], "errors": []}
    for words in rows:
        arguments, got = words[1:-1], words[-1]
        shown = " ".join(arguments)
        expected = reference(name, arguments)
        actual = parse(got)
        if expected[0] == "nan":
            summary["nan"] += 1
            if actual[0] != "nan":
                summary["anomalies"].append((shown, got, "expected NaN"))
        elif expected[0] == "inf":
            summary["overflow"] += 1
            if actual != ("inf", expected[1]):
                summary["anomalies"].append((shown, got, "expected infinity"))
        elif expected[0] == "zero":
            summary["zero"] += 1
            if actual[0] != "finite" or actual[1] != 0:
                summary["anomalies"].append((shown, got, "expected zero"))
        else:
            value = expected[1]
            if actual[0] != "finite":
                summary["anomalies"].append((shown, got, "expected a finite value"))
                continue
            spacing = max(mpf(10) ** (int(floor(log10(fabs(value)))) - 33), SMALLEST)
            error = fabs(actual[1] - value) / spacing
            summary["cases"] += 1
            summary["errors"].append((error, arguments))
            if error > summary["worst"] or not summary["where"]:
                summary["worst"], summary["where"] = error, shown
            if error > mpf("0.5") + SLACK:
                summary["above_half"] += 1
            if error > 1 + SLACK:
                summary["above_one"] += 1
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--only", help="comma-separated function names (default: all twenty-eight)")
    parser.add_argument("--bin", help="a built decimal-sweep (default: build it)")
    parser.add_argument("--worst", type=int, default=0,
                        help="also print the N largest-error arguments per function")
    options = parser.parse_args()
    names = options.only.split(",") if options.only else list(COUNT)
    binary = Path(options.bin) if options.bin else decimal_sweep_tool.build_tool()

    print(f"decimal-sweep seed {SEED}; reference mpmath {mpmath.__version__} at {mp.dps} digits")
    print(f"{'function':12} {'cases':>6} {'worst ulp':>10} {'>0.5':>5} {'>1':>4} {'inf':>5} "
          f"{'zero':>5} {'nan':>4}  argument of the worst error")
    anomalies = 0
    for name in names:
        result = sweep(binary, name)
        print(f"{name:12} {result['cases']:6d} {mpmath.nstr(result['worst'], 6):>10} "
              f"{result['above_half']:5d} {result['above_one']:4d} {result['overflow']:5d} "
              f"{result['zero']:5d} {result['nan']:4d}  {result['where']}")
        if options.worst:
            largest = sorted(result["errors"], key=lambda row: -row[0])[:options.worst]
            for error, arguments in largest:
                shown = ", ".join(f'"{a}"' for a in arguments)
                print(f"    worst {mpmath.nstr(error, 6):>9} ulp: ({shown},)")
        for shown, got, why in result["anomalies"][:5]:
            print(f"    ANOMALY {name} {shown} -> {got}: {why}")
        anomalies += len(result["anomalies"])
    print(f"anomalies: {anomalies}")
    return 1 if anomalies else 0


if __name__ == "__main__":
    sys.exit(main())
