#!/usr/bin/env python3
"""Convert sbayesRC hg38 CSV rows to canonical CHR:POS:REF:ALT IDs."""

import argparse
import csv
from pathlib import Path


ACGT = {"A", "C", "G", "T"}
AUTOSOMES = {str(i) for i in range(1, 23)}


def norm_chrom(value: str) -> str:
    value = value.strip()
    if value.lower().startswith("chr"):
        value = value[3:]
    return value


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--csv", required=True, type=Path)
    parser.add_argument("--rsid-include", type=Path)
    parser.add_argument("--out-ids", required=True, type=Path)
    parser.add_argument("--out-summary", required=True, type=Path)
    args = parser.parse_args()

    args.out_ids.parent.mkdir(parents=True, exist_ok=True)

    rsid_include: set[str] | None = None
    if args.rsid_include:
        with args.rsid_include.open() as handle:
            rsid_include = {
                line.strip().split()[0]
                for line in handle
                if line.strip() and line.strip().split()[0].lower() != "rsid"
            }

    total = 0
    kept = 0
    rsid_matches = 0
    skipped_rsid_filter = 0
    skipped_non_autosome = 0
    skipped_not_snp = 0
    seen: set[str] = set()
    duplicates = 0

    with args.csv.open(newline="") as inp, args.out_ids.open("w") as out:
        reader = csv.DictReader(inp)
        expected = {"chrom", "pos", "ref", "alt"}
        if rsid_include is not None:
            expected.add("rsid")
        missing = expected - set(reader.fieldnames or [])
        if missing:
            raise SystemExit(f"Missing required sbayesRC columns: {sorted(missing)}")

        for row in reader:
            total += 1
            if rsid_include is not None:
                rsid = row["rsid"].strip()
                if rsid not in rsid_include:
                    skipped_rsid_filter += 1
                    continue
                rsid_matches += 1
            chrom = norm_chrom(row["chrom"])
            ref = row["ref"].strip().upper()
            alt = row["alt"].strip().upper()
            if chrom not in AUTOSOMES:
                skipped_non_autosome += 1
                continue
            if len(ref) != 1 or len(alt) != 1 or ref not in ACGT or alt not in ACGT:
                skipped_not_snp += 1
                continue
            variant_id = f"{chrom}:{row['pos'].strip()}:{ref}:{alt}"
            if variant_id in seen:
                duplicates += 1
                continue
            seen.add(variant_id)
            out.write(variant_id + "\n")
            kept += 1

    with args.out_summary.open("w") as out:
        out.write("metric\tvalue\n")
        out.write(f"input_rows\t{total}\n")
        if rsid_include is not None:
            out.write(f"rsid_include_file\t{args.rsid_include}\n")
            out.write(f"rsid_include_ids\t{len(rsid_include)}\n")
            out.write(f"rows_matching_rsid_include\t{rsid_matches}\n")
            out.write(f"skipped_rsid_filter\t{skipped_rsid_filter}\n")
        out.write(f"kept_autosomal_acgt_snps\t{kept}\n")
        out.write(f"skipped_non_autosome\t{skipped_non_autosome}\n")
        out.write(f"skipped_not_acgt_snp\t{skipped_not_snp}\n")
        out.write(f"skipped_duplicate_ids\t{duplicates}\n")

    print(f"Wrote {kept:,} sbayesRC canonical variant IDs")


if __name__ == "__main__":
    main()
