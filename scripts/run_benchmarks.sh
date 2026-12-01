#!/usr/bin/env bash
# Main experiment: sequential (Python) vs Hadoop with 1, 2 and 3 workers.
#
# Every result goes in results/benchmark.csv as one row per run. Then
#   python3 scripts/analyze.py results/benchmark.csv results/
# makes the tables and charts.
#
# Settings (env vars), defaults in brackets:
#   DATASETS  ["1g 5g"]       uses data/logs_<name>.log
#   WORKERS   ["1 2 3"]
#   JOBS      ["urls hosts errors"]
#   RUNS      [3]             timed runs per job per setup
#   REPL      [1]             HDFS replication for the scaling runs, see below
#   REDUCERS  [= workers]     reduce tasks per job
#   SKIP_BASELINE [0]         1 = don't rerun the Python baseline
#
# Example, just redo 2 workers on the 1 GB file:
#   WORKERS=2 DATASETS=1g SKIP_BASELINE=1 scripts/run_benchmarks.sh
#
# Why REPL=1: with 1 worker you can't have 2 copies, so to keep all three setups
# the same, the scaling runs store one copy of each block. The failure test
# uses replication 2 (that's the point of that test).
#
# Each worker count starts a fresh cluster and reloads the data, so the blocks
# only live on the workers that are actually running.
#
# Time: on a 5 GB file a full run is a few hours. Do 1g first to make sure
# everything works.
set -euo pipefail
source "$(dirname "$0")/common.sh"

DATASETS=${DATASETS:-"1g 5g"}
WORKERS=${WORKERS:-"1 2 3"}
JOBS=${JOBS:-"urls hosts errors"}
RUNS=${RUNS:-3}
REPL=${REPL:-1}
SKIP_BASELINE=${SKIP_BASELINE:-0}

CSV=results/benchmark.csv
LOADCSV=results/load_times.csv
mkdir -p results
[ -f "$CSV" ] || echo "timestamp,setup,workers,dataset,size_mb,job,run,seconds,job_seconds,ok,match,job_id" >"$CSV"
[ -f "$LOADCSV" ] || echo "timestamp,workers,dataset,size_mb,replication,seconds" >"$LOADCSV"

size_mb() { du -m "data/logs_$1.log" | cut -f1; }

for ds in $DATASETS; do
    [ -f "data/logs_$ds.log" ] || die "data/logs_$ds.log not found"
done

# ---- 1. Sequential baseline -------------------------------------------------
if [ "$SKIP_BASELINE" != 1 ]; then
    for ds in $DATASETS; do
        for job in $JOBS; do
            for run in $(seq 1 "$RUNS"); do
                log "baseline  $ds  $job  run $run/$RUNS"
                # taskset pins it to 1 core, same as a 1 CPU worker
                out=$(taskset -c 0 python3 scripts/baseline.py "$job" "data/logs_$ds.log" \
                        "results/baseline/$ds/$job.tsv")
                secs=$(echo "$out" | sed -n 's/.*seconds=\([0-9.]*\).*/\1/p')
                echo "$(date -Iseconds),baseline,0,$ds,$(size_mb "$ds"),$job,$run,$secs,$secs,1,," >>"$CSV"
                log "  ${secs}s"
            done
        done
    done
fi

# ---- 2. Hadoop with 1, 2, 3 workers ----------------------------------------
for w in $WORKERS; do
    log "===== Hadoop with $w worker(s) ====="
    cluster_down
    cluster_up "$w"
    reducers=${REDUCERS:-$w}

    for ds in $DATASETS; do
        load_file "logs_$ds.log" "/logs/$ds" "$REPL"
        echo "$(date -Iseconds),$w,$ds,$(size_mb "$ds"),$REPL,$LOAD_SECONDS" >>"$LOADCSV"
        nblocks=$(m hdfs fsck "/logs/$ds" 2>/dev/null | sed -n 's/.*Total blocks (validated):[[:space:]]*\([0-9]*\).*/\1/p' || true)
        log "  $ds is $nblocks HDFS blocks = $nblocks map tasks"

        for job in $JOBS; do
            for run in $(seq 1 "$RUNS"); do
                log "hadoop w=$w  $ds  $job  run $run/$RUNS"
                run_job "$job" "/logs/$ds" "/out/$ds/$job" -D mapreduce.job.reduces="$reducers"
                match=""
                if [ "$JOB_OK" = 1 ] && [ "$run" = 1 ]; then
                    # Check correctness once per setup, it's the same output every run
                    fetch_output "/out/$ds/$job" "results/hadoop/$ds-w$w/$job.tsv"
                    if [ -f "results/baseline/$ds/$job.tsv" ]; then
                        if python3 scripts/compare_outputs.py "results/baseline/$ds/$job.tsv" \
                                "results/hadoop/$ds-w$w/$job.tsv"; then match=1; else match=0; fi
                    fi
                fi
                if [ "$JOB_OK" != 1 ]; then
                    mkdir -p results/logs
                    cp "$JOB_LOG" "results/logs/failed-$ds-w$w-$job-run$run.log"
                    log "  JOB FAILED, log saved in results/logs/"
                fi
                echo "$(date -Iseconds),hadoop,$w,$ds,$(size_mb "$ds"),$job,$run,$JOB_WALL,${JOB_SECONDS:-},$JOB_OK,$match,${JOB_ID:-}" >>"$CSV"
                log "  ${JOB_WALL}s (ok=$JOB_OK match=${match:-skipped})"
                rm -f "$JOB_LOG"
            done
        done
    done
done

cluster_down
log "Done. Now run: python3 scripts/analyze.py $CSV results/"
