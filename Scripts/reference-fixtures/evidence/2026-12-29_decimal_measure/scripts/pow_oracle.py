#!/usr/bin/env python3
"""Stage B's oracle (2026-12-31; POW_CORRECTLY_ROUNDED.md): the correctly rounded x^y in decimal128, the old and new
results against it, and the fast-path estimates against their declared bounds. Computes; draws nothing.

    PYTHONPATH=<mpmath> python3 pow_oracle.py check NEW OLD PREFIX     results (PowPublic, after and before)
    PYTHONPATH=<mpmath> python3 pow_oracle.py ratio EST PREFIX         estimates (PowEstimates)

The correctly rounded value. For a whole y = n with |n| <= 1500 the power is formed exactly as a rational and rounded
once (half to even, subnormals and overflow as decimal128 has them). Otherwise mpmath at 160 digits (80 past what a
decimal128 result needs, plus the exponent's own digits), and the rounding is taken from that unless the value lies
within 10^-100 (relative to a unit in the 35th digit) of a midpoint; there the midpoint is tested exactly
(c^b == x^a with y = a/b, in integers) and, if it is not exact, the power is recomputed at 420 digits. A case that
is still unresolved is reported, never guessed.

Encodings (what the new pow promises, POW_CORRECTLY_ROUNDED.md section 6): where the old pow was exact (whole n, old
result equal to the exact power), and for n in {0, 1, 2, -1} and y = 0.5, the new result must be the old one bit for
bit. Every other finite nonzero result has a 34-digit coefficient unless its exponent is -6176 (subnormal).
"""
import collections
import sys
from fractions import Fraction

import mpmath
from mpmath import mp, mpf

EMIN_Q = -6176
EMAX_Q = 6111


def parse(t):
    if t in ("nan", "inf", "-inf", "-"):
        return t
    s, c, e = t.split(":")
    return (s == "-", int(c), int(e))


def frac(p):
    neg, c, e = p
    v = Fraction(c) * (Fraction(10) ** e)
    return -v if neg else v


def round_fraction(v):
    """A positive rational rounded half to even to decimal128: (coefficient, exponent) or 'inf' or (0, ...)."""
    assert v > 0
    # floor(log10 v) by integer digits
    n, d = v.numerator, v.denominator
    k = int((n.bit_length() - d.bit_length()) * 0.30102999566398120)
    while Fraction(10) ** k > v:
        k -= 1
    while Fraction(10) ** (k + 1) <= v:
        k += 1
    q = max(k - 33, EMIN_Q)
    scaled = v / (Fraction(10) ** q)
    whole = scaled.numerator // scaled.denominator
    rest = scaled - whole
    if rest > Fraction(1, 2) or (rest == Fraction(1, 2) and whole % 2 == 1):
        whole += 1
    if whole == 10 ** 34:
        whole = 10 ** 33
        q += 1
    if q > EMAX_Q:
        return "inf"
    return (whole, q)


def round_mpf(v, dps):
    """mpf v > 0 to decimal128; returns (coefficient, exponent, near) where near is True if within 1e-100 of a
    midpoint in units of the last kept digit."""
    with mp.workdps(dps):
        k = int(mpmath.floor(mpmath.log10(v)))
        # guard against an off-by-one in floor(log10)
        if mpf(10) ** k > v:
            k -= 1
        if mpf(10) ** (k + 1) <= v:
            k += 1
        q = max(k - 33, EMIN_Q)
        scaled = v / mpf(10) ** q
        whole = int(mpmath.floor(scaled))
        rest = scaled - whole
        near = abs(rest - mpf(0.5)) < mpf(10) ** -100
        if rest > 0.5 or (rest == 0.5 and whole % 2 == 1):
            whole += 1
        if whole == 10 ** 34:
            whole, q = 10 ** 33, q + 1
        if q > EMAX_Q:
            return "inf", None, near
        return whole, q, near


def y_fraction(p):
    return frac(p)


def exact_midpoint(x, y, mid):
    """Whether x^y == mid exactly, for a positive rational x, a rational y = a/b, a rational mid."""
    a, b = y.numerator, y.denominator
    if b > 200 or abs(a) > 20000:
        return False
    if a >= 0:
        return mid ** b == x ** a
    return mid ** b * x ** (-a) == 1


def power_fits(xp, n):
    """Whether x^n is exactly a number of at most 34 significant digits (without forming a huge power)."""
    import math
    neg, c, e = xp
    while c % 10 == 0:
        c //= 10
    if n < 0:
        twos = fives = 0
        r = c
        while r % 2 == 0:
            r //= 2
            twos += 1
        while r % 5 == 0:
            r //= 5
            fives += 1
        if r != 1:
            return False
        k = max(twos, fives)
        c = 2 ** (k - twos) * 5 ** (k - fives)
    if c == 1:
        return True
    if abs(n) * math.log10(c) > 35:
        return False
    return c ** abs(n) < 10 ** 34


def correctly_rounded(xp, yp):
    """(negative, coefficient, exponent) / 'inf' / '-inf' / 'zero+' 'zero-' / 'nan' / 'unresolved', for finite nonzero x, y."""
    x = frac(xp)
    y = frac(yp)
    negative = False
    if x < 0:
        if y.denominator != 1:
            return "nan"
        negative = y.numerator % 2 != 0
        x = -x
    if x == 1:
        return (negative, 10 ** 33, -33)
    if y.denominator == 1 and abs(y.numerator) <= 1500:
        v = x ** y.numerator
        r = round_fraction(v)
        if r == "inf":
            return "-inf" if negative else "inf"
        if r[0] == 0:
            return "zero-" if negative else "zero+"
        return (negative, r[0], r[1])
    for dps in (160, 420):
        with mp.workdps(dps + 20):
            lv = mpmath.log10(mpf(x.numerator) / mpf(x.denominator)) * (mpf(y.numerator) / mpf(y.denominator))
            if lv > 6200:
                return "-inf" if negative else "inf"
            if lv < -6300:
                return "zero-" if negative else "zero+"
            v = mpf(x.numerator) / mpf(x.denominator)
            v = v ** (mpf(y.numerator) / mpf(y.denominator))
            whole, q, near = round_mpf(v, dps + 20)
        if whole == "inf":
            return "-inf" if negative else "inf"
        if not near:
            if whole == 0:
                return "zero-" if negative else "zero+"
            return (negative, whole, q)
        # near a midpoint: the midpoint below the rounded value or above it
        with mp.workdps(dps + 20):
            k = q
            scaled = v / mpf(10) ** k
            base = int(mpmath.floor(scaled))
        mid = (Fraction(2 * base + 1, 2)) * Fraction(10) ** k
        if exact_midpoint(x, y, mid):
            r = round_fraction(mid)
            return (negative, r[0], r[1])
    return "unresolved"


def value_of(p):
    if isinstance(p, str):
        return p
    neg, c, e = p
    if c == 0:
        return "zero-" if neg else "zero+"
    while c % 10 == 0:
        c //= 10
        e += 1
    return (neg, c, e)


def normal(r):
    if isinstance(r, str):
        return r
    neg, c, e = r
    while c % 10 == 0 and c:
        c //= 10
        e += 1
    return (neg, c, e)


def ulps(got, expect):
    """|got - expect| in units of the last place of the correctly rounded value (finite nonzero expect)."""
    if isinstance(got, str) or isinstance(expect, str):
        return None
    neg, c, e = expect
    unit = Fraction(10) ** e  # expect has a 34-digit coefficient or is subnormal
    return abs(frac(got) - frac(expect)) / unit


def ieee_special(xp, yp):
    """IEEE 754 pow for the special classes, as (sign, kind) with kind in zero, one, inf, nan."""
    def cls(p):
        if p == "nan":
            return "nan", None
        if p in ("inf", "-inf"):
            return "inf", p == "-inf"
        neg, c, e = p
        return ("zero" if c == 0 else "finite"), neg
    xk, xneg = cls(xp)
    yk, yneg = cls(yp)
    if yk == "zero":
        return "one"
    if xk == "finite" and frac(xp) == 1:
        return "one"
    if xk == "nan" or yk == "nan":
        return "nan"
    yv = None if yk == "inf" else frac(yp)
    odd = yv is not None and yv.denominator == 1 and yv.numerator % 2 != 0
    if xk == "zero":
        if yk == "inf":
            return "inf+" if yneg else "zero+"
        if yv < 0:
            return ("inf-" if (xneg and odd) else "inf+")
        return "zero-" if (xneg and odd) else "zero+"
    if xk == "inf":
        if yk == "inf":
            return "zero+" if yneg else "inf+"
        if yv < 0:
            return "zero-" if (xneg and odd) else "zero+"
        return "inf-" if (xneg and odd) else "inf+"
    # finite nonzero x, infinite y
    ax = abs(frac(xp))
    if ax == 1:
        return "one"
    if (ax > 1) != bool(yneg):
        return "inf+"
    return "zero+"


def kind_of(p):
    if p == "nan":
        return "nan"
    if p == "inf":
        return "inf+"
    if p == "-inf":
        return "inf-"
    neg, c, e = p
    if c == 0:
        return "zero-" if neg else "zero+"
    if frac(p) == 1:
        return "one"
    return "finite"


def check(new_path, old_path, prefix):
    news = [l.rstrip("\n").split("\t") for l in open(new_path) if l.strip()]
    olds = [l.rstrip("\n").split("\t") for l in open(old_path) if l.strip()]
    assert len(news) == len(olds), (len(news), len(olds))
    stats = collections.defaultdict(lambda: collections.Counter())
    changes = collections.defaultdict(list)
    failures = []
    for nrow, orow in zip(news, olds):
        cls, xt, yt, nt, nint = nrow
        _, xo, yo, ot, oint = orow
        assert (xt, yt) == (xo, yo)
        st = stats[cls]
        st["cases"] += 1
        xp, yp, np_, op = parse(xt), parse(yt), parse(nt), parse(ot)
        special = isinstance(xp, str) or isinstance(yp, str) or xp[1] == 0 or yp[1] == 0
        if nint != "-" and nint != nt and not special:
            failures.append(("int-overload-differs", cls, xt, yt, nt, nint))
            st["int_overload_differs"] += 1
        if special:
            # The special cases are kept as they were: the new result must be the old one, bit for bit. Where both
            # differ from IEEE 754's pow it is recorded (a question of semantics for the owner, not changed here).
            expect = ieee_special(xp, yp)
            if nt != ot:
                failures.append(("special-changed", cls, xt, yt, nt, ot))
                st["special_wrong"] += 1
            else:
                st["ok"] += 1
            if kind_of(op) != expect:
                st["old_special_wrong"] += 1
                changes[cls + "-ieee"].append((xt, yt, ot, nt, "old and new " + kind_of(op) + ", IEEE 754 " + expect
                                               + (f"; pow(x, Int) gives {nint}" if nint != "-" else "")))
            continue
        cr = correctly_rounded(xp, yp)
        if cr == "unresolved":
            failures.append(("unresolved", cls, xt, yt, nt, ""))
            st["unresolved"] += 1
            continue
        if cr == "nan":
            good = np_ == "nan"
        elif cr in ("inf", "-inf"):
            good = nt == cr
        elif cr in ("zero+", "zero-"):
            good = value_of(np_) == cr
        else:
            good = normal(np_) == normal(cr) if not isinstance(np_, str) else False
        if not good:
            failures.append(("value", cls, xt, yt, nt, str(cr)))
            st["value_wrong"] += 1
            continue
        st["ok"] += 1
        # encoding rule
        whole = yp[2] >= 0 or (yp[1] % (10 ** (-yp[2])) == 0)
        n = int(frac(yp)) if whole else None
        old_exact = False
        if not isinstance(op, str) and not isinstance(cr, str) and whole and op[1] != 0:
            old_exact = power_fits(xp, n) and frac(op) == frac(xp) ** n
        must_match_old = (whole and n in (0, 1, 2, -1)) or old_exact or (frac(yp) == Fraction(1, 2))
        if must_match_old:
            if nt != ot:
                failures.append(("encoding-old", cls, xt, yt, nt, ot))
                st["encoding_wrong"] += 1
        elif not isinstance(np_, str) and np_[1] != 0:
            if len(str(np_[1])) != 34 and np_[2] != EMIN_Q:
                failures.append(("encoding-34", cls, xt, yt, nt, ""))
                st["encoding_wrong"] += 1
        # old against the correctly rounded value
        if nt != ot:
            if isinstance(cr, str) or isinstance(op, str):
                changes[cls].append((xt, yt, ot, nt, f"old {ot}"))
                st["changed"] += 1
                continue
            u = ulps(op, cr)
            if u == 0:
                st["changed_encoding_only"] += 1
                changes[cls].append((xt, yt, ot, nt, "encoding only (same value)"))
            else:
                st["changed_value"] += 1
                changes[cls].append((xt, yt, ot, nt, f"{float(u):.4f}"))
            st["changed"] += 1
        if not isinstance(cr, str) and not isinstance(op, str):
            u = ulps(op, cr)
            if u is not None:
                st["old_max_ulps_x1e4"] = max(st["old_max_ulps_x1e4"], int(u * 10000))
                if u > 0:
                    st["old_not_cr"] += 1
    with open(prefix + "-summary.txt", "w") as f:
        f.write("class cases ok value_wrong encoding_wrong special_wrong unresolved int_overload_differs changed "
                "changed_value changed_encoding_only old_not_cr old_max_ulps old_special_wrong\n")
        for cls in sorted(stats):
            st = stats[cls]
            f.write(f"{cls} {st['cases']} {st['ok']} {st['value_wrong']} {st['encoding_wrong']} {st['special_wrong']} "
                    f"{st['unresolved']} {st['int_overload_differs']} {st['changed']} {st['changed_value']} "
                    f"{st['changed_encoding_only']} {st['old_not_cr']} {st['old_max_ulps_x1e4'] / 10000:.4f} "
                    f"{st['old_special_wrong']}\n")
    with open(prefix + "-failures.txt", "w") as f:
        for item in failures:
            f.write("\t".join(str(t) for t in item) + "\n")
    with open(prefix + "-changes.tsv", "w") as f:
        f.write("class\tx\ty\told\tnew\told_error_ulps_or_note\n")
        for cls in sorted(changes):
            for item in changes[cls]:
                f.write(cls + "\t" + "\t".join(item) + "\n")
    print(open(prefix + "-summary.txt").read())
    print(f"{len(failures)} failures")


def ratio(est_path, prefix):
    worst = collections.defaultdict(lambda: [0.0, "", 0, 0, 0])
    rows = open(prefix + "-rows.tsv", "w")
    with open(est_path) as f:
        for line in f:
            fields = line.rstrip("\n").split("\t")
            if len(fields) < 2:
                continue
            xp, yp = parse(fields[0]), parse(fields[1])
            x = abs(frac(xp))
            y = frac(yp)
            for part in fields[2:]:
                w = part.split(" ")
                kind = w[0]
                sign, exp, hi, mid, lo, shift, bits, decided = w[1], int(w[2]), int(w[3]), int(w[4]), int(w[5]), int(w[6]), int(w[7]), int(w[8])
                with mp.workdps(200):
                    words = mpf(hi) * mpf(2) ** 128 + mpf(mid) * mpf(2) ** 64 + mpf(lo)
                    v = words / mpf(2) ** 192 * mpf(2) ** exp * mpf(10) ** shift
                    if sign == "-":
                        v = -v
                    xm = mpf(x.numerator) / mpf(x.denominator)
                    ym = mpf(y.numerator) / mpf(y.denominator)
                    exact = xm ** ym
                    r = abs(v - exact) / (abs(exact) * mpf(2) ** (-bits))
                key = kind
                wv = worst[key]
                wv[2] += 1
                wv[3] += decided
                rf = float(r)
                if rf > wv[0]:
                    wv[0] = rf
                    wv[1] = f"{fields[0]} {fields[1]} bits {bits}"
                if rf >= 0.5:
                    wv[4] += 1
                rows.write(f"{fields[0]}\t{fields[1]}\t{kind}\t{bits}\t{shift}\t{decided}\t{rf:.6g}\n")
    rows.close()
    with open(prefix + "-ratio.txt", "w") as f:
        for key in sorted(worst):
            wv = worst[key]
            f.write(f"{key}: {wv[2]} estimates, {wv[3]} decided, max error/bound {wv[0]:.4f} at {wv[1]}; at or above 0.5: {wv[4]}\n")
    print(open(prefix + "-ratio.txt").read())


if __name__ == "__main__":
    if sys.argv[1] == "check":
        check(sys.argv[2], sys.argv[3], sys.argv[4])
    else:
        ratio(sys.argv[2], sys.argv[3])
