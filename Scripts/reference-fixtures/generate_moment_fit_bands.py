#!/usr/bin/env python3
"""Reference values for `DistributionMomentFit` where its shape solve used to fail: moments near the normal and near the
lognormal line, and a bounded member near the impossible-moments boundary (2026-12-12).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    ../../.venv/bin/python generate_moment_fit_bands.py

Writes Tests/BusinessMathTests/Fixtures/momentFitBands.json: for each moment set, the pdf and cdf at the 12-digit numeral
nearest the quantile of each probability, and the quantile of each probability, to 40 significant digits.

Draws nothing. Written from the Johnson (1949) definitions and independent of the Swift code: the shape `(gamma, log delta)`
is found by `mpmath.findroot` at 60 digits and **the script checks that the member found has the requested skewness and
kurtosis to 1e-45 before it writes a value**, so a fixture is self-certifying whichever start found it. The start is the
lognormal member's shape (`delta = 1/sqrt(ln w)` with `w` the root of `(w + 2)^2 (w - 1) = skewness^2`) displaced along `gamma`:
near the lognormal line a Johnson SU or SB member is that lognormal with `gamma = -+ m delta` for an `m` that grows as the
moments approach the line, and a symmetric one near the normal has a large `delta` and `gamma = 0`. The bounded member's raw
moments are `mpmath.quad` of the logistic powers against the normal density.
"""

import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

mp.dps = 60

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "momentFitBands.json"
# No tail probabilities: a 12-digit argument near the edge of a narrow bounded member's support is the support's edge to `Double`
# (`(x - location) / scale` of a number within 1e-6 of `location` loses 1e-10 of the answer to the subtraction), which measures the
# argument and not the fit; the existing fixture has the tails.
PROBABILITIES = ["0.02", "0.1", "0.3", "0.5", "0.75", "0.95"]
# Added for a negative skewness only: the mirrored fit reads the opposite end of the scale, and `1 - p` is 1 in `Double` for
# p = 1e-20 and in `RealDecimal128` for p = 1e-40 (the sweep: 23 quantiles infinite or wrong by a factor of three).
TAIL_PROBABILITIES = ["1e-20", "1e-40"]

# (label, mean, standard deviation, skewness, kurtosis); the first is the sweep's failing set, seed 20261212, cases 340 to 349.
# The others are chosen by the rule in the label, with the line's kurtosis computed here.
def line_of(beta1):
    if beta1 == 0:
        return mpf(3)
    w = mpmath.findroot(lambda t: (t + 2) ** 2 * (t - 1) - beta1, mpf("1.0000001") + beta1 / 9)
    return w ** 4 + 2 * w ** 3 + 3 * w ** 2 - 3


def cases():
    skew = mpf("0.03301144851092196690306407959846821")
    yield ("sweep case 340: above the lognormal line by 3e-5", "13.92781216360058120612506398598256",
           "6.814178614753476426630769425370137", "0.03301144851092196690306407959846821",
           "3.001969694599281223460762451914977")
    yield ("symmetric, kurtosis 3.002", "5", "2", "0", "3.002")
    yield ("symmetric, kurtosis 2.998", "5", "2", "0", "2.998")
    yield ("skewness 0.03, 1e-3 below the line", "-3", "1.5", "0.03", mpmath.nstr(line_of(mpf("0.03") ** 2) - mpf("1e-3"), 30))
    yield ("skewness -0.04, 1e-3 above 3", "10", "4", "-0.04", "3.004")
    yield ("skewness 0.5, 1e-6 above the line", "0", "1", "0.5", mpmath.nstr(line_of(mpf("0.5") ** 2) + mpf("1e-6"), 30))
    yield ("symmetric bounded near the boundary, kurtosis 1.5", "10", "1", "0", "1.5")
    yield ("skewness 1, bounded near the boundary, kurtosis 3.0", "2", "3", "1", "3.0")


# The fallback for moments far from both the normal and the lognormal line.
GRID = [(mpf(g), mpf(d)) for g in ("0", "0.5", "-0.5", "1.5", "-1.5", "3", "-3") for d in ("1", "2", "0.5", "4", "0.25")]


def shape_start(skewness, kurtosis, family):
    """Starts in `(gamma, delta)`, the likeliest first. Symmetric: `delta` from the first term of the expansion about the normal
    (`kurtosis - 3` is `4/delta^2` for SU and `-2/delta^2` for SB). Skewed: the lognormal member's `delta` with `gamma = -+ m delta`,
    for a ladder of `m` (the solution is at m = 2 for the unbounded member 3e-5 above the line and near 6 for the bounded one 2e-5 below it)."""
    beta1 = skewness ** 2
    if beta1 == 0:
        excess = abs(kurtosis - 3)
        guess = 2 / mpmath.sqrt(excess) if family == "unbounded" else mpmath.sqrt(2 / excess)
        return [(mpf(0), guess * mpf(f)) for f in ("1", "0.5", "2", "0.25", "4")]
    w = mpmath.findroot(lambda t: (t + 2) ** 2 * (t - 1) - beta1, mpf("1.0000001") + beta1 / 9)
    delta = 1 / mpmath.sqrt(mpmath.log(w))
    sign = -1 if family == "unbounded" else 1
    ladder = [mpf(m) for m in ("2", "1", "3", "4", "5", "6", "7", "8", "10", "12", "16", "20")]
    return [(sign * m * delta, delta) for m in ladder] + GRID


def moments(family, gamma, delta):
    """The member's mean, variance, skewness and kurtosis. The unbounded member's raw moments are closed-form sums of
    exponentials; the bounded member's central moments are `mpmath.quad` of `(W - mean)^k` against the normal density, in two
    passes (the mean first), because near the lognormal line `W` varies by about 1e-2 of itself and the raw route
    `m4 - 4 m1 m3 + ...` loses most of the digits a 30-digit solve has."""
    if family == "unbounded":
        e = lambda t: mpmath.exp(-t * gamma / delta + t * t / (2 * delta * delta))
        raw = [sum((-1) ** j * mpmath.binomial(k, j) * e(k - 2 * j) for j in range(k + 1)) / 2 ** k for k in range(1, 5)]
        m1, m2, m3, m4 = raw
        variance = m2 - m1 ** 2
        third = m3 - 3 * m1 * m2 + 2 * m1 ** 3
        fourth = m4 - 4 * m1 * m3 + 6 * m1 ** 2 * m2 - 3 * m1 ** 4
        return m1, variance, third / variance ** mpf("1.5"), fourth / variance ** 2
    reach = mpmath.sqrt(2 * mp.dps * mpmath.log(10)) + 2
    nodes = mpmath.linspace(-reach, reach, 7)
    logistic = lambda z: 1 / (1 + mpmath.exp(-(z - gamma) / delta))
    m1 = mpmath.quad(lambda z: logistic(z) * mpmath.npdf(z), nodes)
    second, third, fourth = (mpmath.quad(lambda z, k=k: (logistic(z) - m1) ** k * mpmath.npdf(z), nodes) for k in (2, 3, 4))
    return m1, second, third / second ** mpf("1.5"), fourth / second ** 2


def solve(skewness, kurtosis):
    """The family and `(gamma, delta)`. A start is tried at 30 digits (20 left the residual at the noise floor, 1.6e-14 against a tolerance of 1e-14, for the sweep's double-precision moments), and the
    root it reaches is polished at 60 (Newton from an accurate start doubles the digits each step); the result is accepted only
    if it reproduces the moments to three quarters of the working digits (1e-45 at the 60 this script runs at)."""
    certified = mpf(10) ** -(3 * mp.dps // 4)
    target = abs(skewness)
    line = line_of(target ** 2)
    family = "unbounded" if kurtosis > line else "bounded"

    def residual(g, ld):
        return tuple(a - b for a, b in zip(moments(family, g, mpmath.exp(ld))[2:], (target, kurtosis)))

    for gamma0, delta0 in shape_start(target, kurtosis, family):
        try:
            with mp.workdps(30):
                rough = mpmath.findroot(residual, (gamma0, mpmath.log(delta0)), tol=mpf(10) ** -14, maxsteps=25)
            root = mpmath.findroot(residual, (rough[0], rough[1]), tol=mpf(10) ** -(5 * mp.dps // 6), maxsteps=10)
        except (ValueError, ZeroDivisionError, OverflowError):
            continue
        gamma, delta = root[0], mpmath.exp(root[1])
        _, _, skew, kurt = moments(family, gamma, delta)
        if abs(skew - target) < certified and abs(kurt - kurtosis) < certified:
            return family, gamma, delta
    raise AssertionError("no start reached the requested moments to the working precision")


def build(mean, sd, skewness, kurtosis):
    mirrored = skewness < 0
    family, gamma, delta = solve(skewness, kurtosis)
    m1, variance, _, _ = moments(family, gamma, delta)
    spread = sd / mpmath.sqrt(variance)
    location = mean - spread * (-m1 if mirrored else m1)
    transform = (lambda z: mpmath.sinh((z - gamma) / delta)) if family == "unbounded" else (lambda z: 1 / (1 + mpmath.exp(-(z - gamma) / delta)))
    inverse = (lambda w: gamma + delta * mpmath.asinh(w)) if family == "unbounded" else (lambda w: gamma + delta * mpmath.log(w / (1 - w)))

    def quantile(p):
        z = mpmath.sqrt(2) * mpmath.erfinv(2 * (1 - p if mirrored else p) - 1)
        w = transform(z)
        return location + spread * (-w if mirrored else w)

    def inside(w):
        # A numeral that rounds onto (or past) the edge of a bounded member's support has no finite density: refused, not answered.
        if family == "bounded" and not (0 < w < 1):
            raise ValueError("the argument is not inside the support")

    def cdf(x):
        w = (x - location) / spread
        v = -w if mirrored else w
        inside(v)
        probability = mpmath.ncdf(inverse(v))
        return 1 - probability if mirrored else probability

    def pdf(x):
        w = (x - location) / spread
        w = -w if mirrored else w
        inside(w)
        z = inverse(w)
        slope = delta / mpmath.sqrt(1 + w * w) if family == "unbounded" else delta / (w * (1 - w))
        return mpmath.npdf(z) * slope / spread

    return family, pdf, cdf, quantile


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def main():
    out = []
    for label, mean, sd, skew, kurt in cases():
        parameters = {"mean": mean, "standardDeviation": sd, "skewness": skew, "kurtosis": kurt}
        family, pdf, cdf, quantile = build(mpf(mean), mpf(sd), mpf(skew), mpf(kurt))
        for text in PROBABILITIES + (TAIL_PROBABILITIES if mpf(skew) < 0 else []):
            p = mpf(text)
            x = quantile(p)
            argument = mpmath.nstr(x, 12, min_fixed=-20, max_fixed=20)
            exact = mpf(argument)
            # The density's closed form is checked against the derivative of the distribution function before it is written.
            assert abs(pdf(exact) - mpmath.diff(cdf, exact)) < mpf(10) ** -25 * abs(pdf(exact)), label
            out.append({"label": label, "family": "MomentFit", "member": family, "parameters": parameters,
                        "function": "pdf", "argument": argument, "value": forty(pdf(exact))})
            out.append({"label": label, "family": "MomentFit", "member": family, "parameters": parameters,
                        "function": "cdf", "argument": argument, "value": forty(cdf(exact))})
            out.append({"label": label, "family": "MomentFit", "member": family, "parameters": parameters,
                        "function": "quantile", "argument": text, "value": forty(x)})
        print(f"{label}: {family}", flush=True)
    document = {"reference": "mpmath %s at 60 digits; the shape is verified to reproduce the moments to 1e-45; "
                             "arguments chosen in generate_moment_fit_bands.py, none drawn" % mpmath.__version__,
                "cases": out}
    OUTPUT.write_text(json.dumps(document, indent=1, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
