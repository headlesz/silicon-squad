#!/bin/bash
# usage: run_bench.sh <engine> <project_dir> <plan.json> <tag> [timeout_sec] [extra_override_file]
set -u
ENGINE="$1"; PROJ="$2"; PLAN="$3"; TAG="$4"; TMO="${5:-240}"; EXTRA="${6:-}"
D="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$PROJ/_bench" "$D/out" "$D/shots/$TAG"
cp "$D/bench/bench.gd" "$PROJ/_bench/bench.gd"
{
  echo '[application]'
  echo 'config/use_custom_user_dir=true'
  echo 'config/custom_user_dir_name="CrueltySquad_PortTest"'
  echo '[autoload]'
  echo 'ZBench="*res://_bench/bench.gd"'
  echo '[display]'
  echo 'window/vsync/use_vsync=false'
  [ -n "$EXTRA" ] && cat "$EXTRA"
} > "$PROJ/override.cfg"
rm -f "$D/out/$TAG.jsonl"
export CS_BENCH_PLAN="$PLAN" CS_BENCH_OUT="$D/out/$TAG.jsonl" CS_BENCH_SHOTS="$D/shots/$TAG"
"$ENGINE" --path "$PROJ" > "$D/out/$TAG.log" 2>&1 &
PID=$!
SECS=0
while kill -0 $PID 2>/dev/null; do
  sleep 1; SECS=$((SECS+1))
  if [ $SECS -ge $TMO ]; then echo "TIMEOUT after ${TMO}s"; kill $PID; sleep 1; kill -9 $PID 2>/dev/null; break; fi
done
wait $PID 2>/dev/null
echo "run finished in ${SECS}s (exit $?)"
