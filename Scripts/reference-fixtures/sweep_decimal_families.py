#!/usr/bin/env python3
"""Sweep every distribution family generic over `Real` (and the non-central F, and the Nelson-Siegel curve), in
RealDecimal128 or Double, against mpmath, and report the worst errors per family, function and region.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    PATH="$HOME/.swiftly/bin:$PATH"                  # a Swift 6.4 toolchain first on PATH
    .venv/bin/python sweep_decimal_families.py       # no arguments: the canonical decimal run
    .venv/bin/python sweep_decimal_families.py --double

This script draws nothing. Every parameter set and probability comes from the `decimal-sweep family` command
(`Sources/DecimalSweep/FamilyCases.swift` and `FamilySpecs*.swift`) by the rules in `SweepDraws.swift`; the seed and
the count per region are the literals below. Each family has five regions (central parameters; the lower tail
`p = d e-k`, `k` 3 to 25; the upper tail `p = 1 - d e-k`; extreme small shape or scale parameters; extreme large ones),
100 cases each. A case's argument is the family's own quantile of its probability, and the density (or mass),
distribution function and quantile are each compared with the oracle at that argument. Round-trip is not an oracle.

Oracles, mpmath 1.4.1 at 120 digits, from the exact numerals the executable printed (in `--double` mode the exact binary
value of each Double):

- Density, mass and distribution function: the formulas in `generate_decimal_distribution_families.py` (`CONTINUOUS`,
  `DISCRETE`, `TABULATED`, `TABULATED_DISCRETE`), imported, not copied; for the families that file does not have
  (the normal, log-normal, exponential, gamma, beta, Weibull, uniform, triangular, Pareto, PERT, Rayleigh, logistic,
  hyperbolic secant, Kumaraswamy, double triangular and geometric), the textbook formulas written here.
- Quantile: where the family has a closed form in the generator or here, that form; every quantile is then checked by
  its residual, `|F(q) - p| < 1e-60 min(p, 1 - p)`, and where the closed form fails the check or there is none, Newton's
  method on `F` from the executable's answer (the root of a monotone function is unique, so the start proves nothing),
  with the same residual check. A discrete quantile is the smallest `k` with `F(k) >= p`, by bracketing and bisection.
- Non-central F: the Poisson mixture `sum_j exp(-h) h^j / j! I_z(d1/2 + j, d2/2)`, `h = lambda/2`, `I` by `betainc` at the
  top of the window and the exact positive recurrence below it.
- Nelson-Siegel: the textbook yield and forward rate, and a price that discounts each coupon `100 c / m` at
  `exp(-y(i/m) i/m)`, as the library's convention is documented.

Any case whose relative error exceeds 1e-25 (1e-13 in `--double`) is recomputed with the oracle at 240 digits; the table
counts those ("rechecked") and any whose oracle moved by more than 1e-60 ("moved"). If a process dies on a case it is
recorded as TRAPPED, and if it prints nothing for 300 seconds as HUNG; the sweep restarts after that case.

For each family and function the table gives the cases compared, those that failed (NaN, infinity, trap, hang, a
parameter that did not read), those the initialiser refused, those excluded (a probability that rounds to 1, an argument that is
not finite), those whose exact value is below the type's smallest normal number ("uflow"), the worst error in units
in the last place of the exact value, the worst relative error, and the digits that agrees with.

Exit status 1 if any case has no trustworthy oracle value.
"""

import argparse
import decimal
import queue
import signal
import struct
import subprocess
import sys
import tempfile
import threading
import time
from concurrent.futures import ProcessPoolExecutor, as_completed
from pathlib import Path

import mpmath
from mpmath import mp, mpf, fabs, floor

sys.path.insert(0, str(Path(__file__).resolve().parent))
import decimal_sweep_tool  # noqa: E402
import generate_decimal_distribution_families as gen  # noqa: E402
import generate_moment_fit_bands as bands  # noqa: E402
import sweep_decimal_solvers as solvers  # noqa: E402

DPS = 120
RECHECK_DPS = 240
HIGH_DPS = 600
mp.dps = DPS

SEED = 20261212
"""The master seed. Each family's stream is this seed combined with the family's name."""

PER_REGION = 100
"""Cases per region, five regions to a family."""

IDLE_SECONDS = 300
"""A process that prints nothing for this long is killed and its current case is HUNG."""

ORACLE_SECONDS = 120
MF_ORACLE_SECONDS = 240
"""An oracle evaluation that takes longer than this is abandoned and the case is SKIPPED and counted (not an anomaly: the
library was not wrong, the reference was not obtained). The moment fit's oracle is built once per parameter set and the outcome,
a timeout included, is cached, so a family costs at most one such wait per distinct set (50 sets, so 200 minutes at the
very worst). With `generate_moment_fit_bands.py`'s staged solve a bounded set took 30 to 45 s under load (2 of 50 passed 120 s on a
loaded machine), where the generator's own solve took 105 s to more than 900 s (9 of 50 passed 120 s) and the `Double` sweep never finished."""

RESIDUAL = mpf(10) ** -60
SMALLEST_NORMAL = {False: mpf("1e-6143"), True: mpf(2) ** -1022}
LARGEST = {False: mpf("9.999999999999999999999999999999999e6144"), True: mpf(1.7976931348623157e308)}
RECHECK_THRESHOLD = {False: mpf("1e-25"), True: mpf("1e-13")}
FLAG_THRESHOLD = {False: mpf("1e-30"), True: mpf("1e-13")}

# Families whose generator builder has a closed-form quantile (the others bisect, which is too slow for a sweep).
CLOSED_GENERATOR = {
    "Cauchy", "Laplace", "Levy", "Burr12", "Dagum", "LogLogistic", "Reciprocal", "Pareto2", "MaxExtreme", "MinExtreme",
    "Frechet", "JohnsonSB", "JohnsonSU", "FatigueLife", "Erf", "Myerson", "MomentFit",
}
FUNCTIONS = {"continuous": ("pdf", "cdf", "quantile"), "discrete": ("pmf", "cdf", "quantile"),
             "nonCentralF": ("cdf",), "nelsonSiegel": ("yield", "forwardRate", "price")}
SLOT = {"pdf": 2, "pmf": 2, "cdf": 3, "quantile": 4, "yield": 2, "forwardRate": 3, "price": 4}
NUMBER = solvers.num


# ------------------------------------------------------------ the regularized incomplete beta, fast

def fast_beta_cdf(a, b, x):
    """I_x(a, b) by the continued fraction of Lentz's method (Numerical Recipes 6.4), at the working precision.

    mpmath's `betainc` takes minutes at `a = b = 5e4` (the F and negative binomial draws reach that), and this
    takes milliseconds. It replaces the generator's `beta_cdf` for this script only, and `verify_fast_beta` checks it
    against `mpmath.betainc` at moderate parameters (agreement to 1e-100) every time the script starts.
    """
    if x <= 0:
        return mpf(0)
    if x >= 1:
        return mpf(1)
    if x > (a + 1) / (a + b + 2):
        return 1 - fast_beta_cdf(b, a, 1 - x)
    log_front = (mpmath.loggamma(a + b) - mpmath.loggamma(a) - mpmath.loggamma(b) + a * mpmath.log(x)
                 + b * mpmath.log1p(-x))
    tiny = mpf(10) ** (-mp.dps * 2)
    eps = mpf(10) ** (-mp.dps)
    qab, qap, qam = a + b, a + 1, a - 1
    c = mpf(1)
    d = 1 - qab * x / qap
    d = 1 / (d if fabs(d) > tiny else tiny)
    h = d
    for m in range(1, 1_000_000):
        m2 = 2 * m
        aa = m * (b - m) * x / ((qam + m2) * (a + m2))
        d = 1 + aa * d
        c = 1 + aa / c
        d = 1 / (d if fabs(d) > tiny else tiny)
        c = c if fabs(c) > tiny else tiny
        h *= d * c
        aa = -(a + m) * (qab + m) * x / ((a + m2) * (qap + m2))
        d = 1 + aa * d
        c = 1 + aa / c
        d = 1 / (d if fabs(d) > tiny else tiny)
        c = c if fabs(c) > tiny else tiny
        delta = d * c
        h *= delta
        if fabs(delta - 1) < eps:
            return mpmath.exp(log_front) * h / a
    raise RuntimeError("the incomplete beta continued fraction did not converge")


def verify_fast_beta():
    """Agreement of the continued fraction with mpmath at 120 digits on a grid; raises if it fails."""
    mp.dps = DPS
    for a, b, x in [("0.5", "0.5", "0.3"), ("3", "4", "0.9"), ("40", "7", "0.8"), ("2.5", "300", "0.01"), ("120", "150", "0.45"),
                    ("1", "1", "1e-20"), ("30", "30", "0.999999")]:
        a, b, x = mpf(a), mpf(b), mpf(x)
        expected = mpmath.betainc(a, b, 0, x, regularized=True)
        got = fast_beta_cdf(a, b, x)
        if fabs(got - expected) > mpf(10) ** -100 * max(expected, mpf(10) ** -100):
            raise RuntimeError(f"fast_beta_cdf disagrees with mpmath.betainc at a={a}, b={b}, x={x}")


verify_fast_beta()
gen.beta_cdf = fast_beta_cdf


def verify_outside_support():
    """The bounded oracles answer outside their support, at the exact values of the distribution: no density, a distribution
    function of 0 below the lower bound and 1 above the upper. A library quantile that rounds one unit past a bound (see
    `triage_sweep_anomalies.py`) is an argument outside the support, and the oracle used to take the logarithm of a negative
    number there: a complex density (so the case was reported as having no trustworthy oracle value) and, for the Johnson SB
    distribution function, `TypeError: '<' not supported between instances of 'mpc' and 'int'` from `mpmath.ncdf`. Raises if any
    of the three bounded oracles does not answer; run every time the script starts, as `verify_fast_beta` is."""
    mp.dps = DPS
    lo, hi = mpf("-2"), mpf("3")
    above, below = hi + mpf(2) ** -50, lo - mpf(2) ** -50
    bounded = {
        "JohnsonSB": gen.johnson_sb((mpf("0.5"), mpf("1.2"), lo, hi)),
        "BetaGeneralised": gen.beta_generalised((mpf("0.6"), mpf("1.7"), lo, hi)),
        "Kumaraswamy": new_oracle("Kumaraswamy", {"shape1": mpf("0.6"), "shape2": mpf("1.7"), "min": lo, "max": hi}),
    }
    for family, functions in bounded.items():
        pdf, cdf = (functions.pdf, functions.cdf) if isinstance(functions, Oracle) else functions[:2]
        if (pdf(above), pdf(below), cdf(above), cdf(below)) != (0, 0, 1, 0):
            raise RuntimeError(f"the {family} oracle does not answer outside its support")


UNVERIFIED = 0
"""Quantiles accepted from a closed form whose residual could not be resolved (see `continuous_quantile`)."""


class OracleTimeout(Exception):
    """An oracle evaluation ran past ORACLE_SECONDS."""


class Alarm:
    """Raises OracleTimeout in the block after `seconds` (the worker's main thread)."""

    def __init__(self, seconds):
        self.seconds = seconds

    def __enter__(self):
        signal.signal(signal.SIGALRM, self._raise)
        signal.alarm(self.seconds)

    def __exit__(self, *arguments):
        signal.alarm(0)

    @staticmethod
    def _raise(*arguments):
        raise OracleTimeout()


# ------------------------------------------------------------ the executable

def tool_lines(binary, name, per_region, start):
    """Run `decimal-sweep family` from case `start`; returns (lines read, failure or None, stderr tail)."""
    errors = tempfile.TemporaryFile()
    process = subprocess.Popen([str(binary), "family", name, str(SEED), str(per_region), str(start)],
                               stdout=subprocess.PIPE, stderr=errors, text=True)
    lines = queue.Queue()

    def read():
        for line in process.stdout:
            lines.put(line.rstrip("\n"))
        lines.put(None)

    threading.Thread(target=read, daemon=True).start()
    got = []
    while True:
        try:
            line = lines.get(timeout=IDLE_SECONDS)
        except queue.Empty:
            process.kill()
            process.wait()
            return got, "HUNG", ""
        if line is None:
            break
        got.append(line)
    code = process.wait()
    errors.seek(0)
    tail = errors.read().decode(errors="replace")[-400:]
    return got, (None if code == 0 else f"TRAPPED (exit {code})"), tail


def collect(binary, name, per_region):
    """Every case's words, by index; a case the process died or hung on is `[name, 'TRAPPED' or 'HUNG', detail]`."""
    total = 5 * per_region
    rows = {}
    start = 0
    while start < total:
        got, failure, tail = tool_lines(binary, name, per_region, start)
        for line in got:
            words = line.split(" ")
            rows[int(words[2])] = words
        start += len(got)
        if failure is None:
            break
        if start < total:
            rows[start] = [name, failure.split(" ")[0], tail.strip().replace("\n", " | ")[-200:]]
            start += 1
    return rows


def region_labels(binary, name):
    done = subprocess.run([str(binary), "family-regions", name], check=True, capture_output=True, text=True)
    return [line for line in done.stdout.splitlines() if line]


def family_names(binary):
    done = subprocess.run([str(binary), "family-names"], check=True, capture_output=True, text=True)
    return [line for line in done.stdout.splitlines() if line]


def argument_lines(binary, name, per_region):
    done = subprocess.run([str(binary), "family-arguments", name, str(SEED), str(per_region)],
                          check=True, capture_output=True, text=True)
    return done.stdout.splitlines()


# ------------------------------------------------------------ oracle construction

def exact_text(token, in_double):
    """A token as an exact decimal numeral, for the generator's builders that read text."""
    if in_double and token.startswith("d") and len(token) <= 17:
        return str(decimal.Decimal(struct.unpack(">d", int(token[1:], 16).to_bytes(8, "big"))[0]))
    return token


def text_dict(raw, in_double):
    """The parameters as the strings the generator's table builders read: lists comma-separated, a boundedness `kind:L:U`."""
    out = {}
    for key, token in raw.items():
        if key == "boundedness":
            out[key] = ":".join(exact_text(part, in_double) if index else part
                                for index, part in enumerate(token.split(":")))
        else:
            out[key] = ",".join(exact_text(part, in_double) for part in token.split(","))
    return out


def scalars(raw):
    return {key: NUMBER(token) for key, token in raw.items() if "," not in token and ":" not in token}


class Oracle:
    """pdf (or pmf), cdf and, when closed, quantile at the working precision; a discrete one has `first` and `last`."""

    def __init__(self, pdf, cdf, quantile=None, first=None, last=None, discrete=False):
        self.pdf, self.cdf, self.quantile = pdf, cdf, quantile
        self.first, self.last, self.discrete = first, last, discrete


def memo_cdf(pmf, first):
    """The distribution function by one running sum of the mass function, kept: a sum per call is quadratic."""
    cumulative = []

    def cdf(k):
        if k < first:
            return mpf(0)
        while len(cumulative) <= k - first:
            index = first + len(cumulative)
            cumulative.append((cumulative[-1] if cumulative else mpf(0)) + pmf(index))
        return cumulative[k - first]

    return cdf


def new_oracle(family, s):
    """The oracles for the families `generate_decimal_distribution_families.py` does not have."""
    sqrt2 = mpmath.sqrt(2)
    if family == "Normal":
        m, sd = s["mean"], s["stdDev"]
        return Oracle(lambda x: mp.npdf((x - m) / sd) / sd, lambda x: mp.ncdf((x - m) / sd),
                      lambda p: m + sd * sqrt2 * mpmath.erfinv(2 * p - 1))
    if family == "LogNormal":
        m, sd = s["logMean"], s["logStdDev"]
        return Oracle(lambda x: mp.npdf((mpmath.log(x) - m) / sd) / (x * sd), lambda x: mp.ncdf((mpmath.log(x) - m) / sd),
                      lambda p: mpmath.exp(m + sd * sqrt2 * mpmath.erfinv(2 * p - 1)))
    if family == "Exponential":
        lam = s["lambda"]
        return Oracle(lambda x: lam * mpmath.exp(-lam * x), lambda x: -mpmath.expm1(-lam * x),
                      lambda p: -mpmath.log1p(-p) / lam)
    if family == "Gamma":
        k, theta = s["shape"], s["scale"]
        return Oracle(lambda x: x ** (k - 1) * mpmath.exp(-x / theta) / (mpmath.gamma(k) * theta ** k),
                      lambda x: mpmath.gammainc(k, 0, x / theta, regularized=True))
    if family == "Beta":
        a, b = s["alpha"], s["beta"]
        return Oracle(lambda x: x ** (a - 1) * (1 - x) ** (b - 1) / mpmath.beta(a, b),
                      lambda x: mpmath.betainc(a, b, 0, x, regularized=True))
    if family == "Weibull":
        k, lam = s["shape"], s["scale"]
        return Oracle(lambda x: (k / lam) * (x / lam) ** (k - 1) * mpmath.exp(-((x / lam) ** k)),
                      lambda x: -mpmath.expm1(-((x / lam) ** k)), lambda p: lam * (-mpmath.log1p(-p)) ** (1 / k))
    if family == "Uniform":
        lo, hi = s["min"], s["max"]
        return Oracle(lambda x: 1 / (hi - lo) if lo <= x <= hi else mpf(0), lambda x: (x - lo) / (hi - lo),
                      lambda p: lo + p * (hi - lo))
    if family == "Triangular":
        a, b, c = s["low"], s["high"], s["base"]

        def pdf(x):
            return 2 * (x - a) / ((b - a) * (c - a)) if x < c else (2 * (b - x) / ((b - a) * (b - c)) if x > c else 2 / (b - a))

        def cdf(x):
            return (x - a) ** 2 / ((b - a) * (c - a)) if x <= c else 1 - (b - x) ** 2 / ((b - a) * (b - c))

        def quantile(p):
            return a + mpmath.sqrt(p * (b - a) * (c - a)) if p < (c - a) / (b - a) else b - mpmath.sqrt((1 - p) * (b - a) * (b - c))

        return Oracle(pdf, cdf, quantile)
    if family == "Pareto":
        xm, a = s["scale"], s["shape"]
        return Oracle(lambda x: a * xm ** a / x ** (a + 1), lambda x: 1 - (xm / x) ** a,
                      lambda p: xm * (1 - p) ** (-1 / a))
    if family == "Pert":
        lo, likely, hi, lam = s["min"], s["likely"], s["max"], s["lambda"]
        w = hi - lo
        a, b = 1 + lam * (likely - lo) / w, 1 + lam * (hi - likely) / w
        pdf, cdf, _ = gen.beta_generalised((a, b, lo, hi))
        return Oracle(pdf, cdf)
    if family == "Rayleigh":
        sigma = s["scale"]
        return Oracle(lambda x: x / sigma ** 2 * mpmath.exp(-x * x / (2 * sigma ** 2)),
                      lambda x: -mpmath.expm1(-x * x / (2 * sigma ** 2)),
                      lambda p: sigma * mpmath.sqrt(-2 * mpmath.log1p(-p)))
    if family == "Logistic":
        m, scale = s["mean"], s["stdDev"] * mpmath.sqrt(3) / mpmath.pi
        return Oracle(lambda x: 1 / (4 * scale * mpmath.cosh((x - m) / (2 * scale)) ** 2),
                      lambda x: 1 / (1 + mpmath.exp(-(x - m) / scale)), lambda p: m + scale * mpmath.log(p / (1 - p)))
    if family == "HypSecant":
        loc, sd = s["loc"], s["scale"]
        c = mpmath.pi / (2 * sd)
        return Oracle(lambda x: 1 / (2 * sd * mpmath.cosh(c * (x - loc))),
                      lambda x: 2 / mpmath.pi * mpmath.atan(mpmath.exp(c * (x - loc))),
                      lambda p: loc + 2 * sd / mpmath.pi * mpmath.log(mpmath.tan(mpmath.pi * p / 2)))
    if family == "Kumaraswamy":
        a, b, lo, hi = s["shape1"], s["shape2"], s["min"], s["max"]
        w = hi - lo
        return Oracle(lambda x: mpf(0) if x < lo or x > hi else a * b * ((x - lo) / w) ** (a - 1) * (1 - ((x - lo) / w) ** a) ** (b - 1) / w,
                      lambda x: mpf(0) if x < lo else (mpf(1) if x > hi else 1 - (1 - ((x - lo) / w) ** a) ** b),
                      lambda p: lo + w * (1 - (1 - p) ** (1 / b)) ** (1 / a))
    if family == "DoubleTriangular":
        lo, likely, hi, p0 = s["min"], s["likely"], s["max"], s["p"]

        def pdf(x):
            return 2 * p0 * (x - lo) / (likely - lo) ** 2 if x < likely else 2 * (1 - p0) * (hi - x) / (hi - likely) ** 2

        def cdf(x):
            if x <= likely:
                return p0 * ((x - lo) / (likely - lo)) ** 2
            return p0 + (1 - p0) * (1 - ((hi - x) / (hi - likely)) ** 2)

        def quantile(p):
            if p <= p0:
                return lo + (likely - lo) * mpmath.sqrt(p / p0)
            return hi - (hi - likely) * mpmath.sqrt((1 - p) / (1 - p0))

        return Oracle(pdf, cdf, quantile)
    if family == "Geometric":
        q = 1 - s["p"]
        p0 = s["p"]
        return Oracle(lambda k: q ** (k - 1) * p0, lambda k: 1 - q ** k if k >= 1 else mpf(0), first=1, discrete=True)
    return None


def build_oracle(family, raw, in_double):
    """The oracle for a family at the printed parameters; cached by the caller."""
    if family == "MomentFit":
        # The generator's own `moment_fit` solves the bounded member by `findroot` over `mp.quad` at 120 digits from a fixed grid of
        # starts, and took 105 seconds to more than 900 for the cases below the lognormal line. This one is certified (it checks that
        # its member reproduces the moments to 1e-45 before it answers), so a faster solve is not a weaker oracle. It is built at 60
        # digits whatever the sweep's precision (120 digits of quadrature per residual is what made the old solve slow), which is
        # 26 digits finer than the 34 a result can have; so the 240-digit recheck of a large error repeats this same solve and
        # cannot move it: for this family the recheck is not an independent check of the oracle's precision.
        mean, deviation, skewness, kurtosis = (NUMBER(raw[key]) for key in ("mean", "standardDeviation", "skewness", "kurtosis"))
        with mp.workdps(60):
            _, pdf, cdf, quantile = bands.build(mean, deviation, skewness, kurtosis)
        return Oracle(pdf, cdf, quantile)
    if family in gen.CONTINUOUS:
        names, _, builder = gen.CONTINUOUS[family]
        parameters = tuple(NUMBER(raw[n]) for n in names)
        pdf, cdf, quantile = builder(parameters)
        if family == "Pearson6":
            cdf = pearson6_upper_tail_cdf(*parameters)
        return Oracle(pdf, cdf, quantile if family in CLOSED_GENERATOR else None)
    if family in gen.DISCRETE:
        names, _, builder, _ = gen.DISCRETE[family]
        pmf, cdf, first, last = builder(tuple(NUMBER(raw[n]) for n in names))
        if family in ("HyperGeometric", "Logarithmic"):
            cdf = memo_cdf(pmf, first)
        return Oracle(pmf, cdf, None, first, last, True)
    if family in gen.TABULATED:
        pdf, cdf, quantile = gen.TABULATED[family][2](text_dict(raw, in_double))
        return Oracle(pdf, cdf, quantile if family in ("Cumul", "Histogram", "Metalog") else None)
    if family in gen.TABULATED_DISCRETE:
        texts = text_dict(raw, in_double)
        if family == "DiscreteUniform":
            texts["count"] = str(len(texts["values"].split(",")))
        pmf, cdf, quantile, _ = gen.TABULATED_DISCRETE[family][2](texts)
        return Oracle(pmf, cdf, quantile, None, None, True)
    return new_oracle(family, scalars(raw))


def pearson6_upper_tail_cdf(a1, a2, b):
    """The Pearson VI cdf with the upper tail held directly (2026-12-10).

    The generator's `I_z(a1, a2)` at `z = y/(1 + y)` rounds `z` to one once `y` passes `10^dps`, and the cdf of a case
    at `x = 1e176` came out as one where the survival is about `x^-a2`. Above the median this takes the survival
    `I_w(a2, a1)` at `w = 1/(1 + y)`, which keeps its own relative accuracy at any `y`, and forms `1 - survival` at a
    precision raised by the digits the survival's size takes (`a2 * log10(y)`), so the cdf keeps `DPS` digits.
    """
    def cdf(x):
        y = x / b
        if y <= 1:
            return fast_beta_cdf(a1, a2, y / (1 + y))
        raised = mp.dps + int(a2 * mpmath.log10(y)) + 2
        with mpmath.workdps(raised):
            survival = fast_beta_cdf(a2, a1, 1 / (1 + y))
            return 1 - survival
    return cdf


def real(value):
    """`value` as a finite real mpf, or None."""
    if isinstance(value, mpmath.mpc):
        if fabs(value.imag) > mpf(10) ** -(DPS // 2) * max(fabs(value.real), mpf(10) ** -60):
            return None
        value = value.real
    return value if mpmath.isfinite(value) else None


def newton_quantile(oracle, p, start):
    """The root of F(x) = p by Newton's method, steps halved until the residual falls; None if it does not converge."""
    complement = min(p, 1 - p)
    x = start
    for _ in range(200):
        try:
            f = real(oracle.cdf(x))
            d = real(oracle.pdf(x))
        except (ValueError, ZeroDivisionError, OverflowError, TypeError):
            return None
        if f is None or d is None or d == 0:
            return None
        if fabs(f - p) <= RESIDUAL * complement:
            return x
        step = (f - p) / d
        for _ in range(300):
            candidate = x - step
            try:
                value = real(oracle.cdf(candidate))
            except (ValueError, ZeroDivisionError, OverflowError, TypeError):
                value = None
            if value is not None and fabs(value - p) < fabs(f - p):
                break
            step /= 2
        else:
            return None
        x = candidate
    return None


def continuous_quantile(oracle, p, got):
    """The exact quantile: the closed form when it passes its residual check, else Newton's method."""
    complement = min(p, 1 - p)
    closed = None
    if oracle.quantile is not None:
        try:
            q = real(oracle.quantile(p))
            closed = q
            if q is not None and fabs(real(oracle.cdf(q)) - p) <= RESIDUAL * complement:
                return q
        except (ValueError, ZeroDivisionError, OverflowError, TypeError):
            pass
    if got is not None:
        root = newton_quantile(oracle, p, got)
        if root is not None:
            return root
        if closed is not None and fabs(closed - got) <= mpf(10) ** -40 * fabs(closed):
            # The closed form agrees with the executable to 40 digits but its residual cannot be resolved at this precision (the quantile
            # differs from a support boundary by less than 1e-120). The closed form is independent of the library; accept it, and count it.
            global UNVERIFIED
            UNVERIFIED += 1
            return closed
    return None


def discrete_quantile(oracle, p, got):
    """The smallest k with F(k) >= p, found by bracketing from the executable's answer and bisecting."""
    if oracle.quantile is not None:
        return oracle.quantile(p)
    first = oracle.first if oracle.first is not None else 0
    high = max(got if got is not None else first, first)
    if oracle.cdf(high) >= p:
        # Gallop down from the executable's answer: usually the answer is right and this costs two evaluations.
        low, step = high - 1, 1
        while low >= first and oracle.cdf(low) >= p:
            high = low
            low = low - step
            step *= 2
        low = max(low, first - 1)
    else:
        low, step = high, 1
        while True:
            high = high + step if oracle.last is None else min(high + step, oracle.last)
            if oracle.cdf(high) >= p or (oracle.last is not None and high >= oracle.last):
                break
            low = high
            step *= 2
    # F(low) < p <= F(high), or low is one before the first point: the smallest k is in (low, high].
    while high - low > 1:
        middle = (low + high) // 2
        if oracle.cdf(middle) >= p:
            high = middle
        else:
            low = middle
    return high


# ------------------------------------------------------------ the other two kinds

def ncf_oracle(x, d1, d2, lam):
    """P(F' <= x), the Poisson mixture of central beta distribution functions."""
    previous = mp.dps
    mp.dps = max(previous, 160)
    try:
        h, a0, b = lam / 2, mpf(d1) / 2, mpf(d2) / 2
        z = d1 * x / (d1 * x + d2)

        def central(j):
            return mpmath.betainc(a0 + j, b, 0, z, regularized=True)

        def weight(j):
            return mpmath.exp(-h + j * mpmath.log(h) - mpmath.loggamma(j + 1))

        mode = int(floor(h))
        spread = int(mpmath.sqrt(h)) + 1
        peak = weight(mode) * central(mode)
        probes = [mode]
        for sign in (1, -1):
            step = spread
            while True:
                j = max(mode - step, 0) if sign < 0 else mode + step
                value = weight(j) * central(j)
                peak = max(peak, value)
                if value < mpf(10) ** -125 * peak or j == 0:
                    break
                step *= 2
            probes.append(j)
        low, high = min(probes), max(probes)
        total = mpf(0)
        value = central(high)
        log_beta = mpmath.log(mpmath.beta(a0, b))
        for j in range(high, low - 1, -1):
            total += weight(j) * value
            if j > 0:
                a = a0 + j - 1
                value += mpmath.exp(a * mpmath.log(z) + b * mpmath.log1p(-z) - mpmath.log(a) - mpmath.log(mpmath.beta(a, b)))
        return +total
    finally:
        mp.dps = previous


def ns_oracle(function, raw):
    s = scalars(raw)
    b0, b1, b2, lam, tau, coupon = s["beta0"], s["beta1"], s["beta2"], s["lambda"], s["tau"], s["coupon"]
    years, frequency = int(raw["years"]), int(raw["frequency"])

    def yield_at(t):
        scaled = t / lam
        if scaled == 0:
            return b0 + b1
        e = mpmath.exp(-scaled)
        f1 = -mpmath.expm1(-scaled) / scaled
        return b0 + b1 * f1 + b2 * (f1 - e)

    if function == "yield":
        return yield_at(tau)
    if function == "forwardRate":
        scaled = tau / lam
        e = mpmath.exp(-scaled)
        return b0 + b1 * e + b2 * scaled * e
    payment = 100 * coupon / frequency
    price = mpf(0)
    for i in range(1, years * frequency + 1):
        t = mpf(i) / frequency
        price += payment * mpmath.exp(-yield_at(t) * t)
    return price + 100 * mpmath.exp(-yield_at(mpf(years)) * years)


# ------------------------------------------------------------ one family

def new_group():
    return {"cases": 0, "failed": 0, "refused": 0, "excluded": 0, "underflow": 0, "anomalies": [], "rechecked": 0,
            "moved": 0, "boundary": 0, "unverified": 0, "skipped": 0, "worst_ulp": 0.0, "worst_rel": 0.0, "worst_abs": 0.0, "worst_case": "", "wrong": 0}


def parse(words):
    """(name, region, index, raw parameter tokens, [p, x, f, F, Q] tokens)."""
    count = int(words[3])
    raw = dict(word.split("=", 1) for word in words[4:4 + count])
    return words[0], int(words[1]), int(words[2]), raw, words[4 + count:]


def exact_for(kind, function, family, raw, tokens, oracle, in_double, p):
    """The exact value of `function` at the printed argument; raises on a case the oracle cannot answer."""
    if kind == "nelsonSiegel":
        return ns_oracle(function, raw)
    if kind == "nonCentralF":
        s = scalars(raw)
        return ncf_oracle(NUMBER(tokens[1]), int(raw["df1"]), int(raw["df2"]), s["lambda"])
    discrete = kind == "discrete"
    x = int(tokens[1]) if discrete else NUMBER(tokens[1])
    if function in ("pdf", "pmf"):
        return oracle.pdf(x)
    if function == "cdf":
        return oracle.cdf(x)
    got = None
    if tokens[4] not in ("ERROR", "INF", "-INF", "NOARG"):
        got = int(tokens[4]) if discrete else NUMBER(tokens[4])
    return discrete_quantile(oracle, p, got) if discrete else continuous_quantile(oracle, p, got)


def support_of(family, raw):
    """`(lower, upper)` of a family's support where it has a bound (`mpmath.inf` for a side with none), else None."""
    if family == "Beta":
        return mpf(0), mpf(1)
    if family in ("JohnsonSB", "Kumaraswamy", "BetaGeneralised", "BetaSubjective", "Pert", "Uniform", "DoubleTriangular",
                  "Histogram", "Reciprocal"):
        return NUMBER(raw["min"]), NUMBER(raw["max"])
    if family in ("General", "Cumul"):
        return NUMBER(raw["lower"]), NUMBER(raw["upper"])
    if family == "Triangular":
        return NUMBER(raw["low"]), NUMBER(raw["high"])
    if family == "Metalog":
        kind, *numerals = raw["boundedness"].split(":")
        bounds = [NUMBER(t) for t in numerals]
        return {"unbounded": (-mpmath.inf, mpmath.inf), "below": (bounds[0] if bounds else None, mpmath.inf),
                "above": (-mpmath.inf, bounds[0] if bounds else None), "bounded": tuple(bounds)}[kind]
    return None


def process_family(binary, family, in_double, per_region, kind):
    """Sweep one family; returns {(region, function): group} and the labels."""
    name = family + ("Double" if in_double else "")
    rows = collect(binary, name, per_region)
    labels = region_labels(binary, name)
    functions = FUNCTIONS[kind]
    groups = {(r, f): new_group() for r in range(5) for f in functions}
    cache = {}
    arguments = None
    for index in sorted(rows):
        words = rows[index]
        region = index // per_region
        if words[1] in ("TRAPPED", "HUNG"):
            if arguments is None:
                arguments = argument_lines(binary, name, per_region)
            for f in functions:
                group = groups[(region, f)]
                group["failed"] += 1
                if not group["anomalies"]:
                    group["anomalies"].append(f"{words[1]} on case {index}: {arguments[index][:300]} ({words[2]})")
            continue
        _, region, _, raw, tokens = parse(words) if words[4] != "INIT_FAILED" else (words[0], region, index, {}, ["INIT_FAILED"] * 5)
        p = None
        if tokens[0] not in ("INIT_FAILED", "SKIP", "REFUSED"):
            p = NUMBER(tokens[0])
        if kind == "continuous" and raw and tokens[4] not in ("INIT_FAILED", "SKIP", "REFUSED", "NOARG", "ERROR", "INF", "-INF"):
            bounds = support_of(family, raw)
            argument = NUMBER(tokens[4])
            if bounds is not None and not bounds[0] <= argument <= bounds[1]:
                # The quantile is a point of the support by definition. One that rounds past a bound is a defect of the library, and the
                # oracle has nothing to say about the density there (the argument is outside what it is defined on).
                groups[(region, "quantile")]["anomalies"].append(f"quantile outside the support, case {index}: " + " ".join(words[4:4 + int(words[3])])[:160])
        for function in functions:
            group = groups[(region, function)]
            token = tokens[SLOT[function]] if len(tokens) == 5 else "INIT_FAILED"
            if token in ("SKIP", "NOARG", "NA"):
                group["excluded"] += 1
                continue
            if token == "REFUSED":
                group["refused"] += 1
                continue
            if token in ("INIT_FAILED", "ERROR", "INF", "-INF"):
                if token in ("INF", "-INF") and infinity_is_right(kind, function, family, raw, tokens, cache, in_double, p, group):
                    continue
                group["failed"] += 1
                if len(group["anomalies"]) < 3 and token != "INIT_FAILED":
                    group["anomalies"].append(f"{token} for case {index}: " + " ".join(words[4:4 + int(words[3])] + tokens)[:240])
                continue
            if family == "Metalog" and function in ("pdf", "cdf") and on_metalog_bound(raw, tokens[1]):
                # The argument is the quantile rounded to 34 digits, and a metalog's bound is the limit of its quantile: x is the
                # bound itself, where the density and distribution function are 0 or infinite and a rounded argument says nothing.
                group["excluded"] += 1
                group["boundary"] += 1
                continue
            try:
                with Alarm(MF_ORACLE_SECONDS if family == "MomentFit" else ORACLE_SECONDS):
                    evaluate(kind, function, family, raw, tokens, token, index, region, group, cache, in_double, p, words)
            except OracleTimeout:
                group["skipped"] += 1
            except (ValueError, ZeroDivisionError, OverflowError, TypeError, RuntimeError, AssertionError, KeyError, MemoryError) as problem:
                if function in ("pdf", "pmf", "cdf") and isinstance(problem, (ZeroDivisionError, ValueError)):
                    # The density or distribution function is not finite at the printed argument: it rounds onto a support boundary.
                    group["excluded"] += 1
                    group["boundary"] += 1
                else:
                    group["anomalies"].append(f"oracle raised {type(problem).__name__}: {str(problem)[:60]}, case {index}")
    return {"family": family, "kind": kind, "labels": labels, "groups": groups, "in_double": in_double}


def infinity_is_right(kind, function, family, raw, tokens, cache, in_double, p, group):
    """Whether an infinity from the library is the right answer: the exact value is past the type's range, or is itself infinite
    (a density at a support boundary the printed argument rounds onto). Counted as excluded when it is."""
    try:
        with Alarm(ORACLE_SECONDS):
            oracle = get_oracle(kind, family, raw, in_double, cache)
            exact = exact_for(kind, function, family, raw, tokens, oracle, in_double, p)
    except (ValueError, ZeroDivisionError, OverflowError):
        if function in ("pdf", "pmf", "cdf"):
            group["excluded"] += 1
            group["boundary"] += 1
            return True
        return False
    except Exception:  # noqa: BLE001 - any other oracle failure leaves the infinity a failure
        return False
    if exact is None:
        return False
    if not mpmath.isfinite(exact) and function in ("pdf", "pmf", "cdf"):
        group["excluded"] += 1
        group["boundary"] += 1
        return True
    infinite_token = tokens[SLOT[function]]
    if mpmath.isfinite(exact) and fabs(exact) > LARGEST[in_double] and (exact > 0) == (infinite_token == "INF"):
        group["excluded"] += 1
        return True
    return False


def on_metalog_bound(raw, argument):
    """Whether the printed argument is exactly one of the metalog's bounds."""
    parts = raw["boundedness"].split(":")[1:]
    return any(NUMBER(part) == NUMBER(argument) for part in parts)


def get_oracle(kind, family, raw, in_double, cache, dps=DPS):
    if kind in ("nonCentralF", "nelsonSiegel"):
        return None
    key = (family, tuple(sorted(raw.items())), dps)
    if key not in cache:
        if len(cache) > 40:
            cache.clear()
        previous = mp.dps
        mp.dps = dps
        try:
            cache[key] = build_oracle(family, raw, in_double)
        except Exception as problem:  # noqa: BLE001 - kept, so a parameter set that cannot be built is tried once
            cache[key] = problem
        finally:
            mp.dps = previous
    if isinstance(cache[key], Exception):
        raise cache[key]
    return cache[key]


def evaluate(kind, function, family, raw, tokens, token, index, region, group, cache, in_double, p, words):
    global UNVERIFIED
    oracle = get_oracle(kind, family, raw, in_double, cache)
    before = UNVERIFIED
    exact = exact_for(kind, function, family, raw, tokens, oracle, in_double, p)
    group["unverified"] += UNVERIFIED - before
    integer = kind == "discrete" and function == "quantile"
    if exact is None and function == "quantile" and kind == "continuous":
        # The quantile may differ from a support boundary (or a location) by less than 1e-120: solve again at 600 digits.
        previous = mp.dps
        mp.dps = HIGH_DPS
        try:
            finer = get_oracle(kind, family, raw, in_double, cache, HIGH_DPS)
            exact = exact_for(kind, function, family, raw, tokens, finer, in_double, NUMBER(tokens[0]))
            if exact is not None:
                group["rechecked"] += 1
        finally:
            mp.dps = previous
    if not integer and function in ("pdf", "pmf", "cdf") and exact is not None and not mpmath.isfinite(exact):
        group["excluded"] += 1
        group["boundary"] += 1
        return
    if exact is None or (not integer and real(exact) is None):
        group["anomalies"].append(f"no trustworthy oracle value, case {index}: " + " ".join(words[4:4 + int(words[3])])[:160])
        return
    value = mpf(int(token)) if integer else NUMBER(token)
    if integer:
        exact = mpf(exact)
    elif exact < 0 and function in ("pdf", "pmf"):
        group["anomalies"].append(f"negative density from the oracle, case {index}")
        return
    if in_double and not integer and fabs(exact) > LARGEST[True]:
        group["excluded"] += 1
        return
    if not integer and fabs(exact) < SMALLEST_NORMAL[in_double] and function in ("pdf", "pmf", "cdf") and exact != 0:
        group["underflow"] += 1
        return
    if exact == 0:
        group["cases"] += 1
        if value != 0:
            group["anomalies"].append(f"expected zero, got {token}, case {index}")
            group["failed"] += 1
        return
    error = fabs(value - exact)
    relative = error / fabs(exact)
    if relative > RECHECK_THRESHOLD[in_double] and not integer:
        exact, relative, error = recheck(kind, function, family, raw, tokens, in_double, p, cache, exact, value, group, index)
    group["cases"] += 1
    spacing = mpf(1) if integer else solvers.spacing(exact, in_double)
    ulp = error / spacing
    if integer and error != 0:
        group["wrong"] += 1
    if float(relative) >= group["worst_rel"] or not group["worst_case"]:
        group["worst_case"] = (f"case {index} region {region}: " + " ".join(words[4:4 + int(words[3])])[:400]
                               + f" | p={tokens[0]} x={tokens[1]} exact={mpmath.nstr(exact, 22)} got={mpmath.nstr(value, 22)}")
    group["worst_ulp"] = max(group["worst_ulp"], float(ulp))
    group["worst_rel"] = max(group["worst_rel"], float(relative))
    group["worst_abs"] = max(group["worst_abs"], float(error))


def recheck(kind, function, family, raw, tokens, in_double, p, cache, exact, value, group, index):
    """The oracle again at 240 digits for a case that looks wrong; keeps the finer value, counts whether it moved."""
    group["rechecked"] += 1
    previous = mp.dps
    mp.dps = RECHECK_DPS
    try:
        oracle = get_oracle(kind, family, raw, in_double, cache, RECHECK_DPS)
        finer_p = NUMBER(tokens[0]) if tokens[0] not in ("SKIP", "INIT_FAILED") else None
        finer = exact_for(kind, function, family, raw, tokens, oracle, in_double, finer_p)
        if finer is None:
            return exact, fabs(value - exact) / fabs(exact), fabs(value - exact)
        moved = fabs(finer - exact) / fabs(finer) if finer != 0 else fabs(finer - exact)
        if moved > mpf(10) ** -60:
            group["moved"] += 1
            group["anomalies"].append(f"oracle moved by {mpmath.nstr(moved, 3)} at 240 digits, case {index}")
        error = fabs(value - finer)
        return finer, error / fabs(finer), error
    finally:
        mp.dps = previous


# ------------------------------------------------------------ reporting

def digits(relative):
    if relative == 0:
        return "exact"
    return mpmath.nstr(-mpmath.log10(mpf(relative)), 4)


def merge(into, group):
    for key in ("cases", "failed", "refused", "excluded", "underflow", "rechecked", "moved", "wrong", "boundary", "unverified", "skipped"):
        into[key] += group[key]
    for key in ("worst_ulp", "worst_rel", "worst_abs"):
        into[key] = max(into[key], group[key])
    if group["worst_rel"] >= into["worst_rel"] and group["worst_case"]:
        into["worst_case"] = group["worst_case"]
    into["anomalies"] += group["anomalies"]


def row(label, function, g):
    return (f"{label[:62]:62} {function:>11} {g['cases']:5d} {g['failed']:5d} {g['refused']:5d} {g['excluded']:5d} "
            f"{g['underflow']:5d} {g['worst_ulp']:10.4g} {g['worst_rel']:10.3g} {digits(g['worst_rel']):>7} {g['worst_abs']:10.3g}")


def report(results, per_region, in_double):
    anomalies = 0
    flagged = []
    matrix = []
    for result in results:
        family, kind, labels, groups = result["family"], result["kind"], result["labels"], result["groups"]
        print(f"\n{family} ({5 * per_region} cases)")
        print(f"{'region':62} {'function':>11} {'cases':>5} {'fail':>5} {'refus':>5} {'excl':>5} {'uflow':>5} "
              f"{'worst ulp':>10} {'worst rel':>10} {'digits':>7} {'worst abs':>10}")
        for function in FUNCTIONS[kind]:
            total = new_group()
            for region in range(5):
                group = groups[(region, function)]
                print(row(labels[region], function, group))
                for shown in group["anomalies"][:3]:
                    print(f"    ANOMALY: {shown}")
                anomalies += len(group["anomalies"])
                merge(total, group)
            print(row("all regions", function, total))
            matrix.append((family, function, total))
            if total["boundary"] or total["unverified"]:
                print(f"    note: {total['boundary']} cases excluded because the argument rounds onto a support boundary where the value is "
                      f"not finite; {total['unverified']} quantiles taken from a closed form that agrees with the executable to 40 digits "
                      "but whose residual cannot be resolved at 120 digits")
            if total["skipped"]:
                print(f"    SKIPPED: {total['skipped']} cases, because the oracle did not finish within its time limit (not counted as cases)")
            if total["worst_case"]:
                print(f"    worst: {total['worst_case']}")
            if total["failed"] or total["worst_rel"] > float(FLAG_THRESHOLD[in_double]) or total["moved"]:
                flagged.append((family, function, total))
    print("\nSummary: family, function, cases, failed, refused, worst relative error, digits")
    for family, function, g in matrix:
        print(f"{family:18} {function:12} {g['cases']:5d} {g['failed']:5d} {g['refused']:5d} {g['worst_rel']:10.3g} {digits(g['worst_rel']):>7}")
    print("\nFlagged (a failure, a relative error above "
          f"{mpmath.nstr(FLAG_THRESHOLD[in_double], 2)}, or an oracle that moved at 240 digits):")
    for family, function, g in flagged:
        print(f"  {family} {function}: failed {g['failed']}, worst rel {g['worst_rel']:.3g}, rechecked {g['rechecked']}, moved {g['moved']}")
        print(f"    {g['worst_case']}")
    print(f"\nanomalies: {anomalies}")
    return anomalies


def run(task):
    binary, family, in_double, per_region, kind = task
    mp.dps = DPS
    return process_family(binary, family, in_double, per_region, kind)


def kind_of(family):
    if family == "NonCentralF":
        return "nonCentralF"
    if family == "NelsonSiegel":
        return "nelsonSiegel"
    if family in gen.DISCRETE or family in gen.TABULATED_DISCRETE or family == "Geometric":
        return "discrete"
    return "continuous"


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--only", help="comma-separated family names (default: all)")
    parser.add_argument("--double", action="store_true", help="evaluate the same draws in Double")
    parser.add_argument("--bin", help="a built decimal-sweep (default: build it)")
    parser.add_argument("--jobs", type=int, default=0, help="worker processes (default: one per CPU)")
    options = parser.parse_args()
    verify_outside_support()
    binary = Path(options.bin) if options.bin else decimal_sweep_tool.build_tool()
    names = options.only.split(",") if options.only else family_names(binary)
    print(f"decimal-sweep seed {SEED}, {PER_REGION} cases a region; reference mpmath {mpmath.__version__} at {DPS}+ digits")
    if options.double:
        print("(Double: ulps are of the result's binary exponent, 2^-52 relative; arguments are the nearest Doubles)")
    print("Multivariate distributions (DistributionMVNormal, DistributionMVLogNormal, CorrelatedNormals) are not swept.")
    tasks = [(binary, name, options.double, PER_REGION, kind_of(name)) for name in names]
    finished = {}
    with ProcessPoolExecutor(max_workers=options.jobs or None) as pool:
        futures = {pool.submit(run, task): task[1] for task in tasks}
        for future in as_completed(futures):
            finished[futures[future]] = future.result()
            print(f"[{time.strftime('%H:%M:%S')}] {futures[future]} done ({len(finished)}/{len(tasks)})", file=sys.stderr, flush=True)
    results = [finished[name] for name in names]
    return 1 if report(results, PER_REGION, options.double) else 0


if __name__ == "__main__":
    sys.exit(main())
