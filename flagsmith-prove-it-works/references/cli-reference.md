# Flagsmith CLI reference for this skill

CLI version used: v2.0.0, installed with `curl -fsSL https://get.flagsmith.com | sh`.
Full command reference: https://github.com/Flagsmith/flagsmith-cli (README) and
https://docs.flagsmith.com/clients/cli

Every command below was checked against the CLI v2.0.0 `--help` output on
26 Nov 2026. Commands marked "live tested" were also run against real
Flagsmith Cloud. The demo run is in `DEMO.md` and `demo-run.log` at the
repo root (read-only, OnboardLift project). The full live test, which
created a flag, a metric, and an experiment and completed it, is in
`LIVE-TEST.md` at the repo root (ProveIt Test organisation).

## Verified commands

| Command | What it does | Credential needed | Live tested |
| --- | --- | --- | --- |
| `flagsmith --version` | Print the CLI version, must be v2 or later | None | Yes, v2.0.0 |
| `flagsmith config` | Show resolved context and where each value comes from | None | Yes |
| `flagsmith init --project <project> --environment <key>` | Bind a directory to a project, writes `flagsmith.json` | OAuth login | Help only |
| `flagsmith login` / `logout` | Browser OAuth (PKCE, loopback) | Browser | Not tested, needs a browser |
| `flagsmith auth status` | Identity, organisations, credential source, token expiry | OAuth login | No, keychain error (see below) |
| `flagsmith project list --json --jq ...` | List projects | Master API Key or OAuth | Yes, live test |
| `flagsmith environment list --project <project> --json --jq ...` | List environments | Master API Key or OAuth | Yes, live test |
| `flagsmith environment document` | Output the local-evaluation environment document | Master API Key or OAuth | No, keychain error |
| `flagsmith flag list --json --jq ...` | List flags in the current environment | Master API Key or OAuth | No, keychain error |
| `flagsmith flag get <feature> --json` | Show one flag's state | Master API Key or OAuth | No, keychain error |
| `flagsmith flag update <feature> --weight <key>=<pct> --yes` | Re-weight a multivariate flag's variants | Master API Key or OAuth | Yes, live test |
| `flagsmith flag enable` / `disable <feature>` | Toggle a flag | Master API Key or OAuth | Help only |
| `flagsmith feature list --json` | List project features | Master API Key or OAuth | Help only |
| `flagsmith feature get <feature> --json` | Show a feature and its variants | Master API Key or OAuth | Yes, live test |
| `flagsmith feature create <name> --value <v> --enabled` | Create a feature | Master API Key or OAuth | Yes, live test |
| `flagsmith feature variant add <feature> --value <v> --key <k> --weight <n>` | Add a keyed variant | Master API Key or OAuth | Yes, live test |
| `flagsmith feature variant list` / `update` / `delete` | Manage variants | Master API Key or OAuth | Help only |
| `flagsmith evaluate [feature] --identity <id> --json --jq ...` | The flags an SDK resolves for an identity | Environment key alone | Yes |
| `flagsmith evaluate <feature> --identity <id> --test` | Exit non-zero when the flag is disabled | Environment key alone | Yes, exit 0 |
| `flagsmith api <path> --json --jq ...` | Call any Admin API endpoint | Master API Key or OAuth | Yes, live test |
| `flagsmith api --sdk <path> --json --jq ...` | Call the SDK API with the environment key | Environment key alone | Yes, `api/v1/flags/` |
| `flagsmith api <path> --input -` | Read a JSON body from stdin | Master API Key or OAuth | Yes, live test |
| `flagsmith api <path> -X POST` | Bodiless POST (start, results refresh, complete) | Master API Key or OAuth | Yes, live test |

## The headless-machine finding

On a headless machine with no desktop session, OAuth login cannot work: the
CLI stores its session in the OS keychain, and there is none. Verified error,
26 Nov 2026, for every management command run with only an environment key:

```text
Error: OS keychain unavailable: exec: "dbus-launch": executable file not found in $PATH
Set FLAGSMITH_API_KEY to use a Master API key instead.
```

Consequence for the skill: on a headless machine, management commands
(flag list, feature create, `flagsmith api` on the Admin API) need
`FLAGSMITH_API_KEY`. Read-only evaluation (`flagsmith evaluate`,
`flagsmith api --sdk`) works with `FLAGSMITH_ENVIRONMENT_KEY` alone. The
skill checks which credential is present before each step and stops with
the exact command the user must run, instead of failing obscurely.

## Commands that do not exist

The CLI v2.0.0 has no direct command for experiments or for metrics. There
is no `flagsmith experiment` and no `flagsmith metric` command. Both are
done with `flagsmith api` and the raw endpoints from the Flagsmith docs.
See `experiment-api.md`. Do not invent a direct command; the CLI help
output lists every command, and neither appears in it.

## Conventions used by this skill

- `--json` for machine-readable output, `--jq <expr>` to filter it. The
  `--jq` flag implies `--json`.
- Static credentials: `FLAGSMITH_API_KEY` (Admin API, a Master API Key) or
  `FLAGSMITH_ENVIRONMENT_KEY` (SDK, a client-side or server-side key).
- Self-hosted: `--api-url` or `FLAGSMITH_API_URL`.
- `flagsmith.json` holds no secrets and is safe to commit.
- `flagsmith api` defaults to GET. A call with a JSON body (`--input`)
  implies POST, but a bodiless POST needs `-X POST`: start, results
  refresh, and complete all fail with 405 without it.
- `flag update` prompts for confirmation. In a non-interactive run pass
  `--yes`, or the CLI refuses with "pass --yes to confirm".
- `control` is a reserved variant key. It cannot be added with
  `feature variant add` and cannot be weighted with `--weight control=...`.
  Control is the flag's default value; only non-control variations have
  ids and weights.

## jq shape warning, verified live

`flagsmith evaluate <feature>` returns the flag object, so `.variant`
works. `flagsmith evaluate` with no feature returns a map under `.flags`,
so the same expression returns `null`. Use `.flags.<feature>.variant`
for the all-flags shape. A wrong shape returns `null`, not an error,
so always check the value you got is not null before deciding.
