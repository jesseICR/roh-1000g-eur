#!/usr/bin/env bash
#
# main.sh — 1000G EUR ROH Reference Pipeline
# ==========================================
# Idempotent top-level orchestrator. Re-running skips completed heavy stages
# and refreshes compact summary/manifests from existing outputs.
#
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
TOOLS_BIN="${PROJECT_DIR}/tools/bin"

export DOWNLOADS_DIR="${PROJECT_DIR}/downloads"
export RESULTS_DIR="${PROJECT_DIR}/results"
export RAW_DIR="${RESULTS_DIR}/raw"
export KEEP_DIR="${RESULTS_DIR}/keep"
export PGEN_DIR="${RESULTS_DIR}/pgen"
export QC_DIR="${RESULTS_DIR}/qc"
export PANEL_DIR="${RESULTS_DIR}/panel"
export ROH_DIR="${RESULTS_DIR}/roh"
export SUMMARY_DIR="${RESULTS_DIR}/summary"
export OUTPUTS_DIR="${PROJECT_DIR}/outputs"
export PLINK1="${TOOLS_BIN}/plink1"
export PLINK2="${TOOLS_BIN}/plink2"
export PYTHON="${PROJECT_DIR}/tools/venv/bin/python"

export PLINK_THREADS="${PLINK_THREADS:-6}"
export PLINK_MEMORY="${PLINK_MEMORY:-14000}"
export KEEP_HEAVY_INTERMEDIATES="${KEEP_HEAVY_INTERMEDIATES:-0}"

export HIGH_CONF_RSID_FILE="${PROJECT_DIR}/hrc_topmed_rsids_dense_chr1_22.txt"
export SBAYESRC_EXTRACT_IDS="${PANEL_DIR}/sbayesrc_hg38_hq.ids"
export SBAYESRC_EXTRACT_SUMMARY="${PANEL_DIR}/sbayesrc_hg38_hq_extract_summary.tsv"
export HIGH_LD_BED_URL="https://raw.githubusercontent.com/meyer-lab-cshl/plinkQC/master/inst/extdata/high-LD-regions-hg38-GRCh38.bed"
export HIGH_LD_BED="${PANEL_DIR}/high-LD-regions-hg38-GRCh38.bed"
export HIGH_LD_RANGE="${PANEL_DIR}/high_ld_regions_hg38_plink.range"

export PRIMARY_QC_PREFIX="${QC_DIR}/kg30x_eur_hq_maf05_qc"
export PRIMARY_QC_NO_LONG_LD_PREFIX="${QC_DIR}/kg30x_eur_hq_maf05_no_long_ld_qc"
export PRIMARY_PRUNE_PREFIX="${QC_DIR}/kg30x_eur_hq_maf05_no_long_ld_pairwise_r2_0p5"
export PRIMARY_PRUNED_PREFIX="${QC_DIR}/kg30x_eur_hq_maf05_no_long_ld_pairwise_r2_0p5_pruned"
export PRIMARY_ROH_PREFIX="${ROH_DIR}/kg30x_eur_hq_maf05_no_long_ld_pairwise_r2_0p5_snp50_roh"
export PRIMARY_DENSITY_QC="${PANEL_DIR}/kg30x_eur_hq_maf05_no_long_ld_pairwise_r2_0p5_density_qc.tsv"
export PRIMARY_LAUTO="${PANEL_DIR}/kg30x_eur_hq_maf05_no_long_ld_pairwise_r2_0p5_lauto.tsv"

PIPELINE_OUTPUT="${PROJECT_DIR}/pipeline-output"
if [[ -d "${PIPELINE_OUTPUT}" ]]; then
    echo "==> Volume detected at ${PIPELINE_OUTPUT}; redirecting generated directories"
    for subdir in downloads results outputs logs; do
        target="${PIPELINE_OUTPUT}/${subdir}"
        link="${PROJECT_DIR}/${subdir}"
        mkdir -p "${target}"
        if [[ ! -e "${link}" ]]; then
            ln -s "${target}" "${link}"
        fi
    done
fi

mkdir -p "${PROJECT_DIR}/logs"
LOG_FILE="${PROJECT_DIR}/logs/main_run_$(date +%Y%m%d_%H%M%S).log"
exec > >(tee -a "${LOG_FILE}") 2>&1

print_tsv() {
    local path="$1"
    if [[ ! -f "${path}" ]]; then
        echo "  [missing] ${path}"
        return 0
    fi
    if command -v column >/dev/null 2>&1; then
        column -t -s $'\t' "${path}" | sed 's/^/  /'
    else
        sed 's/^/  /' "${path}"
    fi
}

print_data_rows() {
    local label="$1" path="$2"
    if [[ -f "${path}" ]]; then
        awk -v label="${label}" 'END { printf "  %-42s %s\n", label, (NR > 0 ? NR - 1 : 0) }' "${path}"
    else
        printf "  %-42s missing\n" "${label}"
    fi
}

echo "============================================"
echo "1000G EUR ROH Reference Pipeline — $(date)"
echo "============================================"
echo "  PLINK_THREADS=${PLINK_THREADS}"
echo "  PLINK_MEMORY=${PLINK_MEMORY}"
echo "  KEEP_HEAVY_INTERMEDIATES=${KEEP_HEAVY_INTERMEDIATES}"
echo "  LOG_FILE=${LOG_FILE}"
echo ""

echo "============================================"
echo "Step 1: Install local tools"
echo "============================================"
bash "${PROJECT_DIR}/setup_plink.sh"
bash "${PROJECT_DIR}/setup_python.sh"
"${PLINK1}" --version >/dev/null 2>&1 || { echo "Error: PLINK 1.9 failed to run" >&2; exit 1; }
"${PLINK2}" --version >/dev/null 2>&1 || { echo "Error: PLINK 2.0 failed to run" >&2; exit 1; }
echo ""

echo "============================================"
echo "Step 2: Download public inputs"
echo "============================================"
bash "${PROJECT_DIR}/download_files.sh"
echo ""

echo "============================================"
echo "Step 3: Build unrelated EUR sample set"
echo "============================================"
mkdir -p "${KEEP_DIR}"
if [[ -f "${KEEP_DIR}/1000g_eur_unrelated.metadata.tsv" ]]; then
    echo "  [skip] EUR keep files already exist"
else
    "${PYTHON}" "${PROJECT_DIR}/scripts/make_eur_keep.py" \
        --psam "${DOWNLOADS_DIR}/kg_all.psam" \
        --related "${DOWNLOADS_DIR}/deg2_hg38.king.cutoff.out.id" \
        --out-dir "${KEEP_DIR}"
fi
echo "  Unrelated EUR samples retained by population:"
print_tsv "${KEEP_DIR}/1000g_eur_unrelated.population_counts.tsv"
echo ""

echo "============================================"
echo "Step 4: Build sbayesRC extraction list"
echo "============================================"
mkdir -p "${PANEL_DIR}"
if [[ ! -f "${HIGH_CONF_RSID_FILE}" ]]; then
    echo "Error: high-confidence rsID list not found at ${HIGH_CONF_RSID_FILE}" >&2
    exit 1
fi
if [[ -f "${SBAYESRC_EXTRACT_IDS}" ]]; then
    echo "  [skip] high-confidence sbayesRC extract list already exists"
else
    "${PYTHON}" "${PROJECT_DIR}/scripts/make_sbayesrc_extract.py" \
        --csv "${DOWNLOADS_DIR}/sbayesrc_hg38.csv" \
        --rsid-include "${HIGH_CONF_RSID_FILE}" \
        --out-ids "${SBAYESRC_EXTRACT_IDS}" \
        --out-summary "${SBAYESRC_EXTRACT_SUMMARY}"
fi
echo "  sbayesRC/high-confidence rsID extraction summary:"
print_tsv "${SBAYESRC_EXTRACT_SUMMARY}"
echo ""

echo "============================================"
echo "Step 5: Build QC'd and LD-pruned ROH panel"
echo "============================================"
bash "${PROJECT_DIR}/scripts/build_roh_panel.sh"
echo "  Panel build count summary:"
print_tsv "${PANEL_DIR}/primary_panel_counts.tsv"
echo ""

echo "============================================"
echo "Step 6: Panel density and L_AUTO"
echo "============================================"
"${PYTHON}" "${PROJECT_DIR}/scripts/panel_density_qc.py" \
    --bim "${PRIMARY_PRUNED_PREFIX}.bim" \
    --window-mb 1.5 \
    --min-snps-window 50 \
    --out "${PRIMARY_DENSITY_QC}"

"${PYTHON}" "${PROJECT_DIR}/scripts/compute_lauto.py" \
    --bim "${PRIMARY_PRUNED_PREFIX}.bim" \
    --max-gap-bp 500000 \
    --out "${PRIMARY_LAUTO}"
echo "  Panel density summary:"
awk -F'\t' '$1 == "TOTAL" {
    printf "  final_panel_markers                 %s\n", $2
    printf "  median_gap_bp                       %s\n", $5
    printf "  p95_gap_bp                          %s\n", $6
    printf "  1p5Mb_windows_with_50plus_markers   %s/%s (%.2f%%)\n", $10, $9, 100 * $11
}' "${PRIMARY_DENSITY_QC}"
awk -F'\t' '$1 == "TOTAL" {
    printf "  l_auto_panel_mb                     %.6f\n", $5
    printf "  l_auto_covered_intervals            %s\n", $3
}' "${PRIMARY_LAUTO}"
echo ""

echo "============================================"
echo "Step 7: Write frozen panel manifest"
echo "============================================"
"${PYTHON}" "${PROJECT_DIR}/scripts/write_panel_manifest.py" \
    --bim "${PRIMARY_PRUNED_PREFIX}.bim" \
    --sbayesrc-csv "${DOWNLOADS_DIR}/sbayesrc_hg38.csv" \
    --out "${PANEL_DIR}/roh_panel.hg38.tsv" \
    --out-ids "${PANEL_DIR}/roh_panel.ids"
print_data_rows "frozen_panel_variants" "${PANEL_DIR}/roh_panel.hg38.tsv"
echo ""

echo "============================================"
echo "Step 8: Call ROH"
echo "============================================"
bash "${PROJECT_DIR}/scripts/run_roh.sh"
print_data_rows "roh_segments_called" "${PRIMARY_ROH_PREFIX}.hom"
echo ""

echo "============================================"
echo "Step 9: Summarize ROH"
echo "============================================"
mkdir -p "${SUMMARY_DIR}"
"${PYTHON}" "${PROJECT_DIR}/scripts/summarize_roh.py" \
    --hom "${PRIMARY_ROH_PREFIX}.hom" \
    --metadata "${KEEP_DIR}/1000g_eur_unrelated.metadata.tsv" \
    --lauto "${PRIMARY_LAUTO}" \
    --thresholds-mb 1.5,5,10 \
    --out-samples "${SUMMARY_DIR}/kg30x_eur_roh_sample_summary.tsv" \
    --out-segments "${SUMMARY_DIR}/kg30x_eur_roh_segments_hg38.tsv" \
    --out-chr "${SUMMARY_DIR}/kg30x_eur_roh_by_chr.tsv"
echo "  ROH summary rows:"
print_data_rows "sample_summary_samples" "${SUMMARY_DIR}/kg30x_eur_roh_sample_summary.tsv"
print_data_rows "segment_summary_segments" "${SUMMARY_DIR}/kg30x_eur_roh_segments_hg38.tsv"
print_data_rows "chromosome_summary_rows" "${SUMMARY_DIR}/kg30x_eur_roh_by_chr.tsv"
echo ""

echo "============================================"
echo "Step 10: Population distribution tables and plots"
echo "============================================"
"${PYTHON}" "${PROJECT_DIR}/scripts/plot_roh_distributions.py" \
    --sample-summary "${SUMMARY_DIR}/kg30x_eur_roh_sample_summary.tsv" \
    --out-dir "${SUMMARY_DIR}/plots" \
    --out-summary "${SUMMARY_DIR}/population_distribution_summary.tsv"
print_data_rows "population_metric_rows" "${SUMMARY_DIR}/population_distribution_summary.tsv"
echo ""

echo "============================================"
echo "Step 11: Run manifest and public outputs"
echo "============================================"
"${PYTHON}" "${PROJECT_DIR}/scripts/write_run_manifest.py" \
    --out "${SUMMARY_DIR}/run_manifest.tsv"

mkdir -p "${OUTPUTS_DIR}"
mkdir -p "${OUTPUTS_DIR}/plots"
cp "${PANEL_DIR}/roh_panel.hg38.tsv" "${OUTPUTS_DIR}/"
cp "${PANEL_DIR}/roh_panel.ids" "${OUTPUTS_DIR}/"
cp "${PRIMARY_DENSITY_QC}" "${OUTPUTS_DIR}/panel_density_qc.tsv"
cp "${PRIMARY_LAUTO}" "${OUTPUTS_DIR}/lauto.tsv"
cp "${SUMMARY_DIR}/kg30x_eur_roh_sample_summary.tsv" "${OUTPUTS_DIR}/"
cp "${SUMMARY_DIR}/kg30x_eur_roh_segments_hg38.tsv" "${OUTPUTS_DIR}/"
cp "${SUMMARY_DIR}/kg30x_eur_roh_by_chr.tsv" "${OUTPUTS_DIR}/"
cp "${SUMMARY_DIR}/population_distribution_summary.tsv" "${OUTPUTS_DIR}/"
cp "${SUMMARY_DIR}/run_manifest.tsv" "${OUTPUTS_DIR}/"
cp "${SUMMARY_DIR}/plots/"*.png "${OUTPUTS_DIR}/plots/"
echo "  Public outputs copied to ${OUTPUTS_DIR}"
echo ""

echo "============================================"
echo "Pipeline complete."
echo "Log saved to ${LOG_FILE}"
echo "============================================"
