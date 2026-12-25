"""Worst error per type and function, in units in the last place (subnormal spacing below the smallest normal): analyze2.py fixture dump [threshold] [top]"""
import json, sys
from mpmath import mp, mpf, floor, log10, log
mp.dps = 60
fx = json.load(open(sys.argv[1])); thr = float(sys.argv[3]) if len(sys.argv) > 3 else 20; top = int(sys.argv[4]) if len(sys.argv) > 4 else 15
worst = {}; over = []; n = {}; bad = []; t = {}
for line in open(sys.argv[2]):
    p = line.rstrip('\n').split('\t'); kind, idx, fn, args, got = p[:5]
    c = fx['cases'][int(idx)]
    exp = mpf(c['doubleValue'] if kind == 'D' and 'doubleValue' in c else c['value'])
    k = (kind, fn); n[k] = n.get(k, 0) + 1; t[k] = t.get(k, 0) + (float(p[5]) if len(p) > 5 else 0)
    if got in ('nan', 'THREW', 'PARSE', 'inf', '-nan'):
        bad.append((kind, fn, args, got)); continue
    g = mpf(got)
    if kind == 'D':
        u = max(mpf(2) ** (int(floor(log(abs(exp), 2))) - 52), mpf(2) ** -1074)
    else:
        u = max(mpf(10) ** (int(floor(log10(abs(exp)))) - 33), mpf(10) ** -6176)
    sc = c.get('scale')
    e = abs(g - exp) / u if not sc else abs(g - exp) / mpf(sc) / (mpf(2) ** -52 if kind == 'D' else mpf(10) ** -33)
    if k not in worst or e > worst[k][0]: worst[k] = (e, abs(g - exp) / abs(exp), args)
    if e > thr: over.append((float(e), kind, fn, args, float(exp) if exp > mpf('1e-300') else 0.0))
for k in sorted(worst):
    print('%s %-15s n=%-4d worst %10.1f units rel %.2e at %-40s time %.1f s' % (k[0], k[1], n[k], float(worst[k][0]), float(worst[k][1]), worst[k][2][:40], t[k]))
print('failed:', len(bad), bad[:14])
over.sort(reverse=True)
print('over %g units: %d' % (thr, len(over)))
for o in over[:top]: print('  %.0f %s %s %s value %.3g' % o)
