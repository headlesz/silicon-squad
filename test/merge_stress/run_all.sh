#!/bin/bash
# usage: ./run_all.sh <debug or sanitizer engine binary>
# Everything, one run after the other (about 20 minutes). Prints the summary of every run; exit code 1 if any failed.
ENGINE="$1"
[ -x "$ENGINE" ] || { echo "usage: $0 <engine binary>"; exit 2; }
cd "$(dirname "$0")" || exit 2
FAIL=0
run() {
	python3 run_suite.py "$ENGINE" "$@" || FAIL=1
	echo
}
for T in 1 0; do
	run --thread $T
	run --thread $T --variant pool1mb
	run --thread $T --variant manyobj
	run --thread $T --variant long
done
# other configurations, render thread only: depth prepass, asynchronous shader compilation, 8 bit targets with
# MSAA, ray traced reflections, and the feature created only when first switched on
run --thread 1 --variant prepass
run --thread 1 --variant async
run --thread 1 --variant ldr_msaa
run --thread 1 --variant raytrace
run --thread 1 --start-off --groups static,final
[ $FAIL = 0 ] && echo "ALL RUNS PASSED" || echo "SOME RUNS FAILED"
exit $FAIL
