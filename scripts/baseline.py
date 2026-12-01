#!/usr/bin/env python3
"""
Single machine baseline. Does the same 3 jobs as the Hadoop jar, one plain
sequential pass over the file per job, and writes the counts in the same
tab separated format so compare_outputs.py can check them against Hadoop.

    python3 scripts/baseline.py urls   data/logs_1g.log results/baseline/1g/urls.tsv
    python3 scripts/baseline.py all    data/logs_1g.log results/baseline/1g/

Prints a BASELINE_RESULT line with the time, same idea as LOGJOBS_RESULT in
the Java driver. The time includes reading the file and writing the output,
the Hadoop time also includes those so it's a fair comparison.

To keep it fair with a 1 CPU worker, run_benchmarks.sh pins this to one core
with taskset. It's single threaded anyway, but that stops the OS from moving
it around.
"""
import os
import sys
import time
from collections import Counter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from logparse import parse, read_lines  # noqa: E402

JOBS = ("urls", "hosts", "errors")


def count(job, path):
    counts = Counter()
    malformed = 0
    no_url = 0
    for line in read_lines(path):
        rec = parse(line)
        if rec is None:
            malformed += 1
            continue
        host, url, status, hour = rec
        if job == "urls":
            if url is None:
                no_url += 1
                continue
            counts[url] += 1
        elif job == "hosts":
            counts[host] += 1
        elif status >= 400:
            counts[f"{hour}\t{status}"] += 1
    return counts, malformed, no_url


def write_tsv(counts, out_path):
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as f:
        for key in sorted(counts):
            f.write(f"{key}\t{counts[key]}\n")


def main():
    if len(sys.argv) != 4 or sys.argv[1] not in JOBS + ("all",):
        print(__doc__)
        sys.exit(2)
    job, path, out = sys.argv[1:]
    jobs = JOBS if job == "all" else (job,)

    for j in jobs:
        out_path = os.path.join(out, f"{j}.tsv") if job == "all" else out
        start = time.perf_counter()
        counts, malformed, no_url = count(j, path)
        write_tsv(counts, out_path)
        seconds = time.perf_counter() - start
        print(f"BASELINE_RESULT mode={j} seconds={seconds:.3f} keys={len(counts)} "
              f"malformed={malformed} no_url={no_url}", flush=True)


if __name__ == "__main__":
    main()
