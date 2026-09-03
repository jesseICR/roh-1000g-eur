#!/usr/bin/env bash
#
# download_files.sh
# -----------------
# Downloads the public inputs needed by the 1000G EUR ROH reference pipeline.
#
# Required environment:
#   DOWNLOADS_DIR
#
set -euo pipefail

if [[ -z "${DOWNLOADS_DIR:-}" ]]; then
    echo "Error: DOWNLOADS_DIR is not set." >&2
    exit 1
fi

mkdir -p "${DOWNLOADS_DIR}"

if command -v sha256sum >/dev/null 2>&1; then
    sha256() { sha256sum "$1" | awk '{print $1}'; }
elif command -v shasum >/dev/null 2>&1; then
    sha256() { shasum -a 256 "$1" | awk '{print $1}'; }
else
    sha256() { python3 -c "import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "$1"; }
fi

download() {
    local dest="$1" url="$2" expected_sha256="${3:-}"
    local partial="${dest}.partial"

    if [[ -f "${dest}" ]]; then
        echo "  [skip] $(basename "${dest}") already exists"
        return 0
    fi

    echo "  [download] $(basename "${dest}")"
    curl -fL --retry 3 --retry-delay 5 -o "${partial}" "${url}"
    mv "${partial}" "${dest}"

    if [[ -n "${expected_sha256}" ]]; then
        local actual
        actual="$(sha256 "${dest}")"
        if [[ "${actual}" != "${expected_sha256}" ]]; then
            echo "  [CHECKSUM FAILED] $(basename "${dest}")" >&2
            echo "    Expected: ${expected_sha256}" >&2
            echo "    Actual:   ${actual}" >&2
            rm -f "${dest}"
            exit 1
        fi
        echo "  [verified] $(basename "${dest}")"
    fi
}

echo "==> Downloading 1000 Genomes GRCh38 pfiles"

download "${DOWNLOADS_DIR}/kg_all.pgen.zst" \
    "https://www.dropbox.com/s/j72j6uciq5zuzii/all_hg38.pgen.zst"

download "${DOWNLOADS_DIR}/kg_all.pvar.zst" \
    "https://www.dropbox.com/scl/fi/fn0bcm5oseyuawxfvkcpb/all_hg38_rs.pvar.zst?rlkey=przncwb78rhz4g4ukovocdxaz"

download "${DOWNLOADS_DIR}/kg_all.psam" \
    "https://www.dropbox.com/scl/fi/u5udzzaibgyvxzfnjcvjc/hg38_corrected.psam?rlkey=oecjnk4vmbhc8b1p202l0ih4x" \
    "727a01b637d5e1ef02516a53069dc552b1fa46f442004ad50ea3d069c7741cdd"

download "${DOWNLOADS_DIR}/deg2_hg38.king.cutoff.out.id" \
    "https://www.dropbox.com/s/4zhmxpk5oclfplp/deg2_hg38.king.cutoff.out.id" \
    "22094d03c593276ba88ea5c564e106bab2a755f0d2a3e6c77aaff2f8bcd83b66"

echo "==> Downloading sbayesRC hg38 variant table"

download "${DOWNLOADS_DIR}/sbayesrc_hg38.csv" \
    "https://github.com/human-genomics/sbayesrc-liftover/releases/download/v1.0/sbayesrc_hg38.csv"

echo "==> Downloads complete."
