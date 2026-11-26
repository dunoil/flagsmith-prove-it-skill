#!/usr/bin/env bash
# rollout.sh: roll the winning variant out to 100 percent by completing the
# experiment. Dry-run is the default. A real rollout needs BOTH --execute
# and a typed --confirm phrase: ROLL OUT <flag> <winner> TO 100%
# The rollback command is printed BEFORE any change is made.
#
# Verified live 26 Nov 2026 (see LIVE-TEST.md at the repo root): while an
# experiment is running, its variations are locked and `flag update` does
# NOT change what enrolled identities see, so the rollout must complete
# the experiment. Completing is irreversible: the experiment cannot be
# reopened. After completion, the rollback is a flag re-weight, which was
# also verified live.
#
# Usage: rollout.sh --flag <name> --winner <key> --loser <key> --experiment <id>
#   [--winner-variant-id <id>] [--environment <key>]
#   [--dry-run | --execute --confirm "ROLL OUT <flag> <winner> TO 100%"]
# --winner-variant-id is the numeric multivariate option id of the winner.
# It is required when the winner is a variant; omit it when the winner is
# control. When the winner is control, the rollout decision is "control".
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: rollout.sh --flag <name> --winner <key> --loser <key> --experiment <id>
  [--winner-variant-id <id>] [--environment <key>]
  [--dry-run | --execute --confirm "ROLL OUT <flag> <winner> TO 100%"]

Dry-run (default) prints the complete command, the payload, and the
rollback, and runs nothing. A real rollout needs --execute plus the exact
confirm phrase. After the rollout it verifies with flagsmith evaluate for
a fresh identity and for an identity that was in the losing variant.

Completing an experiment is irreversible. The rollback after completion
re-weights the flag: --weight <winner>=0 returns everyone to control.
EOF
}

FLAG=""
WINNER=""
LOSER=""
EXPERIMENT=""
WINNER_VARIANT_ID=""
ENV_KEY="${FLAGSMITH_ENVIRONMENT_KEY:-}"
MODE="dry-run"
CONFIRM=""

while [ $# -gt 0 ]; do
  case "$1" in
    --help|-h) usage; exit 0 ;;
    --flag) FLAG="$2"; shift 2 ;;
    --winner) WINNER="$2"; shift 2 ;;
    --loser) LOSER="$2"; shift 2 ;;
    --experiment) EXPERIMENT="$2"; shift 2 ;;
    --winner-variant-id) WINNER_VARIANT_ID="$2"; shift 2 ;;
    --environment) ENV_KEY="$2"; shift 2 ;;
    --dry-run) MODE="dry-run"; shift ;;
    --execute) MODE="execute"; shift ;;
    --confirm) CONFIRM="$2"; shift 2 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ -z "$FLAG" ] || [ -z "$WINNER" ] || [ -z "$LOSER" ] || [ -z "$EXPERIMENT" ]; then
  echo "Missing required input: --flag, --winner, --loser, and --experiment are all required." >&2
  usage >&2
  exit 2
fi
if [ "$WINNER" != "control" ] && [ -z "$WINNER_VARIANT_ID" ]; then
  echo "Missing --winner-variant-id: required when the winner is a variant (not control)." >&2
  echo "Find it with: flagsmith feature get $FLAG --json" >&2
  exit 2
fi
if [ -z "$ENV_KEY" ]; then
  echo "Missing environment key. Set FLAGSMITH_ENVIRONMENT_KEY or pass --environment <key>." >&2
  exit 2
fi

# The complete payload. "variant" needs the numeric multivariate option id;
# "control" takes no rollout_variant.
if [ "$WINNER" = "control" ]; then
  COMPLETE_JSON='{"rollout_decision": "control"}'
  ROLLBACK_CMD="flagsmith flag update $FLAG --weight $LOSER=50 --yes"
  ROLLBACK_NOTE="Rollback restores the 50/50 split manually (the experiment cannot be reopened)."
else
  COMPLETE_JSON="{\"rollout_decision\": \"variant\", \"rollout_variant\": $WINNER_VARIANT_ID}"
  ROLLBACK_CMD="flagsmith flag update $FLAG --weight $WINNER=0 --yes"
  ROLLBACK_NOTE="Rollback returns everyone to control, the flag default value. Verified live 26 Nov 2026."
fi

echo "ROLLOUT PLAN for flag $FLAG, experiment $EXPERIMENT"
echo "Winner: $WINNER goes to 100 percent. Loser: $LOSER goes to 0 percent."
echo "This COMPLETES the experiment. Completing is irreversible."
echo ""
echo "Rollback command (run this to undo the rollout):"
echo "  $ROLLBACK_CMD"
echo "  ($ROLLBACK_NOTE)"
echo ""
echo "Rollout command:"
echo "  flagsmith api api/v1/environments/<environment key>/experiments/$EXPERIMENT/complete/ -X POST --input <complete-payload.json> --json"
echo "  Payload: $COMPLETE_JSON"
echo ""

if [ "$MODE" = "dry-run" ]; then
  echo "Dry-run mode: nothing was changed."
  echo "To run it for real, repeat with --execute and the typed confirm phrase:"
  echo "  rollout.sh --flag $FLAG --winner $WINNER --loser $LOSER --experiment $EXPERIMENT --winner-variant-id $WINNER_VARIANT_ID --execute --confirm \"ROLL OUT $FLAG $WINNER TO 100%\""
  exit 0
fi

EXPECTED="ROLL OUT $FLAG $WINNER TO 100%"
if [ "$CONFIRM" != "$EXPECTED" ]; then
  echo "Refused: the confirm phrase did not match." >&2
  echo "Expected exactly: $EXPECTED" >&2
  echo "Nothing was changed." >&2
  exit 2
fi

if [ -z "${FLAGSMITH_API_KEY:-}" ]; then
  echo "Refused: completing an experiment changes production and needs a Master API Key or an OAuth login." >&2
  echo "Set FLAGSMITH_API_KEY, or run 'flagsmith login' first. Nothing was changed." >&2
  exit 3
fi

PAYLOAD_FILE="$(mktemp)"
trap 'rm -f "$PAYLOAD_FILE"' EXIT
printf '%s' "$COMPLETE_JSON" > "$PAYLOAD_FILE"

echo "Approval accepted. Completing experiment $EXPERIMENT with winner $WINNER."
flagsmith api "api/v1/environments/$ENV_KEY/experiments/$EXPERIMENT/complete/" -X POST --input "$PAYLOAD_FILE" --json --jq '{id, status, rollout_decision, rollout_variant}'

echo "--- verify: fresh identity ---"
flagsmith evaluate "$FLAG" --identity "rollout-check-fresh" --jq '{variant: .variant}'

echo "--- verify: identity that was in the losing variant ---"
flagsmith evaluate "$FLAG" --identity "rollout-check-loser" --jq '{variant: .variant}'

echo "Rollout done. Both identities must resolve to $WINNER."
echo "If verification failed, roll back at once:"
echo "  $ROLLBACK_CMD"
