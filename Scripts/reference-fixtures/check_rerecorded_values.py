#!/usr/bin/env python3
"""Every value behind a recording that is about to change, against the exact one (2026-12-25).

Run by hand before a fold of `HoistedConstantBitIdentityTests` or a row of `DoubleSamplingPinTests` is recorded again.

    RERECORD_DUMP_DIR=<new> swift test --filter ReRecordDumpTests      # on the tree to be recorded
    RERECORD_DUMP_DIR=<old> swift test --filter ReRecordDumpTests      # on the tree the recording was made on
    python3 check_rerecorded_values.py <new> [<old>] [--only hoisted_double|hoisted_decimal|pinned_rows] [--jobs N]

A fold is a hash and a pin is a digest: neither says how far a value moved or towards what. This reads the values themselves
(`ReRecordDumpTests` writes them and checks they hash to what the recording tests hash) and reports, for every key, how many
values changed and the worst distance from the exact value, in units in the last place, before and after. It draws nothing.

Exact values, mpmath at 50 digits:

- a forward incomplete gamma or beta: `gammainc`, `betainc`;
- an inverse, or a quantile, or a draw: one Newton step at 50 digits from the value itself on the exact distribution function,
  which from a value right to 1e-15 is right to 1e-29;
- a draw: a row that draws by inverse transform has its uniforms in `pinned_uniforms.tsv`, and `ReRecordDumpTests` writes them
  only after finding that the row's own quantile of each uniform is the draw, bit for bit. The exact draw is the exact
  quantile of that uniform. A row that draws another way has no uniforms; a changed draw of such a row is reported as
  unchecked, and nothing is claimed for it. (The first version of this script took one uniform stream for every row.
  `DistributionStudentT` maps the generator's bits to its uniform differently, by about one unit in the last place, and the
  script reported its draw nearest the median as 10,741 units from exact when it is within one: the quantile was right and
  the uniform was not the one it had been given.)

The script exits 1 if any checked value is further from the exact one than its bound, or if a changed value could not be checked.
"""

import argparse
import sys
from multiprocessing import Pool
from pathlib import Path

from mpmath import mp, mpf, floor, log, log10, gammainc, betainc, gamma, beta as beta_function, exp, sqrt, pi

mp.dps = 50

# The bounds, in units in the last place of the exact value. Stated here, with where each comes from, before anything is measured
# against them.
#
# - forward: `CentralIncompleteTests` holds the three functions to 1e-15, 2e-15 and 1e-15 relative in `Double` (4.5 units at the
#   least) on its own fixture, measured at 1.0, 1.0 and 1.9; 4 units is under every one of those ceilings.
# - inverse, quantile, draw: the solvers stop on a step under 4 units in the last place of the root (`relativeTolerance` in
#   `inverseRegularizedLowerIncompleteGamma.swift` and `inverseRegularizedIncompleteBeta.swift`), and the forward function's
#   4 units of a probability is `4 P / (x P')` units of the root, which is not bounded where the distribution is flat. So an
#   inverse is held to 4 units plus the forward bound carried through the slope: `4 + 4 |P / (x P')|`, computed per value.
FORWARD_BOUND = 4


def double_from_hex(text):
    import struct
    return struct.unpack(">d", struct.pack(">Q", int(text, 16)))[0]


def binary_units(got, exact):
    if exact == 0:
        return mpf(0) if got == 0 else mpf("inf")
    spacing = max(mpf(2) ** (int(floor(log(abs(exact), 2))) - 52), mpf(2) ** -1074)
    return abs(mpf(got) - exact) / spacing


def decimal_units(got, exact):
    if exact == 0:
        return mpf(0) if got == 0 else mpf("inf")
    spacing = mpf(10) ** (int(floor(log10(abs(exact)))) - 33)
    return abs(got - exact) / spacing


def lower(a, x):
    return gammainc(a, 0, x, regularized=True)


def upper(a, x):
    return gammainc(a, x, mp.inf, regularized=True)


def gamma_density(a, x):
    return exp((a - 1) * log(x) - x) / gamma(a) if a < 100 else exp((a - 1) * log(x) - x - mp.loggamma(a))


def incomplete_beta(a, b, x):
    return betainc(a, b, 0, x, regularized=True)


def beta_density(a, b, x):
    return exp((a - 1) * log(x) + (b - 1) * log(1 - x) - (mp.loggamma(a) + mp.loggamma(b) - mp.loggamma(a + b)))


def root_and_slope(function, density, value, target):
    """One Newton step from `value` on `function(x) = target`, and `|P / (x P')|` there."""
    x = mpf(value)
    slope = density(x)
    at = function(x)
    root = x - (at - target) / slope
    return root, abs(target / (root * slope))


def check_hoisted(row):
    key, index, p_text, a_text, b_text, value_text, decimal = row
    name = key.split(".")[-1]
    if value_text == "THREW":
        return (key, index, None, None, "threw")
    if decimal:
        p, a, b, got = mpf(p_text), mpf(a_text), mpf(b_text), mpf(value_text)
        units = decimal_units
    else:
        p, a, b = (mpf(double_from_hex(t)) for t in (p_text, a_text, b_text))
        got = mpf(double_from_hex(value_text))
        units = binary_units
    if name == "gammaLower":
        return (key, index, float(units(got, lower(a, b))), FORWARD_BOUND, None)
    if name == "gammaUpper":
        return (key, index, float(units(got, upper(a, b))), FORWARD_BOUND, None)
    if name == "beta":
        return (key, index, float(units(got, incomplete_beta(a, b, p))), FORWARD_BOUND, None)
    if name == "invGammaLower":
        exact, flat = root_and_slope(lambda x: lower(a, x), lambda x: gamma_density(a, x), got, p)
    elif name == "invGammaUpper":
        exact, flat = root_and_slope(lambda x: -upper(a, x), lambda x: gamma_density(a, x), got, -p)
    else:
        exact, flat = root_and_slope(lambda x: incomplete_beta(a, b, x), lambda x: beta_density(a, b, x), got, p)
    return (key, index, float(units(got, exact)), float(4 + 4 * flat), None)


def read_hoisted(directory, name):
    rows = {}
    path = Path(directory) / name
    if not path.exists():
        return rows
    for line in path.read_text().splitlines():
        if not line or line.startswith("#"):
            continue
        key, index, p, a, b, value = line.split("\t")
        rows[(key, int(index))] = (key, int(index), p, a, b, value, name == "hoisted_decimal.tsv")
    return rows


def report_hoisted(new_dir, old_dir, name, jobs):
    new = read_hoisted(new_dir, name)
    if not new:
        print(f"{name}: not present in {new_dir}")
        return True
    old = read_hoisted(old_dir, name) if old_dir else {}
    with Pool(jobs) as pool:
        new_results = pool.map(check_hoisted, [new[k] for k in sorted(new)], chunksize=16)
        changed = sorted(k for k in new if k in old and old[k][5] != new[k][5])
        old_results = pool.map(check_hoisted, [old[k] for k in changed], chunksize=16)
    ok = True
    keys = sorted({r[0] for r in new_results})
    worst_old = {}
    for key, index, units, bound, note in old_results:
        if units is not None:
            worst_old[key] = max(worst_old.get(key, 0.0), units)
    print(f"== {name}: units in the last place from the exact value")
    for key in keys:
        mine = [r for r in new_results if r[0] == key]
        threw = sum(1 for r in mine if r[4] == "threw")
        measured = [r for r in mine if r[2] is not None]
        over = [r for r in measured if r[2] > r[3]]
        worst = max(measured, key=lambda r: r[2]) if measured else None
        moved = sum(1 for k in changed if k[0] == key)
        before = f"{worst_old[key]:.2f}" if key in worst_old else "-"
        print(f"  {key:28s} n={len(mine):5d} changed={moved:5d} worst now {worst[2]:8.2f} (bound {worst[3]:.1f}, index {worst[1]})"
              f"  worst of the changed before {before}  over bound {len(over)}  threw {threw}")
        for r in over[:5]:
            print(f"      over: index {r[1]} {r[2]:.2f} units against {r[3]:.2f}")
        ok = ok and not over
    return ok


# The pinned rows: each family's distribution function and density, exact, at the parameters `DoubleSamplingPinTests` builds.

def student_cdf(nu, t):
    tail = betainc(nu / 2, mpf(1) / 2, 0, nu / (nu + t * t), regularized=True) / 2
    return 1 - tail if t > 0 else tail


def student_pdf(nu, t):
    return gamma((nu + 1) / 2) / (sqrt(nu * pi) * gamma(nu / 2)) * (1 + t * t / nu) ** (-(nu + 1) / 2)


def subjective_shapes():
    low, likely, mean, high = -1.0, 3.0, 3.5, 9.0
    alpha = (mean - low) * (2 * likely - low - high) / ((likely - mean) * (high - low))
    return alpha, alpha * (high - mean) / (mean - low)


def scaled_beta(a, b, low, width):
    return (lambda x: incomplete_beta(a, b, (x - low) / width), lambda x: beta_density(a, b, (x - low) / width) / width,
            (low, low + width))


def families():
    alpha, betas = subjective_shapes()
    d1, d2 = mpf(4), mpf(7)
    return {
        "Erlang": (lambda x: lower(3, x / 2), lambda x: gamma_density(3, x / 2) / 2, (0, mp.inf)),
        "Pearson5": (lambda x: upper(3, 2 / x), lambda x: gamma_density(3, 2 / x) * 2 / (x * x), (0, mp.inf)),
        "Pearson6": (lambda x: incomplete_beta(3, 4, x / (x + 2)), lambda x: beta_density(3, 4, x / (x + 2)) * 2 / (x + 2) ** 2,
                     (0, mp.inf)),
        "BetaGeneralised": scaled_beta(mpf(2), mpf(3), mpf(-1), mpf(10)),
        "BetaSubjective": scaled_beta(mpf(alpha), mpf(betas), mpf(-1), mpf(10)),
        "ChiSquaredWhole": (lambda x: lower(mpf(5) / 2, x / 2), lambda x: gamma_density(mpf(5) / 2, x / 2) / 2, (0, mp.inf)),
        "ChiSquaredFractional": (lambda x: lower(mpf("1.25"), x / 2), lambda x: gamma_density(mpf("1.25"), x / 2) / 2, (0, mp.inf)),
        "F": (lambda x: incomplete_beta(d1 / 2, d2 / 2, d1 * x / (d1 * x + d2)),
              lambda x: beta_density(d1 / 2, d2 / 2, d1 * x / (d1 * x + d2)) * d1 * d2 / (d1 * x + d2) ** 2, (0, mp.inf)),
        "T": (lambda t: student_cdf(mpf(5), t), lambda t: student_pdf(mpf(5), t), (-mp.inf, mp.inf)),
        "StudentT": (lambda t: student_cdf(mpf("5.5"), t), lambda t: student_pdf(mpf("5.5"), t), (-mp.inf, mp.inf)),
    }


def counting_families():
    """The four counting rows of `DoubleSamplingPinTests`: (probability of a count, the lowest count), parameters as the `Double`s."""
    rate, wait, chance = mpf(4.2), mpf(0.4), mpf(0.6)
    return {
        "Poisson": (lambda k: mp.exp(-rate) * rate ** k / mp.factorial(k), 0, None),
        # 10 draws from 40 of which 12 are marked
        "HyperGeometric": (lambda k: mp.binomial(12, k) * mp.binomial(28, 10 - k) / mp.binomial(40, 10), 0, 10),
        "NegativeBinomial": (lambda k: mp.binomial(k + 2, k) * wait ** 3 * (1 - wait) ** k, 0, None),
        "Logarithmic": (lambda k: -chance ** k / (k * mp.log(1 - chance)), 1, None),
    }


def counting(row, label, got):
    """A counting row's value against the definition: a probability, a sum of them, or the first count whose sum reaches `p`."""
    term, lowest, highest = counting_families()[row]
    inside = lambda k: k >= lowest and (highest is None or k <= highest)
    kind, text = label.split(" ")
    if kind == "pmf":
        k = int(text)
        return float(binary_units(got, term(k) if inside(k) else mpf(0))), float(FORWARD_BOUND)
    if kind == "cdf":
        k = int(text) if highest is None else min(int(text), highest)
        return float(binary_units(got, mp.fsum(term(j) for j in range(lowest, k + 1)))), float(FORWARD_BOUND)
    # A quantile is a whole number: the first count whose distribution function reaches the probability, and nothing else.
    target = mpf(double_from_hex(text))
    k = lowest
    total = term(k)
    while total < target and (highest is None or k < highest):
        k += 1
        total += term(k)
    return (0.0 if got == k else float("inf")), 0.0


def check_pinned(item):
    row, label, index, value_text, uniform_text = item
    got = mpf(double_from_hex(value_text))
    if row in counting_families():
        if label == "count":
            return (row, label, index, None, None, "a draw of a counting row: compared with the old tree's only")
        distance, limit = counting(row, label, got)
        return (row, label, index, distance, limit, None)
    cdf, pdf, support = families()[row]
    kind = label.split(" ")[0]
    if kind in ("pdf", "cdf"):
        x = mpf(label.split(" ")[1])
        if not (support[0] < x < support[1]):
            exact = mpf(0) if kind == "pdf" or x <= support[0] else mpf(1)
        else:
            exact = pdf(x) if kind == "pdf" else cdf(x)
        return (row, label, index, float(binary_units(got, exact)), float(FORWARD_BOUND), None)
    if kind == "quantile":
        target = mpf(double_from_hex(label.split(" ")[1]))
    else:
        if uniform_text is None:
            return (row, label, index, None, None, "no uniform recorded")
        target = mpf(double_from_hex(uniform_text))
    slope = pdf(got)
    exact = got - (cdf(got) - target) / slope
    flat = abs(min(target, 1 - target) / (exact * slope)) if exact != 0 else mpf(0)
    return (row, label, index, float(binary_units(got, exact)), float(4 + 4 * flat), None)


def read_pinned(directory):
    rows = {}
    path = Path(directory) / "pinned_rows.tsv"
    if not path.exists():
        return rows
    for line in path.read_text().splitlines():
        row, label, index, value = line.split("\t")
        rows[(row, label, int(index))] = value
    return rows


def report_pinned(new_dir, old_dir, jobs):
    new = read_pinned(new_dir)
    if not new:
        print(f"pinned_rows.tsv: not present in {new_dir}")
        return True
    old = read_pinned(old_dir) if old_dir else {}
    # A value is checked if it changed, or if the old tree's values do not hold it at all.
    changed = sorted(k for k in new if k in old and old[k] != new[k])
    keys = sorted(k for k in new if k not in old or old[k] != new[k])
    uniforms = {}
    uniform_path = Path(new_dir) / "pinned_uniforms.tsv"
    if uniform_path.exists():
        for line in uniform_path.read_text().splitlines():
            row, index, text = line.split("\t")
            uniforms[(row, int(index))] = text

    def item(k, values):
        return (k[0], k[1], k[2], values[k], uniforms.get((k[0], k[2])) if k[1] == "draw" else None)

    with Pool(jobs) as pool:
        after = pool.map(check_pinned, [item(k, new) for k in keys], chunksize=8)
        before = pool.map(check_pinned, [item(k, old) for k in changed], chunksize=8)
    ok = True
    print("== pinned_rows.tsv: the values that changed, units in the last place from the exact value")
    for row in sorted({k[0] for k in new}):
        mine = [r for r in after if r[0] == row]
        theirs = [r for r in before if r[0] == row]
        unchecked = [r for r in mine if r[3] is None]
        measured = [r for r in mine if r[3] is not None]
        over = [r for r in measured if r[3] > r[4]]
        worst = max(measured, key=lambda r: r[3]) if measured else None
        worst_before = max((r[3] for r in theirs if r[3] is not None), default=None)
        before_by_key = {(r[1], r[2]): r[3] for r in theirs}
        nearer = sum(1 for a in mine if a[3] is not None and before_by_key.get((a[1], a[2])) is not None
                     and a[3] < before_by_key[(a[1], a[2])])
        text = f"worst now {worst[3]:.2f} (bound {worst[4]:.1f}, {worst[1]} {worst[2]})" if worst else "nothing to measure"
        was = f"{worst_before:.2f}" if worst_before is not None else "-"
        print(f"  {row:22s} changed={len(mine):4d} {text}  worst before {was}  nearer now {nearer}  over bound {len(over)}"
              f"  unchecked {len(unchecked)}")
        for r in unchecked[:3]:
            print(f"      unchecked: {r[1]} {r[2]}: {r[5]}")
        for r in over[:5]:
            print(f"      over: {r[1]} {r[2]}: {r[3]:.2f} units against {r[4]:.2f}")
        ok = ok and not over and not unchecked
    return ok


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("new")
    parser.add_argument("old", nargs="?")
    parser.add_argument("--only")
    parser.add_argument("--jobs", type=int, default=4)
    arguments = parser.parse_args()
    ok = True
    for name in ("hoisted_double", "hoisted_decimal"):
        if arguments.only in (None, name):
            ok = report_hoisted(arguments.new, arguments.old, name + ".tsv", arguments.jobs) and ok
    if arguments.only in (None, "pinned_rows"):
        ok = report_pinned(arguments.new, arguments.old, arguments.jobs) and ok
    print("every checked value is within its bound" if ok else "NOT every value is within its bound, or some could not be checked")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
