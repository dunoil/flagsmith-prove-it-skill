#!/usr/bin/env bash
# results.sh: refresh and read experiment results for flagsmith-prove-it-works.
# Read-only on the experiment itself, but it calls the Admin API, so it needs
# a Master API Key (FLAGSMITH_API_KEY) or an OAuth login. Without either it
# prints the exact commands and stops, instead of failing obscurely.
# Refresh is allowed once every 5 minutes.
# Usage: results.sh --experiment <id> [--environment <key>]
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: results.sh --experiment <id> [--environment <key>]

Refreshes the experiment results (once per 5 minutes) and prints the
result with --json and --jq: status, exposures per variant, conversion
rate per variant, and win probability.

Needs FLAGSMITH_API_KEY or an OAuth login. With only an environment key
this stops and shows the commands instead, because the Admin API refuses
environment-key-only credentials.
EOF
}

EXPERIMENT=""
ENV_KEY="${FLAGSMITH_ENVIRONMENT_KEY:-}"

while [ $# -gt 0 ]; do
  case "$1" in
    --help|-h) usage; exit 0 ;;
    --experiment) EXPERIMENT="$2"; shift 2 ;;
    --environment) ENV_KEY="$2"; shift 2 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ -z "$EXPERIMENT" ]; then
  echo "Missing --experiment <id>." >&2; usage >&2; exit 2
fi
if [ -z "$ENV_KEY" ]; then
  echo "Missing environment key. Set FLAGSMITH_ENVIRONMENT_KEY or pass --environment <key>." >&2
  exit 2
fi

if [ -z "${FLAGSMITH_API_KEY:-}" ]; then
  cat <<EOF
Cannot read results yet: this step needs a Master API Key or an OAuth login.
With only an environment key the Admin API refuses the call (verified live:
the CLI reports the OS keychain is unavailable on a headless machine and
asks for FLAGSMITH_API_KEY instead).

Run these once FLAGSMITH_API_KEY is set, or after 'flagsmith login':
  flagsmith api api/v1/environments/<environment key>/experiments/$EXPERIMENT/results/refresh/ -X POST --json
  flagsmith api api/v1/environments/<environment key>/experiments/$EXPERIMENT/results/ --json --jq '.'

Dashboard link:
  https://app.flagsmith.com/project/<project id>/environment/<environment key>/experiments/$EXPERIMENT
EOF
  exit 3
fi

echo "--- refresh results for experiment $EXPERIMENT (allowed once per 5 minutes) ---"
# Refresh is a bodiless POST: flagsmith api defaults to GET, so -X POST is required.
flagsmith api "api/v1/environments/$ENV_KEY/experiments/$EXPERIMENT/results/refresh/" -X POST --json --jq '{status}'

echo "--- results ---"
flagsmith api "api/v1/environments/$ENV_KEY/experiments/$EXPERIMENT/results/" --json --jq '.'

echo "--- experiment status ---"
flagsmith api "api/v1/environments/$ENV_KEY/experiments/$EXPERIMENT/" --json --jq '{id, name, status}'
