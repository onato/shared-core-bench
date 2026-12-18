# Setting up a repo like this one

Every setting this repo changed from GitHub's defaults, and what each needs from outside the repo,
so the next repo can start from a checklist. The workflows, checks and loop all come from
[Onato-Limited/dev-tooling](https://github.com/Onato-Limited/dev-tooling) `@v2`; the files below
are what call it. `README.md` → Protected `main` says what each check enforces.

## Files to copy

| File | What it sets up |
|---|---|
| `.github/workflows/pr.yml` | `policy / *` checks: size, required checks, secrets, PR shape, codeowners |
| `.github/workflows/claude.yml` | `claude / review`; `allowed-bots` names the loop's app |
| `.github/workflows/approval-rerun.yml` | re-runs `size` and `codeowners` after an approving review |
| `.github/workflows/owner-gate.yml` | the owner gate's verdict, posted as its own app |
| `.github/workflows/blame-ignore-revs.yml` | nightly: adds `Structural:` squash commits to `.git-blame-ignore-revs` |
| `.github/workflows/ci.yml` | the repo's own `ci` and `ci-ios` |
| `.github/required-checks` | the required checks, kept in step with the ruleset |
| `.github/CODEOWNERS` | paths only the owner's approval merges |
| `.github/pr-size-exclude` | generated and vendored paths left out of the 400-line limit |
| `.ralph/config` | the loop: app, board, model, notifications |

## Repository settings

**Settings → General → Pull Requests**

- Squash merging only: merge commits and rebase merging off.
- Squash commit message: **Pull request title and description**.
- **Allow auto-merge** on (the loop merges with it).
- **Automatically delete head branches** on.

**Settings → General → Features:** Wiki off.

**Settings → Rules → Rulesets:** one ruleset, `protect-main`.

- Target: the default branch. Enforcement: Active. **No bypass list**, admins included.
- Restrict deletions; block force pushes; require linear history.
- Require a pull request before merging:
  - 0 required approvals;
  - dismiss stale approvals when new commits are pushed;
  - require review from Code Owners;
  - require extra approval for unattributed changes (`require_extra_approval_for_unattributed_changes` in the API);
  - require conversation resolution;
  - allowed merge method: squash.
- Require status checks: the six in `.github/required-checks` (`ci`, `ci-ios`, `policy / size`,
  `policy / required-checks`, `policy / secrets`, `claude / review`). **Leave "Require branches
  to be up to date before merging" off**: with it on, every merge sent each open PR back through
  CI for nothing. A clash between two PRs shows up in `main`'s own CI run, and the loop stops when
  `main` is red.

No classic branch protection: the ruleset does it all.

**Settings → Actions → Policies:** a policy that allows `pull_request_target`, which GitHub blocks
on a public repo by default; `owner-gate.yml` runs on it. New policy → Enforcement **Active**, All
workflows, tick **Restrict events** and keep its default list (it includes `pull_request_target`).

**Settings → Environments:** `owner-gate`, with deployment branches limited to `main`, so only
`main`'s runs reach its secrets and a PR can't post a passing verdict of its own.

## Secrets

| Where | Name | What it is |
|---|---|---|
| Repository | `CLAUDE_CODE_OAUTH_TOKEN` | Claude Code token for the review and the owner gate's assessor (`claude setup-token`) |
| Repository | `AGENT_APP_PRIVATE_KEY` | the `onato-agent` app's private key (`.pem`), for the nightly blame-ignore job |
| Environment `owner-gate` | `OWNER_GATE_APP_ID` | the `onato-owner-gate` app's App ID |
| Environment `owner-gate` | `OWNER_GATE_APP_KEY` | that app's private key (`.pem`) |

The App ID is the number on the app's settings page (`github.com/settings/apps/<slug>`), not the
installation's ID in `github.com/settings/installations/<n>`.

## GitHub Apps

Each is created once under the owner's account and installed on each repo that needs it, with
**Only select repositories** chosen.

- **`onato-agent`:** the loop opens, edits and merges PRs as this app, so its PRs are bots' PRs the
  review must allow (`allowed-bots`). Its ID and the installation's ID go in `.ralph/config`.
  Locally, its private key lives in the login keychain: service `onato-agent`, account
  `private-key`.
- **`onato-owner-gate`:** posts the owner gate's check run. Permissions: Checks read and write;
  Contents and Pull requests read; no webhook.

## Project board

A user project (here `users/onato/projects/2`), with the repo's issues added to it. Its Status
field has the options the loop moves issues through: **Todo, Attended, In progress, In review,
Done**. `.ralph/config` names the board (`board_owner`, `board_number`).

## Labels

Besides GitHub's defaults:

- **The loop's workflow:** `draft`, `plan-approved`, `proposal`, `retro-proposal`, `checkpoint`.
  Their descriptions say what each does; the loop reads them.
- **Areas:** `platform:android`, `platform:ios`, `core:kmp`, `core:rust`, `core:lua`,
  `area:contract`, `area:bench`, `area:ci`, `area:storage-port`. These are specific to this
  project.

## On the machine that runs the loop

- The `onato-agent` key in the keychain (above).
- The `telegram` skill, which `scripts/notify.sh` uses to message the owner.
- The `sim-pool` skill (`simpool`), which `.ralph/config`'s `session_path` points at.
