#!/usr/bin/env python3
"""
Builds the test datasets.

The two NASA logs together are only ~370 MB, so to get 1 GB and 5 GB this
copies them over and over until the file is big enough. Each copy moves the
year forward by 1 (copy 0 is 1995, copy 1 is 1996, ...) so the errors-per-hour
job gets new hours instead of the same hours with bigger numbers. Hosts and
URLs just repeat, which is fine, real traffic repeats too.
Lines that don't parse are copied as they are so the malformed rate stays
the same as the real logs.

Real NASA data (either .gz or already unzipped works):
    python3 scripts/prepare_data.py --size 1G --out data/logs_1g.log \\
        data/raw/NASA_access_log_Jul95.gz data/raw/NASA_access_log_Aug95.gz

No NASA files yet / quick test, makes fake logs in the same format:
    python3 scripts/prepare_data.py --synthetic --size 200M --out data/logs_test.log
"""
import argparse
import gzip
import os
import random
import sys


def parse_size(s):
    s = s.strip().upper()
    mult = {"K": 1024, "M": 1024**2, "G": 1024**3}
    if s[-1] in mult:
        return int(float(s[:-1]) * mult[s[-1]])
    return int(s)


def shift_year(line, years):
    """Adds `years` to the year in [01/Jul/1995:...]. Leaves junk lines alone."""
    if years == 0:
        return line
    b = line.find(b"[")
    if b < 0 or len(line) < b + 12:
        return line
    y = line[b + 8:b + 12]
    if not y.isdigit():
        return line
    return line[:b + 8] + str(int(y) + years).encode() + line[b + 12:]


def copy_real(sources, out, target):
    written = 0
    copy = 0
    with open(out, "wb") as f:
        while written < target:
            for src in sources:
                opener = gzip.open if src.endswith(".gz") else open
                with opener(src, "rb") as inp:
                    for line in inp:
                        line = shift_year(line, copy)
                        f.write(line)
                        written += len(line)
                        if written >= target:
                            return copy + 1
            copy += 1
            print(f"  copy {copy} done, {written / 1024**3:.2f} GB so far", flush=True)
    return copy


def synthetic(out, target, seed=42):
    """Fake NASA-style traffic. Some URLs and hosts are way more popular than
    others like real logs, and ~1% of lines are broken on purpose."""
    rng = random.Random(seed)
    months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
              "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    hosts = [f"host{i}.example.com" if i % 3 else f"10.{i // 250 % 250}.{i % 250}.{i % 7}"
             for i in range(20000)]
    urls = [f"/shuttle/missions/sts-{i}/mission-sts-{i}.html" for i in range(300)] + \
           [f"/images/img{i}.gif" for i in range(1500)] + \
           [f"/history/apollo/apollo-{i}/" for i in range(200)]
    statuses = [200] * 880 + [304] * 70 + [302] * 25 + [404] * 20 + [403] * 2 + [500] * 2 + [501]
    host_w = [1.0 / (i + 1) ** 0.9 for i in range(len(hosts))]
    url_w = [1.0 / (i + 1) ** 1.1 for i in range(len(urls))]

    written = 0
    t = 0  # seconds since start
    with open(out, "wb") as f:
        while written < target:
            hs = rng.choices(hosts, host_w, k=1000)
            us = rng.choices(urls, url_w, k=1000)
            buf = []
            for h, u in zip(hs, us):
                t += rng.randint(0, 2)
                day = t // 86400
                year = 1995 + day // 336
                mon = months[(day // 28) % 12]
                dd = day % 28 + 1
                hh, mm, ss = (t // 3600) % 24, (t // 60) % 60, t % 60
                st = rng.choice(statuses)
                size = "-" if st in (304, 404) else str(rng.randint(100, 90000))
                r = rng.random()
                if r < 0.005:
                    line = f"{h} - - [{dd:02d}/{mon}/{year}:{hh:02d}:{mm:02d}:{ss:02d} -0400] \"GET\" 400 -\n"
                elif r < 0.01:
                    line = f"{h} - - [{dd:02d}/{mon}/{year}:{hh:02d}:{mm:02d}:{ss:02d} -0400] GET {u}\n"
                else:
                    line = (f"{h} - - [{dd:02d}/{mon}/{year}:{hh:02d}:{mm:02d}:{ss:02d} -0400] "
                            f"\"GET {u} HTTP/1.0\" {st} {size}\n")
                buf.append(line)
            chunk = "".join(buf).encode()
            f.write(chunk)
            written += len(chunk)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("sources", nargs="*", help="NASA log files (.gz ok)")
    p.add_argument("--size", required=True, help="target size, e.g. 1G, 5G, 200M")
    p.add_argument("--out", required=True)
    p.add_argument("--synthetic", action="store_true", help="make fake logs instead")
    args = p.parse_args()

    target = parse_size(args.size)
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)

    if args.synthetic:
        synthetic(args.out, target)
    else:
        if not args.sources:
            sys.exit("Give the NASA log files, or use --synthetic")
        copies = copy_real(args.sources, args.out, target)
        print(f"Used {copies} copies of the source logs")

    print(f"Wrote {args.out}: {os.path.getsize(args.out) / 1024**2:.0f} MB")


if __name__ == "__main__":
    main()
