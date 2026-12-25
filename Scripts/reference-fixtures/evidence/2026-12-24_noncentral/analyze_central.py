import json, sys
from mpmath import mp, mpf, floor, log10, log
mp.dps = 60
fx = json.load(open(sys.argv[1])); thr = float(sys.argv[3]) if len(sys.argv) > 3 else 50; top = int(sys.argv[4]) if len(sys.argv) > 4 else 25
def band(fn, a):
    s = max(float(a[0]), float(a[1])) if fn == 'betaI' else float(a[0])
    for hi, name in [(3, 'a shape < 3'), (32, 'b 3 to 32'), (320, 'c 32 to 320'), (1200, 'd 320 to 1200')]:
        if s < hi: return name
    return 'e 1200 and above'
worst = {}; over = []; n = {}; bad = []
for line in open(sys.argv[2]):
    kind, idx, fn, args, got = line.rstrip('\n').split('\t')[:5]
    c = fx['cases'][int(idx)]; a = args.split(',')
    exp = mpf(c['value'])
    k = (kind, fn, band(fn, a)); n[k] = n.get(k, 0) + 1
    if got in ('nan', 'THREW', 'PARSE', 'inf', '-nan'):
        bad.append((kind, fn, args, got)); continue
    g = mpf(got)
    if kind == 'D' and abs(exp) < mpf('2.3e-308'): continue
    u = mpf(2) ** (int(floor(log(abs(exp), 2))) - 52) if kind == 'D' else mpf(10) ** (int(floor(log10(abs(exp)))) - 33)
    e = abs(g - exp) / u
    if k not in worst or e > worst[k][0]: worst[k] = (e, abs(g - exp) / abs(exp), args)
    if e > thr: over.append((float(e), kind, fn, args, float(exp)))
for k in sorted(worst):
    print('%s %-7s %-18s n=%-4d worst %10.1f units rel %.2e at %s' % (k[0], k[1], k[2][2:], n[k], float(worst[k][0]), float(worst[k][1]), worst[k][2]))
print('failed:', len(bad), bad[:12])
over.sort(reverse=True)
print('over %g units: %d' % (thr, len(over)))
for o in over[:top]: print('  %.0f %s %s %s value %.3g' % o)
