# Live test: flagsmith-prove-it-works, whole workflow end to end

Date: 26 Nov 2026, 18:18 to 18:31 WITA (10:18 to 10:31 UTC).
Test organisation: ProveIt Test (ID 42202), a throwaway organisation created
only for this test. Project: ProveIt Test (ID 56491). Production environment
client-side key: APem... (first 4 characters only, full key never printed).
Master API Key: prove-it-live-test, scope Admin, first 4 characters F8MM
(full key never printed, never written to a file, never committed).

Nothing in this test touched "Pasticair's Org" (ID 42189) or its OnboardLift
project (ID 56417). The Master API Key is scoped to the ProveIt Test
organisation: `flagsmith project list` with it returned only project 56491.

CLI: Flagsmith CLI v2.0.0. Auth for management commands: FLAGSMITH_API_KEY
in the environment. Auth for evaluation: the Production environment key.

## 1. Auth and warehouse: PASS

```text
$ flagsmith project list --json
[{"id": 56491, "name": "ProveIt Test", "organisation": 42202, ...}]

$ flagsmith environment list --project 56491 --json
Development (id 120844), Production (id 120845)

$ flagsmith api api/v1/environments/APem.../warehouse-connections/ --json
[{"id": 12830, "warehouse_type": "flagsmith", "status": "created",
  "total_events_received": 0, "unique_events_count": 0}]
```

The managed Flagsmith warehouse exists and was connected, so the
experiment part could proceed.

## 2. Multivariate flag: PASS, with one finding

```text
$ flagsmith feature create prove_it_demo --value control --enabled -p 56491 -e APem...
Created feature prove_it_demo (305290)
{"id": 305290, "name": "prove_it_demo", "type": "standard",
 "default_value": "control", "enabled": true}

$ flagsmith feature variant add prove_it_demo --value control --key control --weight 0
Error: POST .../projects/56491/features/305290/mv-options/ returned 400 Bad Request:
"control" is a reserved variant key.

$ flagsmith feature variant add prove_it_demo --value treatment --key treatment --weight 0
Added variant treatment (37163) to prove_it_demo

$ flagsmith feature get prove_it_demo --json
{"id": 305290, "name": "prove_it_demo", "type": "multivariate",
 "default_value": "control", "enabled": true,
 "variants": [{"id": 37163, "value": "treatment", "weight": 0, "key": "treatment"}]}
```

Finding: `control` is a reserved variant key and cannot be added as a
variation. Control is the flag's own default value. Only non-control
variations are added with `feature variant add`, and the experiment
payload lists only those: control gets the rest of the allocation. The
skill, its payload template, and `plan.sh` were wrong on this point and
have been fixed.

## 3. Metric: PASS, payload exactly as documented

```text
$ flagsmith api api/v1/environments/APem.../experiment-metrics/ \
    --input metric-payload.json --json
{"id": 601, "name": "prove_it_signup_completed", "aggregation": "occurrence",
 "direction": "up", "definition": {"version": 1, "event": "prove_it_signup_completed"}}
```

Payload used: `{"name": "prove_it_signup_completed", "aggregation":
"occurrence", "direction": "up", "definition": {"version": 1, "event":
"prove_it_signup_completed"}}`. It matches the official Flagsmith guide
"Set Up an Experiment with a Coding Agent" exactly.

## 4. Experiment: PASS, payload corrected for the control finding

```text
$ flagsmith api api/v1/environments/APem.../experiments/ \
    --input experiment-payload.json --json
{"id": 608, "feature": 305290, "name": "Prove it works live test",
 "hypothesis": "A short 3-field signup with sample data converts more often
  than a 6-field signup with an empty dashboard.",
 "status": "created", "started_at": null, "ended_at": null}
```

Payload used: feature 305290, metric 601 with expected direction
`increase`, rollout enabled, rollout_percentage 100, feature_state_value
control, and one multivariate entry: variation 37163 at 50 percent.
Control gets the other 50 percent because it is the default value, not a
listed variation. The template in this repo previously listed a control
variation id that does not exist; it has been fixed.

## 5. Start: PASS, but only with -X POST

```text
$ flagsmith api api/v1/environments/APem.../experiments/608/start/ --json
Error: GET .../experiments/608/start/ returned 405 Method Not Allowed
{"detail": "Method \"GET\" not allowed."}

$ flagsmith api api/v1/environments/APem.../experiments/608/start/ -X POST --json
{"id": 608, "status": "running", "started_at": "2026-11-26T10:21:55.827169Z", ...}
```

Finding: `flagsmith api` defaults to GET. A bodiless POST (start, results
refresh, complete) needs `-X POST`. The `--input` flag implies POST for
calls with a body (metric and experiment creation worked without `-X`),
but a call with no body does not. The skill and its scripts now use
`-X POST` on every bodiless POST.

## 6. Traffic and results: PASS, real numbers

Ten test identities through the Node.js SDK (`@flagsmith/nodejs`,
`getExperimentFlag`, then `trackEvent` for 6 of them, then `flushEvents`):

```text
proveit-test-01 -> control     proveit-test-06 -> treatment
proveit-test-02 -> control     proveit-test-07 -> control
proveit-test-03 -> control     proveit-test-08 -> treatment
proveit-test-04 -> treatment   proveit-test-09 -> control
proveit-test-05 -> control     proveit-test-10 -> control
counts: {"control": 7, "treatment": 3, "unknown": 0, "signup": 6}
```

Cross-check with the CLI: `flagsmith evaluate prove_it_demo --identity
proveit-test-04` returned variant `treatment`. About 90 seconds later,
after `POST .../experiments/608/results/refresh/ -X POST`, the results
read:

```json
{"results": {"as_of": "2026-11-26T10:23:26.837214Z",
  "payload": {"metrics": [{"metric_id": 601,
    "variants": {"control": {"n": 7, "sum": 3.0},
                 "treatment": {"n": 3, "sum": 3.0}},
    "inference": {"treatment": null}}],
  "exposures_timeseries": {"points": [{"new_identities":
    {"control": 7, "treatment": 3}}]}}}}
```

Exposures: control 7, treatment 3. Conversions: control 3 of 7,
treatment 3 of 3. Inference is null: 10 exposures are far too few for the
Bayesian engine to call a winner, which is exactly what the skill tells
the user to expect and report.

## 7. Rollout: FAIL first, then PASS with the correct endpoint

### 7a. `flag update` while the experiment is running: FAIL

```text
$ flagsmith flag update prove_it_demo --weight treatment=100 -p 56491 -e APem...
Error: pass --yes to confirm "Update prove_it_demo in environment
Production (APem...)?" without an interactive terminal

$ flagsmith flag update prove_it_demo --weight treatment=100 --yes -p 56491 -e APem...
Set prove_it_demo weights to treatment=100 in environment Production (APem...)
```

The command succeeded and the environment feature state showed
treatment at 100 percent. But evaluation still split about 50/50:
proveit-test-01, -02, -05, -07 and two fresh identities resolved to
control, one fresh identity to treatment, and the experiment object
still showed its rollout at 50/50. Finding: while an experiment is
running, its variations are locked and its rollout governs evaluation.
`flag update` changes the flag's environment state but does not change
what enrolled identities see. The skill previously told the user to roll
out with `flag update` while the experiment was running. That was wrong
and has been fixed. Two smaller findings from the same step: `flag
update` prompts for confirmation and needs `--yes` in a non-interactive
run, and `--weight control=...` cannot be used because control has no
variant key.

### 7b. Complete the experiment: PASS

The complete endpoint is `POST .../experiments/<id>/complete/` and it
requires a `rollout_decision` field. These values were tried and
rejected with 400 "is not a valid choice": `treatment`, `37163` (as a
string and as a JSON integer), `CONTROL`, `TREATMENT`, and the variation
UUID. The valid values, read from the Flagsmith open-source serializer
(`ExperimentRolloutDecisionSerializer` in the Flagsmith repo), are:

- `control`: roll out control, no `rollout_variant` allowed.
- `variant`: roll out one variation, with `rollout_variant` set to the
  multivariate option id (integer). It must belong to the experiment's
  feature.
- `disable`: disable the flag.

```text
$ flagsmith api api/v1/environments/APem.../experiments/608/complete/ \
    -X POST --input complete-payload.json --json
{"id": 608, "status": "completed",
 "started_at": "2026-11-26T10:21:55.827169Z",
 "ended_at": "2026-11-26T10:26:07.916311Z",
 "rollout_decision": "variant", "rollout_variant": 37163}
```

Payload used: `{"rollout_decision": "variant", "rollout_variant": 37163}`.
Verification right after completion, six identities (four that were
control, two fresh): all six resolved to `treatment`. The winner is now
served to everyone, with the same flag.

## 8. Rollback: PASS, verified live after completion

```text
$ flagsmith flag update prove_it_demo --weight treatment=0 --yes -p 56491 -e APem...
Set prove_it_demo weights to treatment=0 in environment Production (APem...)

proveit-test-01 -> control
proveit-test-04 -> control
rollout-check-fresh-006 -> control
```

After the experiment is completed, the variations are unlocked and
`flag update --weight <winner>=0 --yes` reverts everyone to control.
That is the rollback the skill prints. Note that completing an
experiment is irreversible: it cannot be reopened. The typed approval
gate exists for exactly this reason.

## What changed in the skill because of this test

- Experiment payload template: only non-control variations are listed;
  control gets the rest. `assets/experiment-payload.json` fixed.
- New asset: `assets/complete-payload.json` for the complete call.
- Rollout step rewritten: complete the experiment with
  `rollout_decision` (`variant` plus `rollout_variant`, or `control`, or
  `disable`), verify with `evaluate`, and only then use `flag update`
  as the rollback. `scripts/rollout.sh` rewritten to that flow.
- Every bodiless POST (`start`, `results/refresh`, `complete`) now uses
  `-X POST` in the skill, the references, and the scripts.
- `flag update` now always carries `--yes` in non-interactive use.
- `feature variant add` is documented as non-control variations only;
  `control` is reserved and cannot be added.
- The Master API Key route for management commands is now live-tested,
  not just help-verified: project list, environment list, feature
  create/get/variant add, flag update, and `flagsmith api` on the Admin
  API all ran against Flagsmith Cloud in this test.

## Key status after the test

The test Master API Key (prove-it-live-test, F8MM...) is still active.
The Flagsmith CLI v2.0.0 has no documented command to delete an API key,
so it was not revoked from the CLI and no endpoint was guessed. Revoke
it in the dashboard: ProveIt Test organisation, Organisation Settings,
API Access, delete the key named prove-it-live-test. The key is scoped
to the throwaway ProveIt Test organisation only and cannot see or change
the OnboardLift project. No key is stored in this repo: the environment
key appears here only as APem..., the Master API Key only as F8MM....

## Token and output count

This transcript file: 11,308 bytes, 251 lines, 1,508 words, about 2,827
tokens (characters divided by 4). SKILL.md after the live-test fixes:
396 lines, 17,453 bytes, about 4,363 tokens, still under the 500-line
and 5,000-token targets.
Demo run (DEMO.md): 1,985 bytes, 51 lines, about 496 tokens.
