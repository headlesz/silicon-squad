import sys,json,collections
# usage: fps_cmp.py name=file[,file...] ...   -- best fps per level per configuration
cfg=[]; res=collections.defaultdict(dict); order=[]
for a in sys.argv[1:]:
    name,files=a.split('=',1); cfg.append(name)
    for p in files.split(','):
        for l in open(p):
            e=json.loads(l)
            if e['event']=='measure':
                if e['label'] not in order: order.append(e['label'])
                cur=res[e['label']].get(name)
                v=(e['fps_avg'],e['ms_p50'],e['ms_p99'],e.get('draw_calls',0))
                if cur is None or v[0]>cur[0]: res[e['label']][name]=v
print("%-6s"%"level"+"".join("%-30s"%n for n in cfg)+"ratio")
import math
gm=[]
for lab in order:
    row="%-6s"%lab
    for n in cfg:
        v=res[lab].get(n)
        row+="%-30s"%(("%7.0f fps p50 %.2f p99 %.2f"%(v[0],v[1],v[2])) if v else "-")
    if len(cfg)>=2 and all(n in res[lab] for n in cfg[:2]):
        r=res[lab][cfg[-1]][0]/res[lab][cfg[0]][0]; gm.append(r); row+="x%.2f  dc %.0f"%(r,res[lab][cfg[-1]][3])
    print(row)
if gm: print("geometric mean speed-up: x%.2f   min x%.2f max x%.2f"%(math.exp(sum(math.log(x) for x in gm)/len(gm)),min(gm),max(gm)))
