"""Inside the guard, second words that are subnormal (partial underflow of e): Dekker vs fused, bitwise."""
import math, random, sys
sys.path.insert(0, sys.argv[1])
import check_exact_product as m
r = random.Random(11)
n = sub = dis = 0
for i in range(600000):
    ex = r.randint(-1022, 60)
    x = m.rnd_full(r, ex) if i % 2 else m.rnd_short(r, ex, r.randint(20, 53))
    y = math.ldexp(1.0, -960 + r.randint(0, 3)) / x
    y = m.rnd_short(r, math.frexp(y)[1] - 1, r.randint(20, 53)) * (1 if y > 0 else -1) if i % 3 == 0 else y
    for _ in range(r.randint(0, 3)): y = math.nextafter(y, math.inf)
    p, e = m.dekker(x, y)
    if not m.guard(x, y, p): continue
    n += 1
    _, ef, d = m.fused_exact(x, y)
    if e != 0 and abs(e) < 2.0**-1022: sub += 1
    if m.bits(e) != m.bits(ef) or m.Fraction(e) != d: dis += 1
print('inside', n, 'subnormal second words', sub, 'disagreements', dis)
