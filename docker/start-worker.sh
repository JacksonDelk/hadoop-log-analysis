#!/usr/bin/env bash
# Worker node: DataNode (stores HDFS blocks) + NodeManager (runs map/reduce tasks).
# Running both on the same node is what lets YARN send tasks to where the data is.
set -euo pipefail

hdfs --daemon start datanode

stop_all() {
    hdfs --daemon stop datanode || true
    exit 0
}
trap stop_all SIGTERM SIGINT

# NodeManager runs in the foreground, so if it dies the container stops too
yarn nodemanager &
wait $!
