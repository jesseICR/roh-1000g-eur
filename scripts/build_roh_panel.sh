#!/usr/bin/env bash
#
# Build the unrelated EUR, sbayesRC-intersected, QC'd and LD-pruned ROH panel.
#
set -euo pipefail

for var in DOWNLOADS_DIR RAW_DIR KEEP_DIR QC_DIR PANEL_DIR PLINK1 PLINK2 PLINK_THREADS PLINK_MEMORY \
           PRIMARY_QC_PREFIX PRIMARY_PRUNE_PREFIX PRIMARY_PRUNED_PREFIX; do
    if [[ -z "${!var:-}" ]]; then
        echo "Error: ${var} is not set." >&2
        exit 1
    fi
done

mkdir -p "${RAW_DIR}" "${QC_DIR}" "${PANEL_DIR}"

RAW_PREFIX="${RAW_DIR}/kg_all"
EUR_CANONICAL_PREFIX="${QC_DIR}/kg30x_eur_sbayesrc_candidate"
EXTRACT_IDS="${PANEL_DIR}/sbayesrc_hg38.ids"
KEEP_FILE="${KEEP_DIR}/1000g_eur_unrelated.keep"

PLINK2_FLAGS=(--memory "${PLINK_MEMORY}" --threads "${PLINK_THREADS}" --no-input-missing-phenotype)
KEEP_HEAVY_INTERMEDIATES="${KEEP_HEAVY_INTERMEDIATES:-0}"

count_snps() { wc -l < "$1.bim"; }
count_samples() { wc -l < "$1.fam"; }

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

if [[ -f "${PRIMARY_PRUNE_PREFIX}.prune.in" ]]; then
    echo "  [skip] Pairwise LD prune list already exists"
else
    echo "  Running pairwise LD pruning: 500kb window, step 5, r2 0.5"
    "${PLINK1}" \
        --bfile "${PRIMARY_QC_PREFIX}" \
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
        --bfile "${PRIMARY_QC_PREFIX}" \
        --extract "${PRIMARY_PRUNE_PREFIX}.prune.in" \
        --make-bed \
        --out "${PRIMARY_PRUNED_PREFIX}" \
        "${PLINK2_FLAGS[@]}"
fi

{
    echo -e "metric\tvalue"
    echo -e "qc_samples\t$(count_samples "${PRIMARY_QC_PREFIX}")"
    echo -e "qc_variants\t$(count_snps "${PRIMARY_QC_PREFIX}")"
    echo -e "pruned_samples\t$(count_samples "${PRIMARY_PRUNED_PREFIX}")"
    echo -e "pruned_variants\t$(count_snps "${PRIMARY_PRUNED_PREFIX}")"
    echo -e "ld_pruning\tindep-pairwise 500kb 5 0.5"
} > "${PANEL_DIR}/primary_panel_counts.tsv"

echo "  QC variants: $(count_snps "${PRIMARY_QC_PREFIX}")"
echo "  Pruned variants: $(count_snps "${PRIMARY_PRUNED_PREFIX}")"
