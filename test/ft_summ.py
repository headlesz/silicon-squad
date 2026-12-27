import json,sys,collections
for path in sys.argv[1:]:
    rows=collections.defaultdict(dict)
    for l in open(path):
        r=json.loads(l)
        if r['event']=='firetest' and 'rate' in r:
            rows[r['weapon']][r['label']]=(r['rate'],r['shots'],r['died'])
    print("==",path.split('/')[-1])
    caps=[]
    for w in rows:
        for c in rows[w]:
            if c not in caps: caps.append(c)
    print("  weapon  "+"  ".join("%9s"%c for c in caps))
    for w in sorted(rows):
        print("  %6d  "%w+"  ".join(("%6.1f/s%s"%(rows[w][c][0],'!' if rows[w][c][2] else ' ')) if c in rows[w] else "        -" for c in caps))
