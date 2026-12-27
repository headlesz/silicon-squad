#!/bin/bash
# usage: ./run_release.sh <release engine binary> [thread: 1 or 0]
# A release build cannot switch the feature while it runs: three runs of the main suite instead.
#   1. feature off, records a digest of every picture
#   2. feature off again, compares (control: what differs here differs between any two runs)
#   3. feature on, compares: this is the test
ENGINE="$1"
T="${2:-1}"
[ -x "$ENGINE" ] || { echo "usage: $0 <engine binary> [thread]"; exit 2; }
cd "$(dirname "$0")" || exit 2
F="out/xproc_$(basename "$ENGINE")_t$T.json"
G="${GROUPS_OVERRIDE:-static,mutate,final}"
python3 run_suite.py "$ENGINE" --thread $T --groups "$G" --xproc record --xproc-file "$F" || echo "(the recording run reports scenes that are not stable by themselves)"
echo
CTAG="$(basename "$ENGINE")_t${T}_control"
python3 run_suite.py "$ENGINE" --thread $T --groups "$G" --xproc verify --xproc-file "$F" --feature 0 --tag "$CTAG"
echo "(above: the control. What fails there differs between any two runs and is INCONCLUSIVE below.)"
echo
python3 run_suite.py "$ENGINE" --thread $T --groups "$G" --xproc verify --xproc-file "$F" --control "out/$CTAG/result.json"
exit $?
