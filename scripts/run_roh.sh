#!/usr/bin/env bash
#
# Run the primary PLINK 1.9 ROH caller on the frozen production panel.
#
set -euo pipefail

for var in PLINK1 PLINK_THREADS PLINK_MEMORY PRIMARY_PRUNED_PREFIX PRIMARY_ROH_PREFIX ROH_DIR; do
    if [[ -z "${!var:-}" ]]; then
        echo "Error: ${var} is not set." >&2
        exit 1
    fi
done

mkdir -p "${ROH_DIR}"

if [[ -f "${PRIMARY_ROH_PREFIX}.hom" ]]; then
    echo "  [skip] Primary ROH output already exists"
else
    "${PLINK1}" \
        --bfile "${PRIMARY_PRUNED_PREFIX}" \
        --homozyg \
        --homozyg-window-snp 35 \
        --homozyg-snp 35 \
        --homozyg-kb 1500 \
        --homozyg-gap 1000 \
        --homozyg-density 250 \
        --homozyg-window-missing 5 \
        --homozyg-window-het 1 \
        --homozyg-window-threshold 0.05 \
        --threads "${PLINK_THREADS}" \
        --memory "${PLINK_MEMORY}" \
        --out "${PRIMARY_ROH_PREFIX}"
fi
