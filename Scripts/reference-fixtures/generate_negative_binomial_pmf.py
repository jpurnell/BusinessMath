#!/usr/bin/env python3
"""Reference values for the negative binomial's probability mass function (2026-12-25).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath> python3 generate_negative_binomial_pmf.py            # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/negativeBinomialPMF.json. This script draws **nothing**: every count is chosen below, and
every probability is a decimal numeral that is exactly a `Double` (a multiple of 2^-9), so one value serves `Double` and
`RealDecimal128`.

The oracle is the definition, `C(k + s - 1, k) p^s (1 - p)^k`, with mpmath's exact binomial coefficient, at 100 digits and again
at 70 (the two must agree to 45 significant digits). Each case is `arguments` (`[s, p, k]`) and `value` to 40 digits; a value
under 1e-290 carries `"belowDouble": true` and is compared in `RealDecimal128` only, and one under 1e-6000 is left out.

Why: `DistributionNegativeBinomial.pmf` was `exp(ln C + s ln p + k ln(1 - p))`, a sum of three logarithms whose size is that of
the largest. `Scripts/reference-fixtures/check_rerecorded_values.py` measured it 12.9 units in the last place from exact in
`Double` at `(3, 0.4, 8)`, in a row of `DoubleSamplingPinTests` whose other values had just been brought within one.
"""

import hashlib
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "Tests" / "BusinessMathTests" / "Fixtures" / "negativeBinomialPMF.json"

SUCCESSES = [1, 2, 3, 5, 17, 150, 4000]
PROBABILITIES = ["0.001953125", "0.0625", "0.25", "0.40625", "0.5", "0.9375", "0.998046875"]
COUNTS = [0, 1, 2, 3, 8, 20, 57, 300, 5000, 100000]


def exact(s, p_text, k, digits):
    mp.dps = digits
    p = mpf(p_text)
    return mpmath.binomial(k + s - 1, k) * p ** s * (1 - p) ** k


def main():
    cases = []
    for s in SUCCESSES:
        for p_text in PROBABILITIES:
            assert float(p_text) * 512 == int(float(p_text) * 512), p_text
            for k in COUNTS:
                high = exact(s, p_text, k, 100)
                low = exact(s, p_text, k, 70)
                mp.dps = 100
                assert abs(high - low) <= abs(high) * mpf(10) ** -45, (s, p_text, k)
                if high < mpf(10) ** -6000:
                    continue
                case = {"arguments": [str(s), p_text, str(k)], "value": mpmath.nstr(high, 40, strip_zeros=False,
                                                                                  min_fixed=-1, max_fixed=1)}
                if high < mpf(10) ** -290:
                    case["belowDouble"] = True
                cases.append(case)
    document = {
        "reference": f"mpmath {mpmath.__version__}, C(k + s - 1, k) p^s (1 - p)^k at 100 digits, checked at 70",
        "cases": cases,
    }
    text = json.dumps(document, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(len(cases), "cases", sum(1 for c in cases if c.get("belowDouble")), "below Double",
          hashlib.sha256(text.encode()).hexdigest())


if __name__ == "__main__":
    main()
