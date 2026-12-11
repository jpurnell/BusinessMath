#!/usr/bin/env python3
"""Reference values for `DistributionPearson6.quantile` in the upper tail (2026-12-10), from mpmath.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 -m venv .venv && .venv/bin/pip install -r requirements-decimal.txt
    .venv/bin/python generate_pearson6_tails.py

Writes Tests/BusinessMathTests/Fixtures/pearson6Tails.json. This script draws **nothing**: the parameter sets are
the cases of the seeded family sweep (seed 20261212, `decimal-sweep family-arguments Pearson6 20261212 100`, case
numbers in `note`) that failed, copied as the exact numerals the sweep printed, plus a few chosen here by a rule
stated beside them.

Each case has a `precision`. For `decimal` the oracle is evaluated at the exact numerals. For `double` it is
evaluated at the nearest `Double` to each numeral (a `Double` cannot hold `0.9999999992` exactly, and a quantile
that far into the tail moves by a part in 1e7 when the probability moves by one ulp), so the expected value is the
true quantile of the argument the Swift side really passes.

The quantile of a beta prime is `beta * z / (1 - z)` for `z = I^-1(p; a1, a2)`. Written that way the oracle would
lose the answer exactly where the code under test did, so it is computed from the side with the small mass: for
`p >= 1/2`, `w = I^-1(1 - p; a2, a1)` (which is `1 - z`, held directly) and `x = beta * (1 - w) / w`; for `p < 1/2`,
`z = I^-1(p; a1, a2)` and `x = beta * z / (1 - z)` with `1 - z` formed from an `z` that is small or middling. The
root is found by bisection in `log` of the variate (the variate can be 1e-300 and smaller) to 1e-70, then checked:
`|I(root) - target| < 1e-45 * target`.
"""

import json
from pathlib import Path

import mpmath
from mpmath import mp, mpf

mp.dps = 120

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "pearson6Tails.json"

# (note, beta, alpha1, alpha2, p): the sweep's printed numerals.
SWEEP_CASES = [
    ("sweep case 301: infinity", "3.317141163301433190140868160101852", "0.1935780754665667793190669930609593",
     "0.05151083130548765222401481286829040", "0.9999999992"),
    ("sweep case 302: infinity", "1.255901002187578261613437999768938", "0.1997595593962780288630997731116638",
     "0.09145743812469003072783231477248400", "0.9999999998"),
    ("sweep case 303: infinity", "0.8742422698702630552962372130430086", "0.07318119830026883801151898857229790",
     "0.1849184740053866832090998631150661", "0.999999999999999999993"),
    ("sweep case 304: infinity", "1.022330713481919445348866511978110", "0.06616084926898694720863083651932710",
     "0.1645520776875655201324695894462619", "0.99997"),
    ("sweep case 350: infinity", "1.088655304314670099217654085614254", "0.1268651244210198372855526446540709",
     "0.05285529290288029890811057860367908", "0.9999999998"),
    ("sweep case 219: 1.9e-9 off", "4.727185121937204679054700088836757", "0.8977727163537364140963524057601752",
     "0.8909423739103552096392626638956416", "0.999999999999999999999993"),
    ("sweep case 218: upper tail", "0.5382165839619524941920901929212210", "1.968831730492506567711539232042256",
     "5.261771576339696258601909929662520", "0.999999999999999993"),
]

# Chosen here: the same shapes as case 301 away from the tail, so the lower branch is pinned too, and a median
# where `z` is above one half (small `alpha2`), which is the branch a fix must switch on `z`, not on `p`.
CHOSEN_CASES = [
    ("lower tail, shapes of case 301", "3.317141163301433190140868160101852", "0.1935780754665667793190669930609593",
     "0.05151083130548765222401481286829040", "0.001"),
    ("median, z above one half", "3.317141163301433190140868160101852", "0.1935780754665667793190669930609593",
     "0.05151083130548765222401481286829040", "0.4"),
    ("central shapes", "2", "3", "4", "0.75"),
]


def regularized_beta(x, a, b):
    return mpmath.betainc(a, b, 0, x, regularized=True)


def invert(p, a, b):
    """The x in (0, 1) with I_x(a, b) = p, by bisection on log x; checked against the target."""
    low, high = mpf(-20000), mpf(0)
    for _ in range(260):
        middle = (low + high) / 2
        if regularized_beta(mp.exp(middle), a, b) < p:
            low = middle
        else:
            high = middle
    root = mp.exp((low + high) / 2)
    residual = abs(regularized_beta(root, a, b) - p)
    assert residual < mpf(10) ** -45 * p, (p, a, b, residual)
    return root


def quantile(a1, a2, beta, p):
    if p >= mpf(1) / 2:
        w = invert(1 - p, a2, a1)
        return beta * (1 - w) / w
    z = invert(p, a1, a2)
    return beta * z / (1 - z)


# Upper-tail cdf cases (2026-12-10): (note, beta, alpha1, alpha2, [x]). Small shapes in [0.05, 0.3) and shapes near one,
# x from 1e3 up to 1e170. A case is kept only where the survival 1 - cdf is at least 1e-15, so that it is
# representable in `Double` and keeps digits in decimal; that rule drops (x, alpha2) pairs with x**-alpha2 < 1e-15
# (for alpha2 = 0.3 that is every x above 1e50), so the long arguments appear only with the smallest shapes.
CDF_CASES = [
    ("shapes of sweep case 301", "3.317141163301433190140868160101852", "0.1935780754665667793190669930609593",
     "0.05151083130548765222401481286829040", ["1e3", "1e10", "1e20", "1e40", "1e100", "1e170"]),
    ("shapes of sweep case 303", "0.8742422698702630552962372130430086", "0.07318119830026883801151898857229790",
     "0.1849184740053866832090998631150661", ["1e3", "1e10", "1e20", "1e40", "1e80"]),
    ("shapes of sweep case 304", "1.022330713481919445348866511978110", "0.06616084926898694720863083651932710",
     "0.1645520776875655201324695894462619", ["1e3", "1e12", "1e30", "1e60"]),
    ("shapes of sweep case 219 (near one)", "4.727185121937204679054700088836757", "0.8977727163537364140963524057601752",
     "0.8909423739103552096392626638956416", ["1e3", "1e8", "1e12", "1e16"]),
]


def cdf_and_survival(a1, a2, beta, x):
    """(cdf, survival) of the beta prime at x. The survival is the beta integral up to `w = 1/(1+y)` with the shapes
    swapped, held directly; `y` is formed at a precision that grows with the size of `x`, so `w` keeps 120 digits."""
    digits = 120 + max(0, int(mpmath.floor(mpmath.log10(x))))
    with mpmath.workdps(digits):
        y = x / beta
        w = 1 / (1 + y)
        survival = regularized_beta(w, a2, a1)
        cdf = 1 - survival
    return cdf, survival


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def as_double(text):
    return mpf(float(text))


def main():
    cases = []
    for note, beta, a1, a2, p in SWEEP_CASES + CHOSEN_CASES:
        for precision, make in (("decimal", mpf), ("double", as_double)):
            if make(p) >= 1:
                continue  # a `Double` cannot hold this probability below one; the decimal case carries it
            exact = quantile(make(a1), make(a2), make(beta), make(p))
            if precision == "double" and not exact < mpf("1e300"):
                continue
            cases.append({"note": note, "precision": precision, "beta": beta, "alpha1": a1, "alpha2": a2,
                          "p": p, "quantile": forty(exact)})
    cdf_cases = []
    for note, beta, a1, a2, xs in CDF_CASES:
        for precision, make in (("decimal", mpf), ("double", as_double)):
            for x in xs:
                cdf, survival = cdf_and_survival(make(a1), make(a2), make(beta), make(x))
                if survival < mpf("1e-15"):
                    continue
                cdf_cases.append({"note": note, "precision": precision, "beta": beta, "alpha1": a1, "alpha2": a2,
                                  "x": x, "cdf": forty(cdf), "survival": forty(survival)})
    document = {"reference": f"mpmath {mpmath.__version__} at {mp.dps} digits, bisection on log x, residual-checked",
                "cases": cases, "cdfCases": cdf_cases}
    OUTPUT.write_text(json.dumps(document, indent=1) + "\n")
    print(f"wrote {len(cases)} quantile cases and {len(cdf_cases)} cdf cases to {OUTPUT}")


if __name__ == "__main__":
    main()
