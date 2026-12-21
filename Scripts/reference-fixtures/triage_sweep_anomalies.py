#!/usr/bin/env python3
"""Classify every anomaly of the seeded family sweep, in `Double` and then in `RealDecimal128`, by an oracle stronger than the sweep's.

    PATH="$HOME/.swiftly/bin:$PATH" python3 triage_sweep_anomalies.py       # no arguments

`sweep_decimal_families.py --double` (seed 20261212, 100 cases a region) ends with a count of anomalies and exits 1 if
there are any: a case the oracle could not answer ("no trustworthy oracle value"), a library infinity the oracle did not
accept, or an oracle that raised. An anomaly nobody has classified is a case with no verified answer, so this script
re-derives every one of them from the seed, recomputes the exact answer far above the sweep's 120 digits by a method that
does not share the sweep's weakness, and puts each in exactly one class:

- **a**  an oracle limitation, the library is right: the library's value is within one unit in the last place of the exact
         value (usually it is the nearest `Double` to a value that cannot be told from a support boundary), or within the
         sweep's own flag threshold of 1e-13 relative, and it is inside the support;
- **b**  a library defect: the library's value is farther than that from the exact one, or it leaves the distribution's support
         (a quantile above the largest value the support has, which the sweep reports as an anomaly of its own since this script
         was written);
- **c**  the true answer is outside the range of `Double` and the library returns a stand-in for it: an infinity for a
         finite value above `Double.greatestFiniteMagnitude`, or a zero for a positive value below the least subnormal.
         This is a defect of kind *range*: a number that looks like an answer stands in for the answer.

The sweep's weakness, which is what the anomalies measure: its quantile oracle bisects 420 times on `[0, 1]` (so it cannot
place a quantile nearer a boundary than 1e-126), or starts Newton's method from the library's own answer (which fails when
that answer is the boundary itself), and a quantile smaller than 1e-120 or within 1e-120 of a bound has no residual it can
check. This script solves in the logarithm of the distance to the nearest boundary, by Newton's method on
`log F(e^s) - log p` (and on `log S` of the survival function from the upper side), at 120 digits, then composes the
answer at the precision the composition needs (`lo + width * t` for a `t` of 1e-4000 needs 4,000 digits). Each root is
checked against an integral of the density computed by `mpmath.quad`, a method that shares nothing with `betainc` or
`gammainc`, and the closed forms (Burr XII, Metalog) and the piecewise quadratic of the general distribution are evaluated at
2,000 digits.

The anomalies come from `sweep_decimal_families.process_family` itself, so none is lost to the table's cap of three a
region and function; the library's values from `decimal-sweep family`; nothing is drawn here.

Then, because a class b defect the sweep's oracle cannot see is invisible to the anomaly list, every case of the bounded
families is scanned for a quantile outside its support (`1 ulp above max` is a defect even where the density there can be evaluated).

The `RealDecimal128` run (the sweep's `anomalies: 81`, all of them the `Beta` and `BetaGeneralised` quantile in the region of extreme
small shapes) is triaged the same way, with 34-digit spacing and the type's own range, and the same solver at 120 digits (a root
needs no more than `Double`'s, since the decimal type's exponent reaches 1e-6176 and the solve is in the logarithm).

The table: family, function, case, class, the library's value, the oracle's value, the relative error, and what it is.
Exit status 1 if any anomaly is unclassified, or the oracle's own checks fail. Classes b and c are findings, not failures of
this script, and are listed; the exit status does not change with them.
"""

import struct
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import decimal_sweep_tool  # noqa: E402
import generate_decimal_distribution_families as gen  # noqa: E402
import sweep_decimal_families as sweep  # noqa: E402

FAMILIES = ("Burr12", "JohnsonSB", "Pearson6", "BetaGeneralised", "BetaSubjective", "ChiSquared", "Gamma", "Beta",
            "Pert", "Kumaraswamy", "General", "Metalog")
"""Every family that has an anomaly in the seeded `Double` sweep (a group prints three at most, but every group with one
prints it, so no family is missing from this list)."""

BASE_DPS = 120
HIGH_DPS = 2000
IN_DOUBLE = True
LARGEST = mpf(1.7976931348623157e308)
LEAST_SUBNORMAL = mpf(2) ** -1074
FLAG_THRESHOLD = sweep.FLAG_THRESHOLD[True]
"""The type under triage, its largest finite value, its least positive value, and the relative error above which the sweep itself
flags a result. `configure` sets all four (each worker process calls it: they do not inherit the parent's globals)."""

DECIMAL_FAMILIES = ("Beta", "BetaGeneralised")
"""Every family with an anomaly in the seeded `RealDecimal128` sweep: the full run's `anomalies: 81` is 23 of the `Beta` and 58 of the
`BetaGeneralised` quantile, and a run of these and nine other bounded families gives the same 81, so no family is missing."""


def configure(in_double):
    """Triage the `Double` sweep (the default) or the `RealDecimal128` one."""
    global IN_DOUBLE, LARGEST, LEAST_SUBNORMAL, FLAG_THRESHOLD
    IN_DOUBLE = in_double
    LARGEST = sweep.LARGEST[in_double]
    LEAST_SUBNORMAL = mpf(2) ** -1074 if in_double else mpf("1e-6176")
    FLAG_THRESHOLD = sweep.FLAG_THRESHOLD[in_double]


# ------------------------------------------------------------ reading the sweep's output

def double_of(token):
    return struct.unpack(">d", int(token[1:], 16).to_bytes(8, "big"))[0]


def exact(token):
    """The exact value of a printed token: a `Double` as `d` and its 16 hexadecimal digits, else a decimal numeral."""
    return mpf(double_of(token)) if token[0] == "d" else mpf(token)


def library_value(token):
    """`(kind, value)`: the library's result as an exact `mpf`, or its `INF` or `ERROR` marker."""
    if token in ("INF", "-INF", "ERROR", "NOARG", "SKIP", "REFUSED"):
        return token, None
    return "number", exact(token)


# ------------------------------------------------------------ the logarithmic root finder

def newton_log(function, start, target_log, sign):
    """`s` with `log function(e^s) = target_log`; `function` returns `(value, density)`, and `sign` is +1 for a function that
    increases with its argument (a distribution function) and -1 for one that decreases (a survival function). Newton's method
    on `s = log x`, the step limited so a poor start cannot leave the neighbourhood."""
    s = start
    tolerance = mpf(10) ** (-(mp.dps - 12))
    for _ in range(400):
        x = mpmath.exp(s)
        value, density = function(x)
        residual = mpmath.log(value) - target_log
        step = residual / (sign * x * density / value)
        limit = 5 + abs(s) / 4
        if abs(step) > limit:
            step = limit if step > 0 else -limit
        s -= step
        if abs(step) <= tolerance * max(1, abs(s)):
            return s
    raise RuntimeError("the logarithmic Newton iteration did not converge")


class Root:
    """A root found in the logarithm of its distance from a boundary: `side` is `lower` (`t = e^s` is the distance from 0) or
    `upper` (`u = e^s` is the distance from 1, or the large value of a gamma variable), and `gap` is the relative disagreement
    between the probability the root was solved for and the same probability by an integral of the density."""

    def __init__(self, side, s, gap):
        self.side, self.s, self.gap = side, s, gap

    @property
    def log10(self):
        return float(self.s / mpmath.log(10))


def beta_root(a, b, p):
    """Where `I_t(a, b) = p`: from the lower side if `p` is at most the distribution function at 1/2, else `u = 1 - t` from
    the survival, which is `I_u(b, a)`."""
    mp.dps = BASE_DPS
    norm = mpmath.beta(a, b)

    def lower(x, shape1, shape2):
        value = mpmath.betainc(shape1, shape2, 0, x, regularized=True)
        density = mpmath.exp((shape1 - 1) * mpmath.log(x) + (shape2 - 1) * mpmath.log1p(-x)) / norm
        return value, density

    if p <= mpmath.betainc(a, b, 0, mpf(1) / 2, regularized=True):
        s = newton_log(lambda x: lower(x, a, b), mpmath.log(p * a * norm) / a, mpmath.log(p), 1)
        return Root("lower", s, relative_gap(lower_mass_by_quadrature("beta", (a, b), s), p))
    q = 1 - p
    s = newton_log(lambda x: lower(x, b, a), mpmath.log(q * b * norm) / b, mpmath.log(q), 1)
    return Root("upper", s, relative_gap(lower_mass_by_quadrature("beta", (b, a), s), q))


def gamma_root(a, p):
    """Where `P(a, x) = p`: from below if `p` is at most the distribution function at `x = a`, else from the survival."""
    mp.dps = BASE_DPS
    log_gamma = mpmath.loggamma(a)

    def density(x):
        return mpmath.exp((a - 1) * mpmath.log(x) - x - log_gamma)

    if p <= mpmath.gammainc(a, 0, a, regularized=True):
        s = newton_log(lambda x: (mpmath.gammainc(a, 0, x, regularized=True), density(x)),
                       mpmath.log(p * mpmath.gamma(a + 1)) / a, mpmath.log(p), 1)
        return Root("lower", s, relative_gap(lower_mass_by_quadrature("gamma", (a,), s), p))
    q = 1 - p
    s = newton_log(lambda x: (mpmath.gammainc(a, x, mpmath.inf, regularized=True), density(x)),
                   mpmath.log(a - mpmath.log(q)), mpmath.log(q), -1)
    return Root("upper", s, relative_gap(upper_gamma_mass_by_quadrature(a, s), q))


def lower_mass_by_quadrature(kind, shapes, s_root):
    """The probability below `e^s_root` by integrating the density in `s = log x` (no `betainc`, no `gammainc`): the integrand
    `e^(a s) (1 - e^s)^(b - 1) / B(a, b)` (beta) or `e^(a s - e^s) / Gamma(a)` (gamma) decays like `e^(a s)`, so the integral is taken
    from 105 / a below the root, where 1e-45 of it is left, and that remainder added by its leading term."""
    with mp.workdps(50):
        a = shapes[0]
        if kind == "beta":
            norm = mpmath.beta(*shapes)
            b = shapes[1]
            integrand = lambda s: mpmath.exp(a * s + (b - 1) * mpmath.log1p(-mpmath.exp(s))) / norm
        else:
            norm = mpmath.gamma(a)
            integrand = lambda s: mpmath.exp(a * s - mpmath.exp(s)) / norm
        floor = s_root - 105 / a
        points = [floor + (s_root - floor) * k / 16 for k in range(17)]
        return mpmath.quad(integrand, points) + mpmath.exp(a * floor) / (a * norm)


def upper_gamma_mass_by_quadrature(a, s_root):
    """The probability above `e^s_root` for a gamma variable, from the same integrand up to `e^s = 800`."""
    with mp.workdps(50):
        norm = mpmath.gamma(a)
        integrand = lambda s: mpmath.exp(a * s - mpmath.exp(s)) / norm
        top = mpmath.log(800)
        points = [s_root + (top - s_root) * k / 16 for k in range(17)]
        return mpmath.quad(integrand, points)


def relative_gap(value, target):
    return abs(value - target) / target


# ------------------------------------------------------------ the exact quantile of each family

class Exact:
    """An exact quantile and the relative gap of its root against the integral of the density (None for a closed form)."""

    def __init__(self, value, gap=None, where=""):
        self.value, self.gap, self.where = value, gap, where


def params(family, raw):
    names = ("shape1", "shape2", "min", "max") if family == "Kumaraswamy" else gen.CONTINUOUS[family][0]
    return {n: exact(raw[n]) for n in names}


def on_interval(lo, hi, root):
    """`lo + (hi - lo) t` (or `hi - (hi - lo) u`), at the precision the sum needs: a `t` of 1e-4000 beside a `lo` of 3 needs
    4,000 digits for the sum to keep 40 of its own."""
    with mp.workdps(BASE_DPS + max(0, int(-root.log10)) + 20):
        t = mpmath.exp(root.s)
        return lo + (hi - lo) * t if root.side == "lower" else hi - (hi - lo) * t


def exact_quantile(family, raw, p):
    mp.dps = BASE_DPS
    if family in ("Beta", "BetaGeneralised", "BetaSubjective", "Pert"):
        if family == "Beta":
            lo, hi, a, b = mpf(0), mpf(1), exact(raw["alpha"]), exact(raw["beta"])
        elif family == "BetaGeneralised":
            q = params(family, raw)
            lo, hi, a, b = q["min"], q["max"], q["shape1"], q["shape2"]
        elif family == "BetaSubjective":
            lo, likely, mean, hi = (exact(raw[k]) for k in ("min", "likely", "mean", "max"))
            a = (mean - lo) * (2 * likely - lo - hi) / ((likely - mean) * (hi - lo))
            b = a * (hi - mean) / (mean - lo)
        else:
            lo, likely, hi, lam = (exact(raw[k]) for k in ("min", "likely", "max", "lambda"))
            a, b = 1 + lam * (likely - lo) / (hi - lo), 1 + lam * (hi - likely) / (hi - lo)
        root = beta_root(a, b, p)
        return Exact(on_interval(lo, hi, root), root.gap, f"1e{root.log10:.1f} of the width from the {root.side} bound")
    if family == "Pearson6":
        q = params(family, raw)
        root = beta_root(q["alpha1"], q["alpha2"], p)
        with mp.workdps(BASE_DPS + max(0, int(-root.log10)) + 20):
            small = mpmath.exp(root.s)
            y = small / (1 - small) if root.side == "lower" else (1 - small) / small
            return Exact(q["beta"] * y, root.gap, f"the variable's {root.side} end at 1e{root.log10:.1f}")
    if family in ("Gamma", "ChiSquared"):
        if family == "Gamma":
            shape, scale = exact(raw["shape"]), exact(raw["scale"])
        else:
            shape, scale = exact(raw["degreesOfFreedom"]) / 2, mpf(2)
        root = gamma_root(shape, p)
        with mp.workdps(BASE_DPS + 20):
            return Exact(scale * mpmath.exp(root.s), root.gap, f"the variable's {root.side} end at 1e{root.log10:.1f} in units of the scale")
    raise KeyError(family)


def closed_form_quantile(family, raw, p):
    """Burr XII, Metalog and the general distribution at 2,000 digits."""
    with mp.workdps(HIGH_DPS):
        if family == "Burr12":
            q = params(family, raw)
            inner = (1 - p) ** (-1 / q["shape2"]) - 1
            return Exact(q["location"] + q["scale"] * inner ** (1 / q["shape1"]))
        if family == "Metalog":
            return Exact(gen.TABULATED["Metalog"][2](sweep.text_dict(raw, True))[2](p))
        if family == "General":
            return Exact(general_quantile(raw, p))
    raise KeyError(family)


def general_quantile(raw, p):
    """The quantile of the piecewise-linear density by the exact quadratic of the segment `p` falls in."""
    lower, upper = exact(raw["lower"]), exact(raw["upper"])
    values = [exact(t) for t in raw["values"].split(",")]
    weights = [exact(t) for t in raw["weights"].split(",")]
    xs, ws = list(values), list(weights)
    if values[0] > lower:
        xs.insert(0, lower)
        ws.insert(0, mpf(0))
    if values[-1] < upper:
        xs.append(upper)
        ws.append(mpf(0))
    area = sum((xs[i] - xs[i - 1]) * (ws[i] + ws[i - 1]) / 2 for i in range(1, len(xs)))
    ds = [w / area for w in ws]
    cumulative = mpf(0)
    for i in range(1, len(xs)):
        span = xs[i] - xs[i - 1]
        mass = span * (ds[i] + ds[i - 1]) / 2
        if p <= cumulative + mass or i == len(xs) - 1:
            # Within the segment: cdf(t) = cumulative + span * (d0 t + (d1 - d0) t^2 / 2), t in [0, 1]; solve for t.
            d0, d1 = ds[i - 1], ds[i]
            need = (p - cumulative) / span
            slope = (d1 - d0) / 2
            if slope == 0:
                t = need / d0
            else:
                discriminant = d0 * d0 + 4 * slope * need
                t = 2 * need / (d0 + mpmath.sqrt(discriminant))
            return xs[i - 1] + t * span
        cumulative += mass
    raise RuntimeError("probability past the last segment")


def bounds_of(family, raw):
    """`(lower, upper)` of the support of a family that has a bound (the sweep's own table), else None."""
    return sweep.support_of(family, raw)


def any_quantile(family, raw, p):
    """The exact quantile of any family the triage knows, by the strongest method it has for it."""
    if family in ("Burr12", "Metalog", "General"):
        return closed_form_quantile(family, raw, p)
    if family in ("JohnsonSB", "Kumaraswamy"):
        with mp.workdps(HIGH_DPS):
            q = params(family, raw)
            lo, hi = q["min"], q["max"]
            if family == "JohnsonSB":
                return Exact(gen.johnson_sb((q["shape1"], q["shape2"], lo, hi))[2](p))
            a, b = q["shape1"], q["shape2"]
            return Exact(lo + (hi - lo) * (1 - (1 - p) ** (1 / b)) ** (1 / a))
    return exact_quantile(family, raw, p)


# ------------------------------------------------------------ classification

def spacing(value):
    """The gap between adjacent values of the type at `value` (the subnormal gap below the smallest normal number)."""
    magnitude = abs(value)
    if not IN_DOUBLE:
        return max(mpf(10) ** (int(mpmath.floor(mpmath.log10(magnitude))) - 33), LEAST_SUBNORMAL) if magnitude > 0 else LEAST_SUBNORMAL
    if magnitude < mpf(2) ** -1022:
        return mpf(2) ** -1074
    return mpf(2) ** (int(mpmath.floor(mpmath.log(magnitude, 2))) - 52)


class Finding:
    """One anomaly's verdict."""

    def __init__(self, family, function, case, verdict, library, oracle, relative, note):
        self.family, self.function, self.case, self.verdict = family, function, case, verdict
        self.library, self.oracle, self.relative, self.note = library, oracle, relative, note


def shown(value):
    if value is None:
        return "-"
    if isinstance(value, str):
        return value
    with mp.workdps(40):
        return mpmath.nstr(value, 17 if IN_DOUBLE else 34)


def judge_quantile(family, case, raw, tokens, p):
    """Class a, b or c of the library's quantile against the exact one."""
    answer = any_quantile(family, raw, p)
    value = answer.value
    kind, library = library_value(tokens[4])
    bounds = bounds_of(family, raw)  # parsed at the working precision, as the library's value was: a 60-digit parse of a bound is not equal to a 120-digit one
    with mp.workdps(60):
        gap_note = "" if answer.gap is None else f"; root checked by quadrature to {mpmath.nstr(answer.gap, 2)}"
        gap_note = (f"; exact is {answer.where}" if answer.where else "") + gap_note
        if p > mpf(1) / 2:
            gap_note += f"; 1 - p = {mpmath.nstr(1 - p, 3)}"
        shapes = {"Beta": ("alpha", "beta"), "BetaGeneralised": ("shape1", "shape2")}.get(family)
        if shapes:
            gap_note += "; shapes " + ", ".join(mpmath.nstr(exact(raw[n]), 3) for n in shapes)
        if answer.gap is not None and answer.gap > mpf(10) ** -30:
            return Finding(family, "quantile", case, "?", tokens[4], value, None, "the quadrature check of the root failed" + gap_note)
        if kind in ("INF", "-INF"):
            beyond = value > LARGEST if kind == "INF" else value < -LARGEST
            if beyond:
                return Finding(family, "quantile", case, "c", kind, value, None,
                               "the exact value is finite but beyond the range of Double; the library returns an infinity" + gap_note)
            return Finding(family, "quantile", case, "b", kind, value, None, "an infinity where the exact quantile is within range" + gap_note)
        if kind != "number":
            return Finding(family, "quantile", case, "?", tokens[4], value, None, "no library number" + gap_note)
        if value > 0 and library == 0 and value < LEAST_SUBNORMAL / 2:
            return Finding(family, "quantile", case, "c", library, value, None,
                           "the exact value is positive but below the least subnormal Double; the library returns 0" + gap_note)
        if bounds is not None and not bounds[0] <= library <= bounds[1]:
            side = "above max" if library > bounds[1] else "below min"
            ulps = abs(library - (bounds[1] if library > bounds[1] else bounds[0])) / spacing(library)
            return Finding(family, "quantile", case, "b", library, value, abs(library - value) / abs(value),
                           f"the quantile is {mpmath.nstr(ulps, 3)} ulp {side}, outside the support" + gap_note)
        error = abs(library - value)
        ulps = error / spacing(value)
        relative = error / abs(value) if value != 0 else None
        if ulps <= 1:
            note = f"{mpmath.nstr(ulps, 3)} ulp"
            if library == exact_round(value):
                note = f"the nearest {'Double' if IN_DOUBLE else 'RealDecimal128'} to the exact value"
            return Finding(family, "quantile", case, "a", library, value, relative, note + gap_note)
        if relative is not None and relative <= FLAG_THRESHOLD:
            return Finding(family, "quantile", case, "a", library, value, relative,
                           f"{mpmath.nstr(ulps, 3)} ulp, inside the sweep's {mpmath.nstr(FLAG_THRESHOLD, 1)} threshold" + gap_note)
        return Finding(family, "quantile", case, "b", library, value, relative, f"{mpmath.nstr(ulps, 4)} ulp from the exact value" + gap_note)


def exact_round(value):
    """The `Double` nearest `value`, as an `mpf`."""
    if not IN_DOUBLE:
        return mpf(mpmath.nstr(value, 34, strip_zeros=False)) if abs(value) <= LARGEST else None
    return mpf(float(value)) if abs(value) <= LARGEST else None


def judge_outside(family, function, case, raw, tokens, p):
    """A density or distribution function whose argument is the library's own quantile, which left the support."""
    answer = any_quantile(family, raw, p)
    lo, hi = bounds_of(family, raw)
    x = exact(tokens[1])
    with mp.workdps(60):
        if x > hi or x < lo:
            bound = hi if x > hi else lo
            ulps = abs(x - bound) / spacing(bound)
            relative = abs(x - answer.value) / abs(answer.value)
            return Finding(family, function, case, "b", x, answer.value, relative,
                           f"the argument is the library's quantile, {mpmath.nstr(ulps, 3)} ulp outside the support; the exact quantile is inside")
        return Finding(family, function, case, "?", x, answer.value, None, "argument inside the support: no rule")


def classify(family, function, case, rows):
    words = rows[case]
    _, _, _, raw, tokens = sweep.parse(words)
    p = exact(tokens[0])
    if function == "quantile":
        return judge_quantile(family, case, raw, tokens, p)
    if bounds_of(family, raw) is not None and function in ("pdf", "cdf"):
        return judge_outside(family, function, case, raw, tokens, p)
    return Finding(family, function, case, "?", None, None, None, "no rule for this function")


SCANNED = ("Beta", "JohnsonSB", "Kumaraswamy", "BetaGeneralised", "BetaSubjective", "Pert", "General", "Triangular", "Uniform",
           "DoubleTriangular", "Cumul", "Histogram", "Reciprocal", "Metalog")
"""The families with a bound on each side or on one, whose quantile can leave the support by rounding."""


def scan_support(task):  # task: (binary, family, in_double)
    """Every case of a family whose quantile is outside the support: the same defect as the anomalies above, wherever the sweep
    did not report it (the oracle has no complaint about an argument one unit past a bound that it can still evaluate)."""
    binary, family, in_double = task
    configure(in_double)
    mp.dps = sweep.DPS
    rows = sweep.collect(binary, family + ("Double" if in_double else ""), sweep.PER_REGION)
    outside = []
    total = 0
    for index in sorted(rows):
        words = rows[index]
        if words[1] in ("TRAPPED", "HUNG") or words[4] == "INIT_FAILED":
            continue
        _, _, _, raw, tokens = sweep.parse(words)
        if len(tokens) != 5 or tokens[4] in ("NOARG", "SKIP", "REFUSED", "INF", "-INF", "ERROR"):
            continue
        total += 1
        lo, hi = bounds_of(family, raw)
        x = exact(tokens[4])
        if lo is not None and x < lo:
            outside.append((index, "below min", abs(x - lo) / spacing(lo)))
        if hi is not None and x > hi:
            outside.append((index, "above max", abs(x - hi) / spacing(hi)))
    return family, total, outside


def triage_family(task):
    binary, family, in_double = task
    configure(in_double)
    mp.dps = sweep.DPS
    result = sweep.process_family(binary, family, in_double, sweep.PER_REGION, sweep.kind_of(family))
    rows = sweep.collect(binary, family + ("Double" if in_double else ""), sweep.PER_REGION)
    findings = []
    for (region, function), group in sorted(result["groups"].items()):
        for text in group["anomalies"]:
            case = int(text.rsplit("case ", 1)[1].split(":")[0].split(" ")[0])
            try:
                findings.append(classify(family, function, case, rows))
            except Exception as problem:  # noqa: BLE001 - an oracle failure is an unclassified anomaly, reported as one
                findings.append(Finding(family, function, case, "?", None, None, None, f"{type(problem).__name__}: {str(problem)[:80]}"))
    return findings


def report(in_double, binary):
    """Triage one sweep and print its table; returns the findings."""
    configure(in_double)
    families = FAMILIES if in_double else DECIMAL_FAMILIES
    scanned = SCANNED if in_double else tuple(f for f in SCANNED if f in DECIMAL_FAMILIES or f in ("JohnsonSB", "Kumaraswamy", "BetaSubjective", "Pert", "Reciprocal", "Metalog", "Uniform", "Triangular", "DoubleTriangular", "General", "Cumul", "Histogram"))
    findings = []
    with ProcessPoolExecutor(max_workers=len(families)) as pool:
        for batch in pool.map(triage_family, [(binary, family, in_double) for family in families]):
            findings += batch
    configure(in_double)
    print(f"\n=== {'Double' if in_double else 'RealDecimal128'}: the seeded family sweep, seed {sweep.SEED}, {sweep.PER_REGION} cases a region ===")
    print(f"{'family':16} {'function':9} {'case':>4} {'class':>5} {'library':>24} {'oracle':>24} {'rel.err':>9}  note")
    for f in findings:
        relative = "-" if f.relative is None else f"{float(f.relative):.2e}"
        print(f"{f.family:16} {f.function:9} {f.case:4d} {f.verdict:>5} {shown(f.library):>24} {shown(f.oracle):>24} {relative:>9}  {f.note}")
    print("\nQuantiles outside the support, over every case of the bounded families:")
    with ProcessPoolExecutor(max_workers=len(scanned)) as pool:
        for family, total, outside in pool.map(scan_support, [(binary, family, in_double) for family in scanned]):
            where = "; ".join(f"case {i} {side} by {float(ulps):.1f} ulp" for i, side, ulps in outside[:6])
            print(f"  {family:16} {len(outside):3d} of {total:3d}  {where}")
    counts = {}
    for f in findings:
        counts[f.verdict] = counts.get(f.verdict, 0) + 1
    print(f"\n{len(findings)} anomalies: " + ", ".join(f"class {k}: {v}" for k, v in sorted(counts.items())))
    return findings


def main():
    sweep.verify_outside_support()
    binary = decimal_sweep_tool.build_tool()
    findings = report(True, binary) + report(False, binary)
    return 1 if any(f.verdict == "?" for f in findings) else 0


if __name__ == "__main__":
    sys.exit(main())
