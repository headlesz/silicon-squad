import json,sys
for path in sys.argv[1:]:
    print("==", path.split('/')[-1])
    for l in open(path):
        r=json.loads(l)
        if r['event']=='post': print("load L%-2s %6.0f ms +stall %5.0f = ready %6.0f ms | %s"%(r['what'],r['load_ms'],r['stall_ms'],r['ready_ms']," ".join("%.0f"%x for x in r['frames'][:8])))
        if r['event']=='measure': print("  %-10s fps %6.1f avg %5.2f p50 %5.2f p99 %6.2f max %7.2f | >8ms %4d >16ms %3d >33ms %3d hitch %6.1fms | physmax %5.2f procmax %6.2f | dc %5.0f obj %5.0f"%(r['label'],r['fps_avg'],r['ms_avg'],r['ms_p50'],r['ms_p99'],r['ms_max'],r.get('over8',-1),r.get('over16',-1),r.get('over33',-1),r.get('hitch_ms',-1),r['phys_ms'],r['proc_ms'],r['draw_calls'],r['objects']))
