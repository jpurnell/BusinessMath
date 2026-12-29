"""Independent check: Dekker/Veltkamp exactProductBySplitting vs fused RN(xy - RN(xy)), bitwise, binary64.

Dekker is transcribed from doubleWordArithmetic.swift @ 040c9bf9 (split lines 130-135, product lines 198-210).
Fused second word computed two ways: exactly with Fraction then correctly rounded (float(Fraction)), and math.fma.
Guard transcribed from fusedProductIsSafe (lines 189-194).
Seeded (random.Random(seed)) so it is reproducible.
"""
import math, random, struct, sys
from fractions import Fraction
from multiprocessing import Pool

C = 134217729.0
LIM = math.ldexp(1.0, 960)
FLO = math.ldexp(1.0, -960)

def bits(v):
    return struct.unpack('<Q', struct.pack('<d', v))[0]

def split(x):
    scaled = C * x
    gap = scaled - x
    high = scaled - gap
    return high, x - high

def dekker(x, y):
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

def fused_exact(x, y):
    p = x * y
    d = Fraction(x) * Fraction(y) - Fraction(p)
    return p, float(d), d

def guard(x, y, p):
    s = abs(p)
    return s >= FLO and s <= LIM and abs(x) <= LIM and abs(y) <= LIM

def rnd_full(r, e):
    m = 1.0 + r.getrandbits(52) * 2.0**-52
    v = math.ldexp(m, e)
    return -v if r.getrandbits(1) else v

def rnd_short(r, e, w):
    m = r.getrandbits(w) | 1 | (1 << (w - 1))
    v = math.ldexp(float(m), e - w + 1)
    return -v if r.getrandbits(1) else v

def gen(seed, n):
    r = random.Random(seed)
    for i in range(n):
        c = i % 14
        if c == 0:  # random anywhere inside guard-ish
            ex = r.randint(-1022, 960); ey = r.randint(max(-1022, -960 - ex - 2), min(960, 960 - ex + 1))
            yield c, rnd_full(r, ex), rnd_full(r, ey)
        elif c == 1:  # powers of two and neighbours
            ex = r.randint(-1000, 960); ey = r.randint(max(-1022, -962 - ex), min(960, 961 - ex))
            x = math.ldexp(1.0, ex); y = math.ldexp(1.0, ey)
            for _ in range(r.randint(0, 3)): x = math.nextafter(x, r.choice([0.0, math.inf]))
            for _ in range(r.randint(0, 3)): y = math.nextafter(y, r.choice([0.0, math.inf]))
            if r.getrandbits(1): x = -x
            if r.getrandbits(1): y = -y
            yield c, x, y
        elif c == 2:  # all-ones mantissa times random / all-ones
            ex = r.randint(-900, 900); ey = r.randint(max(-1022, -960 - ex), min(960, 959 - ex))
            x = math.ldexp(float(2**53 - 1), ex - 52)
            y = math.ldexp(float(2**53 - 1), ey - 52) if r.getrandbits(1) else rnd_full(r, ey)
            yield c, (-x if r.getrandbits(1) else x), y
        elif c == 3:  # operands at 2^+-960 edges
            x = math.ldexp(1.0, 960) if r.getrandbits(1) else math.nextafter(LIM, 0.0)
            x = rnd_full(r, 959) if r.getrandbits(2) == 0 else x
            ey = r.randint(-1022, 0)
            y = rnd_full(r, ey) if r.getrandbits(1) else math.ldexp(1.0, ey)
            yield c, (-x if r.getrandbits(1) else x), y
        elif c == 4:  # product near 2^-960 edge
            ex = r.randint(-1022, 60); target = -960 + r.randint(-2, 2)
            x = rnd_full(r, ex)
            y = math.ldexp(1.0, target) / x
            for _ in range(r.randint(0, 4)): y = math.nextafter(y, r.choice([0.0, math.inf, -math.inf]))
            if abs(y) <= LIM: yield c, x, y
            else: yield c, x, rnd_full(r, 0)
        elif c == 5:  # product near 2^960 edge
            ex = r.randint(0, 960); target = 960 + r.randint(-2, 1)
            x = rnd_full(r, ex)
            y = math.ldexp(1.0, target) / x
            for _ in range(r.randint(0, 4)): y = math.nextafter(y, r.choice([0.0, math.inf, -math.inf]))
            yield c, x, y
        elif c == 6:  # xy just below power of two: RN rounds up to next binade
            ex = r.randint(-450, 450)
            x = rnd_full(r, ex)
            k = r.randint(-400, 400)
            y = math.ldexp(1.0, k) / x
            y = math.nextafter(y, 0.0) if r.getrandbits(1) else y
            for _ in range(r.randint(0, 2)): y = math.nextafter(y, r.choice([0.0, math.inf]))
            yield c, x, y
        elif c == 7:  # few-bit / 26-27-bit significands (exact products, split boundaries, ties)
            w1 = r.choice([1, 2, 25, 26, 27, 28, 52, 53, r.randint(1, 53)]); w2 = r.choice([1, 26, 27, 28, 53, r.randint(1, 53)])
            ex = r.randint(-480, 480); ey = r.randint(-480, 480)
            yield c, rnd_short(r, ex, w1), rnd_short(r, ey, w2)
        elif c == 8:  # ties: product of two odd 27-bit ints is 53-54 bits; force 54-bit odd -> exact half-ulp ties
            while True:
                a = r.getrandbits(27) | (1 << 26) | 1; b = r.getrandbits(28) | (1 << 27) | 1
                if (a * b).bit_length() == 54: break
            sx = r.randint(-400, 400); sy = r.randint(-400, 400)
            x = math.ldexp(float(a), sx); y = math.ldexp(float(b), sy)
            yield c, (-x if r.getrandbits(1) else x), (-y if r.getrandbits(1) else y)
        elif c == 9:  # cancellation in splitting: values near 2^k(1 +- 2^-27), mantissa bit 26/27 patterns
            e = r.randint(-400, 400)
            m = 1.0 + r.choice([2.0**-26, 2.0**-27, 2.0**-27 + 2.0**-52, 2.0**-26 - 2.0**-52, 1 - 2.0**-27, 1 - 2.0**-26, 0.5 + 2.0**-27, 0.5 - 2.0**-27])
            m += r.getrandbits(r.randint(0, 25)) * 2.0**-52
            x = math.ldexp(m, e); y = rnd_full(r, r.randint(-400, 400)) if r.getrandbits(1) else math.ldexp(1.0 + r.choice([2.0**-27, 1 - 2.0**-27]) + r.getrandbits(20) * 2.0**-52, r.randint(-400, 400))
            yield c, (-x if r.getrandbits(1) else x), y
        elif c == 10:  # squares and neighbour products
            x = rnd_full(r, r.randint(-479, 479))
            yield c, x, (x if r.getrandbits(1) else math.nextafter(x, math.inf))
        elif c == 11:  # subnormal operand with huge partner (still inside guard)
            x = struct.unpack('<d', struct.pack('<Q', r.getrandbits(52) | 1))[0]
            if r.getrandbits(1): x = -x
            ey = r.randint(62, 960)
            yield c, x, rnd_full(r, ey)
        elif c == 12:  # exactly representable products with negative p (signed-zero check)
            x = rnd_short(r, r.randint(-400, 400), r.randint(1, 26)); y = rnd_short(r, r.randint(-400, 400), r.randint(1, 27))
            yield c, -abs(x), abs(y)
        else:  # ordinary hot path
            yield c, rnd_full(r, r.randint(-64, 64)), rnd_full(r, r.randint(-64, 64))

def work(args):
    seed, n = args
    inside = 0; dis = []; per = [0] * 14; dekker_not_exact = 0; fma_mismatch = 0; negzero = 0; zero_e = 0
    for c, x, y in gen(seed, n):
        p, e = dekker(x, y)
        if not guard(x, y, p):
            continue
        inside += 1; per[c] += 1
        pf, ef, d = fused_exact(x, y)
        if Fraction(ef) != d: dekker_not_exact += 1000000  # fused not exact: theorem violated
        if Fraction(e) != d: dekker_not_exact += 1
        mf = math.fma(x, y, -p)
        if bits(mf) != bits(ef): fma_mismatch += 1
        if e == 0:
            zero_e += 1
            if math.copysign(1.0, e) < 0: negzero += 1
        if bits(p) != bits(pf) or bits(e) != bits(ef):
            if len(dis) < 10: dis.append((c, x.hex(), y.hex(), e.hex(), ef.hex()))
    return inside, dis, per, dekker_not_exact, fma_mismatch, negzero, zero_e

def outside_check(seed, n):
    r = random.Random(seed)
    tot = 0; acc = 0
    specials = [math.nan, -math.nan, math.inf, -math.inf, 0.0, -0.0]
    for x in specials:
        for y in specials + [1.0, 2.0**900, 2.0**-900]:
            if guard(x, y, x * y) or guard(y, x, y * x): acc += 1
            tot += 1
    for i in range(n):
        k = i % 5
        if k == 0:  # operand just above 2^960
            x = math.nextafter(LIM, math.inf) if r.getrandbits(1) else rnd_full(r, r.randint(960, 1023)); y = rnd_full(r, r.randint(-1022, -60))
        elif k == 1:  # product just below 2^-960
            x = rnd_full(r, r.randint(-500, 0)); y = math.nextafter(math.ldexp(1.0, -960) / x, 0.0)
            if abs(x * y) >= FLO: continue
        elif k == 2:  # product just above 2^960
            x = rnd_full(r, r.randint(1, 900)); y = math.nextafter(math.ldexp(1.0, 960) / x, math.inf)
            if abs(x * y) <= LIM: y = math.nextafter(y, math.inf)
            if abs(x * y) <= LIM: continue
        elif k == 3:
            x = rnd_full(r, r.randint(-1022, -500)); y = rnd_full(r, r.randint(-1022, -470))
        else:
            x = rnd_full(r, r.randint(-1022, 1023)); y = r.choice([math.nan, math.inf, -math.inf, 0.0, -0.0])
        tot += 1
        if guard(x, y, x * y): acc += 1
    return tot, acc

if __name__ == '__main__':
    total = int(sys.argv[1]) if len(sys.argv) > 1 else 3_500_000
    chunks = 64
    with Pool() as pool:
        res = pool.map(work, [(1000 + i, total // chunks) for i in range(chunks)])
    inside = sum(r[0] for r in res); dis = [d for r in res for d in r[1]]
    per = [sum(r[2][c] for r in res) for c in range(14)]
    print('generated', total, 'inside guard', inside)
    print('per category inside', per)
    print('bitwise disagreements (p,e)', len(dis), dis[:10])
    print('dekker e != exact xy-p (x1) / fused not exact (x1e6):', sum(r[3] for r in res))
    print('math.fma vs Fraction-rounded mismatch:', sum(r[4] for r in res))
    print('zero second words:', sum(r[6] for r in res), 'of which -0 in Dekker:', sum(r[5] for r in res))
    tot, acc = outside_check(7, 400_000)
    print('outside-guard probes', tot, 'accepted by guard (must be 0):', acc)
