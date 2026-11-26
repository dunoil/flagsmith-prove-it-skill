#!/usr/bin/env bash
# check.sh: read-only verification for flagsmith-prove-it-works.
# Works with an environment key alone (FLAGSMITH_ENVIRONMENT_KEY).
# Prints only the fields the next step needs, using --json and --jq.
# Never prints a key in full: at most its first 4 characters.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: check.sh [--flag <name>] [--identity <id>] [--project <id-or-name>] [--environment <key>]

Read-only checks, in order:
  1. flagsmith CLI version (must be v2 or later)
  2. resolved CLI context (flagsmith config)
  3. the flag as an SDK would resolve it for one identity (flagsmith evaluate)

Needs FLAGSMITH_ENVIRONMENT_KEY in the environment, or --environment.
Set FLAGSMITH_PROJECT, or pass --project. Prints nothing secret.
EOF
}

FLAG="onboarding_variant"
IDENTITY="demo-test-001"

while [ $# -gt 0 ]; do
  case "$1" in
    --help|-h) usage; exit 0 ;;
    --flag) FLAG="$2"; shift 2 ;;
    --identity) IDENTITY="$2"; shift 2 ;;
    --project) export FLAGSMITH_PROJECT="$2"; shift 2 ;;
    --environment) export FLAGSMITH_ENVIRONMENT_KEY="$2"; export FLAGSMITH_ENVIRONMENT="$2"; shift 2 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ -n "${FLAGSMITH_ENVIRONMENT_KEY:-}" ]; then
  echo "Environment key: ${FLAGSMITH_ENVIRONMENT_KEY:0:4}... (redacted)"
  export FLAGSMITH_ENVIRONMENT="${FLAGSMITH_ENVIRONMENT:-$FLAGSMITH_ENVIRONMENT_KEY}"
else
  echo "Missing FLAGSMITH_ENVIRONMENT_KEY. Set it, or pass --environment <key>." >&2
  exit 2
fi

echo "--- CLI version ---"
flagsmith --version

echo "--- CLI context ---"
flagsmith config

echo "--- evaluate $FLAG for identity $IDENTITY ---"
flagsmith evaluate "$FLAG" --identity "$IDENTITY" --jq '{name: .name, enabled: .enabled, value: .value, variant: .variant, reason: .reason}'

echo "--- evaluate $FLAG --test (exit 0 means the flag is enabled) ---"
flagsmith evaluate "$FLAG" --identity "$IDENTITY" --test
echo "Flag $FLAG is enabled for identity $IDENTITY."
