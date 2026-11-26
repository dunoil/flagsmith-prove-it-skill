---
name: flagsmith-prove-it-works
description: Take a coding agent through a whole Flagsmith A/B test with the Flagsmith CLI v2: verify the project and environment, create or verify a multivariate flag and a metric, create a 50/50 experiment, check exposure data and win probability, then roll the winner out to 100 percent with the same flag and leave a rollback note. Use this when a user asks to prove a change works with a real experiment, to set up an A/B test, or to ship the winning version. Defaults to dry-run planning and needs a typed human approval before any production mutation.
license: MIT
compatibility: Requires Flagsmith CLI v2.0.0 or later, bash, and jq. Needs network access to Flagsmith Cloud (https://api.flagsmith.com) or a self-hosted Flagsmith instance.
metadata:
  flagsmith-cli: ">=2.0.0"
  track: "Toggle Wars Track 04, Prove it works"
---

# Prove it works: set up an experiment and roll the winner out

Use this skill when a user wants proof that a change is better, not just a flag
that is on. The skill takes an agent through the whole job with the Flagsmith
CLI: verify, plan, create the flag and the metric, create the experiment, start
it, read the result, roll the winner out to everyone with the same flag, and
leave a rollback note. It does not do half the job and stop at flag creation.

## Safety rules, read first

These rules are not optional. They are the point of the skill.

1. **Plan mode is the default.** Before any command that changes anything,
   run `scripts/plan.sh` and show the user the exact commands. Do not run
   them until the user approves.
2. **Production needs a typed approval.** No production mutation runs on a
   plain "yes". The user must type the confirm phrase the script asks for,
   for example `ROLL OUT onboarding_variant treatment TO 100%`. A vague
   approval does not count.
3. **Show the rollback before the rollout.** Every rollout step prints its
   rollback command first. If you cannot state the rollback, do not roll out.
4. **Stop on the first error.** Show the exact error, do not guess a fix,
   and do not work around it by trying a different mutation.
5. **Never print a key.** Keys travel only in environment variables. If a
   key must appear in output, show at most its first 4 characters.
   Never commit a key. Never copy an admin key into the repository.
6. **One experiment per flag.** If the flag already has a running experiment,
   stop and tell the user. Do not create a second one.

## What you need before step 1

Ask the user these questions first and wait for the answers. Do not guess.

- What do you want to test? Find the component or file that renders it.
- What counts as success? Find where that happens in the code; the
  conversion event goes there.
- Which Flagsmith project and environment? Production is the default
  assumption only if the user says so; otherwise ask.
- Which Flagsmith are we using? Flagsmith Cloud, or a self-hosted instance
  (ask for its API URL and, for a local instance, the path to the
  `flagsmith.env` file the local setup wrote).

If there is no app to change, offer a tiny demo instead: a single HTML page
or a script that simulates users, so results show up within minutes.

## Auth: two routes, and what each one can do

| Route | How | Can do |
| --- | --- | --- |
| OAuth login | `flagsmith login`, then `flagsmith init` | Everything, including management commands |
| Master API Key | `FLAGSMITH_API_KEY` set in the environment | Everything, including management commands |
| Environment key only | `FLAGSMITH_ENVIRONMENT_KEY` set in the environment | Read-only evaluation only: `flagsmith evaluate`, `flagsmith api --sdk` |

The user creates a Master API Key in the Flagsmith dashboard
(Settings, API keys) and passes it as an environment variable. The agent
never asks for the key value in chat and never writes it to a file.

Verified on 26 Nov 2026 against Flagsmith Cloud with CLI v2.0.0: with only an
environment key, `flagsmith evaluate` works, but `flagsmith flag list`,
`flagsmith feature get`, `flagsmith project list`, `flagsmith environment
list`, and `flagsmith api` (Admin API) all fail with
`OS keychain unavailable: exec: "dbus-launch": executable file not found in
$PATH`, and the CLI itself says to set `FLAGSMITH_API_KEY` instead. On a
headless machine there is no browser OAuth and no keyring, so the Master API
Key is the only route to management commands. See
`references/cli-reference.md` for the full verified table. A full live
test with a Master API Key on 26 Nov 2026 (see `LIVE-TEST.md` at the repo
root) proved the management route works end to end: project and
environment list, feature create and get, variant add, flag update, and
every `flagsmith api` call in this skill ran against real Flagsmith Cloud.

For read-only checks the environment key is enough. For creating a flag, a
metric, an experiment, or a rollout, you need OAuth login or a Master API
Key. If neither is available, stop after the verification step, show the user
exactly which step needs the key, and do not pretend the job is done.

## Step 0: verify the CLI and the connection

```bash
flagsmith --version            # must report v2 or later
scripts/check.sh --help        # read-only helper, see scripts/check.sh
```

Install the CLI if it is missing or older than v2:

```bash
curl -fsSL https://get.flagsmith.com | sh
```

Use `npm install -g @flagsmith/cli` only as a fallback. Then bind the
repository to the project and environment:

```bash
flagsmith init --project <project> --environment <environment key>
```

This writes `flagsmith.json`, which holds no secrets and is safe to commit.
Check the resolved context with `flagsmith config`.

## Step 1: verify the project and environment, read-only

```bash
flagsmith project list --json --jq '.[] | {id, name}'
flagsmith environment list --project <project> --json --jq '.[] | {name, api_key: (.api_key[0:4] + "...")}'
```

Then check the environment has a warehouse, because experiments need one:

```bash
flagsmith api api/v1/environments/<environment key>/warehouse-connections/ --json --jq 'length'
```

If that returns zero, stop and send the user to
https://docs.flagsmith.com/experimentation/connect-a-warehouse

Run the read-only check script, which works with an environment key alone:

```bash
scripts/check.sh --flag <flag> --identity demo-test-001
```

It prints the flag as an SDK would resolve it, using `--json` and `--jq`
so the output stays small.

## Step 2: plan, then create or verify the multivariate flag

Default: run the planner first and show the plan to the user.

```bash
scripts/plan.sh --flag <flag> --metric <metric> --event <event> --project <project>
```

If the flag already exists, verify it with
`flagsmith feature get <flag> --json` and skip creation. If it does not
exist, create it after approval:

```bash
flagsmith feature create <flag> --value control --enabled
flagsmith feature variant add <flag> --value <value> --key <key> --weight 0
```

Add one variation per non-control version, each with a key. Every
variation needs a key: one without a key records no exposures. `control`
is the flag's own default value and cannot be added as a variation:
`control` is a reserved variant key, and the API returns 400 if you try
(verified live). `--variants` on `feature create` cannot set keys, so
add variants with `feature variant add` one by one. Verify with
`flagsmith feature get <flag> --json`.

## Step 3: create or verify the metric

The CLI has no direct metric command, so use `flagsmith api` with the
exact payload from the Flagsmith docs (see
`references/experiment-api.md` and `assets/metric-payload.json`):

```bash
flagsmith api api/v1/environments/<environment key>/experiment-metrics/ \
  --input assets/metric-payload.json --json --jq '{id, name}'
```

Payload:

```json
{"name": "<name>", "aggregation": "occurrence", "direction": "up",
 "definition": {"version": 1, "event": "<event>"}}
```

The event name is case-sensitive and must match exactly what the code
sends. If a metric with that name already exists, verify it and reuse it.

## Step 4: create the experiment, 50/50, do not start it yet

Use `flagsmith api` with the payload in `assets/experiment-payload.json`
(see `references/experiment-api.md` for every field):

```bash
flagsmith api api/v1/environments/<environment key>/experiments/ \
  --input assets/experiment-payload.json --json --jq '{id, name, status}'
```

The payload sets a 50/50 split across the two variations and names the
metric from step 3 as the primary metric with expected direction
`increase`. Only non-control variations are listed in the payload;
control is the flag's default value and gets the rest of the allocation.
Creating the experiment does not start it. Do not start it
yet: starting locks the flag and turns on the rollout.

## Step 5: show the code changes, get approval, then start it

Plan the code changes and show them to the user. Do not edit anything
until the user confirms. Then:

- Install or upgrade the SDK and initialise it with events enabled, using
  the environment key the app already uses for flags.
- Identify the user with a stable identifier, then get the experiment flag
  (for example `getExperimentFlag`, or `useExperiment` in React) where the
  user actually sees the variation, and render by its value.
- Track the conversion event where success happens, with the same
  identifier used for the exposure. Exposures and conversions are joined
  per identity, so both must use the same identifier.
- Send buffered events before the app exits (for example JavaScript
  `await flushEvents()`, Node.js `await close()`).

Once the changes are in, start the experiment only after approval:

```bash
flagsmith api api/v1/environments/<environment key>/experiments/<id>/start/ -X POST --json
flagsmith api api/v1/environments/<environment key>/experiments/<id>/ --json --jq '{id, status}'
```

Check the status is `running`. The start call is a bodiless POST, so
`-X POST` is required: `flagsmith api` defaults to GET, and without it
the API returns 405 Method Not Allowed (verified live).

## Step 6: traffic, then read the result

Offer to send test traffic with a short script that simulates a few
hundred users, each with its own identifier: get the experiment flag for
each one and track the event for some of them. Flush events before the
script exits. About a minute later, refresh the results (allowed once
every 5 minutes) and read them:

```bash
scripts/results.sh --experiment <id>
```

That script runs:

```bash
flagsmith api api/v1/environments/<environment key>/experiments/<id>/results/refresh/ -X POST --json
flagsmith api api/v1/environments/<environment key>/experiments/<id>/results/ --json --jq '.'
```

The refresh call is also a bodiless POST and needs `-X POST`.

Finish with a link to the experiment in the dashboard:

```text
<dashboard>/project/<project id>/environment/<environment key>/experiments/<id>
```

where the dashboard is https://app.flagsmith.com on Cloud.

Do not call a result final on a handful of exposures. Report the exposure
count per variant, the conversion rate per variant, and the win probability,
and say plainly how much traffic would raise confidence.

## Step 7: roll the winner out to everyone, with approval and rollback

This is the step that changes production. It needs all three:

1. The result from step 6, with the winner named.
2. The rollback command printed first, so it exists before the change.
3. A typed approval from the user, not a plain "yes".

Default: dry-run first.

```bash
scripts/rollout.sh --flag <flag> --winner <winner> --loser <loser> \
  --experiment <id> --winner-variant-id <id> --dry-run
```

That prints the exact rollout command and its rollback. To run it for real,
the user must type the confirm phrase:

```bash
scripts/rollout.sh --flag <flag> --winner <winner> --loser <loser> \
  --experiment <id> --winner-variant-id <id> \
  --execute --confirm "ROLL OUT <flag> <winner> TO 100%"
```

The rollout completes the experiment. That is the only way to roll a
winner out while the experiment is running, and it is irreversible:
the experiment cannot be reopened. The script calls:

```bash
flagsmith api api/v1/environments/<environment key>/experiments/<id>/complete/ \
  -X POST --input assets/complete-payload.json --json
```

with payload `{"rollout_decision": "variant", "rollout_variant": <id>}`
to roll out one variation, where the id is the numeric multivariate
option id of the winner (find it with `flagsmith feature get <flag>
--json`); or `{"rollout_decision": "control"}` to roll out control; or
`{"rollout_decision": "disable"}` to disable the flag. `rollout_variant`
is required only for `variant`. The variant key (`treatment`), its upper
case form, and the variation UUID are all rejected with 400 "is not a
valid choice" (verified live).

Do not roll out with `flagsmith flag update` while the experiment is
running. Verified live: while running, the variations are locked and the
experiment rollout governs evaluation, so `flag update --weight
treatment=100` changes the flag's environment state but enrolled
identities still split 50/50. Two more facts from the same live test:
`flag update` prompts for confirmation and needs `--yes` in a
non-interactive run, and `--weight control=...` cannot be used because
control has no variant key.

Verify the rollout immediately, for a fresh identity and for an identity
that was in the losing variant:

```bash
flagsmith evaluate <flag> --identity <fresh-id> --jq '{variant: .variant}'
flagsmith evaluate <flag> --identity <loser-id> --jq '{variant: .variant}'
```

Both must now resolve to the winner. If either does not, run the rollback
at once. The rollback runs only after completion, when the variations
are unlocked:

```bash
flagsmith flag update <flag> --weight <winner>=0 --yes
```

That returns everyone to control, the flag's default value. It was
verified live: after completing an experiment with the treatment
variant, this command returned all tested identities to control.

Then report: winner, win probability, exposure counts, the dashboard link,
and the rollback command that would undo the rollout.

## Token efficiency

Token count is judged, so keep output small and record the count.

- Every CLI call uses `--json` with `--jq` and asks for only the fields the
  next step needs. Never dump a whole object when one field decides the step.
- `--jq` expressions differ by output shape: a single feature call returns
  the flag object, so use `.variant`; an all-flags call returns a map, so
  use `.flags.<flag>.variant`. A wrong shape returns `null`, not an error.
- The demo run for this skill is in `DEMO.md` and `demo-run.log` at the
  repo root: 9 read-only commands, 1,985 bytes of output, 51 lines, about
  496 tokens (characters divided by 4). The full live test, which created
  a flag, a metric, and an experiment and completed it, is in
  `LIVE-TEST.md` at the repo root, with its own counts.
- Record the token count of every real run the same way and put it in the
  report, so the next run can be compared with it.

## When not to use this skill

- The user only wants a flag turned on or off. Use `flagsmith flag enable`
  or `disable` directly; there is no experiment to prove.
- The metric event does not exist in the code yet. Add the event first;
  an experiment on an event nobody sends measures nothing.
- The flag already has a running experiment. One experiment per flag.
  Finish or complete that one first.
- The environment has no warehouse. Experiments cannot run there; stop at
  step 1.

## Verification checklist

Before calling the job done, confirm each item and say so in the report:

- [ ] CLI version is v2 or later (`flagsmith --version`).
- [ ] Project, environment, and warehouse verified (step 1).
- [ ] Flag exists with a key on every variation (`feature get`).
- [ ] Metric exists and its event matches the code exactly.
- [ ] Experiment exists, 50/50, metric attached, and was started only
      after the code was in.
- [ ] Results read: exposures per variant, conversion rate per variant,
      win probability, dashboard link.
- [ ] Winner rolled out to 100 percent by completing the experiment
      with the correct `rollout_decision`, verified with `evaluate`
      for two identities, rollback command recorded.
- [ ] No key printed in full, no key committed, token count recorded.

## Files in this skill

- `scripts/check.sh`: read-only verification, works with an environment
  key alone.
- `scripts/plan.sh`: prints the exact commands for the whole job, runs
  nothing.
- `scripts/results.sh`: refreshes and reads experiment results, needs a
  Master API Key or OAuth login.
- `scripts/rollout.sh`: completes the experiment to roll the winner
  out, dry-run by default, typed approval to run, prints the rollback
  first.
- `references/cli-reference.md`: the CLI commands this skill uses, with
  what was verified live and what needs which credential.
- `references/experiment-api.md`: the exact `flagsmith api` payloads for
  the metric, the experiment, starting, results, completing, and rollback.
- `references/safety.md`: approval gates, key handling, and stop
  conditions.
- `assets/metric-payload.json`: metric creation payload template.
- `assets/experiment-payload.json`: experiment creation payload template.
- `assets/complete-payload.json`: experiment completion payload template.
