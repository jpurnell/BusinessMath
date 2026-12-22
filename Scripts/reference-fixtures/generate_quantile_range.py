#!/usr/bin/env python3
"""Reference quantiles whose true value lies outside the type's range, and the neighbours that lie inside (2026-12-20).

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    PYTHONPATH=<mpmath 1.4.1> python3 generate_quantile_range.py

Writes Tests/BusinessMathTests/Fixtures/quantileRange.json. This script draws **nothing**: every case is a fixed parameter set
and a fixed probability, so a second run writes the same bytes.

The quantile is the generalised inverse, the smallest representable `x` with `cdf(x) >= p`. Where the true root is above
`greatestFiniteMagnitude` (or below its negative) no representable `x` qualifies, and the answer is an infinity: `overflow`. Where the
true root is positive and rounds to zero, `cdf(0) = 0 < p`, so zero is not the answer and the smallest positive number is:
`underflow`. Every other case is `value`.

Each case is placed by the decade of its true root: a root within half a decade (a factor of 3.2) of a range limit is refused, so the
classification does not depend on how the library rounds the last digit of a boundary. The in-range neighbours sit tens of decades
inside the limit (the decimal small ones in the normal decades 1e-3000 and 1e-6000 and the subnormal decades 1e-6150 and 1e-6160: the incomplete gamma and beta inverses used to reach a normal root such as 1e-3000 by bisection from the mean and took minutes, which kept this fixture to the subnormal decades until 2026-12-20; the leading-term start removed that limit) (a `Double` root of 1e-285 against a least subnormal of 4.9e-324; a `RealDecimal128` root of 1e-6000 against
1e-6176), where the answer is a normal number that an implementation which saturated early would get wrong.

The roots are found at 50 digits by solving `log F(e^L) = log p` for `L` (or `F(x) = p` in the linear variable when the root is
of order one), with `F` computed by `mpmath.gammainc` and `mpmath.betainc`; the Burr XII and the metalog are closed forms. The
parameters and `p` are read the way the library reads them: `float(text)` for `Double` (so the oracle is for exactly that
binary `p`), the decimal string itself for `RealDecimal128`.
"""

import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "quantileRange.json"
mp.dps = 50
MARGIN = mpf("0.5")  # decades

LIMITS = {
    # (log10 of the least positive number, log10 of the greatest finite magnitude)
    "double": (mpf("-323.306"), mpf("308.2547")),
    "decimal": (mpf("-6176"), mpf("6144.99999")),
}


def read(precision, text):
    return mpf(float(text)) if precision == "double" else mpf(text)


def classify(precision, value):
    """`(kind, value)` for a true root `value` (an `mpf`); refuses a root too close to a limit to classify safely."""
    least, greatest = LIMITS[precision]
    if value == 0:
        raise ValueError("a zero root")
    magnitude = mpmath.log10(abs(value))
    if abs(magnitude - greatest) < MARGIN or abs(magnitude - least) < MARGIN:
        raise ValueError(f"{precision}: root 1e{mpmath.nstr(magnitude, 8)} is within half a decade of a range limit")
    if magnitude > greatest:
        return ("overflowPlus" if value > 0 else "overflowMinus"), None
    if magnitude < least:
        if value < 0:
            raise ValueError("a negative root below the range of subnormals is not a case here")
        return "underflow", None
    return "value", value


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def solve_log(log_cdf, log_target, start):
    """The `L` with `log_cdf(L) = log_target`, by secant from `start` (the leading-term estimate)."""
    return mpmath.findroot(lambda level: log_cdf(level) - log_target, (start, start + mpf(1) / 10), solver="secant", tol=mpf(10) ** -40, maxsteps=200)


def gamma_log_cdf(a):
    return lambda level: mpmath.log(mpmath.gammainc(a, 0, mpmath.exp(level), regularized=True))


def gamma_root_log(a, p):
    """`log` of the root of `P(a, y) = p`, for `p` below one half (series start, then the secant)."""
    start = (mpmath.log(p) + mpmath.loggamma(a + 1)) / a
    return solve_log(gamma_log_cdf(a), mpmath.log(p), start)


def gamma_root(a, p):
    """The root of `P(a, y) = p` for `p` of order one, by secant from the mean."""
    return mpmath.findroot(lambda y: mpmath.gammainc(a, 0, y, regularized=True) - p, (a, a * mpf("1.1")), solver="secant", tol=mpf(10) ** -40, maxsteps=200)


def beta_log_cdf(a, b):
    return lambda level: mpmath.log(mpmath.betainc(a, b, 0, mpmath.exp(level), regularized=True))


def beta_root_log(a, b, p):
    start = (mpmath.log(p) + mpmath.log(a) + mpmath.log(mpmath.beta(a, b))) / a
    return solve_log(beta_log_cdf(a, b), mpmath.log(p), start)


cases = []


def add(family, precision, parameters, p_text, truth):
    kind, value = classify(precision, truth)
    cases.append({"family": family, "precision": precision, "parameters": parameters, "p": p_text, "kind": kind,
                  "value": forty(value) if value is not None else None,
                  "log10": mpmath.nstr(mpmath.log10(abs(truth)), 12)})


def decade_cases(precision):
    """Specs per precision. `u` is the decade of an underflowing root, `v` of an in-range small one, `o`/`w` the large side."""
    if precision == "double":
        small_under, small_inside, big_over, big_inside = [330, 600, 1000], [150, 285], 1000, 285
    else:
        small_under, small_inside, big_over, big_inside = [6300, 9000, 20000], [3000, 6000, 6150, 6160], 20000, mpf("6144.2")
    p_small = "0.001"

    # Gamma, shape a, scale 1: root of P(a, y) = 1e-3 is about 10^(-3/a).
    for decade in small_under + small_inside:
        shape = f"{3 / decade:.6g}"
        a = read(precision, shape)
        add("Gamma", precision, {"shape": shape, "scale": "1"}, p_small, mpmath.exp(gamma_root_log(a, read(precision, p_small))))
        # ChiSquared with df = 2a: the same root, doubled.
        df = f"{6 / decade:.6g}"
        half = read(precision, df) / 2
        add("ChiSquared", precision, {"degreesOfFreedom": df}, p_small, 2 * mpmath.exp(gamma_root_log(half, read(precision, p_small))))
        # Beta(a, 1): F(x) = x^a, so the root is p^(1/a); computed from the incomplete beta all the same.
        alpha = f"{3 / decade:.6g}"
        add("Beta", precision, {"alpha": alpha, "beta": "1"}, p_small, mpmath.exp(beta_root_log(read(precision, alpha), mpf(1), read(precision, p_small))))
        # Pearson VI(a1, 1, 1): x = z/(1-z) with z the beta root; z is tiny, so x = z/(1-z).
        z = mpmath.exp(beta_root_log(read(precision, alpha), mpf(1), read(precision, p_small)))
        add("Pearson6", precision, {"alpha1": alpha, "alpha2": "1", "beta": "1"}, p_small, z / (1 - z))
        # Burr XII(0, 1, c, d = 1), p = 1e-3: root = (1/(1-p) - 1)^(1/c) = (p/(1-p))^(1/c).
        c = f"{3 / decade:.6g}"
        pp = read(precision, p_small)
        add("Burr12", precision, {"location": "0", "scale": "1", "shape1": c, "shape2": "1"}, p_small, (pp / (1 - pp)) ** (1 / read(precision, c)))

    # Erlang, stages 1 (an exponential): x = -scale * log(1 - p) at p = 1e-10, a root of 1e-10 times the scale. The scale itself is
    # representable (a subnormal or near-subnormal), the root of the second is not.
    for scale_text in (("1e-300", "1e-315") if precision == "double" else ("1e-6150", "1e-6170")):
        p_text = "1e-10"
        root = -read(precision, scale_text) * mpmath.log(1 - read(precision, p_text))
        add("Erlang", precision, {"stages": "1", "scale": scale_text}, p_text, root)

    # Large side. Pearson VI(1, a2, 1) at p = 0.999: w = I^-1 for the complement is (1 - p)^(1/a2), so x = (1 - w)/w ~ 10^(3/a2).
    for decade in [big_over, big_inside]:
        alpha2 = f"{3 / decade:.6g}"
        a2 = read(precision, alpha2)
        p_text = "0.999"
        complement = 1 - read(precision, p_text)
        # I_w(a2, 1) = w^a2 = 1 - p exactly, because a1 = 1.
        w = complement ** (1 / a2)
        add("Pearson6", precision, {"alpha1": "1", "alpha2": alpha2, "beta": "1"}, p_text, (1 - w) / w)
        # Burr XII(0, 1, c, d = 0.5) at p = 0.5: ((1-p)^(-1/d) - 1)^(1/c) = 3^(1/c).
        c = f"{(mpmath.log10(3) * 1) / decade:.6g}"
        pp = read(precision, "0.5")
        add("Burr12", precision, {"location": "0", "scale": "1", "shape1": c, "shape2": "0.5"}, "0.5", ((1 - pp) ** (-1 / read(precision, "0.5")) - 1) ** (1 / read(precision, c)))

    # Burr XII with a scale: scale * (p/(1-p)) for c = d = 1, a scale 1e3 under the limit and a p that carries it 1e10 past.
    burr_scale = "1e300" if precision == "double" else "1e6140"
    for p_text in ("0.99", "0.9999999999"):
        pp = read(precision, p_text)
        add("Burr12", precision, {"location": "0", "scale": burr_scale, "shape1": "1", "shape2": "1"}, p_text, read(precision, burr_scale) * pp / (1 - pp))

    # Gamma with a scale: shape 5 at p = 1 - 1e-12 has a unit-scale root of about 45, so a scale under the limit by 0.6 decades stays
    # inside and a scale at the limit goes over; and a unit-scale root of 1e-10 under a scale just above the least positive number.
    p_text = "0.999999999999"
    y = gamma_root(read(precision, "5"), read(precision, p_text))
    for text in (("1e306", "1e308") if precision == "double" else ("1e6142", "1e6144")):
        add("Gamma", precision, {"shape": "5", "scale": text}, p_text, y * read(precision, text))
    # A unit-scale root of p (shape 1) under a scale whose reciprocal is finite (the gamma stores a rate): 1e-10 gives a root inside
    # the range and 1e-30 one under it.
    small_scale = "1e-300" if precision == "double" else "1e-6140"
    for p_text in ("1e-10", "1e-30"):
        y = mpmath.exp(gamma_root_log(mpf(1), read(precision, p_text)))
        add("Gamma", precision, {"shape": "1", "scale": small_scale}, p_text, y * read(precision, small_scale))

    # Metalog, unbounded, a1 + a2 logit(p) + a3 (p - 1/2) logit(p), in range. (An unbounded metalog cannot overflow: the initialiser
    # refuses coefficients whose quantile is not finite out to the smallest normal probability, so only the bounded-below one below
    # reaches the end of the range, through exp(z).)
    for p_text in ("0.99999999999", "0.00000000001", "0.3"):
        pp = read(precision, p_text)
        logit = mpmath.log(pp / (1 - pp))
        coefficients = ["5", "1", "0"]
        value = sum(read(precision, c) * b for c, b in zip(coefficients, (1, logit, (pp - mpf(1) / 2) * logit)))
        add("Metalog", precision, {"coefficients": ",".join(coefficients), "boundedness": "unbounded"}, p_text, value)
    # Metalog bounded below at zero: M = exp(a1 + a2 logit(p)); a1 = -z puts the root at e^-z.
    for z, decade in ((800, "under"), (700, "inside"), (-800, "over")) if precision == "double" else ((15000, "under"), (13000, "inside"), (-15000, "over")):
        coefficients = [str(-z), "1"]
        pp = read(precision, "0.5")
        value = mpmath.exp(read(precision, coefficients[0]) + read(precision, coefficients[1]) * mpmath.log(pp / (1 - pp)))
        add("Metalog", precision, {"coefficients": ",".join(coefficients), "boundedness": "boundedBelow0"}, "0.5", value)


def edge_cases(precision):
    """F, Pearson V and Dagum (added 2026-12-21): the three families that answered a bare number where the type cannot hold the root."""
    if precision == "double":
        small_under, small_inside, big_over, big_inside = [330, 600, 1000], [150, 285], 1000, 285
    else:
        small_under, small_inside, big_over, big_inside = [6300, 9000, 20000], [3000, 6000, 6150, 6160], 20000, mpf("6144.2")

    # F(d1, d2): d1 d2-independent small-p behaviour is root ~ p^(2/d1), so only d1 = 1 reaches the range of a Double (root ~ p^2).
    # The root is d2 z / (d1 (1 - z)) with z the beta(d1/2, d2/2) root. The upper tail cannot overflow: with p < 1 representable,
    # 1 - p is at least 1e-16 (Double) or 1e-34 (RealDecimal128), and the root grows only like (1 - p)^(-2/d2) with d2 >= 1.
    f_small = [("1e-200", "1e-250", "1e-300")] if precision == "double" else [("1e-4000", "1e-4500", "1e-5000")]
    for d1, d2 in ((1, 1), (1, 2), (1, 7)):
        for p_text in (f_small[0][0], f_small[0][1], f_small[0][2]):
            a, b = mpf(d1) / 2, mpf(d2) / 2
            z = mpmath.exp(beta_root_log(a, b, read(precision, p_text)))
            add("F", precision, {"df1": str(d1), "df2": str(d2)}, p_text, mpf(d2) * z / (d1 * (1 - z)))
    # In range: F(1, 1) = tan^2(pi p / 2) at p well inside, and a mid-range root, so a saturating implementation is caught too.
    inside = ["1e-100", "1e-140"] if precision == "double" else ["1e-1500", "1e-3000"]
    for p_text in inside:
        z = mpmath.exp(beta_root_log(mpf(1) / 2, mpf(1) / 2, read(precision, p_text)))
        add("F", precision, {"df1": "1", "df2": "1"}, p_text, z / (1 - z))

    # Pearson V (alpha, beta): x = beta / y, y the root of P(alpha, y) = 1 - p.
    for decade in [d for d in (330, 600, 1000)] if precision == "double" else [6300, 9000, 20000]:
        shape = f"{3 / decade:.6g}"
        complement = 1 - read(precision, "0.999")
        y = mpmath.exp(gamma_root_log(read(precision, shape), complement))
        add("Pearson5", precision, {"alpha": shape, "beta": "1"}, "0.999", 1 / y)
    for decade in [150, 285] if precision == "double" else [3000, 6000, 6150, 6160]:
        shape = f"{3 / decade:.6g}"
        complement = 1 - read(precision, "0.999")
        y = mpmath.exp(gamma_root_log(read(precision, shape), complement))
        add("Pearson5", precision, {"alpha": shape, "beta": "1"}, "0.999", 1 / y)
    # Overflow and in-range through the scale: alpha = 1 gives y = -log(1 - ... ) so P(1, y) = 1 - e^-y = 1 - p, y ~ 1 - p.
    big_scale = ("1e300", "1e297") if precision == "double" else ("1e6140", "1e6130")
    for text in big_scale:
        y = mpmath.exp(gamma_root_log(mpf(1), 1 - read(precision, "0.9999999999")))
        add("Pearson5", precision, {"alpha": "1", "beta": text}, "0.9999999999", read(precision, text) / y)
    # Underflow and in-range through a tiny scale: alpha = 1, y = -log p.
    tiny_scale = ("1e-322", "1e-300") if precision == "double" else ("1e-6175", "1e-6140")
    for text, p_text in zip(tiny_scale, ("1e-300", "1e-10")):
        y = -mpmath.log(read(precision, p_text))
        add("Pearson5", precision, {"alpha": "1", "beta": text}, p_text, read(precision, text) / y)

    # Dagum (loc, scale, c, d): root = scale (p^(-1/d) - 1)^(-1/c).
    p_small = "0.001"
    for decade in [330, 600, 1000, 150, 285] if precision == "double" else [6300, 9000, 20000, 3000, 6000, 6150, 6160]:
        pp = read(precision, p_small)
        c1, d1_ = "1", f"{3 / decade:.6g}"
        add("Dagum", precision, {"location": "0", "scale": "1", "shape1": c1, "shape2": d1_}, p_small, (pp ** (-1 / read(precision, d1_)) - 1) ** (-1 / read(precision, c1)))
        c2, d2_ = f"{3 / decade:.6g}", "1"
        add("Dagum", precision, {"location": "0", "scale": "1", "shape1": c2, "shape2": d2_}, p_small, (pp ** (-1 / read(precision, d2_)) - 1) ** (-1 / read(precision, c2)))
    for decade in (big_over, big_inside):
        pp = read(precision, "0.75")
        c = f"{(mpmath.log10(3) * 1) / decade:.6g}"
        add("Dagum", precision, {"location": "0", "scale": "1", "shape1": c, "shape2": "1"}, "0.75", (pp ** (-1) - 1) ** (-1 / read(precision, c)))
    dagum_scale = "1e300" if precision == "double" else "1e6140"
    for p_text in ("0.01", "0.0000000001"):  # scale * (1/p - 1)^-1 = scale * p / (1 - p) at c = d = 1: small, in range
        pp = read(precision, p_text)
        add("Dagum", precision, {"location": "0", "scale": dagum_scale, "shape1": "1", "shape2": "1"}, p_text, read(precision, dagum_scale) * pp / (1 - pp))
    for p_text in ("0.99", "0.9999999999"):
        pp = read(precision, p_text)
        add("Dagum", precision, {"location": "0", "scale": dagum_scale, "shape1": "1", "shape2": "1"}, p_text, read(precision, dagum_scale) * pp / (1 - pp))


def main():
    for precision in ("double", "decimal"):
        decade_cases(precision)
        edge_cases(precision)
    document = {"reference": f"mpmath {mpmath.__version__}, roots at {mp.dps} digits", "cases": cases}
    OUTPUT.write_text(json.dumps(document, indent=1, sort_keys=True) + "\n")
    print(f"wrote {len(cases)} cases to {OUTPUT}")
    counts = {}
    for case in cases:
        key = (case["precision"], case["kind"])
        counts[key] = counts.get(key, 0) + 1
    for key in sorted(counts):
        print(key, counts[key])


if __name__ == "__main__":
    main()
