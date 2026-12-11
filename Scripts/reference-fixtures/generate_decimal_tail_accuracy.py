#!/usr/bin/env python3
"""Reference values for the distribution functions that lost digits to a difference near one (2026-12-10), from mpmath.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    .venv/bin/python generate_decimal_tail_accuracy.py

Writes Tests/BusinessMathTests/Fixtures/decimalTailAccuracy.json.

The seeded sweep of the families (`sweep_decimal_families.py`, seed 20261212) found functions that form `1 - (something
near 1)`, or a distance from an upper bound as `1 - (x - min)/width`, and so lose the digits that say how small the
answer is. Each case here is the sweep's own reproducing input (the parameters and arguments are copied from the worst
case in `project/plans/decimal_family_sweep_decimal.txt`), with the exact value from the oracle the sweep uses
(`sweep_decimal_families.build_oracle`, which is mpmath at 120 digits) and a quantile found by bisection on that
distribution function. Nothing is drawn.

Every case is written twice: for `RealDecimal128` (the numerals are the inputs) and for `Double`. A `Double` case rounds
the parameters to the nearest `Double`, and evaluates the oracle at the exact value of that `Double`; the argument is the
sweep's argument rounded the same way, except where that would land on a support bound (an argument within 1e-30 of a
bound is the bound itself in a `Double`), where it is a stated number of units in the last place from the bound.
Values are 40 significant digits.
"""

import decimal
import json
import math
import sys
from pathlib import Path

import mpmath
from mpmath import mp, mpf

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_decimal_distribution_families as gen  # noqa: E402
import sweep_decimal_families as sweep  # noqa: E402

mp.dps = 120

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "decimalTailAccuracy.json"

# (name, family, parameters, function, argument, bound) -- `bound` names the parameter a Double argument is placed beside.
CASES = [
    ("cauchy-lower-tail", "Cauchy", dict(location="358.568298884432316958211469245072", scale="30611.9"),
     "cdf", "-9.744070404869581658046985716109314e+28", None),
    ("burr12-lower-tail", "Burr12", dict(location="0.143088176074653420230748976460717",
                                          scale="4.384535942373754775127581729852395",
                                          shape1="4.912633061195156431126058276053465",
                                          shape2="4.955760531151622945764027586048796"),
     "cdf", "0.1431139694691365231288540462292975", None),
    ("reciprocal-beside-min", "Reciprocal", dict(min="9.642432294744326728545355513820778",
                                                max="9.651843029033460643846940652986957"),
     "cdf", "9.642432294744326728545355521345694", ("min", +4)),
    ("minextreme-lower-tail", "MinExtreme", dict(location="-0.8756958729305345060791278942992760", scale="1.69588e-8"),
     "cdf", "-0.8756962281565020329298258132463692", None),
    ("johnsonsb-beside-max", "JohnsonSB", dict(shape1="-1.467937718252403386011039904243949",
                                              shape2="0.07224475145479177960336805912600798",
                                              min="1.667469049002026002584707703397925",
                                              max="20.59566404066131250882262831563002"),
     "pdf", "20.59566404066131250882262831563000", ("max", -4)),
    ("johnsonsb-beside-max", "JohnsonSB", dict(shape1="-1.467937718252403386011039904243949",
                                              shape2="0.07224475145479177960336805912600798",
                                              min="1.667469049002026002584707703397925",
                                              max="20.59566404066131250882262831563002"),
     "cdf", "20.59566404066131250882262831563000", ("max", -4)),
    ("kumaraswamy-beside-max", "Kumaraswamy", dict(min="3.912524869876918865573553451501914",
                                                  max="18.35949216098767805035464742905684",
                                                  shape1="0.1921753073502919829583628846090335",
                                                  shape2="0.2125377954816403010962782682196594"),
     "pdf", "18.35949216098767805035464742905683", ("max", -4)),
    ("kumaraswamy-beside-max", "Kumaraswamy", dict(min="3.912524869876918865573553451501914",
                                                  max="18.35949216098767805035464742905684",
                                                  shape1="0.1921753073502919829583628846090335",
                                                  shape2="0.2125377954816403010962782682196594"),
     "cdf", "18.35949216098767805035464742905683", ("max", -4)),
    ("kumaraswamy-lower-tail-quantile", "Kumaraswamy", dict(min="-2.128560088405444548249780523119776",
                                                          max="8.792250581256810238962572685895384",
                                                          shape1="44.66815929419482577727017529984365",
                                                          shape2="81.83021454443726892410594579993725"),
     "quantile", "2e-24", None),
    ("f-upper-tail", "F", dict(df1="2", df2="1"), "cdf", "1.388888888888888888888888888888873e+34", None),
    ("hypsecant-upper-tail-quantile", "HypSecant", dict(loc="-9.602149939825008623346604008826918",
                                                       scale="1.899826789137346344997290232799051"),
     "quantile", "0.9999999999999999999999998", None),
    ("inversegaussian-upper-tail-quantile", "InverseGaussian", dict(mu="1.515687416993185219592471252371582",
                                                                    lambda_="0.8869914227644983241163243210067022"),
     "quantile", "0.9999999999999999999999999", None),
    ("betageneralised-beside-max", "BetaGeneralised", dict(min="-0.848288973175073622118349880017771",
                                                          max="15.74989790237777778939170440887559",
                                                          shape1="0.1314508566165484859317655890316670",
                                                          shape2="0.2331031891286094306286333451319658"),
     "pdf", "15.74989790237777778939170440886966", ("max", -4)),
    ("betageneralised-beside-max", "BetaGeneralised", dict(min="-0.848288973175073622118349880017771",
                                                          max="15.74989790237777778939170440887559",
                                                          shape1="0.1314508566165484859317655890316670",
                                                          shape2="0.2331031891286094306286333451319658"),
     "cdf", "15.74989790237777778939170440886966", ("max", -4)),
    ("pert-beside-max", "Pert", dict(min="-4.443640772218828523626027339411152",
                                     likely="6.420698752350540013929421629593588",
                                     max="15.06273875433164514042131750045816",
                                     lambda_="0.03621389758950680305676739068304467"),
     "pdf", "15.06273875433164514042129436628171", ("max", -4)),
    ("betasubjective-beside-max", "BetaSubjective", dict(min="0.220350668577773019439686617945563",
                                                        likely="4.586206880055169997499136783877856",
                                                        mean="2.882427118005556630515918161593443",
                                                        max="5.428712718028825481243716897993787"),
     "pdf", "5.428712718028825481243655293463835", ("max", -4)),
]


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def as_double(text):
    return float(text)


def exact_double_text(value):
    return repr(value)


def oracle_value(family, raw, function, argument, extra_dps=0):
    oracle = sweep.build_oracle(family, raw, False)
    x = mpf(argument)
    if function == "pdf":
        return oracle.pdf(x)
    if function == "cdf":
        return oracle.cdf(x)
    # A quantile: the oracle's closed form where it has one, else bisection on its distribution function.
    if oracle.quantile is not None:
        return oracle.quantile(x)
    return quantile_by_bisection(family, raw, oracle, x)


def quantile_by_bisection(family, raw, oracle, p):
    """The x with cdf(x) = p, on a logarithmic bracket, to 100 digits. Pearson6 is solved in its own survival variable."""
    if family == "Pearson6":
        beta, a1, a2 = (mpf(raw[k]) for k in ("beta", "alpha1", "alpha2"))
        old = mp.dps
        mp.dps = 600
        try:
            tail = 1 - mpf(p) if mpf(p) > mpf("0.5") else None
            if tail is not None:
                # I_c(a2, a1) = 1 - p with c = 1 / (1 + y): solved for log c.
                low, high = mpf(-3000), mpf(0)
                for _ in range(1300):
                    middle = (low + high) / 2
                    c = mpmath.exp(middle)
                    if mpmath.betainc(a2, a1, 0, c, regularized=True) > tail:
                        high = middle
                    else:
                        low = middle
                c = mpmath.exp((low + high) / 2)
                result = beta * (1 - c) / c
            else:
                raise ValueError("lower-tail Pearson6 quantile is not in this fixture")
            return +result
        finally:
            mp.dps = old
    low, high = mpf(0), mpf(1)
    p = mpf(p)
    # Bracket by doubling outward from the family's scale, then bisect.
    scalars = [mpf(v) for v in raw.values()]
    start = max([abs(v) for v in scalars] + [mpf(1)])
    low, high = -start, start
    while oracle.cdf(low) > p:
        low *= 2
    while oracle.cdf(high) < p:
        high *= 2
    for _ in range(400):
        middle = (low + high) / 2
        if oracle.cdf(middle) < p:
            low = middle
        else:
            high = middle
    return (low + high) / 2


def main():
    out = []
    for name, family, params, function, argument, bound in CASES:
        decimal_raw = {("lambda" if k == "lambda_" else k): v for k, v in params.items()}
        # The decimal case.
        value = oracle_value(family, decimal_raw, function, argument)
        out.append(dict(type="decimal", name=name, family=family, function=function, parameters=decimal_raw,
                        argument=argument, value=forty(value)))
        # The Double case: parameters and argument rounded to the nearest Double; the oracle sees their exact values.
        double_raw = {k: (v if k in ("df1", "df2") else exact_double_text(as_double(v))) for k, v in decimal_raw.items()}
        x = as_double(argument)
        if bound is not None:
            edge = as_double(decimal_raw[bound[0]])
            for _ in range(abs(bound[1])):
                edge = math.nextafter(edge, math.inf if bound[1] > 0 else -math.inf)
            x = edge
        if function == "quantile":
            # A probability within a Double's reach of one (or zero) is whatever Double the numeral rounds to.
            if x >= 1.0:
                x = math.nextafter(1.0, 0.0)
        argument_text = exact_double_text(x)
        try:
            exact_raw = {k: v if k in ("df1", "df2") else str(decimal.Decimal(float(v))) for k, v in double_raw.items()}
            exact = oracle_value(family, exact_raw, function, str(decimal.Decimal(x)))
        except Exception as error:  # an oracle that cannot be evaluated at this Double is reported, never skipped
            print("no Double oracle for", name, function, error, file=sys.stderr)
            continue
        out.append(dict(type="double", name=name, family=family, function=function, parameters=double_raw,
                        argument=argument_text, value=forty(exact)))
    document = {"reference": "mpmath " + mpmath.__version__ + " at 120 digits (sweep_decimal_families oracle)", "cases": out}
    OUTPUT.write_text(json.dumps(document, indent=1) + "\n")
    print("wrote", OUTPUT, len(out), "cases")


if __name__ == "__main__":
    main()
