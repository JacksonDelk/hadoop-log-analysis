#!/usr/bin/env bash
# Live demo, one step at a time. Press Enter to run each step, so you can talk
# in between without typing commands in front of everyone.
#
# Before the presentation (takes a few minutes, do it BEFORE you're up):
#   scripts/demo.sh prep
# During:
#   scripts/demo.sh
#
# Uses data/logs_demo.log, something around 500 MB - 1 GB so a job takes about
# 1-2 minutes on 3 workers. Make it with:
#   python3 scripts/prepare_data.py --size 768M --out data/logs_demo.log data/raw/NASA_access_log_*.gz
set -euo pipefail
source "$(dirname "$0")/common.sh"

DS=demo
FILE=logs_$DS.log

step() {
    echo
    echo "------------------------------------------------------------"
    echo ">> $1"
    shift
    echo "   \$ $*"
    read -r -p "   [Enter to run] " _
    "$@" || true
}

if [ "${1:-}" = prep ]; then
    cluster_down
    cluster_up 3
    load_file "$FILE" /logs/demo 2
    log "Baseline output for the comparison step..."
    python3 scripts/baseline.py errors "data/$FILE" results/baseline/demo/errors.tsv
    log "Ready. Open http://localhost:9870 and http://localhost:8088 in the browser now."
    exit 0
fi

# 1. The cluster
step "Five containers: 1 master, 3 workers, all on one Docker network" \
    docker compose ps
step "HDFS sees 3 live DataNodes (also: NameNode UI -> Datanodes tab)" \
    bash -c "docker exec master hdfs dfsadmin -report | grep -E 'Live datanodes|^Name:'"
step "YARN sees 3 NodeManagers (also: ResourceManager UI -> Nodes)" \
    docker exec master yarn node -list

# 2. The data
step "The log file in HDFS" \
    docker exec master hdfs dfs -ls -h /logs/demo
step "Split into 128 MB blocks, 2 copies each on different workers" \
    bash -c "docker exec master hdfs fsck /logs/demo -files -blocks -locations | grep -E 'blk_|Average block replication' | head -12"

# 3. Run a job
step "Run errors-per-hour. Watch the ResourceManager UI: map tasks run on all 3 workers" \
    docker exec master hadoop jar "$JAR" errors /logs/demo /out/demo/errors
step "Worst hours for errors (hour, status, count)" \
    bash -c "docker exec master bash -c 'hdfs dfs -cat /out/demo/errors/part-*' | sort -t\$'\t' -k3,3nr | head -10"
step "Same counts as the single machine Python script?" \
    bash -c "docker exec master bash -c 'hdfs dfs -cat /out/demo/errors/part-*' > /tmp/demo_errors.tsv && python3 scripts/compare_outputs.py results/baseline/demo/errors.tsv /tmp/demo_errors.tsv"

# 4. Results (pre-recorded, the full benchmark takes hours)
step "Benchmark results: time, speedup and efficiency for 1/2/3 workers" \
    bash -c "cat results/summary.md 2>/dev/null | head -40 || echo 'run analyze.py first'"

# 5. Failure
VICTIM=""
kill_demo() {
    docker exec master hadoop jar "$JAR" hosts /logs/demo /out/demo/hosts >/tmp/demo_fail.log 2>&1 &
    local pid=$! app="" status prog am
    while [ -z "$app" ]; do
        sleep 2
        app=$(m yarn application -list -appStates RUNNING 2>/dev/null | grep -o 'application_[0-9_]*' | head -1 || true)
    done
    # Kill once the maps are going, on a worker that isn't running the AM
    while true; do
        status=$(m yarn application -status "$app" 2>/dev/null || true)
        prog=$(echo "$status" | sed -n 's/.*Progress : \([0-9]*\).*/\1/p')
        [ "${prog:-0}" -ge 25 ] && break
        sleep 1
    done
    am=$(echo "$status" | sed -n 's/.*AM Host : \([^ :.]*\).*/\1/p')
    for w in "${ALL_WORKERS[@]}"; do [ "$w" != "$am" ] && VICTIM=$w && break; done
    echo "   Job at ${prog}%, AM is on $am. Killing $VICTIM..."
    docker kill "$VICTIM" >/dev/null
    if wait $pid; then echo "   JOB FINISHED OK"; else echo "   JOB FAILED"; fi
    grep -E "Launched map tasks|Killed map tasks|Failed map tasks" /tmp/demo_fail.log
}

step "Failure test: run a job and kill a worker partway through. Watch both UIs." \
    kill_demo
step "NameNode marked the worker dead (can take ~60 s after the kill)" \
    bash -c "docker exec master hdfs dfsadmin -report | grep -E 'Live datanodes|Dead datanodes|Under replicated|Missing blocks'"
step "No missing blocks, the lost copies get re-replicated back to 2" \
    bash -c "docker exec master hdfs fsck /logs/demo | grep -E 'Status|Under-replicated|Missing blocks|Average block replication'"

step "Bring the worker back" bash -c 'docker start "$0"' "$VICTIM"
echo
echo "Demo done."
