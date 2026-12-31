#!/usr/bin/env python3
"""Independent oracle for RealDecimal128 pow (review, 2026-12-31). Shares no code with the author's pow_oracle.py.

    oracle.py check NEW.tsv [OLD.tsv] OUTPREFIX

NEW/OLD are RPow outputs (tag x y pow(x,y) pow(x,n)|-), line-aligned. For each finite nonzero x, y:
  * the correctly rounded decimal128 value of x^y (round half to even, 34 digits, subnormals, overflow to inf):
      - exact rational arithmetic when y is whole and the power has at most EXACT_DIGITS (4,000) digits, or y = a/b (b <= 400)
        and x^a is an exact b-th power;
      - otherwise mpmath at 200 digits; a value within 10^-150 (relative to the last place) of a midpoint is redone at
        1,200 digits, and if still that close, reported unresolved (never counted correct);
  * value check of pow(x, y) and pow(x, n), sign included (-0 vs +0 is compared as a sign);
  * encoding rule: a finite nonzero result has coefficient >= 10^33 or exponent -6176, unless it is bit-identical to
    OLD (the claim: exact-by-squaring, y = 0.5 and special cases keep the old encoding);
  * pow(x, n) == pow(x, y) bitwise for whole y in Int range;
  * special cases (x or y zero, infinite or NaN): NEW must equal OLD bitwise (no correctness judgement).
Writes OUTPREFIX-summary.txt and OUTPREFIX-fail.tsv.
"""
import math
import sys
from fractions import Fraction

sys.set_int_max_str_digits(0)

import mpmath
from mpmath import mp, mpf

# Exact rational arithmetic is used up to this many digits; past it a power has far more than 35 digits, so it is
# neither a tie nor exact in 34 digits, and mpmath (with the near-midpoint escalation) decides it.
EXACT_DIGITS = 20_000
TEN34 = 10 ** 34
TEN33 = 10 ** 33
EMIN, EMAX = -6176, 6111


def parse(w):
    if w in ("inf", "-inf", "nan"):
        return w
    s, c, e = w.split(":")
    return (s == "-", int(c), int(e))


def is_special(v):
    return isinstance(v, str) or v[1] == 0


def ilog10_frac(f):
    """floor(log10(f)) for a positive Fraction, exactly."""
    n, d = f.numerator, f.denominator
    k = len(str(n)) - len(str(d))
    # 10^k <= n/d < 10^(k+1) ?
    while n < d * pow10(k):
        k -= 1
    while n >= d * pow10(k + 1):
        k += 1
    return k


def pow10(k):
    return Fraction(10) ** k if k < 0 else 10 ** k


def round_exact(f):
    """Correctly rounded decimal128 of a positive Fraction: ('inf',) or (coef, exp) value (encoding not chosen)."""
    k = ilog10_frac(f)
    q = max(k - 33, EMIN)
    scaled = f / pow10(q) if q >= 0 else f * (10 ** (-q))
    fl = scaled.numerator // scaled.denominator
    rem = scaled - fl
    if rem > Fraction(1, 2) or (rem == Fraction(1, 2) and fl % 2 == 1):
        fl += 1
    if fl == TEN34:
        fl = TEN33
        q += 1
    if fl == 0:
        return (0, 0)
    if q > EMAX:
        return ("inf",)
    return (fl, q)


def round_mp(v, digits):
    """Correctly rounded decimal128 of a positive mpf known to about `digits` digits.
    Returns (coef, exp) or ('inf',), plus a flag 'near' when within 10^-(digits-50) of a midpoint."""
    if v > mpf(10) ** 6146:
        return ("inf",), False
    lg = mpmath.floor(mpmath.log10(v))
    k = int(lg)
    q = max(k - 33, EMIN)
    scaled = v / mpf(10) ** q
    # guard against log10 misplacing an exact power of ten
    if scaled >= TEN34 and q > EMIN:
        q += 1
        scaled = v / mpf(10) ** q
    elif scaled < TEN33 and q > EMIN:
        q -= 1
        scaled = v / mpf(10) ** q
    fl = int(mpmath.floor(scaled))
    rem = scaled - fl
    tol = mpf(10) ** (-(digits - 50))
    near = abs(rem - mpf(1) / 2) < tol
    if rem > mpf(1) / 2 or (rem == mpf(1) / 2 and fl % 2 == 1):
        fl += 1
    if fl == TEN34:
        fl = TEN33
        q += 1
    if fl == 0:
        return (0, 0), near
    if q > EMAX:
        return ("inf",), near
    return (fl, q), near


def norm_value(r):
    """A result (neg, c, e) as a comparable value: ('inf'|'-inf'|'nan') or (neg, Fraction)."""
    if isinstance(r, str):
        return r
    neg, c, e = r
    return (neg, Fraction(c) * pow10(e) if e < 0 else Fraction(c * 10 ** e))


def expected_value(rounded, neg):
    if rounded == ("inf",):
        return "-inf" if neg else "inf"
    c, q = rounded
    return (neg, Fraction(c) * pow10(q) if q < 0 else Fraction(c * 10 ** q))


def decimal_fraction(c, e):
    return Fraction(c) * pow10(e) if e < 0 else Fraction(c * 10 ** e)


def iroot(n, b):
    """The exact b-th root of a non-negative int, or None."""
    if n < 2:
        return n
    if b == 2:
        r = math.isqrt(n)
        return r if r * r == n else None
    # Newton from above for the floor of the b-th root, then an exact check.
    x = 1 << ((n.bit_length() + b - 1) // b)
    while True:
        y = ((b - 1) * x + n // x ** (b - 1)) // b
        if y >= x:
            break
        x = y
    return x if x ** b == n else None


def exact_power(xf, yf):
    """x^y exactly as a Fraction where that is cheap and rational; None otherwise."""
    a, b = yf.numerator, yf.denominator
    nx, dx = xf.numerator, xf.denominator
    digits = max(len(str(nx)), len(str(dx)))
    if b == 1:
        if abs(a) * digits > EXACT_DIGITS:
            return None
        p = Fraction(nx) ** abs(a) / Fraction(dx) ** abs(a)
        return p if a > 0 else 1 / p
    if b > 400 or abs(a) * digits / b > EXACT_DIGITS:
        return None
    rn = iroot(nx, b)
    rd = iroot(dx, b)
    if rn is None or rd is None:
        return None
    base = Fraction(rn, rd)
    p = base ** abs(a)
    return p if a > 0 else 1 / p


def correct(x, y):
    """(expected value, how) for finite nonzero x, y; expected is 'nan', 'inf', '-inf' or (neg, Fraction)."""
    xneg, xc, xe = x
    yneg, yc, ye = y
    xf = decimal_fraction(xc, xe)
    yf = decimal_fraction(yc, ye)
    if yneg:
        yf = -yf
    whole = yf.denominator == 1
    if xneg and not whole:
        return "nan", "negfrac"
    neg = xneg and whole and (yf.numerator % 2 != 0)
    ex = exact_power(xf, yf)
    if ex is not None:
        if ex == 0:
            return (neg, Fraction(0)), "exact"
        return expected_value(round_exact(ex), neg), "exact"
    # mpmath. Quick range test from logs.
    for digits in (200, 1200):
        mp.dps = digits + 20
        lx = mpmath.log(mpf(xc) * mpf(10) ** xe)
        t = mpf(yf.numerator) / mpf(yf.denominator) * lx
        d10 = t / mpmath.log(10)
        if d10 > 6146:
            return ("-inf" if neg else "inf"), "mp-over"
        if d10 < -6178:
            return (neg, Fraction(0)), "mp-under"
        v = mpmath.exp(t)
        r, near = round_mp(v, digits)
        if not near:
            return expected_value(r, neg), f"mp{digits}"
    return "unresolved", "unresolved"


def same_value(got, exp):
    g = norm_value(got)
    if isinstance(exp, str) or isinstance(g, str):
        return g == exp
    gn, gv = g
    en, ev = exp
    return gv == ev and gn == en


def main():
    mode, new_path = sys.argv[1], sys.argv[2]
    old_path = sys.argv[3] if len(sys.argv) == 5 else None
    prefix = sys.argv[-1]
    new = open(new_path).read().splitlines()
    old = open(old_path).read().splitlines() if old_path else None
    stats = {}
    fails = []

    def bump(tag, key, n=1):
        stats.setdefault(tag, {}).setdefault(key, 0)
        stats[tag][key] += n

    for i, line in enumerate(new):
        f = line.split("\t")
        if len(f) < 5:
            continue
        tag, xs, ys, rs, ns = f[:5]
        ol = old[i].split("\t") if old else None
        x, y, r = parse(xs), parse(ys), parse(rs)
        n = parse(ns) if ns != "-" else None
        bump(tag, "cases")
        if is_special(x) or is_special(y):
            bump(tag, "special")
            if ol and ol[3] != rs:
                bump(tag, "special_changed")
                fails.append(f"{tag}\tspecial_changed\t{xs}\t{ys}\tnew={rs}\told={ol[3]}")
            continue
        exp, how = correct(x, y)
        bump(tag, "how_" + how)
        if exp == "unresolved":
            bump(tag, "unresolved")
            fails.append(f"{tag}\tunresolved\t{xs}\t{ys}\tnew={rs}")
            continue
        ok = same_value(r, exp)
        if not ok:
            bump(tag, "wrong_xy")
            fails.append(f"{tag}\twrong_xy\t{xs}\t{ys}\tnew={rs}\texpected={fmt(exp)}\thow={how}"
                         + (f"\told={ol[3]}" if ol else ""))
        if n is not None:
            if ns != rs:
                bump(tag, "n_vs_y_encoding_differs")
                fails.append(f"{tag}\tn_vs_y\t{xs}\t{ys}\tpow_y={rs}\tpow_n={ns}")
            if not same_value(n, exp):
                bump(tag, "wrong_n")
        # encoding rule
        if not isinstance(r, str) and r[1] != 0:
            full = r[1] >= TEN33 or r[2] == EMIN
            if not full:
                if ol and ol[3] == rs:
                    bump(tag, "short_encoding_same_as_old")
                else:
                    bump(tag, "encoding_rule_broken")
                    fails.append(f"{tag}\tencoding\t{xs}\t{ys}\tnew={rs}" + (f"\told={ol[3]}" if ol else ""))
        if ol is not None:
            if ol[3] != rs:
                bump(tag, "changed_vs_old")
                if same_value(parse(ol[3]), exp):
                    bump(tag, "old_correct_new_changed")
                    if ok:
                        bump(tag, "encoding_only_change")
            else:
                bump(tag, "same_as_old")
            # y = 0.5 claim: bit-identical to old
            if not y[0] and decimal_fraction(y[1], y[2]) == Fraction(1, 2) and ol[3] != rs:
                bump(tag, "half_changed")
                fails.append(f"{tag}\thalf_changed\t{xs}\t{ys}\tnew={rs}\told={ol[3]}")
    with open(prefix + "-summary.txt", "w") as out:
        keys = sorted({k for v in stats.values() for k in v})
        for tag in sorted(stats):
            out.write(tag + "\t" + " ".join(f"{k}={stats[tag][k]}" for k in keys if k in stats[tag]) + "\n")
    with open(prefix + "-fail.tsv", "w") as out:
        out.write("\n".join(fails) + ("\n" if fails else ""))
    tot = {}
    for v in stats.values():
        for k, c in v.items():
            tot[k] = tot.get(k, 0) + c
    print(" ".join(f"{k}={tot[k]}" for k in sorted(tot)))


def fmt(e):
    if isinstance(e, str):
        return e
    neg, v = e
    if v == 0:
        return ("-" if neg else "+") + "0"
    k = ilog10_frac(v)
    q = k - 33
    c = v / pow10(q) if q >= 0 else v * 10 ** (-q)
    while c.denominator != 1:
        q -= 1
        c *= 10
    c = c.numerator
    while c % 10 == 0 and c:
        c //= 10
        q += 1
    return f"{'-' if neg else '+'}:{c}:{q}"


if __name__ == "__main__":
    main()
