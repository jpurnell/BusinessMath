#!/usr/bin/env python3
"""Reference values for the discrete distributions' probabilities, one fixture per family (2026-12-25).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath> python3 generate_discrete_probabilities.py            # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/discrete<Family>.json for Binomial, Poisson, HyperGeometric, Logarithmic, Geometric and
NegativeBinomialCDF. This script draws **nothing**: every count is chosen below, and every probability or mean is a decimal numeral
that is exactly a `Double` (a multiple of 2^-9 or of 1/16), so one value serves `Double` and `RealDecimal128`.

The oracles are the definitions, in mpmath at 100 digits and again at 70 (the two must agree to 45 significant digits): exact
binomial coefficients and factorials, powers, and sums of the terms themselves (a distribution function is the sum of its
probabilities; the Poisson's upper tail is summed upward from its first term until a term is under 1e-60 of the sum). Each case is
`function`, `arguments` and `value` to 40 digits; a value under 1e-290 carries `"belowDouble": true` and is compared in
`RealDecimal128` only, and one under 1e-6000 is left out.

Why: `DistributionNegativeBinomial.pmf` was the exponential of a sum of three logarithms and was measured 2.7e-10 from exact in
`Double` (`generate_negative_binomial_pmf.py`). The same shape, `exp` of logarithms of factorials, was in `binomialPMF` past where
its coefficient fits an `Int`, in `poisson`, `poissonCDF` and `poissonSurvival`, and in `hypergeometric`.

The arguments of each function, in the order written:

    binomialPMF            n, k, p
    poissonPMF             k, mean                 poissonCDF, poissonSurvival (P(X >= k)) the same
    hypergeometricPMF      total, successes, draws, k        hypergeometricCDF the same
    logarithmicPMF         p, k                    logarithmicCDF the same
    geometricPMF           p, k                    geometricCDF the same (trials up to and including the first success)
    negativeBinomialCDF    successes, p, k         (failures before the last success)
"""

import hashlib
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

ROOT = Path(__file__).resolve().parents[2]
FIXTURES = ROOT / "Tests" / "BusinessMathTests" / "Fixtures"

PROBABILITIES = ["0.001953125", "0.0625", "0.25", "0.40625", "0.5", "0.9375", "0.998046875"]


def unique(values):
    seen = []
    for v in values:
        if v not in seen:
            seen.append(v)
    return seen


def binomial_cases():
    for n in [1, 5, 20, 66, 67, 150, 1000, 20000]:
        for p in PROBABILITIES:
            mean = int(n * float(p))
            for k in unique([0, 1, 2, n // 4, n // 2, mean, min(n, mean + 1), 3 * n // 4, n - 1, n]):
                if 0 <= k <= n:
                    yield "binomialPMF", [str(n), str(k), p], (lambda n=n, k=k, p=p: mpmath.binomial(n, k) * mpf(p) ** k * (1 - mpf(p)) ** (n - k))


def poisson_term(k, mean):
    return mpmath.exp(-mean) * mean ** k / mpmath.factorial(k)


def poisson_lower(k, text):
    mean = mpf(text)
    return mpmath.fsum(poisson_term(j, mean) for j in range(k + 1))


def poisson_upper(k, text):
    mean = mpf(text)
    term = poisson_term(k, mean)
    total = term
    j = k
    while term > total * mpf(10) ** -60:
        j += 1
        term = term * mean / j
        total += term
    return total


def poisson_cases():
    for text in ["0.0625", "0.5", "1", "3.25", "10", "37.5", "150", "1000.25", "20000"]:
        mean = float(text)
        spread = mean ** 0.5
        counts = unique([0, 1, 2, 5, int(mean), int(mean) + 1] + [max(0, int(mean + z * spread)) for z in (-8, -3, -1, 1, 3, 8, 20)]
                        + [int(2 * mean) + 3])
        for k in counts:
            yield "poissonPMF", [str(k), text], (lambda k=k, text=text: poisson_term(k, mpf(text)))
            if mean <= 1001:
                yield "poissonCDF", [str(k), text], (lambda k=k, text=text: poisson_lower(k, text))
                if k >= 1:
                    yield "poissonSurvival", [str(k), text], (lambda k=k, text=text: poisson_upper(k, text))


def hypergeometric_term(total, successes, draws, k):
    return mpmath.binomial(successes, k) * mpmath.binomial(total - successes, draws - k) / mpmath.binomial(total, draws)


def hypergeometric_cases():
    for total, successes, draws in [(10, 4, 3), (50, 20, 10), (60, 30, 30), (500, 100, 50), (5000, 300, 200), (100000, 5000, 1000),
                                    (100000, 60000, 70000)]:
        low = max(0, draws - (total - successes))
        high = min(draws, successes)
        mode = (draws + 1) * (successes + 1) // (total + 2)
        width = max(1, int((draws * successes / total * (1 - successes / total)) ** 0.5))
        counts = unique([low, low + 1, mode - 6 * width, mode - 2 * width, mode - 1, mode, mode + 1, mode + 2 * width,
                         mode + 6 * width, high - 1, high])
        for k in counts:
            if low <= k <= high:
                arguments = [str(total), str(successes), str(draws), str(k)]
                yield "hypergeometricPMF", arguments, (lambda a=(total, successes, draws, k): hypergeometric_term(*a))
                if total <= 5000:
                    yield "hypergeometricCDF", arguments, (lambda t=total, s=successes, d=draws, k=k, low=low:
                                                          mpmath.fsum(hypergeometric_term(t, s, d, j) for j in range(low, k + 1)))


def logarithmic_term(p, k):
    return -p ** k / (k * mpmath.log(1 - p))


def logarithmic_cases():
    for p in PROBABILITIES:
        for k in [1, 2, 3, 10, 50, 300, 5000]:
            yield "logarithmicPMF", [p, str(k)], (lambda p=p, k=k: logarithmic_term(mpf(p), k))
            if k <= 300:
                yield "logarithmicCDF", [p, str(k)], (lambda p=p, k=k: mpmath.fsum(logarithmic_term(mpf(p), j) for j in range(1, k + 1)))


def geometric_cases():
    for p in PROBABILITIES:
        for k in [1, 2, 3, 10, 57, 300, 5000, 100000]:
            yield "geometricPMF", [p, str(k)], (lambda p=p, k=k: (1 - mpf(p)) ** (k - 1) * mpf(p))
            yield "geometricCDF", [p, str(k)], (lambda p=p, k=k: 1 - (1 - mpf(p)) ** k)


def negative_binomial_term(s, p, k):
    return mpmath.binomial(k + s - 1, k) * p ** s * (1 - p) ** k


def negative_binomial_cases():
    for s in [1, 3, 17, 150]:
        for p in PROBABILITIES:
            for k in [0, 1, 3, 8, 20, 57, 300, 5000]:
                yield "negativeBinomialCDF", [str(s), p, str(k)], (lambda s=s, p=p, k=k:
                                                                 mpmath.fsum(negative_binomial_term(s, mpf(p), j) for j in range(k + 1)))


FAMILIES = {
    "Binomial": binomial_cases,
    "Poisson": poisson_cases,
    "HyperGeometric": hypergeometric_cases,
    "Logarithmic": logarithmic_cases,
    "Geometric": geometric_cases,
    "NegativeBinomialCDF": negative_binomial_cases,
}


def evaluate(oracle):
    mp.dps = 100
    high = +oracle()
    mp.dps = 70
    low = +oracle()
    mp.dps = 100
    if abs(high - low) > abs(high) * mpf(10) ** -45:
        raise SystemExit("100 and 70 digits disagree")
    return high


def main():
    for family, generator in FAMILIES.items():
        cases = []
        skipped = 0
        for function, arguments, oracle in generator():
            for text in arguments:
                if "." in text:
                    assert float(text) * 512 == int(float(text) * 512), text
            value = evaluate(oracle)
            if value < mpf(10) ** -6000:
                skipped += 1
                continue
            case = {"function": function, "arguments": arguments,
                    "value": mpmath.nstr(value, 40, strip_zeros=False, min_fixed=-1, max_fixed=1)}
            if value < mpf(10) ** -290:
                case["belowDouble"] = True
            cases.append(case)
        document = {"reference": f"mpmath {mpmath.__version__}, the definitions at 100 digits, checked at 70", "cases": cases}
        text = json.dumps(document, indent=1, sort_keys=True) + "\n"
        output = FIXTURES / f"discrete{family}.json"
        output.write_text(text)
        counts = {}
        for case in cases:
            counts[case["function"]] = counts.get(case["function"], 0) + 1
        print(f"// wrote {output.name}: {counts}, {sum(1 for c in cases if c.get('belowDouble'))} below Double, "
              f"{skipped} under 1e-6000 left out, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
