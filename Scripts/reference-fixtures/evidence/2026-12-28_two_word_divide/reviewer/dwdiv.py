#!/usr/bin/env python3
"""Independent reimplementation of divideByTwoDigits (doubleWordArithmetic.swift @115c76bf, lines 130-174, 214-219, 272-280)
in Python binary64 floats, checked against exact rationals. Usage: dwdiv.py N seed"""
import math, random, sys, struct
from fractions import Fraction

SPLITTER = 134217729.0
U2 = Fraction(1, 2 ** 106)


def split(x):
    scaled = SPLITTER * x
    gap = scaled - x
    high = scaled - gap
    return high, x - high


def exact_product(x, y):
    product = x * y
    lh, ll = split(x)
    rh, rl = split(y)
    highs = lh * rh
    first = highs - product
    cross1 = lh * rl
    cross2 = ll * rh
    lows = ll * rl
    second = first + cross1
    third = second + cross2
    return product, third + lows


def fast_sum(high, low):
    s = high + low
    rem = s - high
    return s, low - rem


def mul_dw_word(xh, xl, y):
    ph, pl = exact_product(xh, y)
    cross = xl * y
    low = pl + cross
    return fast_sum(ph, low)


def div2(xh, xl, yh, yl):
    first = xh / yh
    rh, rl = mul_dw_word(yh, yl, first)
    head_gap = xh - rh
    tail_gap = xl - rl
    rem = head_gap + tail_gap
    second = rem / yh
    return fast_sum(first, second)


def err_u2(xh, xl, yh, yl, zh, zl):
    x = Fraction(xh) + Fraction(xl)
    y = Fraction(yh) + Fraction(yl)
    z = Fraction(zh) + Fraction(zl)
    return abs(z * y - x) / abs(x) / U2


def normalized(h, l):
    return h + l == h and (l == 0 or abs(l) <= math.ulp(h) / 2)


def mk(h, rng, mode):
    u = math.ulp(h)
    if mode == 0:
        l = (rng.random() - 0.5) * u
    elif mode == 1:
        l = rng.choice([0.5, -0.5]) * u          # exact tie, |l| = ulp/2
    elif mode == 2:
        l = rng.choice([1, -1]) * (0.5 - 2 ** -30) * u
    elif mode == 3:
        l = 0.0
    else:
        l = (rng.random() - 0.5) * u * 2 ** -rng.randint(1, 50)
    s, t = fast_sum(h, l)
    return s, t


def lead(rng, e):
    m = 1 + rng.getrandbits(52) / 2 ** 52
    return rng.choice([1, -1]) * math.ldexp(m, e)


def gen(rng, i):
    cat = i % 7
    mx, my = rng.randint(0, 4), rng.randint(0, 4)
    if cat == 0:  # random
        xh, xl = mk(lead(rng, rng.randint(-300, 300)), rng, mx)
        yh, yl = mk(lead(rng, rng.randint(-300, 300)), rng, my)
    elif cat == 1:  # cancellation: x = y*t (+ perturbation)
        yh, yl = mk(lead(rng, rng.randint(-200, 200)), rng, my)
        t = lead(rng, rng.randint(-200, 200))
        xh, xl = mul_dw_word(yh, yl, t)
        k = rng.randint(0, 3)
        if k == 1:
            xh, xl = fast_sum(xh, xl + math.ulp(xl) if xl != 0 else math.ulp(xh) * 2 ** -40)
        elif k == 2:
            xh, xl = fast_sum(xh, xl - math.ulp(xh) * 2 ** -rng.randint(1, 52))
        elif k == 3:
            xh, xl = yh, yl
    elif cat == 2:  # near one
        def near():
            s = rng.randint(-6, 6)
            h = 1 + s * 2 ** -52 if s >= 0 else 1 + s * 2 ** -53
            return mk(h, rng, rng.randint(0, 4))
        xh, xl = near(); yh, yl = near()
    elif cat == 3:  # powers of two and all-ones mantissas
        def special():
            e = rng.randint(-50, 50)
            k = rng.randint(0, 2)
            if k == 0:
                h = math.ldexp(1.0, e)
            elif k == 1:
                h = math.ldexp(2 - 2 ** -52, e)
            else:
                h = math.ldexp(1 + 2 ** -52, e)
            return mk(rng.choice([1, -1]) * h, rng, rng.randint(0, 4))
        xh, xl = special(); yh, yl = special()
    elif cat == 4:  # mantissa of y large, x small mantissa -> t1 near the bottom of a binade (max relative eps1)
        yh, yl = mk(lead(rng, 0) * 0 + rng.choice([1, -1]) * (2 - rng.random() * 2 ** -20), rng, my)
        xh, xl = mk(rng.choice([1, -1]) * (1 + rng.random() * 2 ** -20), rng, mx)
    elif cat == 5:  # extreme exponents within (A)
        ex = rng.randint(-890, 890)
        ey = rng.randint(max(-890, ex - 890), min(890, ex + 890))
        xh, xl = mk(lead(rng, ex), rng, mx)
        yh, yl = mk(lead(rng, ey), rng, my)
    else:  # x/y such that t1 lands near a rounding tie: x = yh*(t + half ulp) approx
        yh, yl = mk(lead(rng, 0), rng, my)
        t = lead(rng, 0)
        mid = Fraction(t) + Fraction(math.ulp(t)) / 2 * rng.choice([1, -1])
        xr = mid * Fraction(yh)
        xh = float(xr)
        xl = float(xr - Fraction(xh))
        xh, xl = fast_sum(xh, xl)
    return cat, xh, xl, yh, yl


def main():
    n = int(sys.argv[1]); seed = int(sys.argv[2])
    rng = random.Random(seed)
    worst = {}
    bad = 0
    for i in range(n):
        cat, xh, xl, yh, yl = gen(rng, i)
        if xh == 0 or yh == 0 or not normalized(xh, xl) or not normalized(yh, yl):
            continue
        zh, zl = div2(xh, xl, yh, yl)
        if not normalized(zh, zl):
            bad += 1
            print("NOT NORMALIZED", [x.hex() for x in (xh, xl, yh, yl, zh, zl)])
        e = err_u2(xh, xl, yh, yl, zh, zl)
        if e > worst.get(cat, (Fraction(-1),))[0]:
            worst[cat] = (e, (xh, xl, yh, yl))
        if e > 14:
            print("PAST 14u^2", float(e), [x.hex() for x in (xh, xl, yh, yl)])
    for c in sorted(worst):
        e, ops = worst[c]
        print(c, f"{float(e):.4f}", [x.hex() for x in ops])
    print("overall", float(max(w[0] for w in worst.values())), "not normalized", bad)


if __name__ == "__main__":
    main()
