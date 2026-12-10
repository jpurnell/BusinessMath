#!/usr/bin/env python3
"""Reference values for the distribution structs made generic over `Real` (2026-12-10), from mpmath.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    .venv/bin/python generate_decimal_distribution_families.py

Writes Tests/BusinessMathTests/Fixtures/decimalDistributionFamilies.json. Each case is a family, its
parameters as decimal numerals, a function (`pdf`, `cdf` and `quantile`; `pmf`, `cdf` and `quantile` for a
discrete family), the argument, and the exact value rounded to 40 significant digits (six digits finer than
`RealDecimal128`, so a test measures an error against a value finer than the type).

This script draws **nothing**. Every argument is chosen here, by a rule you can read: the quantile
probabilities in `PROBABILITIES` give the points at which the density and the distribution function are
evaluated (each rounded to eight significant digits, so the argument is a short numeral the Swift side
parses exactly), and the same probabilities, plus one near each end, are the arguments of the quantile.
The full seeded accuracy sweep of these families is the next task; this fixture is the part that runs in CI.

Each family's formulas are written from its textbook definition, not from the Swift code under test.
"""

import hashlib
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

mp.dps = 120

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "decimalDistributionFamilies.json"

PROBABILITIES = ["0.02", "0.1", "0.3", "0.5", "0.75", "0.95"]
QUANTILE_PROBABILITIES = ["0.000001", "0.02", "0.1", "0.3", "0.5", "0.75", "0.95", "0.999999"]


def num(text):
    return mpf(text)


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def eight(value):
    return mpmath.nstr(value, 8, min_fixed=-20, max_fixed=20)


def bisect_quantile(cdf, p, low, high):
    """The smallest x with cdf(x) >= p, by expanding the bracket and bisecting to 400 halvings."""
    p = mpf(p)
    step = mpf(1)
    while cdf(low) > p:
        low = low - step
        step *= 2
    step = mpf(1)
    while cdf(high) < p:
        high = high + step
        step *= 2
    for _ in range(420):
        middle = (low + high) / 2
        if cdf(middle) < p:
            low = middle
        else:
            high = middle
    return (low + high) / 2


def phi(z):
    return mp.ncdf(z)


def small_phi(z):
    return mp.npdf(z)


def gamma_cdf(shape, x):
    return mp.gammainc(shape, 0, x, regularized=True)


def beta_cdf(a, b, x):
    return mp.betainc(a, b, 0, x, regularized=True)


# Each continuous family is (parameter names, list of parameter value tuples, builder(params) -> (pdf, cdf, quantile)).
# The builder receives mpf values.

def cauchy(p):
    loc, s = p
    return (lambda x: 1 / (mp.pi * s * (1 + ((x - loc) / s) ** 2)),
            lambda x: mpf(1) / 2 + mp.atan((x - loc) / s) / mp.pi,
            lambda q: loc + s * mp.tan(mp.pi * (q - mpf(1) / 2)))


def laplace(p):
    loc, s = p
    return (lambda x: mp.exp(-abs(x - loc) / s) / (2 * s),
            lambda x: mp.exp((x - loc) / s) / 2 if x <= loc else 1 - mp.exp(-(x - loc) / s) / 2,
            lambda q: loc + s * mp.log(2 * q) if q < mpf(1) / 2 else loc - s * mp.log(2 * (1 - q)))


def levy(p):
    loc, s = p
    return (lambda x: mp.sqrt(s / (2 * mp.pi)) * mp.exp(-s / (2 * (x - loc))) / (x - loc) ** mpf("1.5"),
            lambda x: mp.erfc(mp.sqrt(s / (2 * (x - loc)))),
            lambda q: loc + s / (2 * mp.erfinv(1 - q) ** 2))


def burr12(p):
    loc, s, c, k = p
    return (lambda x: c * k * ((x - loc) / s) ** (c - 1) * (1 + ((x - loc) / s) ** c) ** (-k - 1) / s,
            lambda x: 1 - (1 + ((x - loc) / s) ** c) ** (-k),
            lambda q: loc + s * ((1 - q) ** (-1 / k) - 1) ** (1 / c))


def dagum(p):
    loc, s, c, k = p
    return (lambda x: c * k * ((x - loc) / s) ** (-c - 1) * (1 + ((x - loc) / s) ** (-c)) ** (-k - 1) / s,
            lambda x: (1 + ((x - loc) / s) ** (-c)) ** (-k),
            lambda q: loc + s * (q ** (-1 / k) - 1) ** (-1 / c))


def log_logistic(p):
    loc, s, b = p
    return (lambda x: (b / s) * ((x - loc) / s) ** (b - 1) / (1 + ((x - loc) / s) ** b) ** 2,
            lambda x: 1 / (1 + ((x - loc) / s) ** (-b)),
            lambda q: loc + s * (q / (1 - q)) ** (1 / b))


def reciprocal(p):
    lo, hi = p
    span = mp.log(hi / lo)
    return (lambda x: 1 / (x * span),
            lambda x: mp.log(x / lo) / span,
            lambda q: lo * (hi / lo) ** q)


def pareto2(p):
    s, a = p
    return (lambda x: (a / s) * (1 + x / s) ** (-a - 1),
            lambda x: 1 - (1 + x / s) ** (-a),
            lambda q: s * ((1 - q) ** (-1 / a) - 1))


def max_extreme(p):
    loc, s = p
    return (lambda x: mp.exp(-((x - loc) / s) - mp.exp(-((x - loc) / s))) / s,
            lambda x: mp.exp(-mp.exp(-((x - loc) / s))),
            lambda q: loc - s * mp.log(-mp.log(q)))


def min_extreme(p):
    loc, s = p
    return (lambda x: mp.exp(((x - loc) / s) - mp.exp((x - loc) / s)) / s,
            lambda x: 1 - mp.exp(-mp.exp((x - loc) / s)),
            lambda q: loc + s * mp.log(-mp.log(1 - q)))


def frechet(p):
    loc, s, a = p
    return (lambda x: (a / s) * ((x - loc) / s) ** (-a - 1) * mp.exp(-((x - loc) / s) ** (-a)),
            lambda x: mp.exp(-((x - loc) / s) ** (-a)),
            lambda q: loc + s * (-mp.log(q)) ** (-1 / a))


def inverse_gaussian(p):
    mu, lam = p

    def cdf(x):
        if x <= 0:
            return mpf(0)
        root = mp.sqrt(lam / x)
        return phi(root * (x / mu - 1)) + mp.exp(2 * lam / mu) * phi(-root * (x / mu + 1))

    return (lambda x: mp.sqrt(lam / (2 * mp.pi * x ** 3)) * mp.exp(-lam * (x - mu) ** 2 / (2 * mu ** 2 * x)),
            cdf,
            lambda q: bisect_quantile(cdf, q, mpf(0), mu))


def johnson_sb(p):
    g, d, lo, hi = p
    w = hi - lo
    return (lambda x: d / (w * ((x - lo) / w) * (1 - (x - lo) / w)) * small_phi(g + d * mp.log(((x - lo) / w) / (1 - (x - lo) / w))),
            lambda x: phi(g + d * mp.log(((x - lo) / w) / (1 - (x - lo) / w))),
            lambda q: lo + w / (1 + mp.exp(-(mp.sqrt(2) * mp.erfinv(2 * q - 1) - g) / d)))


def johnson_su(p):
    g, d, loc, s = p
    return (lambda x: d * small_phi(g + d * mp.asinh((x - loc) / s)) / (s * mp.sqrt(1 + ((x - loc) / s) ** 2)),
            lambda x: phi(g + d * mp.asinh((x - loc) / s)),
            lambda q: loc + s * mp.sinh((mp.sqrt(2) * mp.erfinv(2 * q - 1) - g) / d))


def fatigue_life(p):
    loc, s, g = p

    def pdf(x):
        y = (x - loc) / s
        root = mp.sqrt(y)
        return small_phi((root - 1 / root) / g) * (root + 1 / root) / (2 * g * y * s)

    def quantile(q):
        half = g * mp.sqrt(2) * mp.erfinv(2 * q - 1) / 2
        return loc + s * (half + mp.sqrt(half ** 2 + 1)) ** 2

    return (pdf, lambda x: phi((mp.sqrt((x - loc) / s) - 1 / mp.sqrt((x - loc) / s)) / g), quantile)


def erf_family(p):
    (h,) = p
    sigma = 1 / (h * mp.sqrt(2))
    return (lambda x: small_phi(x / sigma) / sigma,
            lambda x: phi(x / sigma),
            lambda q: sigma * mp.sqrt(2) * mp.erfinv(2 * q - 1))


def erlang(p):
    k, s = p
    return (lambda x: x ** (k - 1) * mp.exp(-x / s) / (s ** k * mp.gamma(k)),
            lambda x: gamma_cdf(k, x / s),
            lambda q: bisect_quantile(lambda x: gamma_cdf(k, x / s), q, mpf(0), k * s))


def pearson5(p):
    a, b = p
    return (lambda x: b ** a * x ** (-a - 1) * mp.exp(-b / x) / mp.gamma(a),
            lambda x: 1 - gamma_cdf(a, b / x),
            lambda q: b / bisect_quantile(lambda t: gamma_cdf(a, t), 1 - q, mpf(0), a))


def pearson6(p):
    a1, a2, b = p
    cdf = lambda x: beta_cdf(a1, a2, (x / b) / (1 + x / b))
    return (lambda x: (x / b) ** (a1 - 1) * (1 + x / b) ** (-a1 - a2) / (mp.beta(a1, a2) * b),
            cdf,
            lambda q: bisect_quantile(cdf, q, mpf(0), b))


def beta_generalised(p):
    a, b, lo, hi = p
    w = hi - lo
    cdf = lambda x: beta_cdf(a, b, (x - lo) / w)
    return (lambda x: ((x - lo) / w) ** (a - 1) * (1 - (x - lo) / w) ** (b - 1) / (mp.beta(a, b) * w),
            cdf,
            lambda q: lo + w * bisect_quantile(lambda t: beta_cdf(a, b, t), q, mpf(0), mpf(1)))


def beta_subjective(p):
    lo, likely, mean, hi = p
    alpha = (mean - lo) * (2 * likely - lo - hi) / ((likely - mean) * (hi - lo))
    beta = alpha * (hi - mean) / (mean - lo)
    return beta_generalised((alpha, beta, lo, hi))


def myerson(p):
    low, mode, high, prob = p
    z = mp.sqrt(2) * mp.erfinv(2 * (1 - (1 - prob) / 2) - 1)
    lower_arm, upper_arm = mode - low, high - mode
    b = upper_arm / lower_arm

    def quantile(q):
        standard = mp.sqrt(2) * mp.erfinv(2 * q - 1)
        return mode + upper_arm * (b ** (standard / z) - 1) / (b - 1)

    def standard_at(x):
        inner = 1 + (x - mode) * (b - 1) / upper_arm
        return z * mp.log(inner) / mp.log(b), inner

    def cdf(x):
        standard, inner = standard_at(x)
        return phi(standard)

    def pdf(x):
        standard, inner = standard_at(x)
        return small_phi(standard) * abs(z / mp.log(b) * (b - 1) / (upper_arm * inner))

    return pdf, cdf, quantile


def chi_squared(p):
    (df,) = p
    cdf = lambda x: gamma_cdf(df / 2, x / 2)
    return (lambda x: x ** (df / 2 - 1) * mp.exp(-x / 2) / (2 ** (df / 2) * mp.gamma(df / 2)),
            cdf,
            lambda q: bisect_quantile(cdf, q, mpf(0), df))


def f_family(p):
    d1, d2 = p
    cdf = lambda x: beta_cdf(d1 / 2, d2 / 2, d1 * x / (d1 * x + d2))
    return (lambda x: mp.sqrt((d1 * x) ** d1 * d2 ** d2 / (d1 * x + d2) ** (d1 + d2)) / (x * mp.beta(d1 / 2, d2 / 2)),
            cdf,
            lambda q: bisect_quantile(cdf, q, mpf(0), mpf(1)))


def student_t(p):
    (nu,) = p

    def cdf(x):
        return mpf(1) / 2 + x * mp.gamma((nu + 1) / 2) * mp.hyp2f1(mpf(1) / 2, (nu + 1) / 2, mpf(3) / 2, -x * x / nu) \
            / (mp.sqrt(mp.pi * nu) * mp.gamma(nu / 2))

    # The median of a symmetric law is exactly zero; a bisection would return 1e-122 and a relative error of one against it.
    return (lambda x: mp.gamma((nu + 1) / 2) / (mp.sqrt(nu * mp.pi) * mp.gamma(nu / 2)) * (1 + x * x / nu) ** (-(nu + 1) / 2),
            cdf,
            lambda q: mpf(0) if q == mpf(1) / 2 else bisect_quantile(cdf, q, mpf(-1), mpf(1)))


CONTINUOUS = {
    "Cauchy": (["location", "scale"], [("1", "2"), ("-3", "0.5")], cauchy),
    "Laplace": (["location", "scale"], [("0.5", "1.5"), ("-2", "4")], laplace),
    "Levy": (["location", "scale"], [("-1", "2"), ("3", "0.25")], levy),
    "Burr12": (["location", "scale", "shape1", "shape2"], [("-0.5", "2", "3", "1.5"), ("1", "0.7", "1.2", "4")], burr12),
    "Dagum": (["location", "scale", "shape1", "shape2"], [("-0.5", "2", "3", "1.5"), ("1", "0.7", "1.2", "4")], dagum),
    "LogLogistic": (["location", "scale", "shape"], [("-1", "2", "3"), ("0", "5", "1.5")], log_logistic),
    "Reciprocal": (["min", "max"], [("0.5", "20"), ("3", "4000")], reciprocal),
    "Pareto2": (["scale", "shape"], [("2", "3"), ("0.3", "1.7")], pareto2),
    "MaxExtreme": (["location", "scale"], [("1", "2"), ("-4", "0.6")], max_extreme),
    "MinExtreme": (["location", "scale"], [("1", "2"), ("-4", "0.6")], min_extreme),
    "Frechet": (["location", "scale", "shape"], [("-1", "2", "3"), ("0", "0.5", "1.4")], frechet),
    "InverseGaussian": (["mu", "lambda"], [("2", "3"), ("0.5", "10")], inverse_gaussian),
    "JohnsonSB": (["shape1", "shape2", "min", "max"], [("0.5", "1.2", "-1", "10"), ("-0.7", "0.8", "2", "3")], johnson_sb),
    "JohnsonSU": (["shape1", "shape2", "location", "scale"], [("0.3", "1.4", "1", "2"), ("-1.1", "0.9", "-5", "0.5")], johnson_su),
    "FatigueLife": (["location", "scale", "shape"], [("-1", "2", "0.7"), ("0", "5", "1.8")], fatigue_life),
    "Erf": (["h"], [("0.5",), ("2.5",)], erf_family),
    "Erlang": (["stages", "scale"], [("3", "2"), ("12", "0.4")], erlang),
    "Pearson5": (["alpha", "beta"], [("3", "2"), ("0.8", "5")], pearson5),
    "Pearson6": (["alpha1", "alpha2", "beta"], [("3", "4", "2"), ("0.9", "2.5", "0.3")], pearson6),
    "BetaGeneralised": (["shape1", "shape2", "min", "max"], [("2", "3", "-1", "9"), ("0.6", "1.7", "0", "1")], beta_generalised),
    "BetaSubjective": (["min", "likely", "mean", "max"], [("-1", "3", "3.5", "9"), ("0", "2", "2.6", "10")], beta_subjective),
    "Myerson": (["low", "mode", "high", "probability"], [("1", "3", "10", "0.9"), ("0", "4", "5", "0.95")], myerson),
    "ChiSquared": (["degreesOfFreedom"], [("5",), ("2.5",)], chi_squared),
    "F": (["df1", "df2"], [("4", "7"), ("12", "30")], f_family),
    "T": (["degreesOfFreedom"], [("5",), ("30",)], student_t),
    "StudentT": (["degreesOfFreedom"], [("5.5",), ("1.5",)], student_t),
}
"""Family -> (parameter names, parameter sets as numerals, builder). Names are the Swift initialiser labels."""


def continuous_cases(name, names, sets, builder):
    cases = []
    for numerals in sets:
        pdf, cdf, quantile = builder(tuple(num(t) for t in numerals))
        parameters = dict(zip(names, numerals))
        points = []
        for q in PROBABILITIES:
            x = quantile(num(q))
            points.append(eight(x))
        for text in points:
            x = num(text)
            cases.append({"family": name, "parameters": parameters, "function": "pdf", "argument": text, "value": forty(pdf(x))})
            cases.append({"family": name, "parameters": parameters, "function": "cdf", "argument": text, "value": forty(cdf(x))})
        for q in QUANTILE_PROBABILITIES:
            cases.append({"family": name, "parameters": parameters, "function": "quantile", "argument": q,
                          "value": forty(quantile(num(q)))})
    return cases


# Discrete families: (parameter names, parameter sets, builder(params) -> (pmf(k), cdf(k), support-first, support-last or None)).

def poisson(p):
    (lam,) = p
    return (lambda k: mp.exp(-lam) * lam ** k / mp.factorial(k),
            lambda k: mp.gammainc(k + 1, lam, mp.inf, regularized=True),
            0, None)


def hypergeometric(p):
    n, big_k, total = (int(v) for v in p)
    lower = max(0, n - (total - big_k))
    upper = min(n, big_k)
    pmf = lambda k: mp.binomial(big_k, k) * mp.binomial(total - big_k, n - k) / mp.binomial(total, n)
    return (pmf, lambda k: sum(pmf(i) for i in range(lower, k + 1)), lower, upper)


def negative_binomial(p):
    s, prob = int(p[0]), p[1]
    return (lambda k: mp.binomial(k + s - 1, k) * prob ** s * (1 - prob) ** k,
            lambda k: beta_cdf(s, k + 1, prob),
            0, None)


def logarithmic(p):
    (prob,) = p
    pmf = lambda k: -(prob ** k) / (k * mp.log(1 - prob))
    return (pmf, lambda k: sum(pmf(i) for i in range(1, k + 1)), 1, None)


def discrete_uniform(p):
    count = len(p)
    return (lambda k: mpf(1) / count if 0 <= k < count else mpf(0),
            lambda k: mpf(0) if k < 0 else (mpf(1) if k >= count - 1 else mpf(k + 1) / count),
            0, count - 1)


DISCRETE = {
    "Poisson": (["lambda"], [("4.2",), ("30.5",)], poisson, [0, 1, 3, 4, 7, 12, 25, 40]),
    "HyperGeometric": (["draws", "successes", "population"], [("10", "12", "40"), ("30", "70", "200")], hypergeometric, None),
    "NegativeBinomial": (["successes", "p"], [("3", "0.4"), ("8", "0.15")], negative_binomial, [0, 1, 2, 5, 9, 20, 40]),
    "Logarithmic": (["p"], [("0.6",), ("0.93",)], logarithmic, [1, 2, 3, 5, 9, 20, 60]),
}


def discrete_quantile(pmf_cdf, p, start, ceiling):
    """The smallest k with cdf(k) >= p."""
    k = start
    while True:
        if pmf_cdf(k) >= p or (ceiling is not None and k >= ceiling):
            return k
        k += 1


def discrete_cases(name, names, sets, builder, ks):
    cases = []
    for numerals in sets:
        values = tuple(num(t) for t in numerals)
        pmf, cdf, first, last = builder(values)
        parameters = dict(zip(names, numerals))
        points = ks if ks is not None else list(range(first, last + 1, max(1, (last - first) // 8)))
        for k in points:
            cases.append({"family": name, "parameters": parameters, "function": "pmf", "argument": str(k), "value": forty(pmf(k))})
            cases.append({"family": name, "parameters": parameters, "function": "cdf", "argument": str(k), "value": forty(cdf(k))})
        for q in QUANTILE_PROBABILITIES:
            k = discrete_quantile(cdf, num(q), first, last)
            cases.append({"family": name, "parameters": parameters, "function": "quantile", "argument": q, "value": str(k)})
    return cases


ENABLED = {
    "Cauchy", "Laplace", "Levy", "Burr12", "Dagum", "LogLogistic", "Reciprocal", "Pareto2", "MaxExtreme", "MinExtreme",
    "Frechet", "InverseGaussian", "JohnsonSB", "JohnsonSU", "FatigueLife", "Erf", "Erlang", "Pearson5", "Pearson6",
    "BetaGeneralised", "BetaSubjective", "Myerson",
    "ChiSquared", "F", "T", "StudentT", "Poisson", "HyperGeometric", "NegativeBinomial", "Logarithmic",
}
"""The families that are generic over `Real` in this commit. A family is added here in the commit that converts it, so the fixture
never holds a family the Swift test cannot build."""


def main():
    cases = []
    for name, (names, sets, builder) in CONTINUOUS.items():
        if name in ENABLED:
            cases += continuous_cases(name, names, sets, builder)
    for name, (names, sets, builder, ks) in DISCRETE.items():
        if name in ENABLED:
            cases += discrete_cases(name, names, sets, builder, ks)
    payload = {
        "reference": f"mpmath {mpmath.__version__} at {mp.dps} digits; arguments chosen in generate_decimal_distribution_families.py, none drawn",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
