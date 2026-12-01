#!/usr/bin/env python3
"""
Turns results/benchmark.csv into the numbers and charts for the report.

    python3 scripts/analyze.py results/benchmark.csv results/

Writes:
    results/summary.csv          mean/stdev time, speedup, efficiency per setup
    results/summary.md           same thing as markdown tables, paste into the report
    results/chart_time_<ds>.png  execution time per job, baseline vs 1/2/3 workers
    results/chart_speedup.png    speedup vs workers, one panel per dataset
    results/chart_efficiency.png efficiency vs workers, one panel per dataset

Speedup     S(n) = T(1 worker) / T(n workers)
Efficiency  E(n) = S(n) / n          (1.0 = perfect scaling)
Also reports baseline / T(n) so you can see where Hadoop beats the script.
Only rows with ok=1 are used. Mean is over the repeated runs.
"""
import csv
import os
import statistics
import sys
from collections import defaultdict

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

# Categorical colors in fixed order (slot 1 = baseline, then 1, 2, 3 workers).
# Same color always means the same setup in every chart.
SETUP_COLORS = {"baseline": "#257de0", 1: "#f47230", 2: "#00b894", 3: "#f2a600"}
JOB_COLORS = {"urls": "#257de0", "hosts": "#f47230", "errors": "#00b894"}
TEXT = "#191919"
TEXT_2 = "#666666"
GRID = "#e6e6e6"
JOBS = ["urls", "hosts", "errors"]


def load(path):
    rows = []
    with open(path, newline="") as f:
        for r in csv.DictReader(f):
            if r["ok"] != "1":
                continue
            r["seconds"] = float(r["seconds"])
            r["workers"] = int(r["workers"])
            rows.append(r)
    if not rows:
        sys.exit(f"No successful runs in {path}")
    return rows


def dataset_order(rows):
    sizes = {}
    for r in rows:
        sizes[r["dataset"]] = float(r.get("size_mb") or 0)
    return sorted(sizes, key=lambda d: sizes[d])


def summarize(rows):
    groups = defaultdict(list)
    for r in rows:
        key = (r["dataset"], r["job"], "baseline" if r["setup"] == "baseline" else r["workers"])
        groups[key].append(r["seconds"])

    out = []
    for (ds, job, setup), times in groups.items():
        mean = statistics.mean(times)
        out.append({
            "dataset": ds, "job": job, "setup": setup,
            "runs": len(times), "mean_s": mean,
            "stdev_s": statistics.stdev(times) if len(times) > 1 else 0.0,
            "min_s": min(times), "max_s": max(times),
        })

    by_key = {(s["dataset"], s["job"], s["setup"]): s for s in out}
    for s in out:
        s["speedup"] = s["efficiency"] = s["vs_baseline"] = None
        if s["setup"] == "baseline":
            continue
        one = by_key.get((s["dataset"], s["job"], 1))
        base = by_key.get((s["dataset"], s["job"], "baseline"))
        if one:
            s["speedup"] = one["mean_s"] / s["mean_s"]
            s["efficiency"] = s["speedup"] / s["setup"]
        if base:
            s["vs_baseline"] = base["mean_s"] / s["mean_s"]
    return out


def setup_label(setup):
    return "Python baseline" if setup == "baseline" else f"Hadoop, {setup} worker{'s' if setup > 1 else ''}"


def setup_sort(setup):
    return -1 if setup == "baseline" else setup


def fmt(x, nd=2):
    return "-" if x is None else f"{x:.{nd}f}"


def write_tables(summary, datasets, outdir):
    fields = ["dataset", "job", "setup", "runs", "mean_s", "stdev_s", "min_s", "max_s",
              "speedup", "efficiency", "vs_baseline"]
    with open(os.path.join(outdir, "summary.csv"), "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        for s in sorted(summary, key=lambda s: (datasets.index(s["dataset"]), JOBS.index(s["job"]),
                                                 setup_sort(s["setup"]))):
            w.writerow({k: s[k] for k in fields})

    lines = ["# Benchmark summary", "",
             "Speedup = T(1 worker) / T(n). Efficiency = speedup / n. "
             "vs baseline = T(baseline) / T(n), above 1 means Hadoop was faster than the script.", ""]
    for ds in datasets:
        lines += [f"## {ds}", "",
                  "| Job | Setup | Runs | Mean time (s) | Std dev (s) | Speedup | Efficiency | vs baseline |",
                  "|---|---|---|---|---|---|---|---|"]
        for job in JOBS:
            rows = sorted([s for s in summary if s["dataset"] == ds and s["job"] == job],
                          key=lambda s: setup_sort(s["setup"]))
            for s in rows:
                lines.append(f"| {job} | {setup_label(s['setup'])} | {s['runs']} | {s['mean_s']:.1f} | "
                             f"{s['stdev_s']:.1f} | {fmt(s['speedup'])} | {fmt(s['efficiency'])} | "
                             f"{fmt(s['vs_baseline'])} |")
        lines.append("")
    with open(os.path.join(outdir, "summary.md"), "w") as f:
        f.write("\n".join(lines))


def style(ax):
    for side in ("top", "right"):
        ax.spines[side].set_visible(False)
    for side in ("left", "bottom"):
        ax.spines[side].set_color(GRID)
    ax.tick_params(colors=TEXT_2, labelsize=9)
    ax.yaxis.grid(True, color=GRID, linewidth=0.8)
    ax.set_axisbelow(True)


def chart_time(summary, ds, outdir):
    setups = sorted({s["setup"] for s in summary if s["dataset"] == ds}, key=setup_sort)
    fig, ax = plt.subplots(figsize=(8, 4.2))
    style(ax)
    n = len(setups)
    width = 0.8 / n
    for i, setup in enumerate(setups):
        xs, ys, errs = [], [], []
        for j, job in enumerate(JOBS):
            s = next((s for s in summary if s["dataset"] == ds and s["job"] == job and s["setup"] == setup), None)
            if s:
                xs.append(j - 0.4 + width * (i + 0.5))
                ys.append(s["mean_s"])
                errs.append(s["stdev_s"])
        # white edge = 2px gap between neighboring bars
        ax.bar(xs, ys, width, yerr=errs, color=SETUP_COLORS[setup], edgecolor="white", linewidth=1.5,
               label=setup_label(setup), error_kw={"ecolor": TEXT_2, "elinewidth": 1, "capsize": 3})
    ax.set_xticks(range(len(JOBS)))
    ax.set_xticklabels(["Top URLs", "Top hosts", "Errors per hour"], color=TEXT)
    ax.set_ylabel("Execution time (s), mean of runs", color=TEXT_2, fontsize=9)
    ax.set_title(f"Execution time, {ds} dataset", color=TEXT, fontsize=12, loc="left")
    ax.legend(frameon=False, fontsize=9, ncol=n, loc="upper left", bbox_to_anchor=(0, -0.1))
    fig.tight_layout()
    path = os.path.join(outdir, f"chart_time_{ds}.png")
    fig.savefig(path, dpi=160)
    plt.close(fig)
    return path


def chart_scaling(summary, datasets, metric, outdir):
    fig, axes = plt.subplots(1, len(datasets), figsize=(4.2 * len(datasets), 3.8), sharey=True, squeeze=False)
    axes = axes[0]
    for ax, ds in zip(axes, datasets):
        style(ax)
        ideal = [1, 2, 3] if metric == "speedup" else [1, 1, 1]
        ax.plot([1, 2, 3], ideal, color=TEXT_2, linestyle="--", linewidth=1)
        # label the ideal line mid-way so it never sits on top of the end labels
        ax.text(2.5, 2.5 + 0.12 if metric == "speedup" else 1.03, "ideal", color=TEXT_2, fontsize=8,
                ha="right", va="bottom")
        ends = []
        for job in JOBS:
            pts = sorted([(s["setup"], s[metric]) for s in summary
                          if s["dataset"] == ds and s["job"] == job and s["setup"] != "baseline"
                          and s[metric] is not None])
            if not pts:
                continue
            xs, ys = zip(*pts)
            ax.plot(xs, ys, color=JOB_COLORS[job], linewidth=2, marker="o", markersize=6,
                    markeredgecolor="white", markeredgewidth=1.5, label=job)
            ends.append([ys[-1], xs[-1], f"{job} {ys[-1]:.2f}"])
        # End labels: push them apart so close lines don't print on top of each other
        gap = 0.12 if metric == "efficiency" else 0.3
        placed = []
        for y, x, label in sorted(ends):
            ly = y if not placed else max(y, placed[-1] + gap)
            placed.append(ly)
            ax.text(x + 0.08, ly, label, color=TEXT, fontsize=8, va="center")
        ax.set_xticks([1, 2, 3])
        ax.set_xlim(0.8, 3.7)
        ax.set_xlabel("Workers", color=TEXT_2, fontsize=9)
        ax.set_title(ds, color=TEXT, fontsize=11, loc="left")
    axes[0].set_ylabel("Speedup  T(1) / T(n)" if metric == "speedup" else "Efficiency  S(n) / n",
                       color=TEXT_2, fontsize=9)
    if metric == "efficiency":
        axes[0].set_ylim(0, 1.2)
    else:
        axes[0].set_ylim(0, 3.4)
    handles, labels = axes[0].get_legend_handles_labels()
    fig.legend(handles, labels, frameon=False, fontsize=9, ncol=3, loc="lower left")
    fig.suptitle("Speedup by number of workers" if metric == "speedup" else "Scaling efficiency by number of workers",
                 color=TEXT, fontsize=12, x=0.01, ha="left")
    fig.tight_layout(rect=(0, 0.06, 1, 1))
    path = os.path.join(outdir, f"chart_{metric}.png")
    fig.savefig(path, dpi=160)
    plt.close(fig)
    return path


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    csv_path, outdir = sys.argv[1:]
    os.makedirs(outdir, exist_ok=True)
    rows = load(csv_path)
    datasets = dataset_order(rows)
    summary = summarize(rows)

    write_tables(summary, datasets, outdir)
    made = [chart_time(summary, ds, outdir) for ds in datasets]
    made.append(chart_scaling(summary, datasets, "speedup", outdir))
    made.append(chart_scaling(summary, datasets, "efficiency", outdir))
    print("Wrote summary.csv, summary.md and:")
    for p in made:
        print("  " + p)


if __name__ == "__main__":
    main()
