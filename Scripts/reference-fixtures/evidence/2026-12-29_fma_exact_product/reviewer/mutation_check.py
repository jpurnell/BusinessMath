"""Sanity: the comparison can fail. Widen the guard and count disagreements in the classes it then admits."""
import math, random, sys
sys.path.insert(0, sys.argv[1])
import check_exact_product as m
r = random.Random(5)
def count(xs):
    n = d = 0
    for x, y in xs:
        p, e = m.dekker(x, y); pf, ef, _ = m.fused_exact(x, y); n += 1
        if m.bits(e) != m.bits(ef): d += 1
    return n, d
# products below D1 (exponent sum < -970), nonzero
under = [(m.rnd_full(r, r.randint(-1022, -500)), m.rnd_full(r, r.randint(-560, -450))) for _ in range(200000)]
under = [(x, y) for x, y in under if x*y != 0 and math.frexp(x)[1] + math.frexp(y)[1] - 2 < -970]
print('below -970:', count(under))
big = [(m.rnd_full(r, r.randint(997, 1010)), m.rnd_full(r, r.randint(-600, -20))) for _ in range(50000)]
print('operand >= 2^997:', count(big))
zeros = [(a, b) for a in (0.0, -0.0) for b in (3.0, -3.0, 0.0, -0.0)] + [(b, a) for a in (0.0, -0.0) for b in (3.0, -3.0)]
print('zero operands:', [(x, y, m.dekker(x, y)[1], m.fused_exact(x, y)[1], math.fma(x, y, -(x*y))) for x, y in zeros])
