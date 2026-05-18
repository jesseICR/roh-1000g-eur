#!/usr/bin/env python3
"""Compute final panel autosomal coverage denominator for F_ROH."""

import argparse
from pathlib import Path

import pandas as pd


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--bim", required=True, type=Path)
    parser.add_argument("--max-gap-bp", type=int, default=1_000_000)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()

    bim = pd.read_csv(
        args.bim,
        sep=r"\s+",
        header=None,
        names=["CHR", "ID", "CM", "BP", "A1", "A2"],
    )
    bim = bim[bim["CHR"].astype(str).isin([str(i) for i in range(1, 23)])].copy()
    bim["CHR"] = bim["CHR"].astype(int)
    bim = bim.sort_values(["CHR", "BP"])

    rows = []
    for chrom, group in bim.groupby("CHR"):
        positions = group["BP"].astype(int).tolist()
        if not positions:
            continue
        intervals = []
        start = prev = positions[0]
        for pos in positions[1:]:
            if pos - prev <= args.max_gap_bp:
                prev = pos
            else:
                intervals.append((start, prev))
                start = prev = pos
        intervals.append((start, prev))
        covered_bp = sum(end - start + 1 for start, end in intervals)
        rows.append(
            {
                "CHR": chrom,
                "N_MARKERS": len(positions),
                "N_COVERED_INTERVALS": len(intervals),
                "COVERED_BP": covered_bp,
                "COVERED_MB": covered_bp / 1_000_000,
                "MAX_INTERVAL_MB": max(end - start + 1 for start, end in intervals)
                / 1_000_000,
            }
        )

    out = pd.DataFrame(rows)
    total = pd.DataFrame(
        [
            {
                "CHR": "TOTAL",
                "N_MARKERS": int(out["N_MARKERS"].sum()),
                "N_COVERED_INTERVALS": int(out["N_COVERED_INTERVALS"].sum()),
                "COVERED_BP": int(out["COVERED_BP"].sum()),
                "COVERED_MB": float(out["COVERED_MB"].sum()),
                "MAX_INTERVAL_MB": float(out["MAX_INTERVAL_MB"].max()),
            }
        ]
    )
    out = pd.concat([out, total], ignore_index=True)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    out.to_csv(args.out, sep="\t", index=False)


if __name__ == "__main__":
    main()
