# shellcheck shell=bash disable=SC2034
# Shared helpers, sourced by the other scripts. Not meant to be run directly.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

ALL_WORKERS=(worker1 worker2 worker3)
JAR=/jobs/logjobs.jar

log() { echo "[$(date +%H:%M:%S)] $*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

# Run a command inside the master container
m() { docker exec master "$@"; }

now() { date +%s.%N; }
elapsed() { awk -v a="$1" -v b="$2" 'BEGIN { printf "%.3f", b - a }'; }

# Wait until HDFS has $1 live DataNodes, YARN has $1 NodeManagers and safe mode is off
wait_ready() {
    local want=$1 tries=0
    log "Waiting for $want DataNode(s) and $want NodeManager(s)..."
    while true; do
        local dn nm
        dn=$(m hdfs dfsadmin -report -live 2>/dev/null | sed -n 's/^Live datanodes (\([0-9]*\)).*/\1/p' || true)
        nm=$(m yarn node -list 2>/dev/null | sed -n 's/.*Total Nodes:\([0-9]*\).*/\1/p' || true)
        if [ "${dn:-0}" -eq "$want" ] && [ "${nm:-0}" -eq "$want" ]; then
            break
        fi
        tries=$((tries + 1))
        [ $tries -gt 60 ] && die "cluster not ready after 5 min (DataNodes=${dn:-0}, NodeManagers=${nm:-0}). Check: docker compose logs"
        sleep 5
    done
    m hdfs dfsadmin -safemode wait >/dev/null
    log "Cluster ready: $want worker(s)"
}

# Start master + first N workers on fresh volumes
cluster_up() {
    local n=$1
    [ "$n" -ge 1 ] && [ "$n" -le 3 ] || die "workers has to be 1, 2 or 3"
    [ -f jobs/target/logjobs.jar ] || die "jobs/target/logjobs.jar missing, run: scripts/cluster.sh build"
    docker compose up -d master "${ALL_WORKERS[@]:0:$n}" >/dev/null
    wait_ready "$n"
}

cluster_down() {
    # -v removes the HDFS volumes too, so the next start is a clean cluster
    docker compose down -v >/dev/null 2>&1 || true
}

# Put a local file from data/ into HDFS. Args: local_file hdfs_dir replication
load_file() {
    local file=$1 dir=$2 repl=$3
    [ -f "data/$file" ] || die "data/$file not found (make it with scripts/prepare_data.py)"
    m hdfs dfs -rm -r -f -skipTrash "$dir" >/dev/null 2>&1 || true
    m hdfs dfs -mkdir -p "$dir"
    local t0 t1
    t0=$(now)
    m hdfs dfs -D dfs.replication="$repl" -put "/data-local/$file" "$dir/"
    t1=$(now)
    LOAD_SECONDS=$(elapsed "$t0" "$t1")
    log "Loaded data/$file into $dir (replication $repl) in ${LOAD_SECONDS}s"
}

# Run one job. Args: mode input output [extra -D args...]
# Sets JOB_WALL (seconds measured out here, what the user actually waits),
# JOB_SECONDS (the driver's own number) and JOB_OK (1/0). Full output in $JOB_LOG.
run_job() {
    local mode=$1 input=$2 output=$3
    shift 3
    JOB_LOG=$(mktemp)
    local t0 t1
    t0=$(now)
    if m hadoop jar "$JAR" "$@" "$mode" "$input" "$output" >"$JOB_LOG" 2>&1; then JOB_OK=1; else JOB_OK=0; fi
    t1=$(now)
    JOB_WALL=$(elapsed "$t0" "$t1")
    JOB_SECONDS=$(sed -n 's/.*LOGJOBS_RESULT.*seconds=\([0-9.]*\).*/\1/p' "$JOB_LOG")
    JOB_ID=$(sed -n 's/.*LOGJOBS_RESULT.*job_id=\([^ ]*\).*/\1/p' "$JOB_LOG")
}

# Copy a Hadoop output folder out of HDFS into one local tsv
fetch_output() {
    local hdfs_dir=$1 local_file=$2
    mkdir -p "$(dirname "$local_file")"
    m bash -c "hdfs dfs -cat '$hdfs_dir'/part-*" >"$local_file"
}
