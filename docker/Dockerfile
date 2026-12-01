# One image for every node. The master and worker containers just run a
# different start script.
FROM eclipse-temurin:11-jre-jammy

ARG HADOOP_VERSION=3.4.1
ARG HADOOP_URL=https://archive.apache.org/dist/hadoop/common/hadoop-${HADOOP_VERSION}/hadoop-${HADOOP_VERSION}.tar.gz

# procps is needed because the hadoop --daemon scripts use ps to check pids
RUN apt-get update \
 && apt-get install -y --no-install-recommends curl procps \
 && rm -rf /var/lib/apt/lists/*

# If hadoop-<version>.tar.gz is already sitting in docker/cache/, use it instead
# of downloading ~900 MB again. Otherwise download it.
COPY cache/ /tmp/cache/
RUN if [ ! -f /tmp/cache/hadoop-${HADOOP_VERSION}.tar.gz ]; then \
        curl -fL --retry 3 -o /tmp/cache/hadoop-${HADOOP_VERSION}.tar.gz "${HADOOP_URL}"; \
    fi \
 && tar -xzf /tmp/cache/hadoop-${HADOOP_VERSION}.tar.gz -C /opt \
 && mv /opt/hadoop-${HADOOP_VERSION} /opt/hadoop \
 && rm -rf /tmp/cache /opt/hadoop/share/doc

ENV HADOOP_HOME=/opt/hadoop \
    HADOOP_CONF_DIR=/opt/hadoop/etc/hadoop \
    HADOOP_MAPRED_HOME=/opt/hadoop \
    PATH=/opt/hadoop/bin:/opt/hadoop/sbin:${PATH}

# Running everything as root keeps volume permissions simple. The Hadoop 3
# scripts refuse to start daemons as root unless these are set.
ENV HDFS_NAMENODE_USER=root \
    HDFS_DATANODE_USER=root \
    YARN_RESOURCEMANAGER_USER=root \
    YARN_NODEMANAGER_USER=root \
    MAPRED_HISTORYSERVER_USER=root

COPY start-master.sh start-worker.sh /usr/local/bin/
RUN chmod +x /usr/local/bin/start-master.sh /usr/local/bin/start-worker.sh

WORKDIR /opt/hadoop
