#!/usr/bin/env bash
# Cluster controls.
#
#   scripts/cluster.sh build        build the docker image and the job jar
#   scripts/cluster.sh up 3         fresh cluster with 3 workers (wipes HDFS)
#   scripts/cluster.sh status       live DataNodes / NodeManagers
#   scripts/cluster.sh down         stop everything and delete HDFS volumes
set -euo pipefail
source "$(dirname "$0")/common.sh"

case "${1:-}" in
    build)
        log "Building docker image (first time downloads Hadoop, ~900 MB)..."
        docker compose build master
        log "Building jar..."
        if command -v mvn >/dev/null && command -v javac >/dev/null; then
            (cd jobs && mvn -q -B package)
        else
            # No Java/Maven on the VM, build inside a Maven container instead
            docker run --rm -v "$ROOT/jobs":/src -v "$HOME/.m2":/root/.m2 -w /src \
                maven:3.9-eclipse-temurin-11 mvn -q -B package
        fi
        ls -l jobs/target/logjobs.jar
        ;;
    up)
        cluster_down
        cluster_up "${2:-3}"
        echo "NameNode UI:        http://localhost:9870"
        echo "ResourceManager UI: http://localhost:8088"
        echo "JobHistory UI:      http://localhost:19888"
        ;;
    status)
        docker compose ps
        m hdfs dfsadmin -report | grep -E "Live datanodes|Dead datanodes|^Name:|Under replicated|Missing blocks" || true
        m yarn node -list -all || true
        ;;
    down)
        cluster_down
        log "Cluster stopped, HDFS volumes removed"
        ;;
    *)
        sed -n '2,8p' "$0"
        exit 2
        ;;
esac
