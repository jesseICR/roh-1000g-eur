#!/usr/bin/env python3
"""Create sample, segment, and chromosome ROH summary tables."""

import argparse
from itertools import product
from pathlib import Path

import numpy as np
import pandas as pd


BASE_HOM_COLUMNS = [
    "FID",
    "IID",
    "PHE",
    "CHR",
    "SNP1",
    "SNP2",
    "POS1",
    "POS2",
    "KB",
    "NSNP",
    "DENSITY",
    "PHOM",
    "PHET",
]


def threshold_label(value: float) -> str:
    return str(value).replace(".", "p").rstrip("0").rstrip("p")


def read_hom(path: Path) -> pd.DataFrame:
    if path.stat().st_size == 0:
        return pd.DataFrame(columns=BASE_HOM_COLUMNS)
    hom = pd.read_csv(path, sep=r"\s+")
    for col in BASE_HOM_COLUMNS:
        if col not in hom.columns:
            hom[col] = np.nan
    return hom


def percentile(series: pd.Series) -> pd.Series:
    n = series.notna().sum()
    if n == 0:
        return pd.Series(np.nan, index=series.index)
    return 100.0 * (series.rank(method="average") - 0.5) / n


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--hom", required=True, type=Path)
    parser.add_argument("--metadata", required=True, type=Path)
    parser.add_argument("--lauto", required=True, type=Path)
    parser.add_argument("--thresholds-mb", default="1.5,5,10")
    parser.add_argument("--out-samples", required=True, type=Path)
    parser.add_argument("--out-segments", required=True, type=Path)
    parser.add_argument("--out-chr", required=True, type=Path)
    args = parser.parse_args()

    thresholds = [float(x) for x in args.thresholds_mb.split(",")]
    meta = pd.read_csv(args.metadata, sep="\t", dtype={"FID": str, "IID": str, "POP": str})
    lauto = pd.read_csv(args.lauto, sep="\t")
    l_auto_mb = float(lauto.loc[lauto["CHR"].astype(str) == "TOTAL", "COVERED_MB"].iloc[0])

    hom = read_hom(args.hom)
    if len(hom):
        hom["FID"] = hom["FID"].astype(str)
        hom["IID"] = hom["IID"].astype(str)
        iid_to_fid = dict(zip(meta["IID"].astype(str), meta["FID"].astype(str)))
        # The source 1000G pfile has no FID column, so PLINK emits FID=0 in
        # .hom. Normalize back to the metadata FID so sample-level joins work.
        hom["FID"] = hom["IID"].map(iid_to_fid).fillna(hom["FID"])
        hom["CHR"] = hom["CHR"].astype(int)
        hom["LENGTH_MB"] = hom["KB"].astype(float) / 1000.0
        hom["START_BP_hg38"] = hom["POS1"].astype(int)
        hom["END_BP_hg38"] = hom["POS2"].astype(int)
        hom["START_MB_hg38"] = hom["START_BP_hg38"] / 1_000_000
        hom["END_MB_hg38"] = hom["END_BP_hg38"] / 1_000_000
    else:
        hom = pd.DataFrame(
            columns=BASE_HOM_COLUMNS
            + ["LENGTH_MB", "START_BP_hg38", "END_BP_hg38", "START_MB_hg38", "END_MB_hg38"]
        )

    seg_cols = [
        "FID",
        "IID",
        "CHR",
        "SNP1",
        "SNP2",
        "START_BP_hg38",
        "END_BP_hg38",
        "START_MB_hg38",
        "END_MB_hg38",
        "LENGTH_MB",
        "NSNP",
        "DENSITY",
        "PHOM",
        "PHET",
    ]
    segments = hom[seg_cols].merge(meta, on=["FID", "IID"], how="left")
    segment_order = [
        "FID",
        "IID",
        "POP",
        "SUPERPOP",
        "CHR",
        "SNP1",
        "SNP2",
        "START_BP_hg38",
        "END_BP_hg38",
        "START_MB_hg38",
        "END_MB_hg38",
        "LENGTH_MB",
        "NSNP",
        "DENSITY",
        "PHOM",
        "PHET",
    ]
    segments = segments.reindex(columns=segment_order)

    samples = meta[["FID", "IID", "POP", "SUPERPOP"]].copy()
    samples["L_AUTO_PANEL_MB"] = l_auto_mb

    for threshold in thresholds:
        label = threshold_label(threshold)
        subset = hom[hom["LENGTH_MB"] >= threshold] if len(hom) else hom
        grouped = (
            subset.groupby(["FID", "IID"])
            .agg(
                **{
                    f"N_ROH_{label}": ("LENGTH_MB", "size"),
                    f"L_ROH_{label}_MB": ("LENGTH_MB", "sum"),
                }
            )
            .reset_index()
        )
        samples = samples.merge(grouped, on=["FID", "IID"], how="left")
        samples[f"N_ROH_{label}"] = samples[f"N_ROH_{label}"].fillna(0).astype(int)
        samples[f"L_ROH_{label}_MB"] = samples[f"L_ROH_{label}_MB"].fillna(0.0)
        samples[f"F_ROH_{label}"] = samples[f"L_ROH_{label}_MB"] / l_auto_mb

    if len(hom):
        idx = hom.groupby(["FID", "IID"])["LENGTH_MB"].idxmax()
        longest = hom.loc[
            idx,
            ["FID", "IID", "CHR", "START_BP_hg38", "END_BP_hg38", "LENGTH_MB", "NSNP"],
        ].rename(
            columns={
                "CHR": "LONGEST_ROH_CHR",
                "START_BP_hg38": "LONGEST_ROH_START_BP_hg38",
                "END_BP_hg38": "LONGEST_ROH_END_BP_hg38",
                "LENGTH_MB": "LONGEST_ROH_MB",
                "NSNP": "LONGEST_ROH_NSNP",
            }
        )
    else:
        longest = pd.DataFrame(
            columns=[
                "FID",
                "IID",
                "LONGEST_ROH_CHR",
                "LONGEST_ROH_START_BP_hg38",
                "LONGEST_ROH_END_BP_hg38",
                "LONGEST_ROH_MB",
                "LONGEST_ROH_NSNP",
            ]
        )

    samples = samples.merge(longest, on=["FID", "IID"], how="left")
    samples["LONGEST_ROH_MB"] = samples["LONGEST_ROH_MB"].fillna(0.0)
    samples["LONGEST_ROH_NSNP"] = samples["LONGEST_ROH_NSNP"].fillna(0).astype(int)

    for threshold in thresholds:
        label = threshold_label(threshold)
        l_col = f"L_ROH_{label}_MB"
        samples[f"PCTL_EUR_L_ROH_{label}"] = percentile(samples[l_col])
        samples[f"PCTL_POP_L_ROH_{label}"] = samples.groupby("POP")[l_col].transform(percentile)

    chr_base = pd.DataFrame(
        [(row.FID, row.IID, row.POP, row.SUPERPOP, chrom) for row in meta.itertuples() for chrom in range(1, 23)],
        columns=["FID", "IID", "POP", "SUPERPOP", "CHR"],
    )
    chr_summary = chr_base.copy()
    for threshold in thresholds:
        label = threshold_label(threshold)
        subset = hom[hom["LENGTH_MB"] >= threshold] if len(hom) else hom
        grouped = (
            subset.groupby(["FID", "IID", "CHR"])
            .agg(
                **{
                    f"N_ROH_{label}": ("LENGTH_MB", "size"),
                    f"L_ROH_{label}_MB": ("LENGTH_MB", "sum"),
                }
            )
            .reset_index()
        )
        chr_summary = chr_summary.merge(grouped, on=["FID", "IID", "CHR"], how="left")
        chr_summary[f"N_ROH_{label}"] = chr_summary[f"N_ROH_{label}"].fillna(0).astype(int)
        chr_summary[f"L_ROH_{label}_MB"] = chr_summary[f"L_ROH_{label}_MB"].fillna(0.0)

    if len(hom):
        chr_longest = (
            hom.groupby(["FID", "IID", "CHR"])["LENGTH_MB"]
            .max()
            .reset_index(name="LONGEST_ROH_MB_chr")
        )
        chr_summary = chr_summary.merge(chr_longest, on=["FID", "IID", "CHR"], how="left")
    else:
        chr_summary["LONGEST_ROH_MB_chr"] = 0.0
    chr_summary["LONGEST_ROH_MB_chr"] = chr_summary["LONGEST_ROH_MB_chr"].fillna(0.0)

    for path, frame in [
        (args.out_samples, samples),
        (args.out_segments, segments),
        (args.out_chr, chr_summary),
    ]:
        path.parent.mkdir(parents=True, exist_ok=True)
        frame.to_csv(path, sep="\t", index=False)

    print(f"Wrote sample summary for {len(samples):,} samples")
    print(f"Wrote {len(segments):,} ROH segments")


if __name__ == "__main__":
    main()
