#!/usr/bin/env python3
"""Tables for evidence/2026-12-29_decimal_measure from the raw Starscream files. Reads raw/, writes summary/.

Arithmetic only: every number here comes from a raw file or from a constant written below with its source.
Numbers marked ESTIMATE in `decomposition.csv` are not measurements; their derivations are in README.md.
Run: python3 -I analyze.py   (from this directory)
"""
import csv
import os
import statistics

HERE = os.path.dirname(os.path.abspath(__file__))
RAW = os.path.join(HERE, "raw")
OUT = os.path.join(HERE, "summary")
os.makedirs(OUT, exist_ok=True)

# The timed passes used for every table: runs 4-6, from the binary rebuilt with fma.full.generic (10:52).
# Runs 1-3 (earlier binary, same rows otherwise) are compared below as a reproducibility check.
PRIMARY = (4, 5, 6)
EARLIER = (1, 2, 3)


def read_time(run):
    path = os.path.join(RAW, f"time-{run}.csv")
    with open(path) as f:
        return {r["row"]: r for r in csv.DictReader(line for line in f if not line.startswith("#"))}


def best(runs):
    """Per row: min over runs of the per-batch minimum, and median over runs of the per-run median, ns per call."""
    data = [read_time(r) for r in runs]
    out = {}
    for row in data[0]:
        v = [d[row] for d in data if row in d]
        out[row] = {
            "divisor": int(v[0]["divisor"]),
            "d_min": min(float(x["double_min_ns"]) for x in v),
            "d_med": statistics.median(float(x["double_median_ns"]) for x in v),
            "x_min": min(float(x["decimal_min_ns"]) for x in v),
            "x_med": statistics.median(float(x["decimal_median_ns"]) for x in v),
            "load": [float(x["load1_before"]) for x in v] + [float(x["load1_after"]) for x in v],
        }
    return out


T = best(PRIMARY)
T_EARLY = best(EARLIER)
ident_d = T["identity"]["d_min"]
ident_x = T["identity"]["x_min"]


def per_op(row, which):
    """ns per operation of a 64-operation chained row, the identity call subtracted (minimum over runs)."""
    r = T[row]
    ident = ident_d if which == "d" else ident_x
    return (r[which + "_min"] - ident) / r["divisor"]


# ---- Q1: primitives -------------------------------------------------------------------------------------------
prim_rows = [
    ("add/sub (alternating)", "addsub.full", "addsub.full.generic"),
    ("multiply", "mul.full", "mul.full.generic"),
    ("divide", "div.full", "div.full.generic"),
    ("fused multiply-add", "fma.full", "fma.full.generic"),
    ("sqrt + add", "sqrtadd.full", "sqrtadd.full.generic"),
    ("compare (throughput)", "compare", "compare.generic"),
    ("fromInt (throughput; generic row adds one add)", "fromInt", "fromInt.generic"),
    ("two-word add/sub", "dw.addsub", "dw.addsub.generic"),
    ("two-word multiply", "dw.mul", "dw.mul.generic"),
    ("two-word divide", "dw.div", "dw.div.generic"),
]
with open(os.path.join(OUT, "primitives.csv"), "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["operation", "row_specialized", "row_generic", "double_spec_ns", "double_generic_ns", "decimal_spec_ns",
                "decimal_generic_ns", "decimal_over_double_spec", "decimal_over_double_generic", "generic_over_spec_double",
                "generic_over_spec_decimal", "load1_range"])
    for name, spec, gen in prim_rows:
        ds, dg, xs, xg = per_op(spec, "d"), per_op(gen, "d"), per_op(spec, "x"), per_op(gen, "x")
        loads = T[spec]["load"] + T[gen]["load"]
        w.writerow([name, spec, gen, f"{ds:.3f}", f"{dg:.3f}", f"{xs:.3f}", f"{xg:.3f}", f"{xs/ds:.2f}", f"{xg/dg:.2f}",
                    f"{dg/ds:.2f}", f"{xg/xs:.2f}", f"{min(loads):.2f}-{max(loads):.2f}"])
# sqrt alone = (sqrt + add) - add, an inference from two rows
sqrt_spec_x = per_op("sqrtadd.full", "x") - per_op("addsub.full", "x")
sqrt_gen_x = per_op("sqrtadd.full.generic", "x") - per_op("addsub.full.generic", "x")
sqrt_spec_d = per_op("sqrtadd.full", "d") - per_op("addsub.full", "d")
sqrt_gen_d = per_op("sqrtadd.full.generic", "d") - per_op("addsub.full.generic", "d")

# ---- internal unit costs ----------------------------------------------------------------------------------------
def read_itime(runs):
    out = {}
    for r in runs:
        with open(os.path.join(RAW, f"itime-{r}.csv")) as f:
            for row in csv.DictReader(line for line in f if not line.startswith("#")):
                out.setdefault(row["operation"], []).append(float(row["min_ns_per_op"]))
    return {k: min(v) for k, v in out.items()}


I = read_itime((3, 4))
unit = {
    "wideAdd": I["wide.addsub"], "wideMul": I["wide.mul"], "wideDivSmall": I["wide.divSmall"], "wideRecip": I["wide.reciprocal"],
    "wideSqrt": I["wide.squareRoot"], "wideToDecimal": I["wide.toDecimal128"], "wideFromDecimal": I["wide.fromDecimal128"],
    "wideReduction": I["wide.reduceModuloHalfPi"], "f192Mul": I["float192.mul"], "f192Add": I["float192.addsub"],
    "f192MulSmall": I["float192.mulSmall"], "f192DivSmall": I["float192.divSmall"], "f192Recip": I["float192.reciprocal"],
    "fixed191MulAdd": I["fixed191.expSeries(21 coeffs)"] / 20, "fixed38Mul": I["fixed38.mul"], "fixed38Div": I["fixed38.div"],
    "fixed38DivSmall": I["fixed38.divSmall"],
}

# ---- internal counts --------------------------------------------------------------------------------------------
icount = {}
with open(os.path.join(RAW, "icount-2.csv")) as f:
    rows = list(csv.reader(f))
head = rows[0]
kinds = head[3:3 + 18]
for r in rows[1:]:
    fn = r[0]
    # The path field of the powInt rows holds unquoted commas, so the 18 counts are read from the end:
    # they are the fields before the quoted detail and the match flag.
    icount.setdefault(fn, []).append({k: int(v) for k, v in zip(kinds, r[-20:-2])})
# pow rows: the first five are pow.real's arguments (the sixth, 1.005^360.5, is an extra point)
icount["pow.real"] = icount["pow"][:5]
icount["powInt"] = icount["powInt"][:4]


def mean_counts(fn):
    lst = icount[fn]
    return {k: sum(d[k] for d in lst) / len(lst) for k in kinds}


def reconstruct(fn):
    c = mean_counts(fn)
    timed = sum(c[k] * unit[k] for k in unit if c[k])
    untimed = {k: c[k] for k in kinds if c[k] and k not in unit}
    return c, timed, untimed


# ---- library-level counts ----------------------------------------------------------------------------------------
lib = {}
with open(os.path.join(RAW, "count-2.csv")) as f:
    for r in csv.DictReader(f):
        lib[(r["row"], r["type"])] = r

# ---- Q2: functions ------------------------------------------------------------------------------------------------
func_rows = [
    ("sin", "sin"), ("cos", "cos"), ("tan", "tan"), ("exp", "exp"), ("log", "log"),
    ("pow (real y)", "pow.real"), ("pow (whole y as T)", "pow.wholeReal"), ("pow (Int n)", "powInt"),
    ("sqrt", "sqrt (single calls)"), ("gamma", "gamma"), ("logGamma", "logGamma"), ("erf", "erf"),
    ("normalCDF", "normalCDF"), ("P(2.5, 1.667)", "gammaP.a2.5x1.667"), ("P series rows", "gammaP.series"),
    ("incomplete beta", "betaI"), ("payment(.005, 360)", "payment.r005n360"), ("npv (20 flows)", "npv"),
    ("irr", "irr"), ("amortizationSchedule360", "amortizationSchedule360"), ("interestPayment", "interestPayment"),
    ("cumulativeInterest", "cumulativeInterest"), ("bondPrice", "bondPrice"),
]
internal_of = {"sin": "sin", "cos": "cos", "tan": "tan", "exp": "exp", "log": "log", "pow.real": "pow.real",
               "powInt": "powInt", "gamma": "gamma", "logGamma": "logGamma", "erf": "erf"}
with open(os.path.join(OUT, "functions.csv"), "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["function", "row", "double_min_ns", "double_med_ns", "decimal_min_ns", "decimal_med_ns", "ratio_min",
                "decimal_lib_primitives_per_call", "decimal_lib_function_calls", "double_lib_primitives_per_call",
                "double_lib_function_calls", "decimal_internal_ops_per_call", "decimal_ns_per_counted_op",
                "internal_reconstructed_ns", "reconstructed_over_measured", "untimed_internal_kinds", "load1_range"])
    for name, row in func_rows:
        r = T[row]
        xl, dl = lib[(row, "RealDecimal128")], lib[(row, "Double")]
        xp, xf = float(xl["primitives_per_call"]), float(xl["function_calls_per_call"])
        dp, df = float(dl["primitives_per_call"]), float(dl["function_calls_per_call"])
        iops = recon = ratio = ""
        untimed = ""
        nsop = ""
        if row in internal_of:
            c, timed, unt = reconstruct(internal_of[row])
            total_ops = sum(c.values())
            iops = f"{total_ops:.1f}"
            nsop = f"{(r['x_min'] - ident_x) / total_ops:.1f}"
            recon = f"{timed:.0f}"
            ratio = f"{timed / (r['x_min'] - ident_x):.2f}"
            untimed = ";".join(f"{k}={v:.1f}" for k, v in unt.items())
        elif xp > 0 and xf == 0:
            # Only where the row makes no function calls: otherwise the calls' time would be charged to the primitives.
            nsop = f"{(r['x_min'] - ident_x) / xp:.1f}"
        w.writerow([name, row, f"{r['d_min']:.2f}", f"{r['d_med']:.2f}", f"{r['x_min']:.1f}", f"{r['x_med']:.1f}",
                    f"{r['x_min'] / r['d_min']:.1f}", f"{xp:.1f}", f"{xf:.1f}", f"{dp:.1f}", f"{df:.1f}", iops, nsop, recon,
                    ratio, untimed, f"{min(r['load']):.2f}-{max(r['load']):.2f}"])

# ---- reproducibility: runs 1-3 (earlier binary) against 4-6 --------------------------------------------------------
with open(os.path.join(OUT, "reproducibility.csv"), "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["row", "decimal_min_runs1to3", "decimal_min_runs4to6", "ratio", "double_min_runs1to3", "double_min_runs4to6", "ratio"])
    for row in T_EARLY:
        if row in T:
            a, b = T_EARLY[row], T[row]
            w.writerow([row, f"{a['x_min']:.1f}", f"{b['x_min']:.1f}", f"{b['x_min']/a['x_min']:.3f}", f"{a['d_min']:.2f}",
                        f"{b['d_min']:.2f}", f"{b['d_min']/a['d_min']:.3f}"])

# ---- Q5: decompositions ---------------------------------------------------------------------------------------------
# Every table's factors multiply to its measured total (identity call subtracted from both types). A factor marked
# ESTIMATE rests on a sound-algorithm operation count or cost that was not measured; README.md derives each.
def gparts(run):
    out = {}
    with open(os.path.join(RAW, f"gtime-{run}.csv")) as f:
        for r in csv.DictReader(line for line in f if not line.startswith("#")):
            out[r["part"]] = float(r["min_ns"])
    return out


G = {k: min(v1, v2) for (k, v1), v2 in zip(gparts(1).items(), gparts(2).values())}
lines = []


def factor(table, name, value, kind, basis):
    lines.append([table, name, f"{value:.3f}", kind, basis])


# Per-operation unit costs (ns), specialized and generic, decimal and Double, from the chained rows.
spec_x = {"add": per_op("addsub.full", "x"), "mul": per_op("mul.full", "x"), "div": per_op("div.full", "x"),
          "fma": per_op("fma.full", "x"), "sqrt": sqrt_spec_x, "compare": per_op("compare", "x"), "conv": per_op("fromInt", "x")}
gen_x = {"add": per_op("addsub.full.generic", "x"), "mul": per_op("mul.full.generic", "x"), "div": per_op("div.full.generic", "x"),
         "fma": per_op("fma.full.generic", "x"), "sqrt": sqrt_gen_x, "compare": per_op("compare.generic", "x"),
         "conv": per_op("fromInt.generic", "x") - per_op("addsub.full.generic", "x")}
spec_d = {"add": per_op("addsub.full", "d"), "mul": per_op("mul.full", "d"), "div": per_op("div.full", "d"),
          "fma": per_op("fma.full", "d"), "sqrt": sqrt_spec_d, "compare": per_op("compare", "d"), "conv": per_op("fromInt", "d")}


def op_mix(row):
    r = lib[(row, "RealDecimal128")]
    f = lambda k: float(r[k])
    return {"add": f("add") + f("sub"), "mul": f("mul"), "div": f("div"), "fma": f("fma"), "sqrt": f("sqrt"),
            "compare": f("compare"), "conv": f("fromInt") + f("literal"), "other": f("other")}


def cost(mix, table):
    return sum(mix[k] * table[k] for k in table)


def library_decomposition(table, row, sound_ops, sound_note):
    """Generic BusinessMath code: dispatch x residual x per-op floor x work ratio (op excess x design)."""
    tx = T[row]["x_min"] - ident_x
    td = T[row]["d_min"] - ident_d
    mix = op_mix(row)
    ops = sum(mix.values())
    generic, special, at_double = cost(mix, gen_x), cost(mix, spec_x), cost(mix, spec_d)
    factor(table, "TOTAL decimal / Double (identity subtracted)", tx / td, "measured", f"{tx:.0f} / {td:.2f} ns")
    factor(table, "dispatch: op list at generic decimal cost / at specialized decimal cost", generic / special, "measured unit costs x counted ops",
           f"{generic:.0f} / {special:.0f} ns")
    factor(table, "residual: measured / op list at generic cost (uncounted work)", tx / generic, "measured", f"{tx:.0f} / {generic:.0f} ns")
    factor(table, "type floor: op list at specialized decimal cost / same list at Double cost", special / at_double,
           "measured unit costs x counted ops", f"{special:.0f} / {at_double:.1f} ns")
    factor(table, "work: decimal op list at Double cost / Double's own time", at_double / td, "measured",
           f"{at_double:.1f} / {td:.2f} ns; = op-count excess x design below")
    factor(table, "  of which op-count excess: counted ops / sound ops", ops / sound_ops, "ESTIMATE (numerator measured)",
           f"{ops:.0f} / {sound_ops:.0f}; {sound_note}")
    factor(table, "  of which design: sound decimal work / Double's work", (at_double / td) / (ops / sound_ops), "ESTIMATE (derived)",
           "two-word arithmetic and the algorithm Double takes")
    return tx, td


# sin: the work is in Wide, not in Decimal128 operations, so the floor is taken against a sound design ESTIMATE.
sin_x = T["sin"]["x_min"] - ident_x
sin_d = T["sin"]["d_min"] - ident_d
c, timed, _ = reconstruct("sin")
n_x = sum(c.values())
exp_fixed = (T["exp"]["x_min"] - ident_x) - 20 * unit["fixed191MulAdd"] - 7 * unit["f192Mul"]
# ESTIMATE, two designs (README): (A) table reduction to |r| <= 1/128, sine and cosine series of 7 terms in Fixed191,
# 4 Float192 operations to combine, plus exp's fixed costs; (B) no table, one series of 17 terms by Float192 Horner.
sound_A_ops, sound_A = 14 + 4 + 2, 14 * unit["fixed191MulAdd"] + 4 * (unit["f192Mul"] + unit["f192Add"]) / 2 + exp_fixed
sound_B_ops, sound_B = 34 + 2 + 2, 17 * (unit["f192Mul"] + unit["f192Add"]) + 2 * unit["f192Mul"] + exp_fixed
for label, n_s, t_s in (("A table", sound_A_ops, sound_A), ("B no table", sound_B_ops, sound_B)):
    tab = f"sin ({label})"
    factor(tab, "TOTAL decimal / Double (identity subtracted)", sin_x / sin_d, "measured", f"{sin_x:.0f} / {sin_d:.2f} ns")
    factor(tab, "dispatch (generic call / direct call)", (T["exp.generic"]["x_min"] - ident_x) / (T["exp"]["x_min"] - ident_x),
           "measured on exp (no generic sin row)", "exp.generic / exp")
    disp = (T["exp.generic"]["x_min"] - ident_x) / (T["exp"]["x_min"] - ident_x)
    factor(tab, "floor: sound decimal sin / Double sin", t_s / sin_d, "ESTIMATE", f"sound sin {t_s:.0f} ns")
    factor(tab, "op-count excess: counted internal ops / sound ops", n_x / n_s, "ESTIMATE (numerator measured)", f"{n_x:.1f} / {n_s}")
    factor(tab, "per-op excess: ns per counted Wide op / ns per sound op", (timed / n_x) / (t_s / n_s), "ESTIMATE (numerator measured)",
           f"{timed / n_x:.1f} / {t_s / n_s:.1f} ns")
    factor(tab, "uncounted Wide bookkeeping: measured / reconstructed", sin_x / timed, "measured", f"{sin_x:.0f} / {timed:.0f} ns")
    factor(tab, "residual (dispatch measured on exp, not in the sin row)", (sin_x / sin_d) / ((t_s / sin_d) * (n_x / n_s)
           * ((timed / n_x) / (t_s / n_s)) * (sin_x / timed)), "derived", "should be 1")

library_decomposition("payment", "payment.r005n360", 12 * 9 + 9,
                      "12 two-word multiplies of 9 ops (dw.mul count) and 9 one-word ops (README)")
factor("payment", "measured: DoubleWordArithmetic<T>() per call, ns", G["gammaP.arith"], "measured (testable build)", "GammaParts")
factor("payment", "measured: wholePowerInTwoWords(1.005, 360), ns", G["payment.power"], "measured (testable build)", "GammaParts")
factor("payment", "measured: payment(), testable build, ns", G["payment.whole"], "measured (testable build)", "GammaParts")

library_decomposition("gammaP", "gammaP.a2.5x1.667", 1155 + 1873 + 825 + 122,
                      "series and term as measured, shape term by shift-to-20 + 18 Stirling terms (~825 ops), setup 122 (README)")
for part in ("gammaP.series", "gammaP.shape", "gammaP.stirling", "gammaP.term", "gammaP.whole"):
    factor("gammaP", f"measured part time {part}, ns", G[part], "measured (testable build)", "GammaParts")

with open(os.path.join(OUT, "decomposition.csv"), "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["table", "factor", "value", "kind", "basis"])
    w.writerows(lines)

# ---- print -----------------------------------------------------------------------------------------------------------
print(f"identity: Double {ident_d:.3f} ns, decimal {ident_x:.3f} ns")
print(f"sqrt alone (inferred: sqrt+add less add): decimal spec {sqrt_spec_x:.2f} generic {sqrt_gen_x:.2f}; Double spec {sqrt_spec_d:.2f} generic {sqrt_gen_d:.2f}")
print(f"exp fast path fixed costs (exp less series and squarings): {exp_fixed:.1f} ns; sound sin ESTIMATES A {sound_A:.1f} ns, B {sound_B:.1f} ns")
print("unit costs (ns):", {k: round(v, 2) for k, v in unit.items()})
for fn in ("sin", "cos", "tan", "exp", "log", "erf", "gamma", "logGamma", "pow.real", "powInt"):
    c, timed, unt = reconstruct(fn)
    print(fn, {k: round(v, 1) for k, v in c.items() if v}, f"reconstructed {timed:.0f} ns", "untimed:", unt)
for name, file in (("primitives", "primitives.csv"), ("functions", "functions.csv"), ("decomposition", "decomposition.csv"),
                   ("reproducibility", "reproducibility.csv")):
    print(f"\n== {name}")
    with open(os.path.join(OUT, file)) as f:
        print(f.read())
