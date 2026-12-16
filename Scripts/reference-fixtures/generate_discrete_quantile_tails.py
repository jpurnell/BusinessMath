#!/usr/bin/env python3
"""Reference quantiles of the discrete count distributions in their upper tails (2026-12-10), from mpmath.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    .venv/bin/python generate_discrete_quantile_tails.py

Writes Tests/BusinessMathTests/Fixtures/discreteQuantileTails.json.

The quantile of a discrete distribution is the smallest `k` with `F(k) >= p`. A linear scan that stops at a
ceiling returns the ceiling when the tail is longer than the ceiling allows: `DistributionNegativeBinomial` with one
success and `p = 0.002955` answered 7195 at probability `1 - 2.0e-25` where the answer is 18748, and the logarithmic
distribution stopped at 100,000 places. This fixture holds the exact answers at arguments chosen here, by a rule you
can read (nothing is drawn): a fixed list of parameter sets, and for each a list of probabilities `1 - 10^-j`.

Every case is stated twice, once for `RealDecimal128` (the numerals are the exact inputs) and once for `Double`: the
parameters and the probability are first rounded to the nearest `Double`, and the oracle is evaluated at the exact value
of that `Double`, written back as its shortest numeral so that `Double(text)` is the same number. The oracle is
evaluated at 80 digits and the search is exact: a bracket by doubling, then bisection on `F(k) >= p`.
"""

import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

mp.dps = 80

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "discreteQuantileTails.json"

NEGATIVE_BINOMIAL = [(1, "0.002955"), (1, "0.02"), (3, "0.0002"), (10, "0.05"), (50, "0.3"), (2, "0.0008")]
LOGARITHMIC = ["0.6", "0.95", "0.999", "0.99999"]
POISSON = ["1", "100", "10000", "1000000"]
DECIMAL_PROBABILITIES = ["0.5", "0.999", "0.999999999", "0.999999999999999", "0.9999999999999999999999992"]
DOUBLE_PROBABILITIES = ["0.5", "0.999", "0.999999999", "0.999999999999999"]


def smallest_k(cdf, first, probability):
    """The smallest k >= first with cdf(k) >= probability, by doubling and bisection."""
    if cdf(first) >= probability:
        return first
    low, high, step = first, first + 1, 1
    while cdf(high) < probability:
        low = high
        step *= 2
        high = high + step
    while high - low > 1:
        middle = (low + high) // 2
        if cdf(middle) >= probability:
            high = middle
        else:
            low = middle
    return high


def negative_binomial_cdf(successes, p):
    return lambda k: mpmath.betainc(successes, k + 1, 0, p, regularized=True)


def logarithmic_cdf(p):
    normaliser = -mpmath.log1p(-p)

    def cdf(k):
        tail = p ** (k + 1) / (k + 1) * mpmath.hyp2f1(1, k + 1, k + 2, p)
        return 1 - tail / normaliser

    return cdf


def poisson_cdf(rate):
    return lambda k: mpmath.gammainc(k + 1, rate, mpmath.inf, regularized=True)


def as_double(text):
    """The nearest Double to a numeral, as its shortest numeral and as the exact value the oracle must use."""
    value = float(text)
    return repr(value), mpf(value)


def main():
    cases = []
    for kind in ("decimal", "double"):
        probabilities = DECIMAL_PROBABILITIES if kind == "decimal" else DOUBLE_PROBABILITIES

        def inputs(text):
            return (text, mpf(text)) if kind == "decimal" else as_double(text)

        for successes, shape in NEGATIVE_BINOMIAL:
            shape_text, shape_value = inputs(shape)
            cdf = negative_binomial_cdf(successes, shape_value)
            for probability in probabilities:
                probability_text, probability_value = inputs(probability)
                cases.append({"type": kind, "family": "NegativeBinomial",
                              "parameters": {"successes": str(successes), "p": shape_text},
                              "probability": probability_text,
                              "k": smallest_k(cdf, 0, probability_value)})
        for shape in LOGARITHMIC:
            shape_text, shape_value = inputs(shape)
            cdf = logarithmic_cdf(shape_value)
            for probability in probabilities:
                probability_text, probability_value = inputs(probability)
                cases.append({"type": kind, "family": "Logarithmic",
                              "parameters": {"p": shape_text},
                              "probability": probability_text,
                              "k": smallest_k(cdf, 1, probability_value)})
        for rate in POISSON:
            rate_text, rate_value = inputs(rate)
            cdf = poisson_cdf(rate_value)
            for probability in probabilities:
                probability_text, probability_value = inputs(probability)
                cases.append({"type": kind, "family": "Poisson",
                              "parameters": {"lambda": rate_text},
                              "probability": probability_text,
                              "k": smallest_k(cdf, 0, probability_value)})

    document = {"reference": "mpmath " + mpmath.__version__ + " at 80 digits", "cases": cases}
    OUTPUT.write_text(json.dumps(document, indent=1) + "\n")
    print("wrote", OUTPUT, len(cases), "cases")


if __name__ == "__main__":
    main()
