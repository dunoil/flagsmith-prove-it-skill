# Demo run: flagsmith-prove-it-works

Date: 26 Nov 2026. Full output: `demo-run.log` (redacted, the environment
key appears only as its first 4 characters, `Yi8w`).

Update, same day: the create, start, results, and rollout paths that this
demo could not test were live-tested the same evening with a Master API
Key in a throwaway organisation. The full transcript is in `LIVE-TEST.md`
at the repo root. Finding 3 below is superseded by that test: the payloads
are now live-tested, not docs-verified.

## Setup

- Flagsmith CLI v2.0.0, installed with `curl -fsSL https://get.flagsmith.com | sh`.
- Flagsmith Cloud, project OnboardLift (ID 56417), Production environment.
- Flag `onboarding_variant` (multivariate, control 50 percent, treatment
  50 percent), metric `signup_completed`, experiment "Onboarding signup
  test" (ID 523), experiment rollout held at 0 percent.
- Auth for the demo: client-side environment key only, from the OnboardLift
  `.env` file (`FLAGSMITH_ENVIRONMENT_KEY`). No Master API Key was used.
- Mode: read-only plus dry-run planning only. No flags created, no
  experiment started or changed, no events sent, no users enrolled.

## Commands and results

| # | Command | Result |
| --- | --- | --- |
| 1 | `flagsmith --version` | `flagsmith version v2.0.0` |
| 2 | `flagsmith config` | Project 56417 from env, API https://api.flagsmith.com, SDK API https://edge.api.flagsmith.com |
| 3 | `flagsmith evaluate onboarding_variant --identity demo-test-001 --json` | enabled true, value `control`, variant `control`, reason `DEFAULT` |
| 4 | `flagsmith evaluate onboarding_variant --identity demo-test-001 --jq '{variant: .variant, enabled: .enabled, value: .value}'` | `{"enabled":true,"value":"control","variant":"control"}` |
| 5 | `flagsmith evaluate --identity demo-test-001 --jq '.flags \| keys'` | `["onboarding_variant","show_demo_button"]` |
| 6 | `flagsmith api --sdk api/v1/flags/ --json --jq '.[] \| .feature.name'` | `show_demo_button`, `onboarding_variant` |
| 7 | `flagsmith flag list --json` | Failed, see finding 2 below |
| 8 | `flagsmith api api/v1/environments/<key>/experiments/523/ --json` | Failed, see finding 2 below |
| 9 | `flagsmith evaluate onboarding_variant --identity demo-test-001 --test` | Exit 0, flag enabled, variant `control`, reason `DEFAULT` |

Three further identities (`demo-test-002`, `demo-test-003`) also resolved
to `control`, which is consistent with a 0 percent rollout: nobody is
enrolled, so every identity gets the default.

The skill scripts were also tested on this VM:

- `scripts/check.sh --flag onboarding_variant --identity demo-test-001`:
  passed live, printed the evaluated flag with `--jq` and passed `--test`.
- `scripts/plan.sh --flag onboarding_variant --metric signup_completed --event signup_completed --project 56417`:
  printed the full plan, ran nothing.
- `scripts/rollout.sh --flag onboarding_variant --winner treatment --loser control --experiment 523 --winner-variant-id <id>`:
  dry-run printed the rollback command first, changed nothing.
- `scripts/rollout.sh ... --execute --confirm "yes"`: refused, exit 2,
  "confirm phrase did not match", nothing changed.
- `scripts/results.sh --experiment 523` (no Master API Key): stopped with
  exit 3 and printed the exact commands to run once a key is set.

## Token count

- Output: 1,985 bytes, 51 lines, 228 words.
- Estimated tokens: about 496 (characters divided by 4).
- Method: every CLI call uses `--json` with `--jq` and asks for only the
  fields the next step needs. Command 4 returns 55 bytes where command 3
  returns 130 bytes for the same flag; that is the saving `--jq` buys on
  every call.

## Findings

1. **Reason DEFAULT is correct at 0 percent rollout.** The experiment
   exists and is running, but its rollout is 0 percent, so no identity is
   enrolled and the SDK returns the flag default. The skill treats a
   `DEFAULT` reason as a signal to check the rollout before concluding
   anything about the variants.
2. **Management commands need a Master API Key on a headless machine.**
   With only an environment key, `flag list`, `feature get`, `project
   list`, `environment list`, `environment document`, and `flagsmith api`
   on the Admin API all fail with: `Error: OS keychain unavailable:
   exec: "dbus-launch": executable file not found in $PATH. Set
   FLAGSMITH_API_KEY to use a Master API key instead.` OAuth login cannot
   work there because there is no OS keychain. The skill documents this
   in `references/cli-reference.md` and stops with the exact command to
   run, instead of failing obscurely.
3. **The CLI has no direct experiment or metric command.** There is no
   `flagsmith experiment` and no `flagsmith metric`. Both go through
   `flagsmith api` with the raw endpoints from the Flagsmith docs. The
   payloads in `references/experiment-api.md` and `assets/` were
   docs-verified when this demo ran, and were live-tested the same
   evening: see `LIVE-TEST.md`. The live test also corrected two things
   the docs alone did not make clear: `control` cannot be added as a
   variation (it is a reserved key), and the rollout completes the
   experiment instead of re-weighting the flag.
4. **A second flag already exists in the project.** `show_demo_button`
   (disabled, static) predates this skill and was left untouched. The
   skill only ever names the flag the user asked for.
5. **`--jq` shape matters.** `evaluate <feature>` returns the flag object,
   so `.variant` works. `evaluate` with no feature returns a map under
   `.flags`, so the same expression returns `null`. The skill warns about
   this in `references/cli-reference.md`.
