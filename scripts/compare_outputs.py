#!/usr/bin/env python3
"""
Checks that Hadoop and the baseline got the exact same counts.

    python3 scripts/compare_outputs.py results/baseline/1g/urls.tsv results/hadoop/1g-w3/urls

The second argument can be a single .tsv or a Hadoop output folder with
part-r-00000, part-r-00001, ... in it (one per reducer).
Exit code 0 = identical, 1 = something is different.
"""
import glob
import os
import sys


def load(path):
    files = sorted(glob.glob(os.path.join(path, "part-*"))) if os.path.isdir(path) else [path]
    if not files:
        sys.exit(f"No part-* files in {path}")
    counts = {}
    for fname in files:
        with open(fname, encoding="utf-8") as f:
            for line in f:
                line = line.rstrip("\n")
                if not line:
                    continue
                # key can have a tab in it (errors job), count is always the last column
                key, _, value = line.rpartition("\t")
                if key in counts:
                    sys.exit(f"Key shows up twice: {key!r} (in {fname})")
                counts[key] = int(value)
    return counts


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    a_path, b_path = sys.argv[1:]
    a, b = load(a_path), load(b_path)

    only_a = a.keys() - b.keys()
    only_b = b.keys() - a.keys()
    diff = [k for k in a.keys() & b.keys() if a[k] != b[k]]

    if not (only_a or only_b or diff):
        print(f"MATCH  {len(a)} keys, {sum(a.values())} total  ({a_path} == {b_path})")
        return 0

    print(f"DIFFERENT  {a_path} vs {b_path}")
    print(f"  keys only in first: {len(only_a)}, only in second: {len(only_b)}, different counts: {len(diff)}")
    for k in list(only_a)[:5]:
        print(f"  only first : {k!r} = {a[k]}")
    for k in list(only_b)[:5]:
        print(f"  only second: {k!r} = {b[k]}")
    for k in diff[:5]:
        print(f"  {k!r}: {a[k]} vs {b[k]}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
