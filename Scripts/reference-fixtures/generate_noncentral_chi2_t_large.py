#!/usr/bin/env python3
"""Reference values for the non-central chi-squared and t cdfs at large non-centralities (2026-12-22).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath> python3 generate_noncentral_chi2_t_large.py            # mpmath 1.4.1
    PYTHONPATH=<mpmath> python3 generate_noncentral_chi2_t_large.py --grid OUT --only nonCentralT  # one function, elsewhere

Writes Tests/BusinessMathTests/Fixtures/nonCentralChi2TLarge.json. This script draws **nothing**; every argument is chosen here
and is a decimal numeral that is exactly a `Double`, so one value serves `Double` and `RealDecimal128`. The schema is that of
`decimalDistributions.json` (`function`, `arguments`, `value`, `doubleArguments`, `doubleValue`), and the cases of that file for
these two functions are recomputed here and must agree with its 40 digits, at both its decimal and its `Double` arguments, or the
script stops.

The oracles are the defining mixtures, every incomplete function mpmath's own (no recurrence), at 120 digits and again at 80; the
two must agree to 45 significant digits.

- Chi-squared: `P(X <= x) = sum_j e^(-h) h^j / j!  P(df/2 + j, x/2)`, `h = lambda / 2`, summed outward from the mode. Every term
  is positive and the central cdf is at most one, so the weights still to come bound what is left: below the mode they fall by
  `j / h` a step and above it by `h / (j + 1)`, and each side stops when its geometric bound is under 1e-140 of the sum.
- t, `t >= 0`: `P(T <= t) = Phi(-delta) + 1/2 sum_j [p_j I_x(j + 1/2, nu/2) + q_j I_x(j + 1, nu/2)]` (Lenth 1989, AS 243),
  `x = t^2 / (t^2 + nu)`, `p_j = e^(-d) d^j / j!`, `q_j = delta e^(-d) d^j / (sqrt 2 Gamma(j + 3/2))`, `d = delta^2 / 2`, with the
  same bound on `|p_j| + |q_j|`, under `10^-(digits + 5)` of the sum's size. For `t < 0`, `1 - P(T <= -t; -delta)`, with as many extra digits as the result is small, so the
  subtraction costs nothing at the stated precision. A few cases are also checked against the integral
  `int_0^inf Phi(t sqrt(v / nu) - delta) f_nu(v) dv` (mpmath.quad), which shares nothing with the series.
"""

import argparse
import hashlib
import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "Tests" / "BusinessMathTests" / "Fixtures" / "nonCentralChi2TLarge.json"
EXISTING = ROOT / "Tests" / "BusinessMathTests" / "Fixtures" / "decimalDistributions.json"
STOP = 140


def poisson(h, j):
    return mpmath.exp(-h + j * mpmath.log(h) - mpmath.loggamma(j + 1))


def ncx2(x, df, lam):
    """The chi-squared mixture at the current precision."""
    if lam == 0:
        return mpmath.gammainc(mpf(df) / 2, 0, x / 2, regularized=True)
    h, shape, y = lam / 2, mpf(df) / 2, x / 2
    mode = int(mpmath.floor(h))
    tolerance = mpf(10) ** -STOP

    def term(j):
        return poisson(h, j) * mpmath.gammainc(shape + j, 0, y, regularized=True)

    total = term(mode)
    j = mode
    while j > 0:
        j -= 1
        total += term(j)
        # Weights below j: at most w_(j-1) / (1 - (j-1)/h).
        if j == 0:
            break
        below = poisson(h, j - 1) / (1 - mpf(j - 1) / h)
        if below < tolerance * total:
            break
    j = mode
    while True:
        j += 1
        total += term(j)
        ratio = h / (j + 2)
        if ratio < 1:
            above = poisson(h, j + 1) / (1 - ratio)
            if above < tolerance * total:
                break
    return total


def nct_nonnegative(t, nu, delta):
    """P(T <= t) for t >= 0 at the current precision."""
    if t == 0:
        return mpmath.ncdf(-delta)
    x = t * t / (t * t + nu)
    b = nu / 2
    d = delta * delta / 2
    half = mpf(1) / 2
    if d == 0:
        return mpmath.ncdf(0) + half * mpmath.betainc(half, b, 0, x, regularized=True)
    sign = 1 if delta > 0 else -1
    tolerance = mpf(10) ** -(mp.dps + 5)

    def p(j):
        return poisson(d, j)

    def q(j):
        return sign * mpmath.exp(mpmath.log(abs(delta)) - mpmath.log(mpmath.sqrt(2)) - d + j * mpmath.log(d)
                                 - mpmath.loggamma(j + mpf("1.5")))

    def term(j):
        return p(j) * mpmath.betainc(j + half, b, 0, x, regularized=True) + q(j) * mpmath.betainc(j + 1, b, 0, x, regularized=True)

    mode = int(mpmath.floor(d))
    total = term(mode)
    j = mode
    while j > 0:
        j -= 1
        total += term(j)
        if j == 0:
            break
        # Below j - 1 both weights fall at least by (j - 1/2) / d a step.
        ratio = (j - half) / d
        if ratio < 1:
            below = (p(j - 1) + abs(q(j - 1))) / (1 - ratio)
            if below < tolerance * abs(total):
                break
    j = mode
    while True:
        j += 1
        total += term(j)
        ratio = d / (j + 2)
        if ratio < 1:
            above = (p(j + 1) + abs(q(j + 1))) / (1 - ratio)
            if above < tolerance * abs(total):
                break
    return mpmath.ncdf(-delta) + total / 2


def nct(t, df, delta, digits):
    """P(T <= t) to `digits` significant digits: extra working digits cover the subtraction for t < 0."""
    nu = mpf(df)
    extra = 10
    while True:
        mp.dps = digits + extra
        if t >= 0:
            value = nct_nonnegative(t, nu, delta)
        else:
            value = 1 - nct_nonnegative(-t, nu, -delta)
        if value <= 0:
            extra *= 2
            continue
        lost = int(-mpmath.log10(value)) + 10 if value < 1 else 10
        if lost <= extra:
            return value
        extra = lost + 10


def number(text, in_double):
    """A numeral read exactly: at 200 digits, or, for a `Double` case, as the `Double` it parses to (as Swift reads it)."""
    mp.dps = 200
    return mpf(float(text)) if in_double else mpf(text)


def chi2_at(arguments, digits, in_double=False):
    x, lam = number(arguments[0], in_double), number(arguments[2], in_double)
    mp.dps = digits
    return ncx2(x, int(arguments[1]), lam)


def t_at(arguments, digits, in_double=False):
    t, delta = number(arguments[0], in_double), number(arguments[2], in_double)
    return nct(t, int(arguments[1]), delta, digits)


def nct_integral(arguments):
    """The integral representation at 60 digits, an independent check of the series' signs."""
    mp.dps = 60
    t, nu, delta = number(arguments[0], False), mpf(arguments[1]), number(arguments[2], False)
    mp.dps = 60

    def density(v):
        return mpmath.exp((nu / 2 - 1) * mpmath.log(v) - v / 2 - (nu / 2) * mpmath.log(2) - mpmath.loggamma(nu / 2))

    def integrand(v):
        return mpmath.ncdf(t * mpmath.sqrt(v / nu) - delta) * density(v)

    centre = nu
    spread = 40 * mpmath.sqrt(2 * nu)
    points = [0, centre / 64, centre / 8, centre / 2, centre, centre + spread / 4, centre + spread, centre + 8 * spread, mpmath.inf]
    return mpmath.quad(integrand, points)


ORACLES = {"nonCentralChi2": chi2_at, "nonCentralT": t_at}


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def sixteenth(value):
    """A positive value rounded to a multiple of 1/16, written so that it is exactly a Double."""
    scaled = int(mpmath.nint(value * 16))
    return str(mpf(scaled) / 16) if scaled % 16 else str(scaled // 16)


def exact_double(text):
    return float(text) == float(mpf(text)) and mpf(float(text)) == mpf(text)


# The grid: chi-squared at `x` = mean + z sd (rounded to a sixteenth), t at `t` = factor * delta (and its mirror image, which
# takes the upper-tail series), for every non-centrality and degrees of freedom below.
CHI2_LAMBDAS = [100, 300, 1000, 3000, 5000]
CHI2_DFS = [1, 4, 20, 100]
CHI2_ZS = [-10, -4, -1, 0, 2, 5]
T_DELTAS = [5, 10, 20, 30, 45, 60]
T_DFS = [3, 10, 50, 300]
T_FACTORS = ["0.4", "0.7", "0.9", "1", "1.15", "1.5", "2.5"]


def chi2_grid():
    cases = []
    for lam in CHI2_LAMBDAS:
        for df in CHI2_DFS:
            mean = mpf(df + lam)
            sd = mpmath.sqrt(2 * (df + 2 * mpf(lam)))
            for z in CHI2_ZS:
                x = mean + z * sd
                if x <= 1:
                    continue
                cases.append(["nonCentralChi2", [sixteenth(x), str(df), str(lam)]])
    return cases


def t_grid():
    cases = []
    for delta in T_DELTAS:
        for df in T_DFS:
            for factor in T_FACTORS:
                t = sixteenth(delta * mpf(factor))
                cases.append(["nonCentralT", [t, str(df), str(delta)]])
                # The mirror image, P(T <= -t; -delta) = 1 - P(T <= t; delta): the upper-tail series.
                cases.append(["nonCentralT", ["-" + t, str(df), "-" + str(delta)]])
    return cases


def evaluate(function, arguments, in_double=False):
    oracle = ORACLES[function]
    fine = oracle(arguments, 120, in_double)
    coarse = oracle(arguments, 80, in_double)
    mp.dps = 120
    agreement = abs(fine - coarse) / abs(fine)
    if agreement > mpf(10) ** -45:
        raise SystemExit(f"{function} {arguments}: 120 and 80 digits disagree by {mpmath.nstr(agreement, 3)}")
    return fine


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--grid", help="write to this path instead of the committed fixture")
    parser.add_argument("--only", help="comma-separated function names")
    options = parser.parse_args()
    only = set(options.only.split(",")) if options.only else set(ORACLES)

    existing = json.loads(EXISTING.read_text())
    cases = []
    # The existing cases, at their decimal and Double arguments, must reproduce decimalDistributions.json.
    for item in existing["cases"]:
        function = item["function"]
        if function not in only:
            continue
        value = evaluate(function, item["arguments"])
        mp.dps = 120
        if abs(value - mpf(item["value"])) > mpf(10) ** -38 * abs(value):
            raise SystemExit(f"{function} {item['arguments']}: {forty(value)} is not decimalDistributions.json's {item['value']}")
        entry = {"function": function, "arguments": item["arguments"], "value": forty(value), "source": "decimalDistributions"}
        if "doubleArguments" in item:
            double_value = evaluate(function, item["doubleArguments"], in_double=True)
            mp.dps = 120
            if abs(double_value - mpf(item["doubleValue"])) > mpf(10) ** -38 * abs(double_value):
                raise SystemExit(f"{function} {item['doubleArguments']}: {forty(double_value)} is not {item['doubleValue']}")
            entry["doubleArguments"] = item["doubleArguments"]
            entry["doubleValue"] = forty(double_value)
        if "scale" in item:
            entry["scale"] = item["scale"]
        cases.append(entry)
        print(function, item["arguments"], entry["value"], flush=True)

    grid = []
    if "nonCentralChi2" in only:
        grid += chi2_grid()
    if "nonCentralT" in only:
        grid += t_grid()
    for function, arguments in grid:
        for text in (arguments[0], arguments[2]):
            if not exact_double(text):
                raise SystemExit(f"{text} is not exactly a Double")
        value = evaluate(function, arguments)
        text = forty(value)
        entry = {"function": function, "arguments": arguments, "value": text, "doubleArguments": arguments, "doubleValue": text,
                 "source": "grid"}
        cases.append(entry)
        print(function, arguments, text, flush=True)

    # The series' signs, against the integral, on a few t cases in each quadrant.
    for arguments in (["20", "10", "20"], ["-20", "10", "-20"], ["4", "50", "5"], ["-4", "50", "-5"], ["-1", "3", "2"]):
        if "nonCentralT" not in only:
            break
        series = t_at(arguments, 60)
        integral = nct_integral(arguments)
        mp.dps = 60
        if abs(series - integral) > mpf(10) ** -40 * abs(series):
            raise SystemExit(f"nonCentralT {arguments}: series {forty(series)} and integral {forty(integral)} disagree")
        print("integral agrees", arguments, flush=True)

    payload = {
        "reference": f"mpmath {mpmath.__version__}: the defining Poisson mixtures with mpmath's own incomplete gamma and beta at 120 "
                     "digits, checked at 80; arguments chosen, nothing drawn",
        "cases": cases,
    }
    text = json.dumps(payload, indent=1, sort_keys=True) + "\n"
    target = Path(options.grid) if options.grid else OUTPUT
    target.write_text(text)
    print(f"// wrote {target.name}: {len(cases)} cases, sha256 {hashlib.sha256(text.encode()).hexdigest()}")


if __name__ == "__main__":
    main()
