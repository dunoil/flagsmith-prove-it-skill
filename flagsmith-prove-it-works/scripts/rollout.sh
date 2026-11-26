#!/usr/bin/env bash
# rollout.sh: roll the winning variant out to 100 percent, with the same flag.
# Dry-run is the default. A real rollout needs BOTH --execute and a typed
# --confirm phrase: ROLL OUT <flag> <winner> TO 100%
# The rollback command is printed BEFORE any change is made.
# Usage: rollout.sh --flag <name> --winner <key> --loser <key> [--previous-weights <w>=<n>,<l>=<n>] [--dry-run | --execute --confirm "ROLL OUT ..."]
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: rollout.sh --flag <name> --winner <key> --loser <key>
  [--previous-weights control=50,treatment=50] [--dry-run | --execute --confirm "ROLL OUT <flag> <winner> TO 100%"]

Dry-run (default) prints the rollout command and its rollback, and runs
nothing. A real rollout needs --execute plus the exact confirm phrase.
After the rollout it verifies with flagsmith evaluate for a fresh identity
and for an identity that was in the losing variant.
EOF
}

FLAG=""
WINNER=""
LOSER=""
PREVIOUS="control=50,treatment=50"
MODE="dry-run"
CONFIRM=""

while [ $# -gt 0 ]; do
  case "$1" in
    --help|-h) usage; exit 0 ;;
    --flag) FLAG="$2"; shift 2 ;;
    --winner) WINNER="$2"; shift 2 ;;
    --loser) LOSER="$2"; shift 2 ;;
    --previous-weights) PREVIOUS="$2"; shift 2 ;;
    --dry-run) MODE="dry-run"; shift ;;
    --execute) MODE="execute"; shift ;;
    --confirm) CONFIRM="$2"; shift 2 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ -z "$FLAG" ] || [ -z "$WINNER" ] || [ -z "$LOSER" ]; then
  echo "Missing required input: --flag, --winner, and --loser are all required." >&2
  usage >&2
  exit 2
fi

# Split the previous weights back into two --weight arguments for rollback.
ROLLBACK_ARGS=""
for pair in ${PREVIOUS//,/ }; do
  ROLLBACK_ARGS="${ROLLBACK_ARGS:+$ROLLBACK_ARGS }--weight ${pair}"
done

echo "ROLLOUT PLAN for flag $FLAG"
echo "Winner: $WINNER goes to 100 percent. Loser: $LOSER goes to 0 percent."
echo ""
echo "Rollback command (run this to undo the rollout):"
echo "  flagsmith flag update $FLAG $ROLLBACK_ARGS"
echo ""
echo "Rollout command:"
echo "  flagsmith flag update $FLAG --weight $WINNER=100 --weight $LOSER=0"
echo ""

if [ "$MODE" = "dry-run" ]; then
  echo "Dry-run mode: nothing was changed."
  echo "To run it for real, repeat with --execute and the typed confirm phrase:"
  echo "  rollout.sh --flag $FLAG --winner $WINNER --loser $LOSER --execute --confirm \"ROLL OUT $FLAG $WINNER TO 100%\""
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
  echo "Refused: a rollout changes production and needs a Master API Key or an OAuth login." >&2
  echo "Set FLAGSMITH_API_KEY, or run 'flagsmith login' first. Nothing was changed." >&2
  exit 3
fi

echo "Approval accepted. Rolling out $WINNER to 100 percent on flag $FLAG."
flagsmith flag update "$FLAG" --weight "$WINNER=100" --weight "$LOSER=0" --json --jq '{name, enabled}'

echo "--- verify: fresh identity ---"
flagsmith evaluate "$FLAG" --identity "rollout-check-fresh" --jq '{variant: .variant}'

echo "--- verify: identity that was in the losing variant ---"
flagsmith evaluate "$FLAG" --identity "rollout-check-loser" --jq '{variant: .variant}'

echo "Rollout done. If verification failed, roll back at once:"
echo "  flagsmith flag update $FLAG $ROLLBACK_ARGS"
