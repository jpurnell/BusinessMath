"""Series against integral in the alternating region: analyze_left.py fixture dump [limitD limitQ]
Per type: the walk's error in units in the last place by band of its cancellation, the integral's error and cost."""
import json, sys
from mpmath import mp, mpf, floor, log10, log
mp.dps = 60
fx = json.load(open(sys.argv[1]))
bands = [1.5, 2, 3, 4, 6, 8, 12, 16, 24, 32, 64, 128, 1e3, 1e6, 1e300]
def units(kind, got, exp):
    if got in ('THREW', 'nan', 'inf'): return float('inf')
    g = mpf(got)
    if kind == 'D': u = max(mpf(2) ** (int(floor(log(abs(exp), 2))) - 52), mpf(2) ** -1074)
    else: u = max(mpf(10) ** (int(floor(log10(abs(exp)))) - 33), mpf(10) ** -6176)
    return float(abs(g - exp) / u)
rows = {'D': [], 'Q': []}
for line in open(sys.argv[2]):
    kind, idx, args, walk, cancel, integral, nodes, halvings = line.rstrip('\n').split('\t')
    c = fx['cases'][int(idx)]
    exp = mpf(c['doubleValue'] if kind == 'D' and 'doubleValue' in c else c['value'])
    cn = float('inf') if cancel in ('inf', 'nan') else float(cancel)
    rows[kind].append((cn, units(kind, walk, exp), units(kind, integral, exp), int(nodes), int(halvings), args))
for kind in 'DQ':
    r = rows[kind]
    if not r: continue
    print('== %s: %d cases; integral worst %.2f units at %s; nodes mean %.0f max %d; halvings mean %.2f' % (
        kind, len(r), max(x[2] for x in r), max(r, key=lambda x: x[2])[5], sum(x[3] for x in r) / len(r), max(x[3] for x in r), sum(x[4] for x in r) / len(r)))
    low = 0
    for b in bands:
        sel = [x for x in r if low < x[0] <= b]
        if sel:
            w = max(sel, key=lambda x: x[1])
            print('  cancellation (%g, %g]: n=%-4d walk worst %10.2f units (cancel %.3g at %s); units/cancel worst %.3f; integral worst %.2f' % (
                low, b, len(sel), w[1], w[0], w[5], max(x[1] / x[0] for x in sel), max(x[2] for x in sel)))
        low = b
