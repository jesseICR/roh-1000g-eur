#!/usr/bin/env python3
"""Write the frozen ROH panel manifest with canonical IDs and rsIDs."""

import argparse
import csv
from pathlib import Path

import pandas as pd


def norm_chrom(value: str) -> str:
    value = str(value).strip()
    if value.lower().startswith("chr"):
        value = value[3:]
    return value


def load_bim(path: Path) -> pd.DataFrame:
    bim = pd.read_csv(
        path,
        sep=r"\s+",
        header=None,
        names=["CHR", "ID", "CM", "BP", "A1", "A2"],
        dtype={"CHR": str, "ID": str},
    )
    parts = bim["ID"].str.split(":", expand=True)
    if parts.shape[1] != 4:
        raise SystemExit("Expected all BIM IDs to use CHR:POS:REF:ALT")
    bim["CHR_OUT"] = parts[0]
    bim["POS"] = parts[1].astype(int)
    bim["REF"] = parts[2]
    bim["ALT"] = parts[3]
    return bim


def scan_rsids(path: Path, wanted: set[str]) -> dict[str, str]:
    rsids: dict[str, str] = {}
    with path.open(newline="") as inp:
        reader = csv.DictReader(inp)
        for row in reader:
            chrom = norm_chrom(row["chrom"])
            variant_id = f"{chrom}:{row['pos'].strip()}:{row['ref'].strip().upper()}:{row['alt'].strip().upper()}"
            if variant_id in wanted and variant_id not in rsids:
                rsids[variant_id] = row.get("rsid", "")
    return rsids


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--bim", required=True, type=Path)
    parser.add_argument("--sbayesrc-csv", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--out-ids", required=True, type=Path)
    args = parser.parse_args()

    bim = load_bim(args.bim)
    wanted = set(bim["ID"])
    rsids = scan_rsids(args.sbayesrc_csv, wanted)

    out = pd.DataFrame(
        {
            "CHR": bim["CHR_OUT"],
            "POS": bim["POS"],
            "REF": bim["REF"],
            "ALT": bim["ALT"],
            "VARIANT_ID": bim["ID"],
            "RSID": [rsids.get(variant_id, "") for variant_id in bim["ID"]],
        }
    )
    out["CHR_SORT"] = out["CHR"].astype(int)
    out = out.sort_values(["CHR_SORT", "POS"]).drop(columns=["CHR_SORT"])

    args.out.parent.mkdir(parents=True, exist_ok=True)
    out.to_csv(args.out, sep="\t", index=False)
    out["VARIANT_ID"].to_csv(args.out_ids, sep="\t", header=False, index=False)
    print(f"Wrote frozen panel with {len(out):,} variants")


if __name__ == "__main__":
    main()
