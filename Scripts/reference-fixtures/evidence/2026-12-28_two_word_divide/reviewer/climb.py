import math, random, sys
sys.path.insert(0, '.')
from dwdiv import div2, err_u2, normalized, fast_sum
rng = random.Random(int(sys.argv[1]))
def make(m, e, lf):
    h = math.ldexp(1 + m / 2**52, e)
    l = lf * math.ulp(h)
    return fast_sum(h, l)
def score(s):
    xh, xl = make(s[0], 0, s[1]); yh, yl = make(s[2], 0, s[3])
    if not (normalized(xh, xl) and normalized(yh, yl)): return -1
    zh, zl = div2(xh, xl, yh, yl)
    return float(err_u2(xh, xl, yh, yl, zh, zl))
best_all = (0, None)
for r in range(int(sys.argv[2])):
    s = [rng.getrandbits(52), rng.uniform(-.5, .5), rng.getrandbits(52), rng.uniform(-.5, .5)]
    if rng.random() < .5: s[0] = rng.getrandbits(20)          # small x mantissa
    if rng.random() < .5: s[2] = (1 << 52) - 1 - rng.getrandbits(20)  # large y mantissa
    cur = score(s)
    for it in range(400):
        t = list(s)
        k = rng.randrange(4)
        if k in (0, 2):
            t[k] ^= 1 << rng.randrange(52) if rng.random() < .7 else rng.getrandbits(52)
            t[k] &= (1 << 52) - 1
        else:
            t[k] = rng.choice([.5, -.5, rng.uniform(-.5, .5), t[k] + rng.gauss(0, .02)])
            t[k] = max(-.5, min(.5, t[k]))
        v = score(t)
        if v >= cur: s, cur = t, v
    if cur > best_all[0]: best_all = (cur, list(s))
print(best_all[0], best_all[1])
