#!/usr/bin/env python3
"""Summarize physical marker density of the final ROH panel."""

import argparse
from pathlib import Path

import numpy as np
import pandas as pd


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--bim", required=True, type=Path)
    parser.add_argument("--window-mb", type=float, default=1.5)
    parser.add_argument("--min-snps-window", type=int, default=35)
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
    all_gaps = []
    window_bp = int(args.window_mb * 1_000_000)
    for chrom, group in bim.groupby("CHR"):
        bp = group["BP"].to_numpy()
        gaps = np.diff(bp)
        all_gaps.extend(gaps.tolist())
        counts = []
        if len(bp):
            for start in range(int(bp.min()), int(bp.max()) + 1, window_bp):
                end = start + window_bp - 1
                counts.append(int(((bp >= start) & (bp <= end)).sum()))
        counts_arr = np.array(counts, dtype=int)
        rows.append(
            {
                "CHR": chrom,
                "N_MARKERS": len(bp),
                "MIN_BP": int(bp.min()) if len(bp) else "",
                "MAX_BP": int(bp.max()) if len(bp) else "",
                "MEDIAN_GAP_BP": float(np.median(gaps)) if len(gaps) else np.nan,
                "P95_GAP_BP": float(np.percentile(gaps, 95)) if len(gaps) else np.nan,
                "P99_GAP_BP": float(np.percentile(gaps, 99)) if len(gaps) else np.nan,
                "MAX_GAP_BP": int(gaps.max()) if len(gaps) else np.nan,
                "N_WINDOWS": len(counts_arr),
                "WINDOWS_GE_MIN_SNPS": int((counts_arr >= args.min_snps_window).sum()),
                "FRAC_WINDOWS_GE_MIN_SNPS": float(
                    (counts_arr >= args.min_snps_window).mean()
                )
                if len(counts_arr)
                else np.nan,
            }
        )

    out = pd.DataFrame(rows)
    total_windows = int(out["N_WINDOWS"].sum())
    total_ge = int(out["WINDOWS_GE_MIN_SNPS"].sum())
    total = pd.DataFrame(
        [
            {
                "CHR": "TOTAL",
                "N_MARKERS": int(out["N_MARKERS"].sum()),
                "MIN_BP": "",
                "MAX_BP": "",
                "MEDIAN_GAP_BP": float(np.median(all_gaps)) if all_gaps else np.nan,
                "P95_GAP_BP": float(np.percentile(all_gaps, 95)) if all_gaps else np.nan,
                "P99_GAP_BP": float(np.percentile(all_gaps, 99)) if all_gaps else np.nan,
                "MAX_GAP_BP": int(max(all_gaps)) if all_gaps else np.nan,
                "N_WINDOWS": total_windows,
                "WINDOWS_GE_MIN_SNPS": total_ge,
                "FRAC_WINDOWS_GE_MIN_SNPS": float(total_ge / total_windows)
                if total_windows
                else np.nan,
            }
        ]
    )
    out = pd.concat([out, total], ignore_index=True)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    out.to_csv(args.out, sep="\t", index=False)


if __name__ == "__main__":
    main()
