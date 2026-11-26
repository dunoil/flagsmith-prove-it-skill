# Safety: approval gates, keys, and stop conditions

Safety is judged for this skill, so the gates below are part of the
workflow, not advice around it. An agent that skips a gate has not done
the job.

## Approval gates

| Gate | When | What counts as approval |
| --- | --- | --- |
| Plan | Before any mutation | User reads `scripts/plan.sh` output and approves the exact commands |
| Code changes | Before editing code | User approves the shown diff |
| Start the experiment | Before `.../experiments/<id>/start/` | User approves, after the code is in place |
| Rollout to 100 percent | Before `.../experiments/<id>/complete/` | User types the exact phrase `ROLL OUT <flag> <winner> TO 100%` |

A plain "yes", "ok", or "go ahead" does not pass the rollout gate. The
typed phrase exists so the approval cannot be accidental and cannot be
reused for a different flag or winner.

## Rollback, ready before the rollout

`scripts/rollout.sh` prints the rollback command before any change is
made, and prints it again after the change. The rollout itself completes
the experiment, which is irreversible: it cannot be reopened. The
rollback after completion re-weights the flag, now that the variations
are unlocked:

```bash
flagsmith flag update <flag> --weight <winner>=0 --yes
```

That returns every identity to control, which is the flag's default
value. It was verified live: after completing an experiment with the
treatment variant, this command returned all tested identities to
control. `--yes` is required in a non-interactive run. Do not try to
roll back with `flag update` while the experiment is still running: the
variations are locked and the experiment rollout governs evaluation, so
the change does not take effect. If the verification after a rollout
fails for any identity, run the rollback at once and report that the
rollout was reverted, instead of debugging in production.

## Key handling

- Keys travel only in environment variables: `FLAGSMITH_API_KEY` for the
  Admin API, `FLAGSMITH_ENVIRONMENT_KEY` for the SDK.
- Never print a key in full. If a key must appear in output, show at most
  its first 4 characters.
- Never write a key to a file in the repository. `.env` files, `*.key`,
  and credential files are gitignored. `flagsmith.json` holds no secrets
  and is safe to commit.
- Never copy a Master API Key into the repository, into a chat message,
  or into a script. The user creates it in the Flagsmith dashboard and
  passes it as an environment variable.
- `flagsmith auth token` prints the active Admin API credential. Do not
  run it unless a human asked for it, and never paste its output anywhere.

## Stop conditions

Stop and tell the user, with the exact error, when any of these happens.
Do not guess a fix and do not try a different mutation.

- The CLI reports a version below v2, or is not installed and cannot be
  installed.
- No Master API Key and no OAuth login are available, and the next step is
  a management command. Read-only checks can still run.
- The environment has no warehouse (`warehouse-connections` returns none).
- The flag already has a running experiment. One experiment per flag.
- The metric event does not exist in the code. An experiment on an event
  nobody sends measures nothing.
- Any `flagsmith api` call returns an error. Show the status and body.
- The rollout verification fails for any identity. Roll back at once.

## What this skill never does

- It never touches production without showing the exact commands first.
- It never creates a second experiment on a flag that already has one.
- It never rolls out a winner on a plain "yes".
- It never sends events, enrolls users, or starts an experiment as part of
  a dry run or a demo.
- It never stores a credential, and it never commits one.
