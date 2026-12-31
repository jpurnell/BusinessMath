#!/usr/bin/env python3
"""CallableBond.price as it was written before 2026-12-24, reproduced in float to find its defects.

Prints, for the probe bond (issued, maturing and valued at 600,000,000, 915,000,000 and 700,000,000 seconds from the reference date:
2020-01-06, 2029-12-30 and 2023-03-08, 5% semiannual, rate 3% + 1%,
volatility 0.1, 50 steps), the steps at which each flow was counted and the price: 1158.2253262240492, the value the
Swift code returned bit for bit. Every coupon is counted at two steps, and the face is the terminal value only.

    python3 callable_tree_before.py
"""
import math, datetime as dt
REF = datetime_ref = dt.datetime(2001,1,1,tzinfo=dt.timezone.utc)
def d(s): return REF + dt.timedelta(seconds=s)
def sec(x): return (x-REF).total_seconds()
def add_months(x, n):
    m = x.month - 1 + n; y = x.year + m // 12; m = m % 12 + 1
    import calendar; day = min(x.day, calendar.monthrange(y, m)[1])
    return x.replace(year=y, month=m, day=day)
def schedule(issue, maturity, asof, face, rate, m):
    flows=[]; cur=issue
    while cur < maturity:
        cur = add_months(cur, 12//m)
        if cur <= maturity and cur > asof: flows.append((cur, face*rate/m, 'c'))
    if maturity > asof: flows.append((maturity, face, 'p'))
    flows.sort(key=lambda f: f[0]); return flows
def current_price(issue, maturity, asof, face, rate, m, r, s, sigma, calls, steps=50, trace=False):
    ti = sec(maturity) - sec(asof)
    T = int(ti) / ((365 + 0.25) * 24 * 3600)
    if T <= 0: return face
    dtt = T/steps; total=r+s; shift=sigma*math.sqrt(dtt); p=0.5
    flows = schedule(issue, maturity, asof, face, rate, m)
    dts = ti/steps
    tree=[[0.0]*(steps+1) for _ in range(steps+1)]
    for i in range(steps+1): tree[i][steps] = flows[-1][1]
    used={}
    for j in reversed(range(steps)):
        cd = sec(asof) + j*dts
        cf = 0.0
        for f in flows:
            if abs(sec(f[0]) - cd) < dts:
                cf = f[1]; used.setdefault(f[0],[]).append(j); break
        cp=None
        for (cdate, cprice) in calls:
            if abs(sec(cdate)-cd) < dts: cp=cprice; break
        for i in range(j+1):
            rate_ = total + shift*((j-i)-i)
            sr = rate_ if rate_ > 0.001 else 0.001
            v = (p*tree[i][j+1] + (1-p)*tree[i+1][j+1]) * math.exp(-sr*dtt) + cf
            if cp is not None: v = min(v, cp)
            tree[i][j]=v
    if trace:
        for k,v in sorted(used.items()): print("  flow", k.date(), "counted at steps", v)
        missing=[f for f in flows if f[0] not in used]
        print("  flows never counted at a step:", [(f[0].date(), f[1], f[2]) for f in missing])
    return tree[0][0]
if __name__ == "__main__":
    issue=d(600_000_000); mat=d(915_000_000); asof=d(700_000_000)
    print("current model, no effective call:", current_price(issue, mat, asof, 1000, 0.05, 2, 0.03, 0.01, 0.1, [], trace=True))
    print("current model, sigma 0, no call:", current_price(issue, mat, asof, 1000, 0.05, 2, 0.03, 0.01, 0.0, []))
    flows=schedule(issue, mat, asof, 1000, 0.05, 2)
    t=lambda x: (sec(x)-sec(asof))/86400/365
    print("continuous at 4%, ACT/365:", sum(f[1]*math.exp(-0.04*t(f[0])) for f in flows))
