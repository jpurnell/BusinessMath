import re,sys,collections
def parse(path):
    runs=collections.defaultdict(dict); cur=None; loads=[]
    for ln in open(path):
        m=re.match(r'== (BASE|HEAD) run (\d) load before: \{ ([\d.]+)',ln)
        if m: cur=(m.group(1),m.group(2)); loads.append(float(m.group(3))); continue
        m=re.match(r'\s+load after: \{ ([\d.]+).*busy: (.*)$',ln)
        if m:
            loads.append(float(m.group(1)))
            if m.group(2).strip(): runs['__busy__'][cur]=m.group(2).strip()
            continue
        p=ln.rstrip().split()
        if cur and len(p)>=7 and p[-1].endswith('x') and p[-2].endswith('x'):
            try: runs[' '.join(p[:-6])][cur]=(float(p[-6]),float(p[-4]))
            except ValueError: pass
    return runs,loads
runs,loads=parse(sys.argv[1]); only=sys.argv[2] if len(sys.argv)>2 else '12'
print('loads %.1f to %.1f; busy runs: %s'%(min(loads),max(loads),dict(runs.pop('__busy__',{}))))
print('%-46s %9s %9s %7s | %10s %10s %7s'%('row','D base','D head','x','Q base','Q head','x'))
for row,v in runs.items():
    def best(k,i):
        a=[v[(k,r)][i] for r in only if (k,r) in v]
        return min(a) if a else None
    bd,hd,bq,hq=best('BASE',0),best('HEAD',0),best('BASE',1),best('HEAD',1)
    f=lambda x: '%9.1f'%x if x is not None else '        -'
    r=lambda a,b: '%6.2fx'%(b/a) if a and b else '      -'
    print('%-46s %s %s %s | %s %s %s'%(row[:46],f(bd),f(hd),r(bd,hd),f(bq),f(hq),r(bq,hq)))
