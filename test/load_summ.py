import json,sys,collections
# usage: load_summ.py <jsonl>...   -- per-file totals of load / ready time; "best" = per-level minimum over its reloads (robust against background noise)
for path in sys.argv[1:]:
    per=collections.defaultdict(list)
    for l in open(path):
        r=json.loads(l)
        if r['event']=='post': per[r['what']].append((r['load_ms'],r['ready_ms']))
    first=[v[0] for v in per.values()]; rest=[x for v in per.values() for x in v[1:]]
    def tot(a,i): return sum(x[i] for x in a)
    best=[min(x[1] for x in v[1:]) for v in per.values() if len(v)>1]
    print("%-22s first: n=%d load %6.0f ready %6.0f | reloads: n=%d avg load %5.0f ready %5.0f | best ready avg %5.0f ms"%(path.split('/')[-1],len(first),tot(first,0),tot(first,1),len(rest),(tot(rest,0)/len(rest)) if rest else 0,(tot(rest,1)/len(rest)) if rest else 0,(sum(best)/len(best)) if best else 0))
