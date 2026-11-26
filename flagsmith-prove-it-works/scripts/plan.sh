#!/usr/bin/env bash
# plan.sh: dry-run planner for flagsmith-prove-it-works.
# Prints the exact commands for the whole job. Runs nothing.
# Show this plan to the user and get approval before running any of it.
# Usage: plan.sh --flag <name> --metric <name> --event <event> --project <id> [--control-value <v>] [--treatment-value <v>] [--hypothesis <text>]
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: plan.sh --flag <name> --metric <name> --event <event> --project <id>
  [--control-value <value>] [--treatment-value <value>] [--hypothesis <text>]
  [--environment <key>] [--experiment <name>]

Prints the exact commands for: verify, create the multivariate flag,
create the metric, create the 50/50 experiment, start it, read results,
and roll the winner out. It executes none of them. This is the plan the
user approves before any production mutation.
EOF
}

FLAG=""
METRIC=""
EVENT=""
PROJECT="${FLAGSMITH_PROJECT:-}"
CONTROL_VALUE="control"
TREATMENT_VALUE="treatment"
HYPOTHESIS="The treatment version beats the control version on the primary metric."
EXPERIMENT=""
ENV_KEY="${FLAGSMITH_ENVIRONMENT_KEY:-}"

while [ $# -gt 0 ]; do
  case "$1" in
    --help|-h) usage; exit 0 ;;
    --flag) FLAG="$2"; shift 2 ;;
    --metric) METRIC="$2"; shift 2 ;;
    --event) EVENT="$2"; shift 2 ;;
    --project) PROJECT="$2"; shift 2 ;;
    --control-value) CONTROL_VALUE="$2"; shift 2 ;;
    --treatment-value) TREATMENT_VALUE="$2"; shift 2 ;;
    --hypothesis) HYPOTHESIS="$2"; shift 2 ;;
    --experiment) EXPERIMENT="$2"; shift 2 ;;
    --environment) ENV_KEY="$2"; shift 2 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ -z "$FLAG" ] || [ -z "$METRIC" ] || [ -z "$EVENT" ] || [ -z "$PROJECT" ]; then
  echo "Missing required input: --flag, --metric, --event, and --project are all required." >&2
  usage >&2
  exit 2
fi
if [ -z "$EXPERIMENT" ]; then EXPERIMENT="$FLAG experiment"; fi
if [ -n "$ENV_KEY" ]; then ENV_DISPLAY="${ENV_KEY:0:4}..."; else ENV_DISPLAY="<environment key>"; fi

cat <<EOF
PLAN: prove it works with Flagsmith Experimentation
===================================================
Flag:        $FLAG (multivariate, control vs treatment)
Metric:      $METRIC (event: $EVENT, occurrence, higher is better)
Project:     $PROJECT
Environment: $ENV_DISPLAY (full key never printed)
Experiment:  $EXPERIMENT, 50/50 split
Hypothesis:  $HYPOTHESIS

This plan runs NOTHING. Each step needs human approval before it runs.

Step 1, verify (read-only):
  flagsmith --version
  flagsmith project list --json --jq '.[] | {id, name}'
  flagsmith environment list --project $PROJECT --json --jq '.[] | {name}'
  flagsmith api api/v1/environments/<environment key>/warehouse-connections/ --json --jq 'length'
  scripts/check.sh --flag $FLAG --identity demo-test-001

Step 2, create the flag (needs Master API Key or OAuth login):
  flagsmith feature create $FLAG --value $CONTROL_VALUE --enabled
  flagsmith feature variant add $FLAG --value $TREATMENT_VALUE --key treatment --weight 0
  flagsmith feature get $FLAG --json
  (Only non-control variations are added: control is a reserved variant
  key and cannot be added. Control is the flag's default value.)

Step 3, create the metric (needs Master API Key or OAuth login):
  flagsmith api api/v1/environments/<environment key>/experiment-metrics/ --input assets/metric-payload.json --json --jq '{id, name}'
  Payload: {"name": "$METRIC", "aggregation": "occurrence", "direction": "up", "definition": {"version": 1, "event": "$EVENT"}}

Step 4, create the experiment, 50/50, do NOT start it yet (needs Master API Key or OAuth login):
  flagsmith api api/v1/environments/<environment key>/experiments/ --input assets/experiment-payload.json --json --jq '{id, name, status}'
  Payload: see assets/experiment-payload.json (feature, name, hypothesis, metric with expected_direction increase, 50/50 rollout)

Step 5, code changes, then start (needs approval of the code diff first, then of the start):
  flagsmith api api/v1/environments/<environment key>/experiments/<id>/start/ -X POST --json
  flagsmith api api/v1/environments/<environment key>/experiments/<id>/ --json --jq '{id, status}'
  (Start is a bodiless POST: -X POST is required, or the API returns 405.)

Step 6, read the result (needs Master API Key or OAuth login):
  scripts/results.sh --experiment <id>

Step 7, roll the winner out (needs a typed approval, see scripts/rollout.sh):
  scripts/rollout.sh --flag $FLAG --winner <winner> --loser <loser> --experiment <id> --winner-variant-id <id> --dry-run
  scripts/rollout.sh --flag $FLAG --winner <winner> --loser <loser> --experiment <id> --winner-variant-id <id> --execute --confirm "ROLL OUT $FLAG <winner> TO 100%"
  (The rollout completes the experiment with rollout_decision "variant"
  plus the winner's multivariate option id, or "control". Do not use
  flag update while the experiment is running: variations are locked and
  it does not change what enrolled identities see.)

Rollback, ready before any rollout (runs after completion only):
  flagsmith flag update $FLAG --weight <winner>=0 --yes

End of plan.
EOF
