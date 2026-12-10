#!/usr/bin/env python3
"""Reference values for RealDecimal128's incomplete beta and gamma and their inverses, from mpmath.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    PATH="$HOME/.swiftly/bin:$PATH" .venv/bin/python generate_decimal_solvers.py

Writes Tests/BusinessMathTests/Fixtures/decimalSolvers.json. Each case is a function name, its
arguments as decimal numerals, and the exact value rounded to 40 significant digits (so the test
measures error against a value 6 digits finer than the type).

This script draws nothing. The arguments are the first `PER_REGION` cases of each region of
`decimal-sweep sweep <solver> SEED <count>` (the regions are `Sources/DecimalSweep/SolverCases.swift`,
the draws the rules in `SweepDraws.swift`), plus the worst arguments the full sweep
(`sweep_decimal_solvers.py`) found, listed in `WORST` below. An inverse's value is the root of the
forward function by Newton's method at 120 digits, started from the executable's answer and checked
against the residual, as in `sweep_decimal_solvers.py`.

The bonds are not here: a yield is tested by a round trip in the test itself (price at a known
yield, ask for it back), whose expected value is a literal.
"""

import hashlib
import json
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import decimal_sweep_tool  # noqa: E402
import sweep_decimal_solvers as sweeps  # noqa: E402

mp.dps = 120

SEED = sweeps.SEED
PER_REGION = 6
SOLVERS = ("incompleteBeta", "incompleteGamma", "inverseBeta", "inverseGamma")
REGIONS = {"incompleteBeta": 6, "incompleteGamma": 6, "inverseBeta": 5, "inverseGamma": 5}

WORST = {
    "incompleteBeta": [],
    "incompleteGamma": [],
    "inverseBeta": [],
    "inverseGamma": [],
}
"""Arguments the full sweep found hardest, as lists of numerals. Empty until a sweep after the fix names them."""

EXTRA = {
    "incompleteBeta": [["0.5", "100000", "100000"], ["0.4", "2000", "3000"]],
    "incompleteGamma": [["1000", "1000"], ["3000", "3000"], ["3000", "3300"]],
    "inverseBeta": [],
    "inverseGamma": [],
}
"""Large shapes, where a series or continued fraction needs hundreds of terms: more than the 200 a
`Double`-sized cap allows, so a cap written for `Double` returns a wrong value silently. Every one is
a pair or triple of numerals chosen here, not drawn. `I_{0.5}(a, a)` is 1/2 by symmetry; mpmath is
slow at shapes of 20,000 and above, so none is used."""

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "decimalSolvers.json"


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def value_for(name, arguments, answer):
    if name == "incompleteBeta" and arguments[0] == "0.5" and arguments[1] == arguments[2]:
        return mpf("0.5")
    if name in ("incompleteBeta", "incompleteGamma"):
        return sweeps.oracle(name, arguments)
    return sweeps.inverse_oracle(name, arguments, answer)


def main():
    binary = decimal_sweep_tool.build_tool()
    cases = []
    for name in SOLVERS:
        count = REGIONS[name] * PER_REGION
        rows = decimal_sweep_tool.sweep_lines(binary, name, SEED, count)
        for words in rows:
            arguments, answer = words[1:-1], words[-1]
            if answer == "ERROR":
                answer = arguments[0]  # the start of the polish; the true root is within 1e-3 or the case is dropped
            exact = value_for(name, arguments, answer)
            if exact is None or exact == 0:
                continue
            cases.append({"function": name, "arguments": arguments, "value": forty(exact)})
        for arguments in EXTRA[name]:
            exact = value_for(name, arguments, None)
            cases.append({"function": name, "arguments": arguments, "value": forty(exact)})
        for extra in WORST[name]:
            # A named hard argument: the answer to polish from is the forward value's own inverse guess.
            guess = extra[-1] if name.startswith("inverse") else None
            arguments = extra[:-1] if guess else extra
            exact = value_for(name, arguments, guess)
            if exact is not None and exact != 0:
                cases.append({"function": name, "arguments": arguments, "value": forty(exact)})
    payload = {
        "reference": f"mpmath {mpmath.__version__} at {mp.dps} digits; arguments from decimal-sweep seed {SEED}",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
