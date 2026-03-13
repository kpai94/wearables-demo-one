#!/usr/bin/env bash
set -euo pipefail

# Runs the vectorDB RAG service using uv.
# - Creates/uses .venv
# - Installs dependencies
# - Seeds Chroma
# - Starts FastAPI (uvicorn)
# - Logs ALL output to a file (stdout+stderr)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

if ! command -v uv >/dev/null 2>&1; then
  echo "ERROR: 'uv' is not installed or not on PATH. Install from https://docs.astral.sh/uv/" >&2
  exit 1
fi

# Load env vars (optional)
if [[ -f ".env" ]]; then
  # shellcheck disable=SC1091
  set -a
  source ".env"
  set +a
fi

TS="$(date +"%Y%m%d-%H%M%S")"
LOG_DIR="${LOG_DIR:-./logs}"
LOG_FILE="${LOG_FILE:-$LOG_DIR/run-$TS.log}"
mkdir -p "$LOG_DIR"

# Tee ALL output to a log file
exec > >(tee -a "$LOG_FILE") 2>&1

echo "== Apparel RAG dev runner =="
echo "Root: $ROOT_DIR"
echo "Log:  $LOG_FILE"

# Create venv if needed
if [[ ! -d ".venv" ]]; then
  echo "Creating virtual environment (.venv) using uv..."
  uv venv
else
  echo "Using existing virtual environment (.venv)"
fi

echo "Installing Python dependencies..."
uv pip install -r requirements.txt

if [[ "${SKIP_SEED:-0}" == "1" ]]; then
  echo "Skipping seed step (SKIP_SEED=1)"
else
  echo "Seeding ChromaDB (initial products)..."
  uv run python -m scripts.seed
fi

echo "Starting API server on http://0.0.0.0:8000 ..."
# Limit reload watching to project code (avoid noisy reloads from .venv changes).
uv run uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload --reload-dir app --reload-dir scripts --reload-exclude ".venv/*"
