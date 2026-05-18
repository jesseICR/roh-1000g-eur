#!/usr/bin/env python3
"""Create unrelated 1000G EUR keep files from the 1000G PSAM."""

import argparse
from pathlib import Path

import pandas as pd


EUR_POPS = ["CEU", "FIN", "GBR", "IBS", "TSI"]


def read_related_ids(path: Path) -> set[str]:
    if not path.exists():
        return set()
    related = pd.read_csv(path, sep=r"\s+", comment=None)
    if related.empty:
        return set()
    return set(related.iloc[:, 0].astype(str))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--psam", required=True, type=Path)
    parser.add_argument("--related", required=True, type=Path)
    parser.add_argument("--out-dir", required=True, type=Path)
    args = parser.parse_args()

    args.out_dir.mkdir(parents=True, exist_ok=True)

    psam = pd.read_csv(args.psam, sep="\t")
    psam = psam.rename(columns={"#IID": "IID"})
    required = {"IID", "SuperPop", "Population"}
    missing = required - set(psam.columns)
    if missing:
        raise SystemExit(f"Missing required PSAM columns: {sorted(missing)}")

    related_ids = read_related_ids(args.related)
    eur = psam[
        (psam["SuperPop"] == "EUR")
        & (psam["Population"].isin(EUR_POPS))
        & (~psam["IID"].astype(str).isin(related_ids))
    ].copy()
    eur = eur.sort_values(["Population", "IID"]).reset_index(drop=True)

    metadata = pd.DataFrame(
        {
            "FID": eur["IID"].astype(str),
            "IID": eur["IID"].astype(str),
            "POP": eur["Population"].astype(str),
            "SUPERPOP": "EUR",
        }
    )
    # The 1000G pfile has #IID but no #FID column, so PLINK2 expects a
    # one-column IID keep file for exact matching. Keep a two-column file too
    # for tools/workflows that require PLINK 1-style FID/IID pairs.
    metadata[["IID"]].rename(columns={"IID": "#IID"}).to_csv(
        args.out_dir / "1000g_eur_unrelated.keep",
        sep="\t",
        index=False,
    )
    metadata[["FID", "IID"]].to_csv(
        args.out_dir / "1000g_eur_unrelated.fid_iid.keep",
        sep="\t",
        header=False,
        index=False,
    )
    metadata[["IID"]].to_csv(
        args.out_dir / "1000g_eur_unrelated.samples",
        sep="\t",
        header=False,
        index=False,
    )
    metadata.to_csv(args.out_dir / "1000g_eur_unrelated.metadata.tsv", sep="\t", index=False)

    pop_counts = metadata["POP"].value_counts().sort_index()
    pop_counts.rename_axis("POP").reset_index(name="N").to_csv(
        args.out_dir / "1000g_eur_unrelated.population_counts.tsv",
        sep="\t",
        index=False,
    )

    print(f"Wrote {len(metadata):,} unrelated EUR samples")
    for pop, count in pop_counts.items():
        print(f"  {pop}: {count:,}")


if __name__ == "__main__":
    main()
