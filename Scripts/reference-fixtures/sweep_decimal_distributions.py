#!/usr/bin/env python3
"""Sweep the inverse normal CDF, the non-central chi-squared and t CDFs, the hypergeometric and
the binomial mass functions, in RealDecimal128 (or Double), against mpmath and exact integers, and
report the worst errors per region.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    PATH="$HOME/.swiftly/bin:$PATH"                    # a Swift 6.4 toolchain first on PATH
    .venv/bin/python sweep_decimal_distributions.py    # no arguments: the canonical run
    .venv/bin/python sweep_decimal_distributions.py --double

This script draws nothing. The arguments come from the `decimal-sweep` executable
(`Sources/DecimalSweep/DistributionCases.swift`), by the rules in `SweepDraws.swift`; the seed and
the counts are the literals below. Exit status 1 if any case has no trustworthy oracle value.

Oracles (mpmath 1.4.1 at 120 digits or more; the exact numerals the executable printed; in `--double`
mode the exact binary value of each Double):

- `inverseNormal`: the root of `ln Phi(z) - ln q` by Newton's method (`Phi(z) = erfc(-z/sqrt 2)/2`),
  where `q = min(p, 1 - p)` and `z` is mirrored for `p > 1/2`; `1 - p` is exact for a numeral of at
  most 34 digits. Started from the executable's answer and checked: the residual of `Phi/q - 1` must
  be below 1e-100.
- `nonCentralChi2`: the defining Poisson mixture
  `sum_j exp(-h) h^j / j! * P(k/2 + j, x/2)`, `h = lambda/2`, with `P` the regularized lower
  incomplete gamma. `P` is computed by mpmath's `gammainc` at the top of the window and by the exact
  recurrence `P(a, x) = P(a+1, x) + x^a e^-x / Gamma(a+1)` below it (every term positive); the first
  case of each stratum with `h > 300` is also summed by direct `gammainc` at every `j` and must agree
  to 1e-100, so the recurrence is checked, not assumed. The window ends where the contribution falls
  below 1e-125 of the largest one probed.
- `nonCentralT`: the series of Lenth (1989), AS 243, and Boost's `non_central_t_distribution`,
  `P(t) = Phi(-d) + 1/2 sum_j [p_j I_x(j + 1/2, v/2) + q_j I_x(j + 1, v/2)]` for `t >= 0`, `x = t^2 /
  (t^2 + v)`, and `P(t; d) = 1 - P(-t; -d)` for `t < 0`, summed at 250 digits with `I` anchored by
  `betainc` and recurred exactly. That is one source; `crosscheck_noncentral.py` checks a handful of
  values against a second, independent one (the defining integral by quadrature, and scipy).
- `hypergeometric`: `C(r, x) C(N - r, n - x) / C(N, n)` in exact integers (`math.comb`), divided once.
- `binomial`: `C(n, k)` exactly times `p^k (1-p)^(n-k)` at 160 digits (the error of the powers is
  below 1e-150).
- `bondYieldNegative`, `amortizingYieldNegative`: the yield solver on bonds priced at a yield below
  zero (`sweep_decimal_solvers.yield_oracle`: the root of the exact price equation on the printed cash
  flows). A yield may be near zero, so the absolute error is the figure to read there.

For each region the table gives the cases compared, the number that threw, returned NaN or trapped
("failed"), the worst error in units in the last place of the exact value, the worst relative error,
the digits that agrees with (-log10 of it), the worst absolute error, and, for a probability above one
half whose complement exceeds 1e-20 (1e-10 in `--double`), "tail rel": the worst relative error of the
complement `1 - result`. A case whose exact value is below the type's smallest normal number is not an
accuracy case: it is counted as "underflow".
"""

import argparse
import math
import struct
import subprocess
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf, fabs, floor, log10

sys.path.insert(0, str(Path(__file__).resolve().parent))
import decimal_sweep_tool  # noqa: E402
import sweep_decimal_solvers as solvers  # noqa: E402

mp.dps = 120

SEED = 20261212
"""The master seed. Each function's stream is this seed combined with the function's name."""

COUNT = {"inverseNormal": 600, "nonCentralChi2": 600, "nonCentralT": 700, "hypergeometric": 500, "binomial": 500,
         "bondYieldNegative": 300, "amortizingYieldNegative": 300}
"""Cases per function, a multiple of its number of regions."""

NUMBER = solvers.num

SMALLEST_NORMAL = {False: mpf("1e-6143"), True: mpf(2) ** -1022}
"""The smallest positive normal number of RealDecimal128 and of Double."""


def run_tool(binary, name, count):
    """The lines of the sweep; if the process dies (a trap), each case is run alone and a case that dies is TRAPPED."""
    done = subprocess.run([str(binary), "sweep", name, str(SEED), str(count)], capture_output=True, text=True)
    if done.returncode == 0:
        return [line.split(" ") for line in done.stdout.splitlines() if line]
    rows = []
    for index in range(count):
        single = subprocess.run([str(binary), "sweep", name, str(SEED), str(count), str(index)],
                                capture_output=True, text=True)
        if single.returncode == 0:
            rows.append(single.stdout.strip().split(" "))
        else:
            # Re-draw the arguments without evaluating: the executable prints nothing for a trap, so the
            # arguments are recovered from the neighbouring stream by the function's own strata (not
            # needed: the case is only counted).
            rows.append([name, "TRAPPED"])
    return rows


def regions(binary, name):
    done = subprocess.run([str(binary), "strata", name.removesuffix("Double")], check=True, capture_output=True, text=True)
    return [line for line in done.stdout.splitlines() if line]


# ---------------------------------------------------------------- oracles

def normal_cdf(z):
    return mpmath.erfc(-z / mpmath.sqrt(2)) / 2


def inverse_normal_oracle(p, got):
    """The z with Phi(z) = p, polished from the executable's answer; None when it cannot be trusted."""
    if p == mpf("0.5"):
        return mpf(0)  # in Double, 1/2 +- 1e-30 is 1/2, whose quantile is exactly zero
    upper = p > mpf("0.5")
    q = 1 - p if upper else p
    z = -NUMBER(got) if upper else NUMBER(got)
    if not (z < 0):
        return None
    for _ in range(200):
        value = normal_cdf(z)
        density = mpmath.exp(-z * z / 2) / mpmath.sqrt(2 * mpmath.pi)
        step = (mpmath.log(value) - mpmath.log(q)) * value / density
        z -= step
        if fabs(step) < mpf(10) ** -110 * fabs(z):
            break
    else:
        return None
    if fabs(normal_cdf(z) / q - 1) > mpf(10) ** -100:
        return None
    return -z if upper else z


def poisson_weight(h, j):
    return mpmath.exp(-h + j * mpmath.log(h) - mpmath.loggamma(j + 1))


def ncx2_oracle(x, df, lam, verify=False):
    """P(X <= x) for the non-central chi-squared, by the Poisson mixture of central CDFs."""
    mp.dps = 160
    try:
        h, a0, half_x = lam / 2, mpf(df) / 2, x / 2

        def central(j):
            return mpmath.gammainc(a0 + j, 0, half_x, regularized=True)

        def contribution(j):
            return poisson_weight(h, j) * central(j)

        mode = int(floor(h))
        spread = int(mpmath.sqrt(h)) + 1
        peak = contribution(mode)
        probes = [mode]
        for sign in (1, -1):
            step = spread
            j = mode
            while True:
                j = max(mode + sign * step, 0) if sign < 0 else mode + step
                value = contribution(j)
                peak = max(peak, value)
                if value < mpf(10) ** -125 * peak or j == 0:
                    break
                step *= 2
            probes.append(j)
        low, high = min(probes), max(probes)
        # P at the top by gammainc, then downward by the exact recurrence.
        total = mpf(0)
        value = central(high)
        for j in range(high, low - 1, -1):
            total += poisson_weight(h, j) * value
            # P(a_{j-1}) = P(a_j) + x^{a_{j-1}} e^-x / Gamma(a_{j-1} + 1)
            a = a0 + j - 1
            if j > 0:
                value += mpmath.exp(a * mpmath.log(half_x) - half_x - mpmath.loggamma(a + 1))
        if verify:
            direct = sum(poisson_weight(h, j) * central(j) for j in range(low, high + 1))
            if fabs(direct - total) > mpf(10) ** -100 * max(total, mpf(10) ** -100):
                raise RuntimeError("the recurrence disagrees with direct gammainc")
        return +total
    finally:
        mp.dps = 120


def nct_oracle(t, df, delta):
    """P(T <= t) for the non-central t, by AS 243's series at 250 digits."""
    mp.dps = 250
    try:
        nu = mpf(df)
        if t < 0:
            return 1 - nct_oracle_upper_half(-t, nu, -delta)
        return nct_oracle_upper_half(t, nu, delta)
    finally:
        mp.dps = 120


def nct_oracle_upper_half(t, nu, delta):
    """P(T <= t) for t >= 0."""
    if t == 0:
        return mpmath.ncdf(-delta)
    x = t * t / (t * t + nu)
    b = nu / 2
    d2 = delta * delta / 2
    if d2 == 0:
        return mpmath.ncdf(0) + mpf("0.5") * mpmath.betainc(mpf("0.5"), b, 0, x, regularized=True)

    def weight_p(j):
        return mpmath.exp(-d2 + j * mpmath.log(d2) - mpmath.loggamma(j + 1))

    def weight_q(j):
        sign = 1 if delta > 0 else -1
        return sign * mpmath.exp(mpmath.log(fabs(delta)) - mpmath.log(mpmath.sqrt(2)) - d2 + j * mpmath.log(d2)
                                 - mpmath.loggamma(j + mpf("1.5")))

    def beta_i(a):
        return mpmath.betainc(a, b, 0, x, regularized=True)

    def step_term(a):
        """I_x(a, b) - I_x(a + 1, b) = x^a (1-x)^b / (a B(a, b))."""
        return mpmath.exp(a * mpmath.log(x) + b * mpmath.log(1 - x) - mpmath.log(a) - mpmath.log(mpmath.beta(a, b)))

    def contribution(j):
        return fabs(weight_p(j) * beta_i(j + mpf("0.5"))) + fabs(weight_q(j) * beta_i(j + 1))

    mode = int(floor(d2))
    spread = int(mpmath.sqrt(d2)) + 1
    peak = contribution(mode)
    probes = [mode]
    for sign in (1, -1):
        step = spread
        while True:
            j = max(mode - step, 0) if sign < 0 else mode + step
            value = contribution(j)
            peak = max(peak, value)
            if value < mpf(10) ** -200 * peak or j == 0:
                break
            step *= 2
        probes.append(j)
    low, high = min(probes), max(probes)
    series = mpf(0)
    value_half = beta_i(high + mpf("0.5"))
    value_whole = beta_i(high + 1)
    for j in range(high, low - 1, -1):
        series += weight_p(j) * value_half + weight_q(j) * value_whole
        if j > 0:
            value_half += step_term(j - mpf("0.5"))
            value_whole += step_term(mpf(j))
    return mpmath.ncdf(-delta) + series / 2


def hypergeometric_oracle(total, r, n, x):
    numerator = math.comb(r, x) * math.comb(total - r, n - x)
    return mpf(numerator) / mpf(math.comb(total, n))


def binomial_oracle(n, k, p):
    mp.dps = 160
    try:
        return mpf(math.comb(n, k)) * p ** k * (1 - p) ** (n - k)
    finally:
        mp.dps = 120


# ---------------------------------------------------------------- the sweep

def spacing(value, in_double):
    return solvers.spacing(value, in_double)


def exact_value(base, arguments, got):
    if base == "inverseNormal":
        return inverse_normal_oracle(NUMBER(arguments[0]), got)
    if base == "nonCentralChi2":
        return ncx2_oracle(NUMBER(arguments[0]), int(arguments[1]), NUMBER(arguments[2]))
    if base == "nonCentralT":
        return nct_oracle(NUMBER(arguments[0]), int(arguments[1]), NUMBER(arguments[2]))
    if base == "hypergeometric":
        total, r, n, x = (int(a) for a in arguments)
        return hypergeometric_oracle(total, r, n, x)
    if base == "binomial":
        return binomial_oracle(int(arguments[0]), int(arguments[1]), NUMBER(arguments[2]))
    if base in ("bondYieldNegative", "amortizingYieldNegative"):
        return solvers.yield_oracle(arguments)
    return None


def sweep(binary, name):
    base = name.removesuffix("Double")
    in_double = base != name
    labels = regions(binary, name)
    rows = run_tool(binary, name, COUNT[base])
    summaries = [{"label": label, "cases": 0, "failed": 0, "skipped": 0, "underflow": 0, "trapped": 0, "anomalies": [],
                  "worst_ulp": mpf(0), "worst_rel": mpf(0), "worst_abs": mpf(0), "worst_tail": mpf(0), "where": ""}
                 for label in labels]
    checked_strata = set()
    for index, words in enumerate(rows):
        stratum = index % len(labels)
        summary = summaries[stratum]
        if words[1:2] == ["TRAPPED"]:
            summary["failed"] += 1
            summary["trapped"] += 1
            continue
        arguments, got = words[1:-1], words[-1]
        if in_double and base == "inverseNormal" and not (0 < NUMBER(arguments[0]) < 1):
            summary["skipped"] += 1
            continue
        if got == "ERROR":
            summary["failed"] += 1
            continue
        verify = base == "nonCentralChi2" and stratum not in checked_strata and NUMBER(arguments[2]) / 2 > 300
        if verify:
            checked_strata.add(stratum)
        if base == "nonCentralChi2":
            exact = ncx2_oracle(NUMBER(arguments[0]), int(arguments[1]), NUMBER(arguments[2]), verify=verify)
        else:
            exact = exact_value(base, arguments, got)
        if exact is None:
            summary["anomalies"].append(" ".join(arguments)[:80])
            continue
        value = NUMBER(got)
        if exact < SMALLEST_NORMAL[in_double] and base in ("hypergeometric", "binomial", "nonCentralChi2", "nonCentralT"):
            summary["underflow"] += 1
            if fabs(value) > 4 * SMALLEST_NORMAL[in_double]:
                summary["anomalies"].append("underflowed exact value, result not tiny: " + " ".join(arguments)[:60])
            continue
        if exact == 0:
            if value != 0:
                summary["anomalies"].append("expected zero: " + " ".join(arguments)[:60])
            continue
        error = fabs(value - exact)
        summary["cases"] += 1
        relative = error / fabs(exact)
        ulp = error / spacing(exact, in_double)
        if ulp > summary["worst_ulp"] or not summary["where"]:
            summary["where"] = " ".join(arguments)[:70]
        summary["worst_ulp"] = max(summary["worst_ulp"], ulp)
        summary["worst_rel"] = max(summary["worst_rel"], relative)
        summary["worst_abs"] = max(summary["worst_abs"], error)
        cdf = base in ("nonCentralChi2", "nonCentralT")
        if cdf and exact > mpf("0.5") and 1 - exact > (mpf("1e-10") if in_double else mpf("1e-20")):
            summary["worst_tail"] = max(summary["worst_tail"], error / (1 - exact))
    return summaries


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--only", help="comma-separated function names (default: all five)")
    parser.add_argument("--double", action="store_true", help="evaluate the same draws in Double")
    parser.add_argument("--bin", help="a built decimal-sweep (default: build it)")
    options = parser.parse_args()
    names = options.only.split(",") if options.only else list(COUNT)
    if options.double:
        names = [name + "Double" for name in names]
    binary = Path(options.bin) if options.bin else decimal_sweep_tool.build_tool()
    print(f"decimal-sweep seed {SEED}; reference mpmath {mpmath.__version__} at {mp.dps}+ digits")
    if options.double:
        print("(Double: ulps are of the result's binary exponent, 2^-52 relative; arguments are the nearest Doubles)")
    anomalies = 0
    for name in names:
        print(f"\n{name} ({COUNT[name.removesuffix('Double')]} cases)")
        print(f"{'region':72} {'cases':>5} {'failed':>6} {'uflow':>5} {'worst ulp':>10} {'worst rel':>10} "
              f"{'digits':>7} {'worst abs':>10} {'tail rel':>9}")
        total = {"cases": 0, "failed": 0, "skipped": 0, "underflow": 0, "trapped": 0,
                 "worst_ulp": mpf(0), "worst_rel": mpf(0), "worst_abs": mpf(0), "worst_tail": mpf(0)}
        for summary in sweep(binary, name):
            for key in total:
                total[key] = max(total[key], summary[key]) if key.startswith("worst") else total[key] + summary[key]
            print(f"{summary['label'][:72]:72} {summary['cases']:5d} {summary['failed']:6d} {summary['underflow']:5d} "
                  f"{mpmath.nstr(summary['worst_ulp'], 4):>10} {mpmath.nstr(summary['worst_rel'], 3):>10} "
                  f"{solvers.digits(summary['worst_rel']):>7} {mpmath.nstr(summary['worst_abs'], 3):>10} "
                  f"{mpmath.nstr(summary['worst_tail'], 3):>9}")
            if summary["skipped"]:
                print(f"    {summary['skipped']} cases skipped: the probability is outside (0, 1) in Double")
            if summary["trapped"]:
                print(f"    {summary['trapped']} cases TRAPPED (the process died evaluating them)")
            for shown in summary["anomalies"][:3]:
                print(f"    ANOMALY (no trustworthy oracle value): {shown}")
            anomalies += len(summary["anomalies"])
        print(f"{'all regions':72} {total['cases']:5d} {total['failed']:6d} {total['underflow']:5d} "
              f"{mpmath.nstr(total['worst_ulp'], 4):>10} {mpmath.nstr(total['worst_rel'], 3):>10} "
              f"{solvers.digits(total['worst_rel']):>7} {mpmath.nstr(total['worst_abs'], 3):>10} "
              f"{mpmath.nstr(total['worst_tail'], 3):>9}")
    print(f"\nanomalies: {anomalies}")
    return 1 if anomalies else 0


if __name__ == "__main__":
    sys.exit(main())
