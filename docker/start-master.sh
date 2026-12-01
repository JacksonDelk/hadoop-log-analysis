#!/usr/bin/env bash
# Master node: NameNode (HDFS), ResourceManager (YARN), JobHistory server.
set -euo pipefail

# Format HDFS only the first time. The NameNode dir lives in a docker volume,
# so this survives restarts until `docker compose down -v`.
if [ ! -d /hadoop/nn/current ]; then
    echo "Formatting NameNode..."
    hdfs namenode -format -force -nonInteractive
fi

hdfs --daemon start namenode
yarn --daemon start resourcemanager
mapred --daemon start historyserver

stop_all() {
    mapred --daemon stop historyserver || true
    yarn --daemon stop resourcemanager || true
    hdfs --daemon stop namenode || true
    exit 0
}
trap stop_all SIGTERM SIGINT

# Keep the container alive and put the daemon logs in `docker compose logs`
sleep 2
tail -F "$HADOOP_HOME"/logs/*.log &
wait $!
