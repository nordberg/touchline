#!/usr/bin/env bash
set -euo pipefail

# Rapid live API verification loop for local agents (e.g., Antigravity / agy).
# Rebuilds ./bin/touchline, refreshes ANTHROPIC_AUTH_TOKEN via `ant` if needed,
# and executes 1 transfer + 1 matchweek probe call (~2 seconds total) printing
# verbatim LLM output and exact typed parser diagnostics on any failure.
#
# Usage:
#   ./scripts/verify_api.sh [touchline.toml] [--phase transfer|matchweek|both] [--show-prompt] [--full]

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

export PATH="$HOME/.blood/bin:$PATH"

CONFIG="touchline.toml"
if [[ $# -gt 0 && "${1}" != --* ]]; then
  CONFIG="$1"
  shift
fi

PHASE="both"
SHOW_PROMPT=""
RUN_FULL=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --phase)
      PHASE="${2:?missing value for --phase}"
      shift 2
      ;;
    --show-prompt)
      SHOW_PROMPT="--show-prompt"
      shift
      ;;
    --full)
      RUN_FULL=1
      shift
      ;;
    -h|--help)
      echo "Usage: $0 [touchline.toml] [--phase transfer|matchweek|both] [--show-prompt] [--full]"
      exit 0
      ;;
    *)
      echo "verify_api.sh: unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

if [[ ! -f "$CONFIG" ]]; then
  echo "verify_api.sh: config file not found: $CONFIG" >&2
  exit 2
fi

echo "==> [1/3] Checking and building ./bin/touchline..."
blood check --all-errors
blood build touchline.main -o ./bin/touchline

# If config uses ANTHROPIC_AUTH_TOKEN and it isn't exported yet, auto-refresh via `ant`.
API_KEY_ENV="$(grep -E '^\s*api_key_env\s*=' "$CONFIG" | head -n1 | sed -E 's/.*=\s*"([^"]+)".*/\1/' || true)"
if [[ "$API_KEY_ENV" == "ANTHROPIC_AUTH_TOKEN" && -z "${ANTHROPIC_AUTH_TOKEN:-}" ]]; then
  if command -v ant >/dev/null 2>&1; then
    echo "==> Refreshing ANTHROPIC_AUTH_TOKEN via ant auth print-credentials..."
    ANTHROPIC_AUTH_TOKEN="$(env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN ant auth print-credentials --access-token)"
    export ANTHROPIC_AUTH_TOKEN
  fi
fi

echo "==> [2/3] Probing live LLM integration (phase=$PHASE)..."
# shellcheck disable=SC2086
./bin/touchline probe --config "$CONFIG" --phase "$PHASE" --show-raw $SHOW_PROMPT

if [[ "$RUN_FULL" -eq 1 ]]; then
  echo "==> [3/3] Running 1-season fail-fast benchmark smoke check..."
  ./bin/touchline bench --config "$CONFIG" --tier midtable --trials 1 --fail-fast --no-tui
else
  echo "==> [3/3] Probe passed! Pass --full to also run a 1-season --fail-fast benchmark."
fi
