import math, random, sys
sys.path.insert(0, '.')
from dwdiv import div2, err_u2, normalized, fast_sum
def make(m, lf):
    h = 1 + m / 2**52; return fast_sum(h, lf * math.ulp(h))
xh, xl = make(747916455356775, 0.24183665490019524); yh, yl = make(113583023628350, -0.45965394253936526)
z = div2(xh, xl, yh, yl)
print("worst found:", [v.hex() for v in (xh, xl, yh, yl)], float(err_u2(xh, xl, yh, yl, *z)))
# subnormal second words inside (A)
rng = random.Random(5); w = 0
for i in range(50000):
    e1, e2 = rng.randint(-900, 900), rng.randint(-900, 900)
    if abs(e1 - e2) > 900: continue
    xh = math.ldexp(1 + rng.random(), e1) * rng.choice([1, -1]); yh = math.ldexp(1 + rng.random(), e2) * rng.choice([1, -1])
    xl = rng.choice([5e-324, -5e-324, 0.0, math.ldexp(rng.random(), -1060)]); yl = rng.choice([5e-324, -5e-324, math.ldexp(rng.random(), -1065)])
    z = div2(xh, xl, yh, yl); w = max(w, float(err_u2(xh, xl, yh, yl, *z)))
print("subnormal lows inside (A): worst", w)
# edges of (A) and outside
for name, args in [("y = 0", (1.0, 0.0, 0.0, 0.0)), ("x=y=0", (0.0, 0.0, 0.0, 0.0)), ("x = 0", (0.0, 0.0, 3.0, 0.0)),
                   ("q = 2^1000 (finite)", (math.ldexp(1, 1000), 0.0, 1.0, 0.0)), ("q = 2^990", (math.ldexp(1.5, 990), 0.0, 1.0, 0.0)),
                   ("xh=2^-1000, y=3", (math.ldexp(1, -1000), 0.0, 3.0, 0.0)), ("xh=2^-1060, y=3", (math.ldexp(1.3, -1060), 0.0, 3.0, 0.0)),
                   ("yh subnormal", (1.0, 0.0, 5e-320, 0.0)), ("yl nan", (1.0, 0.0, 3.0, float('nan'))), ("xl inf", (1.0, float('inf'), 3.0, 0.0)),
                   ("y inf", (1.0, 0.0, float('inf'), 0.0))]:
    try:
        z = div2(*args)
        ok = all(math.isfinite(v) for v in args) and args[2] != 0 and args[0] != 0 and all(math.isfinite(v) for v in z)
        print(name, z, ("rel err u^2 = %.3g" % float(err_u2(*args, *z))) if ok else "")
    except Exception as ex:
        print(name, "EXC", ex)
