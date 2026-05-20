#!/usr/bin/env bash
#
# setup_python.sh
# ----------------
# Creates a local Python virtual environment in tools/venv/ and installs the
# small set of Python packages used by the summary scripts.
#
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
VENV_DIR="${PROJECT_DIR}/tools/venv"
REQUIREMENTS="${PROJECT_DIR}/requirements.txt"

if [[ -d "${VENV_DIR}" && ! -x "${VENV_DIR}/bin/python" ]]; then
    echo "  [recreate] Python venv is missing bin/python at ${VENV_DIR}"
    rm -rf "${VENV_DIR}"
fi

if [[ -d "${VENV_DIR}" ]]; then
    if ! "${VENV_DIR}/bin/python" -m pip --version >/dev/null 2>&1; then
        echo "  [recreate] Python venv has a broken pip at ${VENV_DIR}"
        rm -rf "${VENV_DIR}"
    fi
fi

if [[ -d "${VENV_DIR}" ]]; then
    echo "  [skip] Python venv already exists at ${VENV_DIR}"
else
    echo "  [create] Python venv at ${VENV_DIR}"
    python3 -m venv "${VENV_DIR}"
fi

echo "  [install] Python dependencies"
"${VENV_DIR}/bin/python" -m pip install --quiet --upgrade pip
"${VENV_DIR}/bin/python" -m pip install --quiet -r "${REQUIREMENTS}"

echo "==> Python setup complete."
