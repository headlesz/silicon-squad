#!/usr/bin/env python3
# usage: gen_ab_plan.py <out.json> <envname> <levels comma> [yaws comma] [pitches comma]
# For each level/angle: freeze the scene, take A1,A2 with env=1 and B1 with env=0.
import sys, json
out, env, levels = sys.argv[1], sys.argv[2], [int(x) for x in sys.argv[3].split(',')]
yaws = [float(x) for x in (sys.argv[4] if len(sys.argv) > 4 else '0,90,180,270').split(',')]
pitches = [float(x) for x in (sys.argv[5] if len(sys.argv) > 5 else '0').split(',')]
plan = [{"cmd": "wait", "sec": 2}]
for L in levels:
    plan += [{"cmd": "level", "index": L, "settle": 3}, {"cmd": "freeze", "on": True}, {"cmd": "wait", "sec": 0.5}]
    prev = 0.0
    for p in pitches:
        plan.append({"cmd": "pitch", "deg": p})
        for y in yaws:
            plan.append({"cmd": "rotate", "deg": y - prev}); prev = y
            tag = "L%02d_y%03d_p%+03d" % (L, int(y), int(p))
            plan += [{"cmd": "env", "name": env, "value": "1"}, {"cmd": "wait", "sec": 0.25},
                     {"cmd": "shot", "name": tag + "_A1"}, {"cmd": "wait", "sec": 0.1}, {"cmd": "shot", "name": tag + "_A2"},
                     {"cmd": "env", "name": env, "value": "0"}, {"cmd": "wait", "sec": 0.25},
                     {"cmd": "shot", "name": tag + "_B1"}, {"cmd": "env", "name": env, "value": "1"}]
    plan += [{"cmd": "freeze", "on": False}, {"cmd": "wait", "sec": 0.2}]
plan.append({"cmd": "quit"})
json.dump(plan, open(out, 'w'))
print(len(plan), "steps")
