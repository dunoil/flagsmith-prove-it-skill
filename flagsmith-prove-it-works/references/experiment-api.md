# Experiment and metric API calls

The Flagsmith CLI v2.0.0 has no direct experiment or metric command, so this
skill uses `flagsmith api` with the raw Admin API endpoints. The payloads
below come from the official Flagsmith guide "Set Up an Experiment with a
Coding Agent" (https://docs.flagsmith.com/experimentation/set-up-with-a-coding-agent),
which is the reference the Flagsmith team itself gives to coding agents.
They are labelled docs-verified, not live-tested here, because the demo run
had no Master API Key: the live test of `flagsmith api` on the Admin API
failed with the keychain error documented in `cli-reference.md`, and this
skill never creates a flag, metric, or experiment against the live
OnboardLift project. Replace the placeholders before use, and keep the
templates in `assets/` next to the payloads.

All calls need a Master API Key (`FLAGSMITH_API_KEY`) or an OAuth login.
`<environment key>` is the client-side environment key of the environment
the experiment runs in. The environment must have a warehouse connected,
or experiments cannot run.

## 1. Check the warehouse (read-only, step 1)

```bash
flagsmith api api/v1/environments/<environment key>/warehouse-connections/ --json --jq 'length'
```

If the result is zero, stop and send the user to
https://docs.flagsmith.com/experimentation/connect-a-warehouse

## 2. Create a metric (step 3)

```bash
flagsmith api api/v1/environments/<environment key>/experiment-metrics/ \
  --input assets/metric-payload.json --json --jq '{id, name}'
```

Payload (`assets/metric-payload.json`):

```json
{"name": "<name>", "aggregation": "occurrence", "direction": "up",
 "definition": {"version": 1, "event": "<event>"}}
```

Notes:

- `aggregation` is `occurrence` for "how many times the event fired".
- `direction` is `up` when more of the event is better.
- The event name is case-sensitive and must match exactly what the code
  sends. A mismatch measures nothing and fails silently.

## 3. Create the experiment, 50/50 (step 4)

```bash
flagsmith api api/v1/environments/<environment key>/experiments/ \
  --input assets/experiment-payload.json --json --jq '{id, name, status}'
```

Payload (`assets/experiment-payload.json`):

```json
{"feature": <flag id>, "name": "<name>", "hypothesis": "<hypothesis>",
 "metrics": [{"metric": <metric id>, "expected_direction": "increase"}],
 "experiment_rollout": {"enabled": true, "rollout_percentage": 100,
  "feature_state_value": {"type": "string", "value": "control"},
  "multivariate_feature_state_values": [
    {"multivariate_feature_option": <variation id>, "percentage_allocation": 50}]}}
```

Notes:

- `feature` is the numeric feature id from `flagsmith feature get`, not
  the flag name.
- Each variation gets its own `percentage_allocation` (50 each here) and
  control gets the rest. Every variation needs a key, or it records no
  exposures; add variants with `flagsmith feature variant add` first.
- Creating the experiment does not start it. Do not start it until the
  code that reads the flag and sends the event is in place. Starting locks
  the flag and turns on the rollout.

## 4. Start the experiment (step 5)

```bash
flagsmith api api/v1/environments/<environment key>/experiments/<id>/start/ --json
flagsmith api api/v1/environments/<environment key>/experiments/<id>/ --json --jq '{id, status}'
```

Check the status is `running`.

## 5. Refresh and read results (step 6)

```bash
flagsmith api api/v1/environments/<environment key>/experiments/<id>/results/refresh/ --json
flagsmith api api/v1/environments/<environment key>/experiments/<id>/results/ --json --jq '.'
```

Refresh is allowed once every 5 minutes. The results call returns the
exposure counts, the conversion rate per variant, and the win probability.
`scripts/results.sh` runs both calls and prints the dashboard link.

## 6. Roll the winner out (step 7)

No API call is needed. Re-weight the same flag with the CLI:

```bash
flagsmith flag update <flag> --weight <winner>=100 --weight <loser>=0
```

Then verify with `flagsmith evaluate` for a fresh identity and for an
identity that was in the losing variant. Both must resolve to the winner.
The rollback is the same command with the previous weights:

```bash
flagsmith flag update <flag> --weight <winner>=50 --weight <loser>=50
```

## Dashboard link

```text
<dashboard>/project/<project id>/environment/<environment key>/experiments/<id>
```

The dashboard is https://app.flagsmith.com on Cloud.
