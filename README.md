# flagsmith-prove-it-works

An Agent Skill that takes a coding agent through a whole Flagsmith A/B test
with the Flagsmith CLI: verify the project and environment, create a
multivariate flag and a metric, create a 50/50 experiment, check exposure
data and win probability, then roll the winner out to everyone with the same
flag, and leave a rollback note.

Built for **Toggle Wars, Track 04: Flagsmith Agent Skills** (WeMakeDevs x
Flagsmith, 26 to 29 Nov 2026). The Track 04 idea is "Prove it works: set up
an experiment and roll the winner out to everyone". The winning skills may
be merged into the official Flagsmith skills repo.

## Install

Copy the skill directory into your agent's skills folder. For Claude Code:

```bash
cp -r flagsmith-prove-it-works ~/.claude/skills/flagsmith-prove-it-works
```

Or keep it in a project, under `.claude/skills/flagsmith-prove-it-works/`.
The skill works with any coding agent that follows the Agent Skills spec
(https://agentskills.io/specification).

Install the Flagsmith CLI (v2.0.0 or later):

```bash
curl -fsSL https://get.flagsmith.com | sh
```

Flagsmith in one line: the skill drives one multivariate flag and one
experiment in Flagsmith Cloud through the Flagsmith CLI, from setup to
win probability to rolling the winner out to everyone with the same flag.
Management commands need a Master API Key or an OAuth login; read-only
checks work with an environment key alone.

## What is in this repo

```text
flagsmith-prove-it-works/
  SKILL.md                 The skill: workflow, safety rules, all steps
  scripts/
    check.sh               Read-only verification (works with an environment key alone)
    plan.sh                Dry-run planner: prints the exact commands, runs nothing
    results.sh             Refresh and read experiment results
    rollout.sh             Winner rollout, dry-run by default, typed approval to run
  references/
    cli-reference.md       Verified CLI commands and the credential each one needs
    experiment-api.md      Exact flagsmith api payloads for metric, experiment, start, results
    safety.md              Approval gates, key handling, stop conditions
  assets/
    metric-payload.json    Metric creation payload template
    experiment-payload.json  Experiment creation payload template
    complete-payload.json  Experiment completion payload template
DEMO.md                    Demo run summary, with token count
demo-run.log               Full redacted output of the demo run
LIVE-TEST.md               Full live test transcript: flag, metric, experiment created, started, read, completed, rolled back
```

## How to invoke it

Ask your coding agent, in your own words:

```text
Use the flagsmith-prove-it-works skill. Prove that the shorter signup form
beats the longer one: set up the experiment on flag onboarding_variant with
metric signup_completed, and roll the winner out to everyone.
```

The skill asks first what to test, what counts as success, and which
project and environment to use. It then works step by step and verifies
each step. It defaults to dry-run planning: it shows the exact commands
before running any of them.

## Safety

- Plan mode is the default. No production mutation runs without showing
  the exact commands first.
- A production rollout needs a typed approval, not a plain "yes": the user
  must type `ROLL OUT <flag> <winner> TO 100%`.
- Every rollout prints its rollback command first.
- Keys travel only in environment variables and are never printed in full
  or committed. See `flagsmith-prove-it-works/references/safety.md`.

## Demo run and live test

Demo run on 26 Nov 2026 against the real Flagsmith Cloud project OnboardLift
(ID 56417, Production environment), read-only plus dry-run planning only.
No flags created, no experiment started or changed, no events sent.

- `flagsmith evaluate onboarding_variant --identity demo-test-001`:
  enabled, value `control`, variant `control`, reason `DEFAULT`. The
  experiment was at 0 percent rollout, so the identity was not enrolled,
  and the SDK correctly returned the default.
- `flagsmith api --sdk api/v1/flags/` listed both flags in the project.
- Management commands (`flag list`, `feature get`, `project list`,
  `flagsmith api` on the Admin API) need a Master API Key or OAuth login.
  With only an environment key they fail on a headless machine with
  `OS keychain unavailable`, and the CLI itself says to set
  `FLAGSMITH_API_KEY` instead. The skill documents this and stops with
  the exact command to run, instead of failing obscurely.
- Full output: `demo-run.log`. Summary and findings: `DEMO.md`.

**Token count for the demo run: 1,985 bytes, 51 lines, about 496 tokens**
(characters divided by 4, the standard estimate). Every CLI call in the
skill uses `--json` with `--jq` and asks for only the fields the next step
needs.

Live test, same day, in a throwaway organisation (ProveIt Test, ID 42202)
with a Master API Key. Full transcript: `LIVE-TEST.md`.

- Flag `prove_it_demo` created (id 305290), treatment variation added
  (id 37163). `control` cannot be added as a variation: it is a reserved
  key, and the API returns 400.
- Metric `prove_it_signup_completed` created (id 601) with the exact
  payload from the Flagsmith docs.
- Experiment created (id 608), started, 10 test identities exposed
  (7 control, 3 treatment), 6 signup events sent, results read live:
  control 3 of 7 converted, treatment 3 of 3, inference null (10
  exposures are too few for the Bayesian engine).
- Rollout: `flag update` while running does not change evaluation
  (variations are locked). The rollout completes the experiment with
  `rollout_decision: "variant"` and `rollout_variant: 37163`. After
  completion all 6 tested identities resolved to treatment. Rollback
  with `flag update --weight treatment=0 --yes` returned everyone to
  control. The test Master API Key was revoked in the dashboard on
  26 Nov 2026 at 18:32 WITA (verified: zero API keys remaining in the
  ProveIt Test organisation). It was scoped to the throwaway
  organisation only.

## Honest limits

- The Flagsmith CLI v2.0.0 has no direct experiment or metric command.
  Both go through `flagsmith api` with the raw endpoints from the
  Flagsmith docs. The payloads in this skill come from the official guide
  "Set Up an Experiment with a Coding Agent" and were live-tested on
  26 Nov 2026 (see `LIVE-TEST.md`), including two corrections the docs
  alone did not make clear: `control` is a reserved variant key, and the
  rollout completes the experiment instead of re-weighting the flag.
- On a headless machine, OAuth login cannot work (no OS keychain), so
  management commands need a Master API Key created by the user in the
  Flagsmith dashboard.
- The live test ran 10 exposures, far too few for the Bayesian engine to
  call a winner (inference null). The skill tells the user to report
  exposure counts and how much traffic would raise confidence, instead
  of calling a small sample final.
- Completing an experiment is irreversible. The skill gates it behind a
  typed approval, and the rollback after completion is a flag re-weight,
  verified live.
- The skill does not send traffic. The user runs their own simulator or
  waits for real users, then reads the result with `scripts/results.sh`.

## Toggle Wars submission note

Track 04, Flagsmith Agent Skills, $500. Submission closes 29 Nov 2026
20:00 IST (22:30 WITA). This repo is the submission package: the skill,
its scripts and references, this README, the demo run log, and the demo
video: https://www.youtube.com/watch?v=ITWxVVt5ibY (2:34, public, one
video covering the OnboardLift experiment and the skill CLI run; the
skill segment runs 2:40 to 3:00). Nothing here touches the Track 01
OnboardLift app, its experiment, or its repository.

## License

MIT. See `LICENSE`.
