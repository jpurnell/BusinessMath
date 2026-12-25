"""calltree.py sample.txt [min_fraction] [needle]: the heaviest subtree of a `sample` call graph whose root line contains needle."""
import re, sys
f=sys.argv[1]; frac=float(sys.argv[2]) if len(sys.argv)>2 else 0.04; needle=sys.argv[3] if len(sys.argv)>3 else 'RealDecimal128'
lines=[]; on=False
for ln in open(f,errors='replace'):
    if ln.startswith('Call graph:'): on=True; continue
    if on and ln.startswith('Total number in stack'): break
    if on:
        m=re.match(r'^([ +!:|]*?)(\d+) (.*)$',ln.rstrip('\n'))
        if m: lines.append((len(m.group(1)),int(m.group(2)),m.group(3)))
# find root: the heaviest line containing 'measure' whose subtree contains needle
best=None
for i,(d,n,t) in enumerate(lines):
    if 'Benchmark.measure' in t:
        j=i+1; has=False
        while j<len(lines) and lines[j][0]>d:
            if needle in lines[j][2]: has=True; break
            j+=1
        if has and (best is None or n>lines[best][1]): best=i
if best is None: print('no root'); sys.exit()
d0,n0,_=lines[best]; print('root samples',n0)
j=best
while j<len(lines) and (j==best or lines[j][0]>d0):
    d,n,t=lines[j]
    if n>=frac*n0:
        name=re.sub(r'\s+\(in [^)]*\).*','',t)
        loc=re.search(r'(\w+\.swift:\d+)',t)
        print('%s%5.1f%% %s %s'%(' '*((d-d0)//2), 100*n/n0, name[:110], loc.group(1) if loc else ''))
    j+=1
