# Experiment and metric API calls

The Flagsmith CLI v2.0.0 has no direct experiment or metric command, so this
skill uses `flagsmith api` with the raw Admin API endpoints. The payloads
below come from the official Flagsmith guide "Set Up an Experiment with a
Coding Agent" (https://docs.flagsmith.com/experimentation/set-up-with-a-coding-agent),
which is the reference the Flagsmith team itself gives to coding agents.
They were live-tested on 26 Nov 2026 against Flagsmith Cloud in the
ProveIt Test organisation (see `LIVE-TEST.md` at the repo root): metric
created (id 601), experiment created (id 608), started, read, completed,
and rolled back. Replace the placeholders before use, and keep the
templates in `assets/` next to the payloads.

All calls need a Master API Key (`FLAGSMITH_API_KEY`) or an OAuth login.
`<environment key>` is the client-side environment key of the environment
the experiment runs in. The environment must have a warehouse connected,
or experiments cannot run.

`flagsmith api` defaults to GET. A call with a JSON body (`--input`)
implies POST, but a bodiless POST (start, results refresh, complete)
needs `-X POST`. Without it the call fails with 405 Method Not Allowed.
That was verified live: the start call without `-X POST` returned
`{"detail": "Method \"GET\" not allowed."}`.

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
    {"multivariate_feature_option": <treatment variation id>, "percentage_allocation": 50}]}}
```

Notes:

- `feature` is the numeric feature id from `flagsmith feature get`, not
  the flag name.
- Only non-control variations are listed, each with its own
  `percentage_allocation` (50 here). Control is the flag's own default
  value, not a variation: `control` is a reserved variant key and cannot
  be added with `feature variant add` (verified live: the API returns
  400 `"control" is a reserved variant key`). Control gets the rest of
  the allocation. Listing a control variation id in this payload is
  wrong: no such id exists.
- Every variation needs a key, or it records no exposures; add variants
  with `flagsmith feature variant add` first.
- Creating the experiment does not start it. Do not start it until the
  code that reads the flag and sends the event is in place. Starting locks
  the flag and turns on the rollout.

## 4. Start the experiment (step 5)

```bash
flagsmith api api/v1/environments/<environment key>/experiments/<id>/start/ -X POST --json
flagsmith api api/v1/environments/<environment key>/experiments/<id>/ --json --jq '{id, status}'
```

Check the status is `running`. The start call needs `-X POST`: without
it the CLI sends GET and the API returns 405.

## 5. Refresh and read results (step 6)

```bash
flagsmith api api/v1/environments/<environment key>/experiments/<id>/results/refresh/ -X POST --json
flagsmith api api/v1/environments/<environment key>/experiments/<id>/results/ --json --jq '.'
```

Refresh is allowed once every 5 minutes, and it also needs `-X POST`.
The results call returns the exposure counts, the conversion rate per
variant, and the win probability. `scripts/results.sh` runs both calls
and prints the dashboard link. Live-tested result shape (10 exposures):
control n 7 with 3 conversions, treatment n 3 with 3 conversions, and
`inference` null, because 10 exposures are far too few for the Bayesian
engine to call a winner. Report the counts and say plainly how much
traffic would raise confidence.

## 6. Roll the winner out: complete the experiment (step 7)

Do not roll out with `flagsmith flag update` while the experiment is
running. Verified live: while running, the variations are locked and the
experiment rollout governs evaluation, so a `flag update --weight
treatment=100` changes the flag's environment state but enrolled
identities still split 50/50. The rollout happens by completing the
experiment:

```bash
flagsmith api api/v1/environments/<environment key>/experiments/<id>/complete/ \
  -X POST --input assets/complete-payload.json --json --jq '{id, status, rollout_decision, rollout_variant}'
```

Payload (`assets/complete-payload.json`): roll out one variation with

```json
{"rollout_decision": "variant", "rollout_variant": <multivariate option id>}
```

or roll out control with `{"rollout_decision": "control"}`, or disable
the flag with `{"rollout_decision": "disable"}`. `rollout_variant` is
required only for `variant`, and it must be the numeric id of a
multivariate option of the experiment's feature. The variant key
(`treatment`), the key in upper case, and the variation UUID are all
rejected with 400 "is not a valid choice"; that was verified live, and
the valid values were confirmed against the Flagsmith open-source
`ExperimentRolloutDecisionSerializer`.

Completing is irreversible: the experiment cannot be reopened, and its
status becomes `completed` with `ended_at` set. That is why the typed
approval gate exists. After completion, verify with `flagsmith evaluate`
for a fresh identity and for an identity that was in the losing variant.
Live-tested: after completing with the treatment variant, six identities
(four previously control, two fresh) all resolved to `treatment`.

## 7. Rollback, after completion only

Once the experiment is completed, the variations are unlocked and the
flag can be re-weighted again. The rollback is:

```bash
flagsmith flag update <flag> --weight <winner>=0 --yes
```

Live-tested: after completing the experiment with the treatment variant,
`flagsmith flag update prove_it_demo --weight treatment=0 --yes`
returned every tested identity to `control`. Two notes: `flag update`
prompts for confirmation and needs `--yes` in a non-interactive run
(without it the CLI refuses with "pass --yes to confirm"), and
`--weight control=...` cannot be used because control has no variant
key; setting the winner's weight to 0 restores control, which is the
flag's default value.

## Dashboard link

```text
<dashboard>/project/<project id>/environment/<environment key>/experiments/<id>
```

The dashboard is https://app.flagsmith.com on Cloud.
