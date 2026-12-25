"""Largest relative error (absolute over `scale` where a case has one) per type and function: maxrel.py fixture dump"""
import json, sys
from mpmath import mp, mpf
mp.dps = 60
fx = json.load(open(sys.argv[1])); worst = {}
for line in open(sys.argv[2]):
    p = line.rstrip('\n').split('\t'); kind, idx, fn, args, got = p[:5]
    c = fx['cases'][int(idx)]
    if kind == 'D' and c.get('belowDouble'): continue
    exp = mpf(c['doubleValue'] if kind == 'D' and 'doubleValue' in c else c['value'])
    k = (kind, fn)
    if got in ('nan', 'THREW', 'PARSE', 'inf', '-nan'):
        worst[k] = (mpf('inf'), args); continue
    sc = c.get('scale')
    e = abs(mpf(got) - exp) / (mpf(sc) if sc else abs(exp))
    if k not in worst or e > worst[k][0]: worst[k] = (e, args)
for k in sorted(worst): print('  %s %-15s %.3e at %s' % (k[0], k[1], float(worst[k][0]), worst[k][1][:60]))
