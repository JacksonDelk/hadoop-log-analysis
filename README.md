# Distributed Web Log Analysis with Hadoop MapReduce

CSCI 4335 Cloud Computing semester project. A small Hadoop cluster (1 master + up
to 3 workers, all Docker containers inside the course VirtualBox VM) that runs
three log analysis jobs on the NASA HTTP access logs. It's measured against a
single machine Python script, with 1, 2 and 3 workers, and with a DataNode
killed in the middle of a job.

## What's in here

```
docker-compose.yml        master + worker1..3, CPU/RAM limit per worker
.env                      the limits (1 CPU, 2 GB per worker by default)
docker/                   Dockerfile (Hadoop 3.4.1 on Java 11) + start scripts
conf/                     Hadoop config: replication, YARN resources, failure timeouts
jobs/                     MapReduce jobs in Java (Maven project) + JUnit tests
scripts/
  prepare_data.py         scales the NASA logs up to 1 GB / 5 GB (or makes fake ones)
  baseline.py             single machine version of the same 3 jobs
  logparse.py             the parser baseline.py uses, same rules as LogLine.java
  compare_outputs.py      checks Hadoop and the baseline got the same counts
  cluster.sh              build / up N / status / down
  run_benchmarks.sh       experiment 1: baseline vs 1, 2, 3 workers
  failure_test.sh         experiment 2: kill a DataNode mid-job
  analyze.py              speedup, efficiency, tables and charts
  demo.sh                 step-by-step live demo for the presentation
results/                  benchmark + failure test data, summary tables, charts
REPORT.docx               the project report
```

## The three jobs

| Job | Map emits | Answers |
|---|---|---|
| `urls` | `(url, 1)` | Which pages get hit most |
| `hosts` | `(host, 1)` | Which hosts send the most traffic |
| `errors` | `("1995-07-01 14\t404", 1)` for status >= 400 | How many 4xx/5xx errors per hour, by code |

All three use the same reducer as a combiner, so each map task adds up its own
counts before the shuffle. Malformed lines are skipped and counted
(`MALFORMED_LINES` counter). The parser is lenient, so the NASA logs only have
1 malformed line out of 3,461,612 (plus 11 requests with no URL, `NO_URL`).

## VM requirements

- **4+ CPU cores and ~10 GB RAM** for the VM. The containers take 1 CPU / 2 GB each
  (master + 3 workers = 4 CPUs, 8 GB) and the host needs some left over.
  If the VM can't do that, lower `WORKER_MEM` in `.env` and
  `yarn.nodemanager.resource.memory-mb` in `conf/yarn-site.xml` together.
- **~30 GB free disk**: the 5 GB dataset, a copy of it inside HDFS, outputs, and the
  ~2 GB Docker image.
- Docker with the compose plugin, Python 3 with matplotlib (`sudo apt install python3-matplotlib`).
- Java 11 + Maven are optional, `cluster.sh build` uses a Maven container if they're missing.

## Setup

```bash
# 1. Build the image and the jar (first time downloads Hadoop, ~900 MB)
scripts/cluster.sh build

# 2. Get the NASA logs (Jul95 + Aug95) from https://ita.ee.lbl.gov/html/contrib/NASA-HTTP.html
#    and put the .gz files in data/raw/. No need to unzip them.
mkdir -p data/raw

# 3. Make the datasets
python3 scripts/prepare_data.py --size 1G --out data/logs_1g.log data/raw/NASA_access_log_*.gz
python3 scripts/prepare_data.py --size 5G --out data/logs_5g.log data/raw/NASA_access_log_*.gz
python3 scripts/prepare_data.py --size 768M --out data/logs_demo.log data/raw/NASA_access_log_*.gz

# Can't get the NASA files right now? Fake logs in the same format work for testing:
python3 scripts/prepare_data.py --synthetic --size 1G --out data/logs_1g.log
```

Why the data gets unzipped: gzip files can't be split, so HDFS would still
store the blocks but Hadoop would give the whole file to one map task. Plain
text lets each 128 MB block be its own map task.

## Quick check that the cluster works

```bash
scripts/cluster.sh up 3
scripts/cluster.sh status        # should say 3 live DataNodes, 3 nodes
docker exec master hdfs dfs -mkdir -p /logs/1g
docker exec master hdfs dfs -put /data-local/logs_1g.log /logs/1g/
docker exec master hadoop jar /jobs/logjobs.jar errors /logs/1g /out/errors
docker exec master bash -c 'hdfs dfs -cat /out/errors/part-*' | sort -t$'\t' -k3,3nr | head
```

Web UIs: NameNode http://localhost:9870, ResourceManager http://localhost:8088,
JobHistory http://localhost:19888. If you're opening them from outside the VM,
forward those ports in VirtualBox (Settings > Network > Port Forwarding).

## Experiment 1: sequential vs parallel

```bash
DATASETS=1g RUNS=1 scripts/run_benchmarks.sh      # quick test first, ~20-30 min
rm results/benchmark.csv results/load_times.csv    # throw the test away
scripts/run_benchmarks.sh                          # the real one, a few hours
python3 scripts/analyze.py results/benchmark.csv results/
```

What it does for each worker count (1, 2, 3): wipes and starts a fresh cluster
with only those workers, loads the data (so blocks only live on running workers),
runs each job 3 times, and checks the first run's output against the baseline.
The baseline runs pinned to one core with `taskset` so it's comparable to a
1 CPU worker.

The scaling runs use replication 1 (`REPL=1`), since 1 worker can't hold 2
copies and all three setups should store the data the same way.

`analyze.py` writes `results/summary.md` (paste-able tables), `summary.csv`, and
charts: execution time per dataset, speedup S(n) = T(1)/T(n), and efficiency
E(n) = S(n)/n.

**Don't expect 3 workers to be 3x faster.** Things that eat into it, check which
ones show up in your numbers:
- Fixed cost per job: submitting, starting the ApplicationMaster, starting a JVM
  per task. This is the same with 1 or 3 workers, so on small inputs it's most of the time.
- Not enough map tasks: 1 GB = 8 blocks = 8 map tasks. 3 workers x 2 slots = 6
  at once, so the 2nd "wave" only has 2 tasks and most of the cluster sits idle.
- The ApplicationMaster takes up one slot on one worker.
- Shuffle and reduce: data moves across the network between workers, and the reduce
  phase only has as many tasks as reducers.
- Everything is on one VM: the workers share the same physical disk and memory
  bus, so I/O doesn't scale even if CPU does. Check with `iostat -x 5` /
  `docker stats` during a run.

## Experiment 2: DataNode failure

```bash
DATASET=1g scripts/failure_test.sh            # replication 2, should finish fine
DATASET=1g REPL=1 scripts/failure_test.sh     # optional: no second copy, should fail
```

Shows block locations before (every block on 2 different workers), runs the job
normally once, runs it again and kills a worker at 30% progress, records
live/dead DataNodes and under-replicated blocks every 5 s, checks the output
still matches, and waits for HDFS to copy the lost blocks back up to 2.
Everything goes in `results/failure/<time>-repl<N>/`.

Killing a worker kills its DataNode *and* its NodeManager, so two things recover:
HDFS reads the other copy of each block, and YARN reruns the tasks that were on
that worker (including finished map tasks, since their output lived on that
worker's disk and the reducers still need it). The timeouts for both were
lowered in the config (60 s for HDFS, 30 s for YARN) so this happens in about a
minute instead of 10.

## Tests

```bash
cd jobs && mvn test        # LogLine parser tests
```

`compare_outputs.py` is the real correctness check: the Hadoop output has to
match the Python baseline exactly, every key and every count.

## Troubleshooting

- **Workers start but never register**: `docker compose logs worker1`. Usually
  memory, check `docker stats` and the VM's free RAM.
- **Job stuck at "ACCEPTED"**: YARN doesn't have room for the ApplicationMaster.
  `scripts/cluster.sh status` should list the nodes with memory available.
- **Containers killed with exit code 137**: Docker's memory limit was hit. Raise
  `WORKER_MEM` or lower the task memory in `conf/mapred-site.xml`.
- **Output doesn't match the baseline**: something changed in `LogLine.java` or
  `logparse.py` but not the other one.
