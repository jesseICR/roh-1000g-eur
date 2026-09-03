# 1000G EUR ROH Reference

This repository builds a reproducible runs-of-homozygosity (ROH) reference
distribution for unrelated European samples from the 1000 Genomes Project on
GRCh38. It downloads public data and local binaries, intersects the 1000G
variant set with the hg38 sbayesRC variant table and a high-confidence rsID
list, builds a QC'd and LD-pruned marker panel, calls ROH with PLINK, and writes
sample-level, segment-level, and population-stratified reference outputs.

The default run is intentionally idempotent:

```bash
bash main.sh
```

Re-running the command skips completed heavy stages and refreshes compact
manifests and public outputs.

## Requirements

Minimal local requirements:

- bash, curl, unzip, Python 3
- `python3-venv` on Linux distributions that package venv separately
- Linux x86_64, macOS Intel, or macOS Apple Silicon
- enough disk for 1000G pfiles and intermediate PLINK files

The pipeline installs these into `tools/`:

- PLINK 1.9
- PLINK 2.0
- Python packages from `requirements.txt`

Generated data are written under these directories:

- `downloads/`: public source data
- `tools/`: local binaries and Python venv
- `results/`: working and final pipeline outputs
- `outputs/`: compact public-facing result copies from your local run
- `example-outputs/`: tracked example output snapshot from the validated run
- `logs/`: run logs

`downloads/`, `tools/`, `results/`, `logs/`, `outputs/`, and `reference/` are
gitignored. `example-outputs/` is intentionally tracked so GitHub readers can
inspect real outputs without running the full pipeline first.

By default, the pipeline deletes the largest decompressed/candidate pfile
intermediates after the post-QC bed is created. Set
`KEEP_HEAVY_INTERMEDIATES=1 bash main.sh` to retain them for debugging.

## Runtime and Storage

Local validated run:

- Machine: high-memory Linux workstation
- PLINK threads: `6`
- Wall time with downloads/tools already present, but raw pfiles rebuilt: about 5-6 minutes
- Cached rerun after generated intermediates already exist: about 20 seconds
- First run including downloads is network-dependent; budget roughly 10-30 minutes on a typical fast connection
- First-run download size: about 6.1 GB
- Final retained local run footprint after cleanup: about 7.9 GB total

Measured retained directory sizes after the validated run:

| Directory | Size | Notes |
|---|---:|---|
| `downloads/` | 6.1 GB | Compressed 1000G pfiles and sbayesRC CSV |
| `results/` | 1.5 GB | QC beds, ROH calls, summaries, panel files |
| `tools/` | 287 MB | PLINK binaries and Python venv |
| `outputs/` | 13 MB | Compact local output copy |
| `example-outputs/` | 13 MB | Tracked validated output snapshot |
| `logs/` | <1 MB | Dated run logs such as `logs/main_run_YYYYMMDD_HHMMSS.log` |

Peak transient storage is higher while the raw 1000G pfiles and canonical
candidate pfiles exist. On the validated run, these temporary intermediates
added roughly 150 GB before cleanup. For a fresh run, budget at least 175-200 GB
free disk to leave room for downloads, decompression, QC, and final outputs. If
`KEEP_HEAVY_INTERMEDIATES=1` is set, expect the retained footprint to be much
larger because the decompressed/candidate pfiles are kept.

## Method

### Sample Set

The reference panel uses unrelated 1000G EUR samples. Samples are selected from
the 1000G PSAM by keeping `SuperPop == EUR` and populations:

- `CEU`
- `FIN`
- `GBR`
- `IBS`
- `TSI`

Samples in `deg2_hg38.king.cutoff.out.id` are excluded, matching the relatedness
filter used by `public-statgen`.

### Variant Set

The starting genotype data are the public 1000G GRCh38 pfiles used by
`public-statgen`. Variants are converted to canonical GRCh38 IDs:

```text
CHR:POS:REF:ALT
```

The pipeline then intersects these 1000G EUR variants with two marker lists:

```text
https://github.com/human-genomics/sbayesrc-liftover/releases/download/v1.0/sbayesrc_hg38.csv
hrc_topmed_rsids_dense_chr1_22.txt
```

Using `CHR:POS:REF:ALT` avoids rsID ambiguity from merged, missing, duplicated,
or build-dependent rsIDs. The high-confidence rsID list keeps dense markers that
were observed across the family checks and passed WGS-vs-imputation frequency
agreement checks. The final frozen panel still includes the sbayesRC rsID when
available for readability.

### QC and LD Pruning

Primary QC:

```bash
plink2 \
  --pfile results/qc/kg30x_eur_sbayesrc_candidate \
  --extract results/panel/sbayesrc_hg38_hq.ids \
  --mind 0.02 \
  --geno 0.01 \
  --maf 0.05 \
  --hwe 1e-6 midp \
  --make-bed \
  --out results/qc/kg30x_eur_hq_maf05_qc
```

Known long-range LD regions are excluded before LD pruning:

```bash
plink2 \
  --bfile results/qc/kg30x_eur_hq_maf05_qc \
  --exclude range results/panel/high_ld_regions_hg38_plink.range \
  --make-bed \
  --out results/qc/kg30x_eur_hq_maf05_no_long_ld_qc
```

Primary modern production LD pruning:

```bash
plink \
  --bfile results/qc/kg30x_eur_hq_maf05_no_long_ld_qc \
  --indep-pairwise 500kb 5 0.5 \
  --out results/qc/kg30x_eur_hq_maf05_no_long_ld_pairwise_r2_0p5

plink2 \
  --bfile results/qc/kg30x_eur_hq_maf05_no_long_ld_qc \
  --extract results/qc/kg30x_eur_hq_maf05_no_long_ld_pairwise_r2_0p5.prune.in \
  --make-bed \
  --out results/qc/kg30x_eur_hq_maf05_no_long_ld_pairwise_r2_0p5_pruned
```

The 500 kb window is used instead of a fixed SNP-count window because WGS-derived
marker density is uneven. ROH are physical segments, so pruning in physical
distance is cleaner than allowing the same SNP count to represent very different
genomic spans. The prune-list command is run with PLINK 1.9 to preserve the
validated `500kb 5 0.5` setting. PLINK 1.9 emits a warning that step size `1` is
recommended for kb-based windows; this pipeline keeps step size `5` unless the
validated setting is intentionally changed.

### ROH Calling

The primary ROH call uses PLINK 1.9:

```bash
plink \
  --bfile results/qc/kg30x_eur_hq_maf05_no_long_ld_pairwise_r2_0p5_pruned \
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
  --out results/roh/kg30x_eur_hq_maf05_no_long_ld_pairwise_r2_0p5_snp50_roh
```

The default output summarizes ROH at thresholds of 1.5 Mb, 5 Mb, and 10 Mb.

## Outputs

Compact public-facing outputs are copied to `outputs/` when you run the
pipeline. The repository also tracks the validated snapshot in
`example-outputs/`.

| Output | Description |
|---|---|
| `roh_panel.hg38.tsv` | Frozen marker panel: `CHR`, `POS`, `REF`, `ALT`, `VARIANT_ID`, `RSID` |
| `roh_panel.ids` | Canonical IDs used for extraction |
| `panel_density_qc.tsv` | Marker count, gaps, and 1.5 Mb window density checks |
| `lauto.tsv` | Panel-covered autosomal span used as the `F_ROH` denominator |
| `kg30x_eur_roh_sample_summary.tsv` | One row per 1000G EUR sample with ROH burden and percentiles |
| `kg30x_eur_roh_segments_hg38.tsv` | One row per ROH segment with GRCh38 coordinates |
| `kg30x_eur_roh_by_chr.tsv` | Chromosome-level ROH burden per sample |
| `population_distribution_summary.tsv` | CEU/FIN/GBR/IBS/TSI and pooled EUR summaries |
| `plots/*.png` | Distribution and percentile plots |
| `run_manifest.tsv` | Tool versions, source URLs, commands, counts, and parameters |

Key sample-level columns:

- `L_AUTO_PANEL_MB`: covered autosomal span of the final panel.
- `L_ROH_1p5_MB`, `L_ROH_5_MB`, `L_ROH_10_MB`: summed ROH length above each threshold.
- `F_ROH_1p5`, `F_ROH_5`, `F_ROH_10`: `L_ROH_* / L_AUTO_PANEL_MB`.
- `LONGEST_ROH_*`: chromosome, start, end, length, and SNP count for the longest segment.
- `PCTL_EUR_L_ROH_*`: empirical percentile against all unrelated 1000G EUR samples.
- `PCTL_POP_L_ROH_*`: empirical percentile within the sample's 1000G population.

Population outputs are split by `CEU`, `FIN`, `GBR`, `IBS`, and `TSI`, because
ROH distributions can differ across European subpopulations.

## Applying the Method to Additional EUR Samples

The reference run freezes two things needed for systematic comparison:

1. the exact marker panel in `outputs/roh_panel.ids` from your run, or
   `example-outputs/roh_panel.ids` from the tracked validated snapshot
2. the exact PLINK ROH command and `L_AUTO_PANEL_MB` denominator

For additional EUR short-read WGS samples, first produce diploid GRCh38
genotypes at the frozen panel positions. A sparse variant-only VCF is not
sufficient for ROH because homozygous-reference genotypes and true missingness
must be represented.

If the sample data are already PLINK-formatted with canonical `CHR:POS:REF:ALT`
variant IDs, run:

```bash
bash scripts/apply_roh_panel.sh \
  --pfile path/to/my_eur_samples_hg38 \
  --out results/my_eur_samples/my_eur_samples_roh
```

or, for PLINK bed/bim/fam:

```bash
bash scripts/apply_roh_panel.sh \
  --bfile path/to/my_eur_samples_hg38 \
  --out results/my_eur_samples/my_eur_samples_roh
```

This writes:

- `*.panel.{bed,bim,fam}`: the extracted frozen-panel genotype set.
- `*.marker_recovery.tsv`: observed panel markers divided by total reference panel markers.
- `*.hom`: PLINK ROH segments called with the same method.

Use `scripts/summarize_roh.py` with the same `outputs/lauto.tsv` denominator
from your run, or `example-outputs/lauto.tsv` from the tracked snapshot, to
summarize those ROH segments. Percentiles should be computed against
`outputs/kg30x_eur_roh_sample_summary.tsv` or
`example-outputs/kg30x_eur_roh_sample_summary.tsv`, using pooled EUR or the most
relevant 1000G population distribution as the comparison context.

Recommended marker recovery interpretation:

- `>=95%`: good
- `90-95%`: usable with a flag
- `<90%`: avoid precise percentile interpretation
- `<80%`: do not report a percentile

## Literature

These references motivate the ROH definition, SNP-density choices,
subpopulation interpretation, and use of `F_ROH`/summed ROH burden:

- McQuillan R. et al. Runs of Homozygosity in European Populations. *American Journal of Human Genetics* 83, 359-372 (2008). https://doi.org/10.1016/j.ajhg.2008.08.007
- Howrigan D.P., Simonson M.A. & Keller M.C. Detecting autozygosity through runs of homozygosity: A comparison of three autozygosity detection algorithms. *BMC Genomics* 12, 460 (2011). https://doi.org/10.1186/1471-2164-12-460
- Keller M.C., Visscher P.M. & Goddard M.E. Quantification of Inbreeding Due to Distant Ancestors and Its Detection Using Dense Single Nucleotide Polymorphism Data. *Genetics* 189, 237-249 (2011). https://doi.org/10.1534/genetics.111.130922
- Pemberton T.J. et al. Genomic Patterns of Homozygosity in Worldwide Human Populations. *American Journal of Human Genetics* 91, 275-292 (2012). https://doi.org/10.1016/j.ajhg.2012.06.014
- Joshi P.K. et al. Directional dominance on stature and cognition in diverse human populations. *Nature* 523, 459-462 (2015). https://doi.org/10.1038/nature14618
- Ganna A. et al. Ultra-rare disruptive and damaging mutations influence educational attainment in the general population. *Nature Neuroscience* 19, 1563-1565 (2016). https://doi.org/10.1038/nn.4404
- Ceballos F.C., Hazelhurst S. & Ramsay M. Assessing runs of Homozygosity: a comparison of SNP Array and whole genome sequence low coverage data. *BMC Genomics* 19, 106 (2018). https://doi.org/10.1186/s12864-018-4489-0
- Ceballos F.C. et al. Runs of homozygosity: windows into population history and trait architecture. *Nature Reviews Genetics* 19, 220-234 (2018). https://doi.org/10.1038/nrg.2017.109

The Nature Reviews Genetics review is the best broad overview: ROH are useful
because they connect marker-level homozygosity, population history, recent and
distant shared ancestry, and trait architecture in a single segment-based
framework.
