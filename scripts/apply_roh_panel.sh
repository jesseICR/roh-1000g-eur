#!/usr/bin/env bash
#
# Apply the frozen ROH method to additional GRCh38 PLINK bed/pgen data.
#
# This helper intentionally expects already-called, diploid genotypes at the
# panel markers. Sparse variant-only VCFs are not sufficient for ROH.
#
# Usage:
#   bash scripts/apply_roh_panel.sh --bfile my_data --out results/my_data/my_data_roh
#   bash scripts/apply_roh_panel.sh --pfile my_data --out results/my_data/my_data_roh
#
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PLINK1="${PLINK1:-${PROJECT_DIR}/tools/bin/plink1}"
PLINK2="${PLINK2:-${PROJECT_DIR}/tools/bin/plink2}"
if [[ -z "${PANEL_IDS:-}" ]]; then
    if [[ -f "${PROJECT_DIR}/outputs/roh_panel.ids" ]]; then
        PANEL_IDS="${PROJECT_DIR}/outputs/roh_panel.ids"
    else
        PANEL_IDS="${PROJECT_DIR}/example-outputs/roh_panel.ids"
    fi
fi
THREADS="${PLINK_THREADS:-6}"
MEMORY="${PLINK_MEMORY:-14000}"

BFILE=""
PFILE=""
OUT=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --bfile) BFILE="$2"; shift 2 ;;
        --pfile) PFILE="$2"; shift 2 ;;
        --out) OUT="$2"; shift 2 ;;
        *) echo "Unknown argument: $1" >&2; exit 1 ;;
    esac
done

if [[ -z "${OUT}" ]]; then
    echo "Error: --out is required." >&2
    exit 1
fi
if [[ -n "${BFILE}" && -n "${PFILE}" ]]; then
    echo "Error: provide only one of --bfile or --pfile." >&2
    exit 1
fi
if [[ -z "${BFILE}" && -z "${PFILE}" ]]; then
    echo "Error: provide --bfile or --pfile." >&2
    exit 1
fi
if [[ ! -f "${PANEL_IDS}" ]]; then
    echo "Error: panel IDs not found at ${PANEL_IDS}; run the reference pipeline first." >&2
    exit 1
fi

mkdir -p "$(dirname "${OUT}")"
PANEL_PREFIX="${OUT}.panel"

if [[ -n "${BFILE}" ]]; then
    "${PLINK2}" \
        --bfile "${BFILE}" \
        --extract "${PANEL_IDS}" \
        --make-bed \
        --out "${PANEL_PREFIX}" \
        --threads "${THREADS}" \
        --memory "${MEMORY}"
else
    "${PLINK2}" \
        --pfile "${PFILE}" \
        --extract "${PANEL_IDS}" \
        --make-bed \
        --out "${PANEL_PREFIX}" \
        --threads "${THREADS}" \
        --memory "${MEMORY}"
fi

N_PANEL=$(wc -l < "${PANEL_IDS}")
N_OBS=$(wc -l < "${PANEL_PREFIX}.bim")
awk -v obs="${N_OBS}" -v panel="${N_PANEL}" 'BEGIN {
    printf "marker_recovery\t%d\t%d\t%.6f\n", obs, panel, obs / panel
}' > "${OUT}.marker_recovery.tsv"

"${PLINK1}" \
    --bfile "${PANEL_PREFIX}" \
    --homozyg \
    --homozyg-window-snp 50 \
    --homozyg-snp 50 \
    --homozyg-kb 1500 \
    --homozyg-gap 500 \
    --homozyg-density 100 \
    --homozyg-window-missing 1 \
    --homozyg-window-het 0 \
    --homozyg-window-threshold 0.10 \
    --homozyg-het 1 \
    --threads "${THREADS}" \
    --memory "${MEMORY}" \
    --out "${OUT}"

echo "Wrote ROH output to ${OUT}.hom"
echo "Wrote marker recovery to ${OUT}.marker_recovery.tsv"
