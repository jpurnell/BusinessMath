"""incl_sym.py sample.txt SUBSTRING [top]: inclusive share by symbol under the largest call-graph node whose name contains
SUBSTRING and whose subtree has no Decimal128 frame (the Double half of a row)."""
import re,sys,collections
lines=[]; on=False
for ln in open(sys.argv[1],errors='replace'):
    if ln.startswith('Call graph:'): on=True; continue
    if on and ln.startswith('Total number in stack'): break
    if on:
        m=re.match(r'^([ +!:|]*?)(\d+) (.*)$',ln.rstrip('\n'))
        if m:
            name=re.sub(r'\s+\(in [^)]*\).*','',m.group(3))
            lines.append((len(m.group(1)),int(m.group(2)),name))
best=None
for i,(d,n,t) in enumerate(lines):
    if sys.argv[2] in t:
        j=i+1; dec=False
        while j<len(lines) and lines[j][0]>d:
            if 'Decimal128' in lines[j][2]: dec=True; break
            j+=1
        if not dec and 'Decimal' not in t and (best is None or n>lines[best][1]): best=i
if best is None: sys.exit('no such node')
d0,n0,t0=lines[best]; inc=collections.Counter(); selfc=collections.Counter(); stack=[]
j=best+1
while j<len(lines) and lines[j][0]>d0:
    d,n,t=lines[j]
    t=re.sub(r'^(specialized |protocol witness for |static |generic specialization <[^>]*> of )+','',t)
    while stack and stack[-1][0]>=d: stack.pop()
    if t not in [s[1] for s in stack]: inc[t]+=n
    stack.append((d,t))
    k=j+1; sub=[]
    while k<len(lines) and lines[k][0]>d: sub.append(lines[k]); k+=1
    child=sum(x[1] for x in sub if x[0]==min(y[0] for y in sub)) if sub else 0
    if n-child>0: selfc[t]+=n-child
    j+=1
print('root',n0,t0[:90])
print('-- inclusive')
for t,n in inc.most_common(int(sys.argv[3]) if len(sys.argv)>3 else 18): print('%5.1f%% %s'%(100*n/n0,t[:110]))
print('-- self')
for t,n in selfc.most_common(12): print('%5.1f%% %s'%(100*n/n0,t[:110]))
