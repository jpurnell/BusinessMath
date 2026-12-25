"""incl.py sample.txt: inclusive share per symbol under the decimal Benchmark.measure root (outermost occurrence only)."""
import re, sys, collections
lines=[]; on=False
for ln in open(sys.argv[1],errors='replace'):
    if ln.startswith('Call graph:'): on=True; continue
    if on and ln.startswith('Total number in stack'): break
    if on:
        m=re.match(r'^([ +!:|]*?)(\d+) (.*)$',ln.rstrip('\n'))
        if m:
            name=re.sub(r'\s+\(in [^)]*\).*','',m.group(3)); name=re.sub(r'^(specialized |protocol witness for |static )+','',name)
            lines.append((len(m.group(1)),int(m.group(2)),name))
best=None
for i,(d,n,t) in enumerate(lines):
    if 'Benchmark.measure' in t:
        j=i+1; has=False
        while j<len(lines) and lines[j][0]>d:
            if 'Decimal128' in lines[j][2]: has=True; break
            j+=1
        if has and (best is None or n>lines[best][1]): best=i
d0,n0,_=lines[best]; inc=collections.Counter(); stack=[]
j=best+1
while j<len(lines) and lines[j][0]>d0:
    d,n,t=lines[j]
    while stack and stack[-1][0]>=d: stack.pop()
    if t not in [s[1] for s in stack]: inc[t]+=n
    stack.append((d,t)); j+=1
print('root',n0)
for t,n in inc.most_common(int(sys.argv[2]) if len(sys.argv)>2 else 28): print('%5.1f%% %s'%(100*n/n0,t[:120]))
