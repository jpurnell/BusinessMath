#!/usr/bin/env python3
"""Reference values for the non-central chi-squared and t cdfs where `nonCentralChi2TLarge.json` does not reach (2026-12-23).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath> python3 generate_noncentral_chi2_t_residuals.py            # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/nonCentralChi2TResiduals.json, in the schema of `nonCentralChi2TLarge.json`. This script
draws **nothing**: every argument is chosen below. The oracles are those of `generate_noncentral_chi2_t_large.py` (imported: the
defining Poisson mixtures with mpmath's own incomplete gamma and beta at 120 digits, checked at 80), so the two fixtures cannot
disagree about what the functions are.

Each case is evaluated twice: at its decimal numerals exactly (`arguments`, `value`, for `RealDecimal128`) and at the `Double`s those
numerals parse to (`doubleArguments`, `doubleValue`). A case whose value is below 1e-290 carries no `Double` half (the result is
under or within a few hundred binades of `Double`'s smallest normal number); `scale` of 1 marks the non-central t's alternating
region (`t < 0 < delta`), where only the absolute error is held.

What it adds to the large-non-centrality grid:

- chi-squared at small non-centralities (2^-10 to 20, and three so small that half of one is subnormal or zero in `Double`),
  small `x` (2^-10 to 1), large degrees of freedom (1,157 and 20,000), in the far lower tail (results down to 1e-4900), and at
  34-digit arguments whose halves need a 35th digit;
- t at 1, 2, 4, 8 and 9 degrees of freedom (the second shape `nu / 2` from 1/2 to 9/2, on both sides of where Loader's form of the
  beta density starts), at `|t|` of 1,000, 2^20 and 1e150, at non-centralities from 2^-10 down to 1e-200, at `|t|` of 1e-5 and
  1e-160, in the far lower tail (results down to 1e-215) and in the far upper tail at 4,000 degrees of freedom.
"""

import hashlib
import importlib.util
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUTPUT = ROOT / "Tests" / "BusinessMathTests" / "Fixtures" / "nonCentralChi2TResiduals.json"

_spec = importlib.util.spec_from_file_location("large", HERE / "generate_noncentral_chi2_t_large.py")
large = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(large)

SMALLEST_FOR_DOUBLE = mpf("1e-290")
# The oracle forms `x = t^2 / (t^2 + nu)` at its working precision. At `|t|` of 1e150, `1 - x` is 1e-300 and 120 digits round `x`
# to one: these cases are evaluated at 460 digits and checked at 420.
WIDE_STATISTICS = {"1e150", "-1e150"}


def chi2_x(df, lam, z):
    """`mean + z sd` of the non-central chi-squared, rounded to a sixteenth; None where that is not positive."""
    mp.dps = 50
    mean = mpf(df) + mpf(lam)
    sd = mpmath.sqrt(2 * (mpf(df) + 2 * mpf(lam)))
    x = mean + z * sd
    if x * 16 < 1:
        return None
    return large.sixteenth(x)


def chi2_cases():
    cases = []
    # Small non-centralities: the window is a few terms and the central cdf at its top is most of the answer.
    for lam in ["0.0009765625", "0.5", "3", "20"]:
        for df in [1, 2, 3, 50]:
            for z in [-3, 0, 2, 6]:
                x = chi2_x(df, lam, z)
                if x is not None:
                    cases.append([x, str(df), lam])
    # Small x: the lower tail, where the anchor of the step term is the bottom of the shapes' lattice.
    for x in ["0.0009765625", "0.0625", "1"]:
        for df in [1, 2, 5, 40]:
            for lam in ["1", "100", "3000"]:
                cases.append([x, str(df), lam])
    # Large degrees of freedom.
    for df in [1157, 20000]:
        for lam in ["50", "1000"]:
            for z in [-8, -2, 0, 3]:
                cases.append([chi2_x(df, lam, z), str(df), lam])
    # 34-digit arguments with an odd last digit: x / 2 and lambda / 2 need a 35th digit.
    cases += [
        ["1234.567890123456789012345678901235", "53", "987.6543210987654321098765432109877"],
        ["2718.281828459045235360287471352663", "7", "3141.592653589793238462643383279503"],
        ["4999.999999999999999999999999999999", "100", "5000.000000000000000000000000000001"],
        ["101.0000000000000000000000000000001", "1", "99.99999999999999999999999999999999"],
        ["7.000000000000000000000000000000001", "3", "0.3333333333333333333333333333333333"],
    ]
    # Non-centralities so small that half of one is the smallest subnormal `Double`, or underflows to zero.
    cases += [["3", "4", "1e-300"], ["3", "4", "5e-324"], ["0.5", "1", "1e-323"]]
    # The far lower tail: the step term is formed thousands of shapes above its anchor.
    cases += [
        ["2000", "10000", "50"],
        ["600", "1157", "54.5"],
        ["100", "4", "5000"],
        ["1", "3", "3000"],
        ["9000", "20000", "1000"],
        # Further than the window is long, where the deviance's series applies (`x` above a tenth of the degrees of freedom) and
        # where it does not.
        ["3000", "20000", "50"],
        ["400", "10000", "50"],
    ]
    return [["nonCentralChi2", c, None] for c in cases]


def t_cases():
    cases = []
    # Few degrees of freedom: the second shape is 1/2 to 9/2.
    for nu in [1, 2, 4, 8, 9]:
        for delta in ["0.5", "5", "20", "45"]:
            for factor in ["0.4", "1", "2.5"]:
                t = large.sixteenth(mpf(delta) * mpf(factor))
                cases.append([[t, str(nu), delta], None])
                cases.append([["-" + t, str(nu), "-" + delta], None])
    # Extreme statistics: the upper tail's polynomial decay, and its mirror image near one.
    for t in ["1000", "1048576"]:
        for nu in [1, 3, 50]:
            for delta in ["3", "20"]:
                cases.append([[t, str(nu), delta], None])
                cases.append([["-" + t, str(nu), "-" + delta], None])
    # The alternating region at an extreme statistic: absolute error only.
    cases.append([["-1000", "3", "3"], "1"])
    cases.append([["-8", "1", "2"], "1"])
    # Non-centralities near zero.
    for delta in ["0.0009765625", "1e-8", "1e-20", "1e-200", "-1e-8"]:
        for t in ["0.5", "2", "-2"]:
            for nu in [1, 3, 50]:
                cases.append([[t, str(nu), delta], None])
    # Tiny statistics, down to one whose square underflows in `Double`. A negative one with a positive non-centrality is in the
    # alternating region, whose terms cancel (by a factor of 22 at `(-0.00001, 3, 2)`): absolute error only.
    for t in ["0.00001", "1e-160", "-0.00001"]:
        for delta in ["2", "-2"]:
            alternating = t.startswith("-") and not delta.startswith("-")
            cases.append([[t, "3", delta], "1" if alternating else None])
    # A statistic too large for its square to be split into two words in `Double` (above about 5e145).
    cases.append([["1e150", "1", "2"], None])
    cases.append([["-1e150", "1", "-2"], None])
    # The far lower tail.
    for arguments in [["5", "10", "30"], ["1", "50", "30"], ["10", "3", "37"], ["0.5", "1", "20"], ["3", "300", "25"],
                      ["5", "10", "38"], ["5", "10", "60"], ["20", "2", "60"]]:
        cases.append([arguments, None])
    # The far upper tail at many degrees of freedom: the first step term is needed hundreds of shapes below the peak of the terms.
    cases.append([["-31.625", "4000", "-2"], None])
    cases.append([["-60", "4000", "-2"], None])
    return [["nonCentralT", arguments, scale] for arguments, scale in cases]


def evaluate(function, arguments, in_double=False):
    """`large.evaluate`, or the same check at 460 and 420 digits for a statistic in WIDE_STATISTICS."""
    if function != "nonCentralT" or arguments[0] not in WIDE_STATISTICS:
        return large.evaluate(function, arguments, in_double)
    fine = large.t_at(arguments, 460, in_double)
    coarse = large.t_at(arguments, 420, in_double)
    mp.dps = 460
    agreement = abs(fine - coarse) / abs(fine)
    if agreement > mpf(10) ** -45:
        raise SystemExit(f"{function} {arguments}: 460 and 420 digits disagree by {mpmath.nstr(agreement, 3)}")
    return fine


def main():
    cases = []
    for function, arguments, scale in chi2_cases() + t_cases():
        value = evaluate(function, arguments)
        entry = {"function": function, "arguments": arguments, "value": large.forty(value), "source": "residuals"}
        mp.dps = 120
        if scale is not None or abs(value) >= SMALLEST_FOR_DOUBLE:
            double_value = evaluate(function, arguments, in_double=True)
            entry["doubleArguments"] = arguments
            entry["doubleValue"] = large.forty(double_value)
        if scale is not None:
            entry["scale"] = scale
        cases.append(entry)
        print(function, arguments, entry["value"], entry.get("doubleValue", "-"), flush=True)
    payload = {
        "reference": f"mpmath {mpmath.__version__}: the oracles of generate_noncentral_chi2_t_large.py (the defining Poisson "
                     "mixtures, mpmath's own incomplete gamma and beta at 120 digits, checked at 80); arguments chosen, nothing drawn",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
