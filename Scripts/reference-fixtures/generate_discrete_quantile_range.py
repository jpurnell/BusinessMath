#!/usr/bin/env python3
"""Reference quantiles of the count distributions whose true value may exceed `Int` (2026-12-21), from mpmath.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath 1.4.1> python3 generate_discrete_quantile_range.py

Writes Tests/BusinessMathTests/Fixtures/discreteQuantileRange.json. Nothing is drawn: every case is a fixed parameter set and a
fixed probability, so a second run writes the same bytes.

The quantile of a count distribution is the generalised inverse of its distribution function: the smallest `k` with
`F(k) >= p`. Where that `k` is beyond `Int.max` the set of representable counts with `F(k) >= p` is empty, and the honest answer
is `overflow`. Every other case is a `value`, and `k` is the exact count.

A true count within half a decade of `Int.max` (log10 9.2234e18) is refused, so the classification does not hang on the last
digit of a boundary. The in-range neighbours sit one to several decades inside the limit.

A `Double` counts exactly only up to 2^53: a negative binomial or logarithmic count above that, which still fits `Int`, is
`beyondDoubleCounting` and the library answers `overflow` for a `Double` (it cannot tell `k + 1` from `k`) and the exact value for
a `RealDecimal128`. The search is exact at 60 digits: a bracket by doubling, then bisection on `F(k) >= p`, where `F` is
  negative binomial, one success   the closed form `1 - (1-p)^(k+1)`
  negative binomial, s successes   `1 - sum_{j<s} C(k+s, j) p^j (1-p)^(k+s-j)` (the binomial form of the tail)
  geometric (trials, from 1)       the closed form `1 - (1-p)^k`
  logarithmic                      `1 - T(k)/L`, see `logarithmic_cdf` (hypergeometric below 5000, Bernoulli expansion above).
The parameters and `p` are read the way the library reads them: `float(text)` for `Double` (so the oracle is for exactly that
binary value), the decimal string itself for `RealDecimal128`.
"""

import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

mp.dps = 60

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "discreteQuantileRange.json"


def read(precision, text):
    return mpf(float(text)) if precision == "double" else mpf(text)


def smallest_k(cdf, first, probability):
    """`("value", k)` for the smallest integer k >= first with cdf(k) >= probability, `("overflow", None)` when k is beyond Int.max.

    A count within half a decade of `Int.max` is refused (`ValueError`). Both sides of the limit are decided by one evaluation
    each, at `Int.max` times and divided by 10^0.5, so a case beyond the limit costs two evaluations and not a bisection over
    a range of 1e300.
    """
    int_max = 2 ** 63 - 1
    above = int(mpf(int_max) * mpmath.sqrt(10))
    below = int(mpf(int_max) / mpmath.sqrt(10))
    if cdf(above) < probability:
        return "overflow", None
    if cdf(below) < probability:
        raise ValueError("the count is within half a decade of Int.max")
    if cdf(first) >= probability:
        return "value", first
    low, step = first, 1
    high = first + 1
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
    return "value", high


def nb_cdf(successes, p):
    if successes == 1:
        return lambda k: -mpmath.expm1((k + 1) * mpmath.log1p(-p))

    def cdf(k):
        # P(X > k) = P(Binomial(k + s, p) < s): a finite sum, exact however large k is (the incomplete beta at b = 1e19 does not return).
        n = k + successes
        tail = mpf(0)
        choose = mpf(1)
        for j in range(successes):
            if j > 0:
                choose = choose * (n - j + 1) / j
            tail += choose * mpmath.exp(j * mpmath.log(p) + (n - j) * mpmath.log1p(-p))
        return 1 - tail

    return cdf


def geometric_cdf(p):
    return lambda k: -mpmath.expm1(k * mpmath.log1p(-p))


def logarithmic_cdf(theta):
    """`F(k) = 1 - T(k)/L` with `L = -ln(1 - theta)` and `T(k) = sum_{i>k} theta^i / i`.

    `T` is the hypergeometric form `theta^(k+1)/(k+1) * 2F1(1, k+1; k+2; theta)` for a count below 5000, and for a larger count the
    Bernoulli expansion of `1/(1 - e^-u)` integrated against `e^(-m u)` (`m = k + 1`, `s = -ln theta`):
    `E1(m s) + e^(-m s)/(2 m) + sum_n beta_n Gamma(n, m s) / m^n` for the even `n` up to 12. The two are the same function: at
    `k = 4999` both are evaluated and must agree to 40 digits (the script stops otherwise), and by hand they agree to 30 digits at
    `theta = 0.999, k = 1000 and 5000`, `0.99999, k = 100000` and `0.9999, k = 1500`. (A quadrature of the integral was tried first and
    is wrong in the thirteenth digit at `k` of 1e14, which moved the answer by hundreds of counts.)
    """
    norm = -mpmath.log1p(-theta)
    s = -mpmath.log(theta)
    coefficients = [mpf(1) / 12, -mpf(1) / 720, mpf(1) / 30240, -mpf(1) / 1209600, mpf(1) / 47900160, -mpf(691) / 1307674368000]

    def hypergeometric(k):
        return theta ** (k + 1) / (k + 1) * mpmath.hyp2f1(1, k + 1, k + 2, theta)

    def bernoulli(k):
        m = k + 1
        x = m * s
        total = mpmath.e1(x) + mpmath.exp(-x) / (2 * m)
        for index, beta in enumerate(coefficients):
            n = 2 * (index + 1)
            total += beta * mpmath.gammainc(n, x) / m ** n
        return total

    agreement = abs(hypergeometric(4999) - bernoulli(4999))
    if agreement > mpf(10) ** (-mp.dps + 10) * hypergeometric(4999):
        raise SystemExit("the hypergeometric and Bernoulli forms of the logarithmic tail disagree at k = 4999")

    def cdf(k):
        tail = hypergeometric(k) if k < 5000 else bernoulli(k)
        return 1 - tail / norm

    return cdf


# (family, parameters, probabilities). Each parameter text is exactly representable or rounded the way `float` does.
NEGATIVE_BINOMIAL = [
    (1, "1e-300", ["0.5", "0.999"]),
    (1, "1e-20", ["0.5", "0.999999"]),
    (1, "1e-17", ["0.5", "0.999"]),
    (1, "1e-15", ["0.5", "0.999999"]),
    (1, "1e-9", ["0.5", "0.999999999"]),
    (2, "1e-19", ["0.5"]),
    (2, "1e-12", ["0.5", "0.999"]),
    (3, "1e-30", ["0.9", "0.999999"]),
    (3, "1e-14", ["0.5", "0.999"]),
    (5, "1e-17", ["0.5", "0.999"]),
]
GEOMETRIC = [
    ("1e-300", ["0.5", "0.999"]),
    ("1e-20", ["0.5", "0.999999"]),
    ("1e-17", ["0.5", "0.999"]),
    ("1e-15", ["0.5", "0.999999"]),
    ("1e-9", ["0.5", "0.999999999"]),
]
# `theta` near one: the tail is long, `F(k)` close to one only at counts of order `1/(1-theta)`.
LOGARITHMIC_DECIMAL = [
    ("0.999999999999", ["0.5", "0.99", "0.999"]),
    ("0.999999999999999", ["0.5", "0.99", "0.999"]),
    ("0.9999999999999999999999", ["0.5", "0.99", "0.999"]),
    ("0.999999999999999999999999999999", ["0.5", "0.99"]),
]
LOGARITHMIC_DOUBLE = [
    ("0.999999999", ["0.5", "0.99", "0.999"]),
    ("0.999999999999", ["0.5", "0.99", "0.999"]),
    ("0.9999999999999", ["0.9", "0.999"]),
]


def main():
    cases = []

    def add(precision, family, parameters, p_text, first, cdf):
        try:
            kind, count = smallest_k(cdf, first, read(precision, p_text))
            if precision == "double" and kind == "value":
                # A `Double` counts exactly only up to 2^53 = 9.007e15: above it `k + 1 == k`, and the library reads the count as not
                # reached. A true count between there and Int.max is `beyondDoubleCounting`: `Double` answers overflow, `RealDecimal128`
                # the value. The geometric closed form is not asked to be exact up there, so it refuses the band.
                limit_low = 2 ** 53 / mpmath.sqrt(10)
                limit_high = 2 ** 53 * mpmath.sqrt(10)
                if limit_low <= count <= limit_high:
                    raise ValueError("the count is within half a decade of 2^53, where a Double stops counting exactly")
                if count > limit_high:
                    if family == "Geometric":
                        raise ValueError("a Double geometric closed form is not exact above 2^53")
                    kind = "beyondDoubleCounting"
        except ValueError as refusal:
            print("refused", precision, family, parameters, p_text, refusal, flush=True)
            return
        entry = {"precision": precision, "family": family, "parameters": parameters, "p": p_text, "kind": kind}
        if count is not None:
            entry["k"] = str(count)
            entry["log10"] = mpmath.nstr(mpmath.log10(mpf(count)), 6)
        cases.append(entry)
        print(precision, family, parameters, p_text, kind, count, flush=True)

    for precision in ("double", "decimal"):
        for successes, p_text, probabilities in NEGATIVE_BINOMIAL:
            cdf = nb_cdf(successes, read(precision, p_text))
            for q in probabilities:
                add(precision, "NegativeBinomial", {"successes": str(successes), "p": p_text}, q, 0, cdf)
        for p_text, probabilities in GEOMETRIC:
            cdf = geometric_cdf(read(precision, p_text))
            for q in probabilities:
                add(precision, "Geometric", {"p": p_text}, q, 1, cdf)
        for theta, probabilities in (LOGARITHMIC_DECIMAL if precision == "decimal" else LOGARITHMIC_DOUBLE):
            cdf = logarithmic_cdf(read(precision, theta))
            for q in probabilities:
                add(precision, "Logarithmic", {"p": theta}, q, 1, cdf)

    document = {"reference": "mpmath " + mpmath.__version__ + " at 60 digits", "cases": cases}
    OUTPUT.write_text(json.dumps(document, indent=1) + "\n")
    print("wrote", OUTPUT, len(cases), "cases")


if __name__ == "__main__":
    main()
