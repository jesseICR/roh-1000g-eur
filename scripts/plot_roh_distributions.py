#!/usr/bin/env python3
"""Write population-level ROH distribution summaries and PNG plots."""

import argparse
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd


POP_ORDER = ["CEU", "FIN", "GBR", "IBS", "TSI"]
METRICS = [
    ("L_ROH_1p5_MB", "Total ROH >=1.5 Mb (Mb)"),
    ("L_ROH_5_MB", "Total ROH >=5 Mb (Mb)"),
    ("L_ROH_10_MB", "Total ROH >=10 Mb (Mb)"),
    ("F_ROH_1p5", "F_ROH >=1.5 Mb"),
    ("LONGEST_ROH_MB", "Longest ROH (Mb)"),
]


def write_summary(df: pd.DataFrame, out: Path) -> None:
    rows = []
    for metric, _label in METRICS:
        if metric not in df.columns:
            continue
        for pop, group in df.groupby("POP", sort=False, observed=True):
            values = group[metric].dropna().astype(float)
            rows.append(
                {
                    "POP": pop,
                    "METRIC": metric,
                    "N": len(values),
                    "MEAN": values.mean(),
                    "SD": values.std(ddof=1) if len(values) > 1 else np.nan,
                    "MIN": values.min(),
                    "P05": values.quantile(0.05),
                    "P25": values.quantile(0.25),
                    "MEDIAN": values.median(),
                    "P75": values.quantile(0.75),
                    "P95": values.quantile(0.95),
                    "MAX": values.max(),
                }
            )
        values = df[metric].dropna().astype(float)
        rows.append(
            {
                "POP": "EUR_ALL",
                "METRIC": metric,
                "N": len(values),
                "MEAN": values.mean(),
                "SD": values.std(ddof=1) if len(values) > 1 else np.nan,
                "MIN": values.min(),
                "P05": values.quantile(0.05),
                "P25": values.quantile(0.25),
                "MEDIAN": values.median(),
                "P75": values.quantile(0.75),
                "P95": values.quantile(0.95),
                "MAX": values.max(),
            }
        )
    pd.DataFrame(rows).to_csv(out, sep="\t", index=False)


def plot_metric(df: pd.DataFrame, metric: str, label: str, out: Path) -> None:
    pops = [pop for pop in POP_ORDER if pop in set(df["POP"])]
    data = [df.loc[df["POP"] == pop, metric].dropna().astype(float).to_numpy() for pop in pops]

    fig, ax = plt.subplots(figsize=(8, 4.8), dpi=160)
    parts = ax.violinplot(data, showmeans=False, showmedians=False, showextrema=False)
    for body in parts["bodies"]:
        body.set_facecolor("#7aa6c2")
        body.set_edgecolor("#2f4f5f")
        body.set_alpha(0.55)

    box = ax.boxplot(
        data,
        widths=0.22,
        patch_artist=True,
        showfliers=False,
        medianprops={"color": "#1f2933", "linewidth": 1.6},
        boxprops={"facecolor": "#f2d27c", "edgecolor": "#5c4b1f", "linewidth": 1.0},
        whiskerprops={"color": "#5c4b1f", "linewidth": 1.0},
        capprops={"color": "#5c4b1f", "linewidth": 1.0},
    )
    # Keep a deterministic jitter pattern without relying on randomness.
    for idx, values in enumerate(data, start=1):
        if len(values) == 0:
            continue
        offsets = np.linspace(-0.08, 0.08, len(values)) if len(values) > 1 else np.array([0.0])
        ax.scatter(
            np.full(len(values), idx) + offsets,
            np.sort(values),
            s=9,
            color="#243b53",
            alpha=0.42,
            linewidths=0,
        )

    ax.set_xticks(range(1, len(pops) + 1))
    ax.set_xticklabels([f"{pop}\nn={len(vals)}" for pop, vals in zip(pops, data)])
    ax.set_ylabel(label)
    ax.set_xlabel("1000G EUR population")
    ax.set_title(label + " by 1000G EUR population")
    ax.grid(axis="y", color="#d9e2ec", linewidth=0.8)
    ax.set_axisbelow(True)
    fig.tight_layout()
    fig.savefig(out)
    plt.close(fig)


def plot_percentiles(df: pd.DataFrame, out: Path) -> None:
    metric = "L_ROH_1p5_MB"
    values = np.sort(df[metric].dropna().astype(float).to_numpy())
    if len(values) == 0:
        return
    pctl = 100.0 * (np.arange(1, len(values) + 1) - 0.5) / len(values)
    fig, ax = plt.subplots(figsize=(7.2, 4.8), dpi=160)
    ax.plot(values, pctl, color="#1d6f8a", linewidth=2.0)
    ax.set_xlabel("Total ROH >=1.5 Mb (Mb)")
    ax.set_ylabel("EUR empirical percentile")
    ax.set_title("EUR reference percentile curve")
    ax.grid(color="#d9e2ec", linewidth=0.8)
    fig.tight_layout()
    fig.savefig(out)
    plt.close(fig)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--sample-summary", required=True, type=Path)
    parser.add_argument("--out-dir", required=True, type=Path)
    parser.add_argument("--out-summary", required=True, type=Path)
    args = parser.parse_args()

    df = pd.read_csv(args.sample_summary, sep="\t")
    df["POP"] = pd.Categorical(df["POP"], categories=POP_ORDER, ordered=True)
    df = df.sort_values(["POP", "IID"])

    args.out_dir.mkdir(parents=True, exist_ok=True)
    args.out_summary.parent.mkdir(parents=True, exist_ok=True)
    write_summary(df, args.out_summary)

    for metric, label in METRICS:
        if metric in df.columns:
            plot_metric(df, metric, label, args.out_dir / f"{metric}.by_pop.png")
    if "L_ROH_1p5_MB" in df.columns:
        plot_percentiles(df, args.out_dir / "L_ROH_1p5_MB.eur_percentile_curve.png")

    print(f"Wrote population summary to {args.out_summary}")
    print(f"Wrote plots to {args.out_dir}")


if __name__ == "__main__":
    main()
