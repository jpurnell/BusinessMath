#!/usr/bin/env python3
"""Reference values for the quantiles that go through the shared inverse incomplete gamma and beta (2026-12-16), from mpmath.

Run by hand; commit the output. CI never executes this, and the Swift tests need no Python.

    python3 generate_shared_inverse_tails.py        # mpmath 1.4.1

Writes Tests/BusinessMathTests/Fixtures/sharedInverseTails.json. This script draws **nothing**: the `Double` cases are
cases of the seeded family sweep (seed 20261212, `decimal-sweep family <Name>Double 20261212 100`, case number in
`note`) that failed, written as the sweep printed them (`d` and the 16 hex digits of the `Double`'s bit pattern, which
is exact), plus cases chosen here by a rule stated beside them. The decimal cases are numerals the sweep printed or
chosen ones.

Each case has a `precision`. For `double` the oracle is evaluated at the exact `Double` arguments; for `decimal` at the
exact numerals. The expected value is written as a numeral at 40 digits; the Swift side parses a `Double` from it, which
rounds correctly, so a true quantile below the smallest subnormal is the numeral `1.2e-331` and reads as 0, which is
what the correctly rounded answer is.

Oracles (each root is found by bisection on its own logarithm, so a root of 1e-700 is as accurate as one of 1, and is
checked afterwards against the target):

* chi-squared and gamma: `P(a, x) = p` for `x`, `a = df/2` and a scale of 2 (chi-squared) or the sweep's scale;
* Pearson V (the inverse gamma): `Q(alpha, beta/x) = p`, the *upper* regularised gamma, so `x = beta/u`;
* Student t: `P(T < t) = p`, solved through the two-sided tail `I_{nu/(nu+t^2)}(nu/2, 1/2) = 2 min(p, 1-p)`, evaluated
  at a precision that grows with the size of the answer so that `nu/(nu+t^2)` and its complement keep their digits.
"""

import json
import struct
from pathlib import Path

import mpmath
from mpmath import mp, mpf

mp.dps = 120

OUTPUT = Path(__file__).resolve().parents[2] / "Tests" / "BusinessMathTests" / "Fixtures" / "sharedInverseTails.json"


def exact(token):
    """The exact value of a sweep token as an mpmath number (the bits, not the shortest numeral that parses to them)."""
    assert token.startswith("d") and len(token) == 17, token
    return mpf(struct.unpack(">d", bytes.fromhex(token[1:]))[0])


def double(token):
    """The exact `Double` for a sweep token `d<16 hex digits>`, as a numeral that parses back to the same bits."""
    assert token.startswith("d") and len(token) == 17, token
    return repr(struct.unpack(">d", bytes.fromhex(token[1:]))[0])


# --- the sweep's failing `Double` cases, as printed ------------------------------------------------------------------

# (case, degreesOfFreedom, p): the eight `ChiSquared` quantiles that were NaN. True roots from 1e-321 to 1e-742.
CHI_SQUARED_SWEEP = [
    (301, "d3fae553d5cfc04f2", "d3df49da7e361ce4c"), (306, "d3fae3516769c0815", "d3d819799812dea11"),
    (312, "d3fb1992e913a0cb2", "d3d919799812dea11"), (320, "d3fb92bb1ae9d6c76", "d3b5b3369a815089b"),
    (343, "d3fc05d30fa3ad99a", "d3b5e392010175ee6"), (358, "d3fb0eb5920a2d7fd", "d3ad7361cb863de62"),
    (373, "d3fba6427976edf53", "d3b4e392010175ee6"), (392, "d3fafb5a49a8c3f59", "d3b5527fcd8105c07"),
]

# (case, scale, shape, p): the two `Gamma` quantiles that were NaN.
GAMMA_SWEEP = [
    (308, "d4001b6716385431b", "d3fa1eb75df685a47", "d3cfb05876e5b0120"),
    (364, "d400c9c87b8c8b488", "d3fa42206abdd16d6", "d3bac558e0f15e8f7"),
]

# (case, degreesOfFreedom, p): the five `StudentT` quantiles that were infinite where the answer is finite (1e161 to 1e235).
STUDENT_T_SWEEP = [
    (311, "d3fb8ce642d0aee45", "d3c914b37f4b51f71"), (322, "d3fbc818fe1df5855", "d3c1d83c94fb6d2ac"),
    (386, "d3fb1db6855557794", "d3fefffffffffffff"), (388, "d3fb4ae35cbf7def9", "d3be79ca10c924223"),
    (392, "d3fb0efed3847b9c5", "d3d30e374a4f8e0b4"),
]

# (case, beta, alpha, p): `Pearson5` quantiles that were NaN because `1 - p` rounded to one (12 of the 78), spread over the
# five regions of the sweep.
PEARSON5_SWEEP = [
    (100, "d3ff2c3497612607b", "d40128d227aa4d2ae", "d3b8a71fc0e147309"),
    (102, "d400b865d6205d93b", "d40119e449b0937d2", "d3b482db34012b251"),
    (107, "d400f8b5e49679027", "d40189acfbceb5a83", "d3c29d35025bff857"),
    (119, "d3ffedc71dbcbe04e", "d4000c38a14a4af16", "d3c814b37f4b51f71"),
    (142, "d4006ba12032d0000", "d400e972d3c3ceb88", "d3abef2d0f5da7dd9"),
    (181, "d3fe09b93b164ff29", "d4014b50b2f42c8f1", "d3c6024121797fb36"),
    (192, "d3fe210f8cb314958", "d401314530acc66ca", "d3b382db34012b251"),
    (303, "d40124f23ca3b5314", "d3fc7d6f3264d332b", "d3b76aad80c11872c"),
    (369, "d4012ff5ae782ffc9", "d3fccb7e807a197d3", "d3c309a213cd6d681"),
    (426, "d3fe15bf7ecdea1a6", "d405cbdef7bca1de6", "d3c6024121797fb36"),
    (458, "d4011e285b2dd9d27", "d405252e16058ee7e", "d3c814b37f4b51f71"),
    (498, "d40083fa268c906fb", "d40611844b8b1ea19", "d3acef2d0f5da7dd9"),
]

# --- cases chosen here, by a rule -------------------------------------------------------------------------------------

# Pearson V: a ladder of lower-tail probabilities from 1e-3 down, for two shapes and two scales. `1 - p` loses
# `epsilon/p` of the answer between 1e-16 and 1e-3, and is exactly 1 below 1.1e-16. The ladder stops at 1e-300 for
# `Double`; the decimal cases add 1e-33 and 1e-40, where a 34-digit `1 - p` is also one.
PEARSON5_SHAPES = [("0.5", "1"), ("2.5", "3.7"), ("7.3", "0.02")]  # (alpha, beta)
PEARSON5_LADDER = ["0.4", "1e-3", "1e-6", "1e-10", "1e-14", "1e-17", "1e-25", "1e-60", "1e-300"]
PEARSON5_LADDER_DECIMAL = ["0.4", "1e-3", "1e-6", "1e-10", "1e-20", "1e-30", "1e-33", "1e-40", "1e-300"]

# The upper end of Pearson V (p above one half) is the lower gamma's small root: a tiny shape makes it vanish.
PEARSON5_UPPER = [("0.001", "1", "0.9"), ("0.001", "1", "0.999999"), ("0.05", "2", "0.99"), ("3", "1", "0.9999999999")]

# Student t at small real degrees of freedom: the sweep's worst decimal case (case 317, nu = 0.06408, 24.96 digits) and
# a ladder of nu below one, over probabilities from the median out to 1e-12.
STUDENT_T_NU = ["0.064", "0.2", "0.5", "0.9"]
STUDENT_T_P = ["0.3", "0.45", "0.2", "0.6", "0.8", "1e-6", "1e-12", "0.999999"]
STUDENT_T_SWEEP_DECIMAL = [
    (317, "0.06407998792659772467111930944412760", "0.2620581784071421744905641083867908"),
    (319, "0.1393383818643210673914444974463075", "0.9999999999992"),
]

# Chi-squared and gamma with a tiny shape: roots from 1e-5 down to far below the smallest `Double`, at probabilities that
# are not tiny. `x ~ (p Gamma(a + 1))^(1/a)`, so `a = 0.01` and `p = 0.5` is already 1e-30.
GAMMA_TINY = [("0.01", "0.5"), ("0.01", "1e-3"), ("0.02", "1e-6"), ("0.05", "1e-20"), ("0.05", "0.9"), ("0.001", "0.2"),
              ("0.003", "1e-3"), ("0.0004", "0.5")]


def number(text):
    return mpf(text)


def solve_log(f, target, low, high, steps=240):
    """The `log x` in [low, high] where the increasing `f(exp(log x)) = target`, found by bisection."""
    low, high = mpf(low), mpf(high)
    for _ in range(steps):
        middle = (low + high) / 2
        if f(mp.exp(middle)) < target:
            low = middle
        else:
            high = middle
    return (low + high) / 2


def lower_gamma(a):
    return lambda x: mpmath.gammainc(a, 0, x, regularized=True)


def gamma_root_log(a, p):
    """`log x` for `P(a, x) = p`. A root of 1e-2000 is a range limit however far below; the bracket reaches 1e-6000."""
    log = solve_log(lower_gamma(a), p, -14000, 400)
    residual = abs(lower_gamma(a)(mp.exp(log)) - p)
    assert residual < mpf(10) ** -60 * p, (a, p, residual)
    return log


def upper_gamma_root_log(a, q):
    """`log u` for `Q(a, u) = q` (the upper regularised gamma); `Q` falls as `u` rises."""
    log = solve_log(lambda u: -mpmath.gammainc(a, u, mp.inf, regularized=True), -q, -14000, 400)
    residual = abs(mpmath.gammainc(a, mp.exp(log), mp.inf, regularized=True) - q)
    assert residual < mpf(10) ** -60 * q, (a, q, residual)
    return log


def student_t_magnitude(nu, tail):
    """`t > 0` with `P(T > t) = tail`, `0 < tail < 1/2`."""
    def two_sided(log_t):
        t = mp.exp(log_t)
        digits = 120 + max(0, int(mpmath.floor(2 * log_t / mp.log(10))))
        with mpmath.workdps(digits):
            x = nu / (nu + t * t)
            return mpmath.betainc(nu / 2, mpf(1) / 2, 0, x, regularized=True) / 2

    low, high = mpf(-1500), mpf(2500)
    for _ in range(240):
        middle = (low + high) / 2
        if two_sided(middle) > tail:  # the tail falls as t rises
            low = middle
        else:
            high = middle
    log_t = (low + high) / 2
    assert abs(two_sided(log_t) - tail) < mpf(10) ** -55 * tail, (nu, tail)
    return mp.exp(log_t)


def forty(value):
    return mpmath.nstr(value, 40, min_fixed=-20, max_fixed=40)


def numeral(token):
    return double(token) if token.startswith("d") and len(token) == 17 else token


def exact_double_arguments(text):
    """The oracle's argument for a `Double` case: the nearest `Double` to the numeral."""
    return mpf(float(text))


def gamma_task(task):
    """One gamma or chi-squared case: `task` is a dict holding the exact `shape`, `scale` and `p` (as strings of
    mpmath's own `repr`) and the record to complete."""
    mp.dps = 120
    record = task["record"]
    log_root = gamma_root_log(mpf(task["shape"]), mpf(task["p"]))
    record["quantile"] = forty(mp.exp(log_root + mp.log(mpf(task["scale"]))))
    return record


def pearson5_task(task):
    mp.dps = 120
    record = task["record"]
    log_u = upper_gamma_root_log(mpf(task["alpha"]), mpf(task["p"]))
    record["quantile"] = forty(mp.exp(mp.log(mpf(task["beta"])) - log_u))
    return record


def student_task(task):
    mp.dps = 120
    record = task["record"]
    nu, p = mpf(task["nu"]), mpf(task["p"])
    half = mpf(1) / 2
    tail = p if p < half else 1 - p
    magnitude = student_t_magnitude(nu, tail)
    record["quantile"] = forty(-magnitude if p < half else magnitude)
    return record


def text(value):
    """An mpmath number as a numeral that reads back to the same value at 120 digits."""
    return mpmath.nstr(value, 125, min_fixed=-400, max_fixed=400)


def main():
    from multiprocessing import Pool

    gamma_tasks, pearson_tasks, student_tasks = [], [], []
    for note, rows in (("ChiSquared sweep case", CHI_SQUARED_SWEEP), ("Gamma sweep case", GAMMA_SWEEP)):
        for row in rows:
            chi = note.startswith("Chi")
            if chi:
                _, df, p = row
                params, shape, scale = {"degreesOfFreedom": double(df)}, exact(df) / 2, mpf(2)
            else:
                _, scale_token, shape_token, p = row
                params = {"shape": double(shape_token), "scale": double(scale_token)}
                shape, scale = exact(shape_token), exact(scale_token)
            gamma_tasks.append({"shape": text(shape), "scale": text(scale), "p": text(exact(p)),
                                "record": {"note": f"{note} {row[0]}", "family": "chiSquared" if chi else "gamma",
                                           "precision": "double", **params, "p": double(p)}})
    # The tiny-shape rule: the same for both families and both precisions.
    for shape_text, p_text in GAMMA_TINY:
        for precision, make in (("decimal", number), ("double", exact_double_arguments)):
            shape, p = make(shape_text), make(p_text)
            for family, scale_text in (("gamma", "3"), ("chiSquared", "")):
                if family == "gamma":
                    scale = make(scale_text)
                    params = {"shape": shape_text, "scale": scale_text}
                else:
                    scale = mpf(2)
                    params = {"degreesOfFreedom": mpmath.nstr(2 * shape, 20, min_fixed=-30, max_fixed=30)}
                gamma_tasks.append({"shape": text(shape), "scale": text(scale), "p": text(p),
                                    "record": {"note": f"tiny shape {shape_text} at p = {p_text}", "family": family,
                                               "precision": precision, **params, "p": p_text}})

    for case, beta_token, alpha_token, p_token in PEARSON5_SWEEP:
        pearson_tasks.append({"alpha": text(exact(alpha_token)), "beta": text(exact(beta_token)), "p": text(exact(p_token)),
                              "record": {"note": f"Pearson5 sweep case {case}", "precision": "double",
                                         "alpha": double(alpha_token), "beta": double(beta_token), "p": double(p_token)}})
    for precision, make, ladder in (("decimal", number, PEARSON5_LADDER_DECIMAL), ("double", exact_double_arguments, PEARSON5_LADDER)):
        for alpha_text, beta_text in PEARSON5_SHAPES:
            for p_text in ladder:
                pearson_tasks.append({"alpha": text(make(alpha_text)), "beta": text(make(beta_text)), "p": text(make(p_text)),
                                      "record": {"note": f"Pearson5 ladder alpha {alpha_text} beta {beta_text}",
                                                 "precision": precision, "alpha": alpha_text, "beta": beta_text, "p": p_text}})
        for alpha_text, beta_text, p_text in PEARSON5_UPPER:
            pearson_tasks.append({"alpha": text(make(alpha_text)), "beta": text(make(beta_text)), "p": text(make(p_text)),
                                  "record": {"note": f"Pearson5 upper alpha {alpha_text}", "precision": precision,
                                             "alpha": alpha_text, "beta": beta_text, "p": p_text}})

    def student(note, precision, nu_text, p_text, nu_value, p_value):
        if p_value == mpf(1) / 2:
            return
        student_tasks.append({"nu": text(nu_value), "p": text(p_value),
                              "record": {"note": note, "precision": precision, "degreesOfFreedom": nu_text, "p": p_text}})

    for case, df_token, p_token in STUDENT_T_SWEEP:
        student(f"StudentT sweep case {case}", "double", double(df_token), double(p_token), exact(df_token), exact(p_token))
    for case, nu_text, p_text in STUDENT_T_SWEEP_DECIMAL:
        student(f"StudentT sweep case {case}", "decimal", nu_text, p_text, number(nu_text), number(p_text))
    for precision, make in (("decimal", number), ("double", exact_double_arguments)):
        for nu_text in STUDENT_T_NU:
            for p_text in STUDENT_T_P:
                student(f"StudentT nu {nu_text}", precision, nu_text, p_text, make(nu_text), make(p_text))

    with Pool() as pool:
        # The slowest cases first (a Student t answer of 1e200 needs a precision of 500 digits).
        student_cases = pool.map(student_task, student_tasks, chunksize=1)
        pearson5_cases = pool.map(pearson5_task, pearson_tasks, chunksize=1)
        gamma_cases = pool.map(gamma_task, gamma_tasks, chunksize=1)

    document = {"reference": f"mpmath {mpmath.__version__} at {mp.dps} digits, bisection on the logarithm of the root, residual-checked",
                "gamma": gamma_cases, "pearson5": pearson5_cases, "studentT": student_cases}
    OUTPUT.write_text(json.dumps(document, indent=1) + "\n")
    print(f"wrote {len(gamma_cases)} gamma, {len(pearson5_cases)} Pearson V and {len(student_cases)} Student t cases to {OUTPUT}")


if __name__ == "__main__":
    main()
