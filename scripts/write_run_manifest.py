#!/usr/bin/env python3
"""Write a compact run manifest with versions, counts, and core parameters."""

import argparse
import os
import subprocess
from pathlib import Path

import pandas as pd


def run_capture(cmd: list[str]) -> str:
    try:
        proc = subprocess.run(cmd, check=False, text=True, capture_output=True)
    except FileNotFoundError:
        return "not_found"
    text = (proc.stdout + proc.stderr).strip().splitlines()
    return text[0] if text else ""


def line_count(path: Path) -> str:
    if not path.exists():
        return "missing"
    with path.open() as handle:
        return str(sum(1 for _ in handle))


def data_row_count(path: Path) -> str:
    if not path.exists():
        return "missing"
    with path.open() as handle:
        rows = sum(1 for _ in handle)
    return str(max(rows - 1, 0))


def total_lauto(path: Path) -> str:
    if not path.exists():
        return "missing"
    df = pd.read_csv(path, sep="\t")
    return str(float(df.loc[df["CHR"].astype(str) == "TOTAL", "COVERED_MB"].iloc[0]))


def add(rows: list[dict[str, str]], section: str, key: str, value: object) -> None:
    rows.append({"section": section, "key": key, "value": str(value)})


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()

    project = Path(__file__).resolve().parents[1]
    results = project / "results"
    outputs = project / "outputs"

    plink1 = os.environ.get("PLINK1", str(project / "tools/bin/plink1"))
    plink2 = os.environ.get("PLINK2", str(project / "tools/bin/plink2"))
    python = os.environ.get("PYTHON", str(project / "tools/venv/bin/python"))

    rows: list[dict[str, str]] = []
    add(rows, "versions", "plink1", run_capture([plink1, "--version"]))
    add(rows, "versions", "plink2", run_capture([plink2, "--version"]))
    add(rows, "versions", "python", run_capture([python, "--version"]))
    add(rows, "versions", "pandas", pd.__version__)

    add(rows, "sources", "1000g_pfiles", "PLINK 2 resources mirror used by public-statgen")
    add(rows, "sources", "related_exclusion", "deg2_hg38.king.cutoff.out.id")
    add(
        rows,
        "sources",
        "sbayesrc_hg38",
        "https://github.com/human-genomics/sbayesrc-liftover/releases/download/v1.0/sbayesrc_hg38.csv",
    )
    add(rows, "sources", "high_confidence_rsids", "hrc_topmed_rsids_dense_chr1_22.txt")
    add(
        rows,
        "sources",
        "long_range_ld_regions_hg38",
        "https://raw.githubusercontent.com/meyer-lab-cshl/plinkQC/master/inst/extdata/high-LD-regions-hg38-GRCh38.bed",
    )

    add(rows, "parameters", "sample_set", "1000G unrelated EUR: CEU, FIN, GBR, IBS, TSI")
    add(rows, "parameters", "variant_key", "CHR:POS:REF:ALT on GRCh38")
    add(
        rows,
        "parameters",
        "pre_qc_intersection",
        "sbayesrc_hg38.csv intersected with hrc_topmed_rsids_dense_chr1_22.txt",
    )
    add(rows, "parameters", "qc", "--mind 0.02 --geno 0.01 --maf 0.05 --hwe 1e-6 midp")
    add(rows, "parameters", "long_range_ld_exclusion", "excluded before LD pruning with PLINK --exclude range")
    add(rows, "parameters", "ld_pruning", "PLINK 1.9 --indep-pairwise 500kb 5 0.5")
    add(
        rows,
        "parameters",
        "roh",
        "--homozyg --homozyg-window-snp 50 --homozyg-snp 50 --homozyg-kb 1500 "
        "--homozyg-gap 500 --homozyg-density 100 --homozyg-window-missing 1 "
        "--homozyg-window-het 0 --homozyg-window-threshold 0.10 --homozyg-het 1",
    )

    add(rows, "counts", "samples", data_row_count(results / "keep/1000g_eur_unrelated.keep"))
    add(rows, "counts", "high_confidence_rsid_ids", line_count(project / "hrc_topmed_rsids_dense_chr1_22.txt"))
    add(rows, "counts", "sbayesrc_high_confidence_extract_ids", line_count(results / "panel/sbayesrc_hg38_hq.ids"))
    add(rows, "counts", "frozen_panel_variants_with_header", line_count(results / "panel/roh_panel.hg38.tsv"))
    add(rows, "counts", "sample_summary_rows_with_header", line_count(results / "summary/kg30x_eur_roh_sample_summary.tsv"))
    add(rows, "counts", "segment_rows_with_header", line_count(results / "summary/kg30x_eur_roh_segments_hg38.tsv"))
    add(
        rows,
        "counts",
        "l_auto_panel_mb",
        total_lauto(results / "panel/kg30x_eur_hq_maf05_no_long_ld_pairwise_r2_0p5_lauto.tsv"),
    )
    add(rows, "outputs", "public_output_dir", "outputs/")

    args.out.parent.mkdir(parents=True, exist_ok=True)
    pd.DataFrame(rows).to_csv(args.out, sep="\t", index=False)
    print(f"Wrote run manifest to {args.out}")


if __name__ == "__main__":
    main()
