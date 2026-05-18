#!/usr/bin/env bash
#
# setup_plink.sh
# --------------
# Downloads PLINK 1.9 and PLINK 2.0 into tools/bin/ so the pipeline does not
# depend on system-wide genetics tools.
#
set -euo pipefail

PLINK1_DATE="20250819"
PLINK2_DATE="20260425"
PLINK2_PREFIX="alpha7"

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
TOOLS_DIR="${PROJECT_DIR}/tools"
BIN_DIR="${TOOLS_DIR}/bin"
TMP_DIR="${TOOLS_DIR}/tmp"

mkdir -p "${BIN_DIR}" "${TMP_DIR}"

OS="$(uname -s)"
ARCH="$(uname -m)"

case "${OS}" in
    Darwin) PLINK1_URL="https://s3.amazonaws.com/plink1-assets/plink_mac_${PLINK1_DATE}.zip" ;;
    Linux)  PLINK1_URL="https://s3.amazonaws.com/plink1-assets/plink_linux_x86_64_${PLINK1_DATE}.zip" ;;
    *)      echo "Error: unsupported OS '${OS}' for PLINK 1.9" >&2; exit 1 ;;
esac

case "${OS}-${ARCH}" in
    Darwin-arm64)   PLINK2_URL="https://s3.amazonaws.com/plink2-assets/${PLINK2_PREFIX}/plink2_mac_arm64_${PLINK2_DATE}.zip" ;;
    Darwin-x86_64)  PLINK2_URL="https://s3.amazonaws.com/plink2-assets/${PLINK2_PREFIX}/plink2_mac_avx2_${PLINK2_DATE}.zip" ;;
    Linux-x86_64)   PLINK2_URL="https://s3.amazonaws.com/plink2-assets/${PLINK2_PREFIX}/plink2_linux_x86_64_${PLINK2_DATE}.zip" ;;
    Linux-aarch64)
        echo "Error: PLINK 2.0 does not provide a Linux aarch64 binary." >&2
        echo "See https://www.cog-genomics.org/plink/2.0/ for available builds." >&2
        exit 1
        ;;
    *) echo "Error: unsupported OS/architecture '${OS}-${ARCH}' for PLINK 2.0" >&2; exit 1 ;;
esac

install_plink() {
    local name="$1" url="$2" src_bin="$3" dest_bin="$4"

    if [[ -x "${dest_bin}" ]]; then
        echo "  [skip] ${name} already installed at ${dest_bin}"
        return 0
    fi

    echo "  [download] ${name}"
    curl -fSL -o "${TMP_DIR}/${name}.zip" "${url}"
    python3 -c "
import os
import sys
import zipfile

with zipfile.ZipFile(sys.argv[1]) as z:
    os.makedirs(sys.argv[2], exist_ok=True)
    for member in z.infolist():
        if member.is_dir():
            continue
        member.filename = os.path.basename(member.filename)
        z.extract(member, sys.argv[2])
" "${TMP_DIR}/${name}.zip" "${TMP_DIR}/${name}"

    cp "${TMP_DIR}/${name}/${src_bin}" "${dest_bin}"
    chmod +x "${dest_bin}"
    echo "  [installed] ${dest_bin}"
}

echo "==> Installing PLINK binaries"
install_plink "plink1" "${PLINK1_URL}" "plink"  "${BIN_DIR}/plink1"
install_plink "plink2" "${PLINK2_URL}" "plink2" "${BIN_DIR}/plink2"
rm -rf "${TMP_DIR}"
echo "==> PLINK setup complete."
