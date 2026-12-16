#!/usr/bin/env python3
"""Reference values for the small accuracy losses fixed in the distribution families (2026-12-10), from mpmath.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    .venv/bin/python generate_distribution_small_losses.py

Writes Tests/BusinessMathTests/Fixtures/distributionSmallLosses.json. This script draws **nothing**. Every parameter
set is a case of the seeded family sweep (seed 20261212, `decimal-sweep family-arguments <Name> 20261212 100`; the
case number is in `note`) copied as the numerals the sweep printed, or is chosen here, with the reason beside it.

A case has a `precision`. For `decimal` the oracle is evaluated at the exact numerals. For `double` it is evaluated at
the nearest `Double` to each real-valued numeral, so the expected value is the true value at the arguments the Swift
side really passes. The oracles are written from each family's definition, not from the Swift code under test:

* `General`: the piecewise-linear density through the knots (zero anchors at both bounds), normalised; the
  distribution function is quadratic in each segment and the quantile solves that quadratic, both in 70 digits.
* `T` and `StudentT`: `F(t) = 1 - I_x(nu/2, 1/2)/2` for `t > 0`, `x = nu/(nu + t^2)`; the quantile by bisection.
* `Levy`: `Q(p) = location + scale / Phi^-1(1 - p/2)^2`, `Phi^-1(1 - p/2) = sqrt(2) erfinv(1 - p)`.
* `NonCentralF`: the Poisson mixture `sum_j Pois(j; lambda/2) I_x(d1/2 + j, d2/2)`, `x = d1 f/(d1 f + d2)`.
* `Myerson`: `F(x) = Phi(z ln(1 + d)/ln b)`, `d = (x - mode)(b - 1)/(high - mode)`, `b = (high - mode)/(mode - low)`,
  `z = Phi^-1((1 + probability)/2)`; the density is its derivative.
"""

import json
import struct
from pathlib import Path

import mpmath
from mpmath import mp, mpf

mp.dps = 70

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "distributionSmallLosses.json"


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def numbers(text, make):
    return [make(part) for part in text.split(",")]


# MARK: General

def general_model(lower, upper, values, weights):
    knots, heights = list(values), list(weights)
    if knots[0] > lower:
        knots.insert(0, lower)
        heights.insert(0, mpf(0))
    if knots[-1] < upper:
        knots.append(upper)
        heights.append(mpf(0))
    area = sum((knots[i] - knots[i - 1]) * (heights[i] + heights[i - 1]) / 2 for i in range(1, len(knots)))
    heights = [h / area for h in heights]
    cumulative = [mpf(0)]
    for i in range(1, len(knots)):
        cumulative.append(cumulative[-1] + (knots[i] - knots[i - 1]) * (heights[i] + heights[i - 1]) / 2)
    return knots, heights, cumulative


def general_pdf(model, x):
    knots, heights, _ = model
    for i in range(1, len(knots)):
        if x <= knots[i]:
            t = (x - knots[i - 1]) / (knots[i] - knots[i - 1])
            return heights[i - 1] + t * (heights[i] - heights[i - 1])
    return heights[-1]


def general_quantile(model, p):
    knots, heights, cumulative = model
    for i in range(1, len(knots)):
        if p <= cumulative[i]:
            span = knots[i] - knots[i - 1]
            start, rise = heights[i - 1], heights[i] - heights[i - 1]
            target = (p - cumulative[i - 1]) / span
            # start*t + rise*t^2/2 = target, the root in [0, 1]
            t = (-start + mp.sqrt(start ** 2 + 2 * rise * target)) / rise if rise != 0 else target / start
            return knots[i - 1] + span * t
    return knots[-1]


# MARK: t

def t_upper_tail(nu, t):
    """P(T > t) for t >= 0. The hypergeometric form where t^2/nu is small (the beta function form is very slow
    at a degree of freedom of 1e5 and above), the incomplete beta function otherwise."""
    if t * t < nu:
        centre = t * mp.gamma((nu + 1) / 2) / (mp.sqrt(nu * mp.pi) * mp.gamma(nu / 2)) \
            * mpmath.hyp2f1(mpf(1) / 2, (nu + 1) / 2, mpf(3) / 2, -t * t / nu)
        return mpf(1) / 2 - centre
    return mpmath.betainc(nu / 2, mpf(1) / 2, 0, nu / (nu + t * t), regularized=True) / 2


def t_quantile(nu, p):
    if p == mpf(1) / 2:
        return mpf(0)
    upper = p > mpf(1) / 2
    tail = 1 - p if upper else p
    low, high = mpf(0), mpf(1)
    while t_upper_tail(nu, high) > tail:  # the smallest power of two beyond the root: cheap at large nu
        low, high = high, high * 2
    for _ in range(230):
        middle = (low + high) / 2
        if t_upper_tail(nu, middle) > tail:
            low = middle
        else:
            high = middle
    root = (low + high) / 2
    return root if upper else -root


# MARK: Levy

def levy_quantile(location, scale, p):
    z = mp.sqrt(2) * mpmath.erfinv(1 - p)
    return location + scale / (z * z)


# MARK: Non-central F

def noncentral_f_cdf(df1, df2, lam, f):
    x = df1 * f / (df1 * f + df2)
    half = lam / 2
    total = mpf(0)
    # Every term with a Poisson weight that matters, and the lower terms whose weights are tiny but whose beta values
    # are large: from 0 to fourteen standard deviations above the mean.
    for j in range(0, int(half + 14 * mp.sqrt(half)) + 60):
        weight = mp.exp(-half + j * mp.log(half) - mp.loggamma(j + 1))
        total += weight * mpmath.betainc(mpf(df1) / 2 + j, mpf(df2) / 2, 0, x, regularized=True)
    return total


def double_numeral(bits):
    """The shortest numeral that reads back as the `Double` with this bit pattern."""
    return repr(struct.unpack(">d", struct.pack(">Q", bits))[0])


# MARK: Myerson

def phi(z):
    return mpmath.ncdf(z)


def myerson_parts(low, mode, high, probability):
    b = (high - mode) / (mode - low)
    z = mp.sqrt(2) * mpmath.erfinv(probability)  # Phi^-1((1 + probability)/2)
    return b, z


def myerson_cdf(low, mode, high, probability, x):
    b, z = myerson_parts(low, mode, high, probability)
    d = (x - mode) * (b - 1) / (high - mode)
    return phi(z * mp.log(1 + d) / mp.log(b))


def myerson_pdf(low, mode, high, probability, x):
    b, z = myerson_parts(low, mode, high, probability)
    d = (x - mode) * (b - 1) / (high - mode)
    standard = z * mp.log(1 + d) / mp.log(b)
    slope = z / mp.log(b) / (1 + d) * (b - 1) / (high - mode)
    return mp.exp(-standard ** 2 / 2) / mp.sqrt(2 * mp.pi) * abs(slope)


# MARK: Pearson VI

def pearson6_cdf(a1, a2, beta, x):
    y = x / beta
    return mpmath.betainc(a1, a2, 0, y / (1 + y), regularized=True)


def pearson6_pdf(a1, a2, beta, x):
    y = x / beta
    return y ** (a1 - 1) * (1 + y) ** (-a1 - a2) / (mpmath.beta(a1, a2) * beta)


# MARK: Cases

GENERAL_PARAMETERS = {
    "sweep case 290 (quantile 9.4e-22)": (
        "-5.114769498943011108178862641392194", "1.654621722641156345241964317698686",
        "-4.500098185830369930912026701156759,-2.985783437187385721927855997953316,-0.528187769844374923658481732923525",
        "8.820261566462367639181643003958909,9.601956261410629509660541779148964,6.255647751201080537110290064952671"),
    "sweep case 208 (pdf 2.3e-22)": (
        "-7.723011427409083523025877131656904", "6.252839992242376150460085063430516",
        "-7.305421180134482706077670955134900,-2.878860763300124453309934695828560,-2.721474068011195979360981066578355",
        "2.697225159504419779450571728259816,3.633917729185448432095199087044755,3.135087998998448474048853454991180"),
}

# (note, probability for the quantile, argument for the pdf), all on the two parameter sets above.
GENERAL_QUANTILES = [("sweep case 290 (quantile 9.4e-22)", p) for p in
                     ("0.9999999999999999999999996", "0.999999999", "0.99999999999999", "0.75")]
GENERAL_PDFS = [("sweep case 208 (pdf 2.3e-22)", x) for x in
                ("6.252839992230115164300770234043589", "6.2528399922", "6.25")]


def add(cases, family, function, precision, note, parameters, argument, expected):
    cases.append({"family": family, "function": function, "precision": precision, "note": note,
                  "parameters": parameters, "argument": argument, "expected": forty(expected)})


def main():
    cases = []
    for precision, make in (("decimal", mpf), ("double", lambda text: mpf(float(text)))):
        for note, p in GENERAL_QUANTILES:
            lower, upper, values, weights = GENERAL_PARAMETERS[note]
            model = general_model(make(lower), make(upper), numbers(values, make), numbers(weights, make))
            if make(p) >= 1:
                continue
            add(cases, "General", "quantile", precision, note,
                {"lower": lower, "upper": upper, "values": values, "weights": weights}, p, general_quantile(model, make(p)))
        for note, x in GENERAL_PDFS:
            lower, upper, values, weights = GENERAL_PARAMETERS[note]
            model = general_model(make(lower), make(upper), numbers(values, make), numbers(weights, make))
            add(cases, "General", "pdf", precision, note,
                {"lower": lower, "upper": upper, "values": values, "weights": weights}, x, general_pdf(model, make(x)))

        # T and StudentT: sweep cases 420 and 498 (decimal, df 652176 and 305190), then df and p chosen here: the
        # same shapes of problem, a quantile within 1e-9 and 1e-3 of the median, and a tail.
        for note, df, p in (("sweep case 420 (quantile 9.2e-26)", "652176", "0.5042957902438919842022273406161300"),
                            ("sweep case 498", "305190", "0.1216035838333500870605219649951018"),
                            ("chosen: within 1e-9 of the median, df 1e5", "100000", "0.5000000010"),
                            ("chosen: central, df 1e6", "1000000", "0.4"),
                            ("chosen: lower tail, df 3", "3", "0.00001")):
            expected = t_quantile(make(df), make(p))
            for family in ("T", "StudentT"):
                add(cases, family, "quantile", precision, note, {"degreesOfFreedom": df}, p, expected)

        for note, location, scale, p in (
                ("sweep case 100", "3.69999427263919461554305931403525", "3.318472176941069025923045887946219", "9e-15"),
                ("sweep case 101", "-8.551750136634406298562998611056902", "3.029728692687071906534636062516256", "7e-9"),
                ("sweep case 102", "9.20212411753632006182422340578889", "3.634127643811590743786856930524445", "2e-13"),
                ("chosen: p below the Double epsilon", "0", "1", "1e-20"),
                ("chosen: p above one half", "0", "1", "0.999999999"),
                ("chosen: central", "0", "1", "0.3")):
            expected = levy_quantile(make(location), make(scale), make(p))
            add(cases, "Levy", "quantile", precision, note, {"location": location, "scale": scale}, p, expected)

    # Pearson VI at the shapes of sweep case 357, where the sweep's `Double` pdf and cdf show 0.39 and 1.6 digits: the
    # argument there is the smallest subnormal `Double` (`x = 4.94e-324`, the `Double` quantile of 6e-25 underflowing),
    # a number with one significant bit. At arguments with their bits, the same function is good to 13 digits.
    shape = {"beta": "0.6900884319474292534703962219020564", "alpha1": "0.07153451505885401613490460186452838",
             "alpha2": "0.1359887226870219819782503878610502"}
    for precision, make in (("decimal", mpf), ("double", lambda text: mpf(float(text)))):
        for x in ("1e-300", "1e-200", "0.5"):
            b, a1, a2 = (make(shape[k]) for k in ("beta", "alpha1", "alpha2"))
            add(cases, "Pearson6", "cdf", precision, "sweep case 357 shapes, argument with its bits", shape, x, pearson6_cdf(a1, a2, b, make(x)))
            add(cases, "Pearson6", "pdf", precision, "sweep case 357 shapes, argument with its bits", shape, x, pearson6_pdf(a1, a2, b, make(x)))
    smallest = "4.9406564584124654e-324"
    b, a1, a2 = (mpf(float(shape[k])) for k in ("beta", "alpha1", "alpha2"))
    add(cases, "Pearson6", "cdf", "double", "sweep case 357: the smallest subnormal (one significant bit)", shape, smallest,
        pearson6_cdf(a1, a2, b, mpf(float(smallest))))

    # Levy at the largest `Double` below one, `p = 1 - 2^-53`: the two failed `Double` cases of the sweep (332 and 493).
    # `1 - p/2` rounds to one half there, the normal quantile is zero and the quantile came out infinite; the true
    # value is `scale / z^2` for `z = 1.4e-16`, about 5e31 times the scale.
    largest_below_one = "0.99999999999999988897769753748434595763683319091796875"
    for location, scale in (("0", "1"), ("-8.551750136634406298562998611056902", "3.029728692687071906534636062516256")):
        add(cases, "Levy", "quantile", "double", "sweep cases 332, 493: p = 1 - 2^-53", {"location": location, "scale": scale},
            largest_below_one, levy_quantile(mpf(float(location)), mpf(float(scale)), mpf(float(largest_below_one))))

    # Non-central F and Myerson are swept in decimal only: the losses they show are the rounding of a 34-digit
    # argument, which a `Double` of the same shape does not show at this size.
    add(cases, "NonCentralF", "cdf", "decimal", "sweep case 300 (4.2e-24)",
        {"df1": "5", "df2": "1", "lambda": "0.00662673"}, "4.847399270173347900580765367106770e+21",
        noncentral_f_cdf(5, 1, mpf("0.00662673"), mpf("4.847399270173347900580765367106770e+21")))
    # The ten `Double` cases of the sweep for which `nonCentralFCDF` threw (cases 406, 409 and 421 here): a far lower tail
    # at a non-centrality above 6,500, where the sum is dominated by terms near j = 0.
    for df1, df2, lam, bits, note in ((5, 19, "6654.836523066052903791454681608160", 0x3ec098b0ff9e5713, "sweep case 406"),
                                      (2, 29, "6989.719153131759049997733183650116", 0x3c81da53ce630f3c, "sweep case 409"),
                                      (7, 8, "7376.665194013302482617599454480781", 0x3fc17759b3ddb56b, "sweep case 421")):
        numeral = double_numeral(bits)
        add(cases, "NonCentralF", "cdf", "double", note + " (threw: more terms than the cap)",
            {"df1": str(df1), "df2": str(df2), "lambda": lam}, numeral,
            noncentral_f_cdf(df1, df2, mpf(float(lam)), mpf(float(numeral))))
    add(cases, "NonCentralF", "cdf", "decimal", "chosen: x = 1 - 2e-12",
        {"df1": "4", "df2": "2", "lambda": "3"}, "2e12",
        noncentral_f_cdf(4, 2, mpf(3), mpf("2e12")))

    mye = {"low": "-4.149722955542298890313789052447800", "mode": "-2.938206020790789726782321716612373",
           "high": "3.659206499089570759784686188984751", "probability": "0.5280229215561883874686617580381923"}
    low, mode, high, probability = (mpf(mye[k]) for k in ("low", "mode", "high", "probability"))
    for x in ("-4.422244629705663527365425073131204", "-4.4", "-4.0"):
        add(cases, "Myerson", "cdf", "decimal", "sweep case 382 (3.8e-24)", mye, x, myerson_cdf(low, mode, high, probability, mpf(x)))
        add(cases, "Myerson", "pdf", "decimal", "sweep case 382 (2.8e-24)", mye, x, myerson_pdf(low, mode, high, probability, mpf(x)))

    document = {"reference": f"mpmath {mpmath.__version__} at {mp.dps} digits", "cases": cases}
    OUTPUT.write_text(json.dumps(document, indent=1) + "\n")
    print(f"wrote {len(cases)} cases to {OUTPUT}")


if __name__ == "__main__":
    main()
