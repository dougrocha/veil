import re,sys,statistics as st,collections
d=collections.OrderedDict(); dr=''
for l in open(sys.argv[1],errors='replace'):
    m=re.match(r'\[(.*)\]$',l.strip()) if len(l)<20 else None
    if m: dr=m[1]; continue
    m=re.match(r'== scene=(.*?) exit=(\d+)',l)
    if m: k=dr+' '+m[1]; d.setdefault(k,collections.OrderedDict()); continue
    if 'ERROR' in l:
        m=re.search(r'X end ([\d.]+) submit ([\d.]+) present ([\d.]+)',l)
        if m:
            for n,v in zip(('end','qsub','present'),m.groups()): d[k].setdefault(n,[]).append(float(v))
        else: print(l.strip()[:200])
        continue
    m=re.match(r'\s+cpu  frame ([\d.]+).*wait ([\d.]+)  record ([\d.]+).*submit ([\d.]+)',l)
    if m:
        for n,v in zip(('Cframe','Cwait','Crec','Csubmit'),m.groups()): d[k].setdefault(n,[]).append(float(v))
    m=re.match(r'\s+gpu\s+(\w+(?: \w+)?)\s+([\d.]+) ms',l)
    if m: d[k].setdefault(m[1],[]).append(float(m[2]))
for k,v in d.items(): print(k,'\n   ',' '.join(f'{n}={st.median(x):.3f}/{min(x):.3f}' for n,x in v.items()), 'n=',len(next(iter(v.values()),[])))
