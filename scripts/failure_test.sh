#!/usr/bin/env bash
# Second experiment: normal operation vs a DataNode dying in the middle of a job.
#
# What it does:
#   1. Fresh cluster with 3 workers, loads the dataset with replication 2
#   2. Saves `hdfs fsck` block locations, so you can show every block has 2 copies
#      on 2 different workers BEFORE anything gets killed
#   3. Runs the job once normally (control run, for the time comparison)
#   4. Runs it again and `docker kill`s one worker once the job hits KILL_AT %
#      (a worker that isn't running the ApplicationMaster, so we're testing HDFS +
#      task retry and not AM recovery)
#   5. Samples live/dead DataNodes and under-replicated blocks every 5 s while
#      this happens -> timeline.csv
#   6. Checks the output still matches the control run (and the baseline if it exists)
#   7. Waits for HDFS to re-replicate the lost copies, saves fsck again, restarts
#      the killed worker
#
# Settings (env vars):
#   DATASET  [1g]      uses data/logs_<name>.log
#   JOB      [hosts]   urls | hosts | errors
#   REPL     [2]       try REPL=1 to show what happens WITHOUT a second copy
#                      (the job should fail with missing blocks)
#   KILL_AT  [30]      job progress % when the worker gets killed
#   VICTIM   [auto]    or worker1 / worker2 / worker3
#   SKIP_CONTROL [0]   1 = skip the normal run
#
# Results go in results/failure/<timestamp>/
set -euo pipefail
source "$(dirname "$0")/common.sh"

DATASET=${DATASET:-1g}
JOB=${JOB:-hosts}
REPL=${REPL:-2}
KILL_AT=${KILL_AT:-30}
VICTIM=${VICTIM:-auto}
SKIP_CONTROL=${SKIP_CONTROL:-0}

OUT="results/failure/$(date +%Y%m%d-%H%M%S)-repl$REPL"
mkdir -p "$OUT"
SUMMARY="$OUT/summary.txt"
say() { log "$*"; echo "$*" >>"$SUMMARY"; }

# Pull one number out of `hdfs dfsadmin -report`
report_num() { m hdfs dfsadmin -report 2>/dev/null | sed -n "s/^[[:space:]]*$1[^0-9]*\([0-9]*\).*/\1/p" | head -1 || true; }

say "Failure test: dataset=$DATASET job=$JOB replication=$REPL kill_at=${KILL_AT}%"

cluster_down
cluster_up 3
load_file "logs_$DATASET.log" "/logs-r$REPL/$DATASET" "$REPL"

m hdfs fsck "/logs-r$REPL/$DATASET" -files -blocks -locations >"$OUT/fsck_before.txt" 2>&1 || true
say "Before failure: $(grep -E 'Average block replication' "$OUT/fsck_before.txt" | xargs)"
say "  (full block -> worker list in $OUT/fsck_before.txt)"

# ---- control run ------------------------------------------------------------
if [ "$SKIP_CONTROL" != 1 ]; then
    log "Control run, no failure..."
    run_job "$JOB" "/logs-r$REPL/$DATASET" "/out-fail/control"
    [ "$JOB_OK" = 1 ] || die "control run failed, see $JOB_LOG"
    cp "$JOB_LOG" "$OUT/control_job.log"
    fetch_output "/out-fail/control" "$OUT/control_output.tsv"
    say "Control run: ${JOB_WALL}s"
fi

# ---- failure run ------------------------------------------------------------
log "Failure run, starting job in background..."
FAIL_LOG="$OUT/failure_job.log"
T_START=$(now)
m hadoop jar "$JAR" "$JOB" "/logs-r$REPL/$DATASET" "/out-fail/failure" >"$FAIL_LOG" 2>&1 &
JOB_PID=$!

# Wait for the application to show up and get to KILL_AT %
APP=""
while [ -z "$APP" ]; do
    sleep 2
    kill -0 $JOB_PID 2>/dev/null || die "job ended before it could be killed, check $FAIL_LOG"
    APP=$(m yarn application -list -appStates RUNNING 2>/dev/null | grep -o 'application_[0-9_]*' | head -1 || true)
done
log "Application: $APP"

while true; do
    kill -0 $JOB_PID 2>/dev/null || die "job finished before reaching ${KILL_AT}%, use a bigger DATASET or lower KILL_AT"
    STATUS=$(m yarn application -status "$APP" 2>/dev/null || true)
    PROG=$(echo "$STATUS" | sed -n 's/.*Progress : \([0-9.]*\)%.*/\1/p' | cut -d. -f1)
    [ "${PROG:-0}" -ge "$KILL_AT" ] && break
    sleep 1
done
AM_HOST=$(echo "$STATUS" | sed -n 's/.*AM Host : \([^ :]*\).*/\1/p' | cut -d. -f1)

if [ "$VICTIM" = auto ]; then
    for w in "${ALL_WORKERS[@]}"; do
        if [ "$w" != "$AM_HOST" ]; then VICTIM=$w; break; fi
    done
fi

T_KILL=$(now)
docker kill "$VICTIM" >/dev/null
say "Killed $VICTIM at ${PROG}% progress, $(elapsed "$T_START" "$T_KILL")s into the job (AM was on $AM_HOST)"

# Sample cluster state every 5 s until the job ends
echo "seconds_since_kill,live_datanodes,dead_datanodes,under_replicated_blocks,missing_blocks,live_nodemanagers" >"$OUT/timeline.csv"
sample() {
    local t live dead under missing nms
    t=$(elapsed "$T_KILL" "$(now)")
    live=$(m hdfs dfsadmin -report -live 2>/dev/null | sed -n 's/^Live datanodes (\([0-9]*\)).*/\1/p' || true)
    dead=$(m hdfs dfsadmin -report -dead 2>/dev/null | sed -n 's/^Dead datanodes (\([0-9]*\)).*/\1/p' || true)
    under=$(report_num "Under replicated blocks")
    missing=$(report_num "Missing blocks")
    nms=$(m yarn node -list 2>/dev/null | sed -n 's/.*Total Nodes:\([0-9]*\).*/\1/p' || true)
    echo "$t,${live:-},${dead:-},${under:-},${missing:-},${nms:-}" >>"$OUT/timeline.csv"
}
while kill -0 $JOB_PID 2>/dev/null; do
    sample
    sleep 5
done
if wait $JOB_PID; then FAIL_OK=1; else FAIL_OK=0; fi
T_END=$(now)
FAIL_WALL=$(elapsed "$T_START" "$T_END")
say "Failure run: ok=$FAIL_OK, ${FAIL_WALL}s total"

say "Task counters from the failure run:"
grep -E "Launched map tasks|Failed map tasks|Killed map tasks|Data-local map tasks|Rack-local map tasks|Failed reduce tasks|Killed reduce tasks" \
    "$FAIL_LOG" | sed 's/^[[:space:]]*/  /' | tee -a "$SUMMARY" || true

# ---- check output -----------------------------------------------------------
if [ "$FAIL_OK" = 1 ]; then
    fetch_output "/out-fail/failure" "$OUT/failure_output.tsv"
    if [ -f "$OUT/control_output.tsv" ]; then
        python3 scripts/compare_outputs.py "$OUT/control_output.tsv" "$OUT/failure_output.tsv" | tee -a "$SUMMARY" || true
    fi
    if [ -f "results/baseline/$DATASET/$JOB.tsv" ]; then
        python3 scripts/compare_outputs.py "results/baseline/$DATASET/$JOB.tsv" "$OUT/failure_output.tsv" | tee -a "$SUMMARY" || true
    fi
else
    say "Job FAILED. With REPL=1 this is expected: the only copy of some blocks was on $VICTIM."
    grep -m3 -E "BlockMissingException|Could not obtain block" "$FAIL_LOG" | tee -a "$SUMMARY" || true
fi

# ---- re-replication ---------------------------------------------------------
log "Waiting for the NameNode to mark $VICTIM dead and re-replicate (up to 5 min)..."
for _ in $(seq 1 60); do
    sample
    dead=$(m hdfs dfsadmin -report -dead 2>/dev/null | sed -n 's/^Dead datanodes (\([0-9]*\)).*/\1/p' || true)
    under=$(report_num "Under replicated blocks")
    if [ "${dead:-0}" -ge 1 ] && [ "${under:-1}" -eq 0 ]; then break; fi
    sleep 5
done
say "After failure: dead DataNodes=${dead:-?}, under-replicated blocks=${under:-?}, missing blocks=$(report_num 'Missing blocks')"
m hdfs fsck "/logs-r$REPL/$DATASET" -files -blocks -locations >"$OUT/fsck_after.txt" 2>&1 || true
say "  $(grep -E 'Average block replication' "$OUT/fsck_after.txt" | xargs)"

log "Restarting $VICTIM..."
docker start "$VICTIM" >/dev/null
wait_ready 3

say "Everything is in $OUT/"
