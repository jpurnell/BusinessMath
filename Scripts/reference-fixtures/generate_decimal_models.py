#!/usr/bin/env python3
"""Reference values for the multivariate normal and log-normal and the Nelson-Siegel curve in `RealDecimal128` (2026-12-10), from mpmath.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    .venv/bin/python generate_decimal_models.py

Writes Tests/BusinessMathTests/Fixtures/decimalModels.json. Each case is a model, its parameters as decimal numerals, a function, the
argument and the value rounded to 40 significant digits (six digits finer than `RealDecimal128`). A list is comma-separated.

This script draws **nothing**. The multivariate samplers consume 64-bit generator words, and the test feeds them a scripted generator
that returns the words listed here in order; the words are `WORD_STRIDE * (k + 1) mod 2^64`, a rule you can read, and the oracle maps each
to the uniform the package maps it to (`openUnitUniform`: `((word >> 12) + 1/2) * 2^-52`, exact), applies the Box-Muller sine branch
(`sqrt(-2 ln u1) * sin(2 pi u2)`, the `z1` of `boxMullerSeed`), multiplies by the Cholesky factor of the correlation matrix and scales.
Everything is written from the definitions, not from the Swift code under test.
"""

import hashlib
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

mp.dps = 120

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "decimalModels.json"
WORD_STRIDE = 0x1D8E4E27C47D124F
MASK = (1 << 64) - 1


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def words(count):
    return [(WORD_STRIDE * (k + 1)) & MASK for k in range(count)]


def uniform(word):
    return (mpf(word >> 12) + mpf(1) / 2) / mpf(2) ** 52


def normals(word_list):
    """One standard normal per pair of words: sqrt(-2 ln u1) sin(2 pi u2)."""
    out = []
    for k in range(0, len(word_list), 2):
        u1, u2 = uniform(word_list[k]), uniform(word_list[k + 1])
        out.append(mp.sqrt(-2 * mp.log(u1)) * mp.sin(2 * mp.pi * u2))
    return out


def matrix(text):
    return [[mpf(v) for v in row.split(",")] for row in text.split(";")]


def cholesky(a):
    n = len(a)
    low = [[mpf(0)] * n for _ in range(n)]
    for i in range(n):
        for j in range(i + 1):
            total = sum(low[i][k] * low[j][k] for k in range(j))
            low[i][j] = mp.sqrt(a[i][i] - total) if i == j else (a[i][j] - total) / low[j][j]
    return low


def correlated(correlation, z):
    low = cholesky(correlation)
    return [sum(low[i][j] * z[j] for j in range(len(z))) for i in range(len(z))]


def lst(values):
    return ",".join(forty(v) for v in values)


def mv_normal_cases():
    cases = []
    for parameters in ({"means": "1,-2,0.5", "covariance": "4,1.2,0.3;1.2,2,-0.4;0.3,-0.4,1"},
                       {"means": "0,10", "covariance": "1,0.9;0.9,4"}):
        means = [mpf(v) for v in parameters["means"].split(",")]
        cov = matrix(parameters["covariance"])
        n = len(means)
        sd = [mp.sqrt(cov[i][i]) for i in range(n)]
        corr = [[cov[i][j] / (sd[i] * sd[j]) for j in range(n)] for i in range(n)]
        for draw in range(3):
            w = words(2 * n * 3)[2 * n * draw: 2 * n * (draw + 1)]
            z = correlated(corr, normals(w))
            value = [means[i] + sd[i] * z[i] for i in range(n)]
            cases.append({"model": "MVNormal", "parameters": parameters, "function": "sample",
                          "argument": ",".join(str(x) for x in w), "value": lst(value)})
        cases.append({"model": "MVNormal", "parameters": parameters, "function": "correlation", "argument": "",
                      "value": lst([corr[i][j] for i in range(n) for j in range(n)])})
        cases.append({"model": "MVNormal", "parameters": parameters, "function": "standardDeviations", "argument": "", "value": lst(sd)})
    return cases


def mv_log_normal_cases():
    cases = []
    for parameters in ({"logMeans": "0.1,-0.2", "logStandardDeviations": "0.5,0.3", "correlation": "1,0.4;0.4,1"},
                       {"logMeans": "1,0,-1", "logStandardDeviations": "0.2,0.6,0.1", "correlation": "1,0.5,-0.2;0.5,1,0.1;-0.2,0.1,1"}):
        mu = [mpf(v) for v in parameters["logMeans"].split(",")]
        sigma = [mpf(v) for v in parameters["logStandardDeviations"].split(",")]
        corr = matrix(parameters["correlation"])
        n = len(mu)
        for draw in range(3):
            w = words(2 * n * 3)[2 * n * draw: 2 * n * (draw + 1)]
            z = correlated(corr, normals(w))
            cases.append({"model": "MVLogNormal", "parameters": parameters, "function": "sample", "argument": ",".join(str(x) for x in w),
                          "value": lst([mp.exp(mu[i] + sigma[i] * z[i]) for i in range(n)])})
        cases.append({"model": "MVLogNormal", "parameters": parameters, "function": "expectedValues", "argument": "",
                      "value": lst([mp.exp(mu[i] + sigma[i] ** 2 / 2) for i in range(n)])})
        variances = [mp.expm1(sigma[i] ** 2) * mp.exp(2 * mu[i] + sigma[i] ** 2) for i in range(n)]
        cases.append({"model": "MVLogNormal", "parameters": parameters, "function": "variances", "argument": "", "value": lst(variances)})
        for i in range(n):
            for j in range(n):
                cov = mp.exp(mu[i] + mu[j] + (sigma[i] ** 2 + sigma[j] ** 2) / 2) * mp.expm1(corr[i][j] * sigma[i] * sigma[j])
                cases.append({"model": "MVLogNormal", "parameters": parameters, "function": "covariance", "argument": f"{i},{j}", "value": forty(cov)})
                cases.append({"model": "MVLogNormal", "parameters": parameters, "function": "impliedValueCorrelation", "argument": f"{i},{j}",
                              "value": forty(cov / mp.sqrt(variances[i] * variances[j]))})
    return cases


def ns_yield(b0, b1, b2, lam, tau):
    x = tau / lam
    f1 = (1 - mp.exp(-x)) / x
    return b0 + b1 * f1 + b2 * (f1 - mp.exp(-x))


def nelson_siegel_cases():
    cases = []
    for parameters in ({"beta0": "0.05", "beta1": "-0.01", "beta2": "0.005", "lambda": "2.5"},
                       {"beta0": "0.03", "beta1": "0.02", "beta2": "-0.03", "lambda": "0.75"}):
        b0, b1, b2, lam = (mpf(parameters[k]) for k in ("beta0", "beta1", "beta2", "lambda"))
        for tau in ("0.0000001", "0.01", "0.25", "1", "2.5", "7", "30", "100"):
            t = mpf(tau)
            cases.append({"model": "NelsonSiegel", "parameters": parameters, "function": "yield", "argument": tau,
                          "value": forty(ns_yield(b0, b1, b2, lam, t))})
            x = t / lam
            cases.append({"model": "NelsonSiegel", "parameters": parameters, "function": "forwardRate", "argument": tau,
                          "value": forty(b0 + b1 * mp.exp(-x) + b2 * x * mp.exp(-x))})
        for maturity, coupon, face, frequency in (("5", "0.04", "100", "2"), ("10", "0.06", "1000", "1"), ("2.5", "0.03", "100", "4")):
            m, c, fv, f = mpf(maturity), mpf(coupon), mpf(face), int(frequency)
            periods = max(1, int(m * f))
            total = mpf(0)
            for k in range(1, periods + 1):
                tk = mpf(k) / f
                total += fv * c / f * mp.exp(-ns_yield(b0, b1, b2, lam, tk) * tk)
            total += fv * mp.exp(-ns_yield(b0, b1, b2, lam, m) * m)
            cases.append({"model": "NelsonSiegel", "parameters": parameters, "function": "price",
                          "argument": f"{maturity},{coupon},{face},{frequency}", "value": forty(total)})
    return cases


def main():
    cases = mv_normal_cases() + mv_log_normal_cases() + nelson_siegel_cases()
    payload = {"reference": f"mpmath {mpmath.__version__} at {mp.dps} digits; scripted words WORD_STRIDE*(k+1) mod 2^64, none drawn", "cases": cases}
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    OUTPUT.write_text(text)
    print(f"// wrote {OUTPUT.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
