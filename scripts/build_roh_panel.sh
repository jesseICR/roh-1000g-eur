#!/usr/bin/env bash
#
# Build the unrelated EUR, sbayesRC-intersected, QC'd and LD-pruned ROH panel.
#
set -euo pipefail

for var in DOWNLOADS_DIR RAW_DIR KEEP_DIR QC_DIR PANEL_DIR PLINK1 PLINK2 PLINK_THREADS PLINK_MEMORY \
           PRIMARY_QC_PREFIX PRIMARY_QC_NO_LONG_LD_PREFIX PRIMARY_PRUNE_PREFIX PRIMARY_PRUNED_PREFIX \
           HIGH_LD_BED_URL HIGH_LD_BED HIGH_LD_RANGE; do
    if [[ -z "${!var:-}" ]]; then
        echo "Error: ${var} is not set." >&2
        exit 1
    fi
done

mkdir -p "${RAW_DIR}" "${QC_DIR}" "${PANEL_DIR}"

RAW_PREFIX="${RAW_DIR}/kg_all"
EUR_CANONICAL_PREFIX="${QC_DIR}/kg30x_eur_sbayesrc_candidate"
EXTRACT_IDS="${SBAYESRC_EXTRACT_IDS:-${PANEL_DIR}/sbayesrc_hg38.ids}"
KEEP_FILE="${KEEP_DIR}/1000g_eur_unrelated.keep"

PLINK2_FLAGS=(--memory "${PLINK_MEMORY}" --threads "${PLINK_THREADS}" --no-input-missing-phenotype)
KEEP_HEAVY_INTERMEDIATES="${KEEP_HEAVY_INTERMEDIATES:-0}"

count_snps() { wc -l < "$1.bim"; }
count_samples() { wc -l < "$1.fam"; }
count_keep_samples() { awk 'END { print (NR > 0 ? NR - 1 : 0) }' "$1"; }
count_lines() { wc -l < "$1"; }

if [[ -f "${PRIMARY_QC_PREFIX}.bed" ]]; then
    echo "  [skip] Primary QC bed already exists"
else
    if [[ -f "${RAW_PREFIX}.pgen" && -f "${RAW_PREFIX}.pvar" && -f "${RAW_PREFIX}.psam" ]]; then
        echo "  [skip] Decompressed 1000G pfiles already exist"
    else
        echo "  Decompressing 1000G pfiles"
        "${PLINK2}" --zst-decompress "${DOWNLOADS_DIR}/kg_all.pvar.zst" > "${RAW_PREFIX}.pvar"
        "${PLINK2}" --zst-decompress "${DOWNLOADS_DIR}/kg_all.pgen.zst" > "${RAW_PREFIX}.pgen"
        cp "${DOWNLOADS_DIR}/kg_all.psam" "${RAW_PREFIX}.psam"
    fi

    if [[ -f "${EUR_CANONICAL_PREFIX}.pgen" ]]; then
        echo "  [skip] EUR canonical candidate pfile already exists"
    else
        echo "  Building EUR autosomal A/C/G/T SNP candidate set with canonical IDs"
        "${PLINK2}" \
            --pfile "${RAW_PREFIX}" \
            --keep "${KEEP_FILE}" \
            --chr 1-22 \
            --snps-only just-acgt \
            --max-alleles 2 \
            --set-all-var-ids '@:#:$r:$a' \
            --make-pgen \
            --out "${EUR_CANONICAL_PREFIX}" \
            "${PLINK2_FLAGS[@]}"
    fi

    echo "  Applying sbayesRC intersection and primary QC"
    "${PLINK2}" \
        --pfile "${EUR_CANONICAL_PREFIX}" \
        --extract "${EXTRACT_IDS}" \
        --mind 0.02 \
        --geno 0.01 \
        --maf 0.05 \
        --hwe 1e-6 midp \
        --make-bed \
        --out "${PRIMARY_QC_PREFIX}" \
        "${PLINK2_FLAGS[@]}"

    if [[ "${KEEP_HEAVY_INTERMEDIATES}" != "1" ]]; then
        echo "  Removing heavy raw/candidate intermediates (set KEEP_HEAVY_INTERMEDIATES=1 to retain)"
        rm -f "${RAW_PREFIX}".{pgen,pvar,psam,log}
        rm -f "${EUR_CANONICAL_PREFIX}".{pgen,pvar,psam,log}
    fi
fi

if [[ -f "${PRIMARY_QC_NO_LONG_LD_PREFIX}.bed" ]]; then
    echo "  [skip] Long-range-LD-excluded QC bed already exists"
else
    if [[ ! -f "${HIGH_LD_RANGE}" ]]; then
        if [[ ! -f "${HIGH_LD_BED}" ]]; then
            echo "  Downloading hg38 long-range LD regions"
            curl -fsSL -o "${HIGH_LD_BED}" "${HIGH_LD_BED_URL}"
        fi
        echo "  Converting long-range LD BED to PLINK range format"
        awk 'BEGIN { OFS="\t" } NF >= 3 {
            chr = $1
            sub(/^chr/, "", chr)
            name = (NF >= 4 && $4 != "") ? $4 : "long_range_ld"
            print chr, $2 + 1, $3, name
        }' "${HIGH_LD_BED}" > "${HIGH_LD_RANGE}"
    fi

    echo "  Excluding long-range LD regions before LD pruning"
    "${PLINK2}" \
        --bfile "${PRIMARY_QC_PREFIX}" \
        --exclude range "${HIGH_LD_RANGE}" \
        --make-bed \
        --out "${PRIMARY_QC_NO_LONG_LD_PREFIX}" \
        "${PLINK2_FLAGS[@]}"
fi

if [[ -f "${PRIMARY_PRUNE_PREFIX}.prune.in" ]]; then
    echo "  [skip] Pairwise LD prune list already exists"
else
    echo "  Running pairwise LD pruning: 500kb window, step 5, r2 0.5"
    "${PLINK1}" \
        --bfile "${PRIMARY_QC_NO_LONG_LD_PREFIX}" \
        --indep-pairwise 500kb 5 0.5 \
        --out "${PRIMARY_PRUNE_PREFIX}" \
        --threads "${PLINK_THREADS}" \
        --memory "${PLINK_MEMORY}"
fi

if [[ -f "${PRIMARY_PRUNED_PREFIX}.bed" ]]; then
    echo "  [skip] Primary LD-pruned bed already exists"
else
    echo "  Extracting final LD-pruned ROH panel"
    "${PLINK2}" \
        --bfile "${PRIMARY_QC_NO_LONG_LD_PREFIX}" \
        --extract "${PRIMARY_PRUNE_PREFIX}.prune.in" \
        --make-bed \
        --out "${PRIMARY_PRUNED_PREFIX}" \
        "${PLINK2_FLAGS[@]}"
fi

{
    keep_samples="$(count_keep_samples "${KEEP_FILE}")"
    extract_variants="$(count_lines "${EXTRACT_IDS}")"
    qc_samples="$(count_samples "${PRIMARY_QC_PREFIX}")"
    qc_variants="$(count_snps "${PRIMARY_QC_PREFIX}")"
    no_long_ld_samples="$(count_samples "${PRIMARY_QC_NO_LONG_LD_PREFIX}")"
    no_long_ld_variants="$(count_snps "${PRIMARY_QC_NO_LONG_LD_PREFIX}")"
    pruned_samples="$(count_samples "${PRIMARY_PRUNED_PREFIX}")"
    pruned_variants="$(count_snps "${PRIMARY_PRUNED_PREFIX}")"
    echo -e "metric\tvalue"
    echo -e "unrelated_eur_samples_input\t${keep_samples}"
    echo -e "sbayesrc_high_confidence_extract_variants\t${extract_variants}"
    echo -e "qc_samples_retained\t${qc_samples}"
    echo -e "qc_samples_dropped\t$(( keep_samples - qc_samples ))"
    echo -e "qc_variants_retained\t${qc_variants}"
    echo -e "qc_variants_dropped_from_extract\t$(( extract_variants - qc_variants ))"
    echo -e "no_long_ld_samples_retained\t${no_long_ld_samples}"
    echo -e "no_long_ld_variants_retained\t${no_long_ld_variants}"
    echo -e "long_range_ld_excluded_variants\t$(( qc_variants - no_long_ld_variants ))"
    echo -e "pruned_samples_retained\t${pruned_samples}"
    echo -e "pruned_variants_retained\t${pruned_variants}"
    echo -e "ld_pruned_out_variants\t$(( no_long_ld_variants - pruned_variants ))"
    echo -e "long_range_ld_regions\t${HIGH_LD_BED_URL}"
    echo -e "ld_pruning\tindep-pairwise 500kb 5 0.5"
} > "${PANEL_DIR}/primary_panel_counts.tsv"

echo "  QC retained: $(count_samples "${PRIMARY_QC_PREFIX}") samples, $(count_snps "${PRIMARY_QC_PREFIX}") variants"
echo "  Long-range-LD excluded: $(( $(count_snps "${PRIMARY_QC_PREFIX}") - $(count_snps "${PRIMARY_QC_NO_LONG_LD_PREFIX}") )) variants"
echo "  LD-pruned panel retained: $(count_samples "${PRIMARY_PRUNED_PREFIX}") samples, $(count_snps "${PRIMARY_PRUNED_PREFIX}") variants"
