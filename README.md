# Shared Core Bench

Compares Kotlin Multiplatform, Rust/UniFFI and Lua as a shared business-logic core for an iOS and
an Android app: same demo app, same contract, same benchmarks.

- `SPEC.md` — what is being built and measured
- `ISSUES.md` — delivery milestones and how work flows through PRs
- `CLAUDE.md` — development rules (TDD, coverage, commands)

## Protected `main`

The PR checks, the Claude review and the Ralph loop come from
[Onato-Limited/dev-tooling](https://github.com/Onato-Limited/dev-tooling) `@v2`:
`.github/workflows/pr.yml`, `approval-rerun.yml` and `claude.yml` call its workflows, and the
loop runs as `uvx --from git+https://github.com/Onato-Limited/dev-tooling@v2 devtool ralph --milestone <n>`,
configured by `.ralph/config`.

Every setting changed from GitHub's defaults, for setting up the next repo, is in
`docs/repo-setup.md`.

The `protect-main` ruleset applies to the default branch, with no bypass actors (admins included):

- Changes arrive only through a pull request, squash merge only, so history stays linear.
- Every review thread must be resolved before merge.
- A PR touching a path in `.github/CODEOWNERS` needs the owner's approving review, and a push
  of new commits after it dismisses it (a clean update from `main` doesn't). The approval passes
  `size` and `codeowners` in its own run, and `approval-rerun` re-runs the push's failed run of
  them, which would otherwise keep blocking the merge.
- Required checks are those in `.github/required-checks`. A branch needn't be up to date with
  `main` to merge:
  - `ci` and `ci-ios`: `make lint test coverage` on Linux, and the iOS targets on macOS
  - `policy / size`: at most 400 changed lines, tests included, excluding
    `.github/pr-size-exclude`; an oversized PR passes once the owner approves it
  - `policy / required-checks` and `policy / secrets`
  - `claude / review`: the Claude review must approve. It reads `CODING_STANDARDS.md`,
    `CLAUDE.md`, `SPEC.md` and `REVIEW.md` from `main`, so a PR can't loosen its own review.
- No force pushes and no deletion of `main`.

### Changing the review gate

`claude-code-action` refuses to review a PR that changes `.github/workflows/claude.yml` itself,
so such a PR can never pass the required `claude / review` check. The owner merges it by:

1. Opening the PR on its own, with nothing else in it; the other required checks must pass.
2. Removing `claude / review` from the ruleset's required checks.
3. Squash-merging the PR.
4. Restoring `claude / review` immediately and checking the ruleset against
   `.github/required-checks`.

Say in the PR that it uses this procedure.

## Credits

Parts of the agent instructions are adapted from MIT-licensed work. The notices are in
`THIRD_PARTY_NOTICES.md`.

- **`CLAUDE.md`, "TDD and Tidy First":** from Kent Beck's `CLAUDE.md` for
  [BPlusTree3](https://github.com/KentBeck/BPlusTree3) (commit 8c494da).
- **`CODING_STANDARDS.md`:** "Anti-patterns" is from Matt Pocock's `tdd` skill, and the list of
  "Code smells" (Fowler, *Refactoring*, ch. 3) is from his `code-review` skill
  ([mattpocock/skills](https://github.com/mattpocock/skills)).
- **`.claude/skills/pr`:** from Matt Pocock's `pr` skill (`skills/engineering/pr`), whose menu of
  Summary visuals comes from Dex Horthy's `show-me` skill
  ([humanlayer/skills](https://github.com/humanlayer/skills)). Our version adds `Closes #`,
  red/green test evidence, coverage and the size budget, and drops the `GLOSSARY.md` reference.
- **`.claude/skills/retro`:** from Matt Pocock's `retro` skill (`skills/engineering/retro`): its
  categories of environment fixes and the rule that mechanical mistakes get checks, not
  standards. Our version adds the loop's sources and the split between tightening fixes and
  `retro-proposal` issues.
- **`.claude/skills/swiftui-expert-skill`, `swift-concurrency`, `swift-testing-expert`:** vendored
  unchanged from Antoine van der Lee's agent skills (AvdLee/SwiftUI-Agent-Skill 5.3.0,
  Swift-Concurrency-Agent-Skill 2.3.1, Swift-Testing-Agent-Skill 1.2.0).
- **`.claude/skills/rust-skills`:** vendored unchanged from Leonardo Maldonado's
  [rust-skills](https://github.com/leonardomso/rust-skills) (commit 0e94a9e, v1.7.0).
- **`.claude/skills/kotlin-*`, `compose-*`:** nine skills vendored unchanged from Chris Banes'
  [skills](https://github.com/chrisbanes/skills) (commit 01b92ce), under the Apache License
  2.0. His `gradle-run` skill, which they link to, isn't vendored.
- **`core-lua/vendor`:** the C that the Lua core's bridge links, vendored unchanged: Lua 5.4.9
  (Lua.org, PUC-Rio), lua-cjson 2.1.0.14 (Mark Pulford, OpenResty) and lsqlite3 0.9.7 (Tiago
  Dionizio, Doug Currie) with the public-domain SQLite 3.53.0 amalgamation it bundles.
- **`core-lua/vendor/dkjson`:** vendored unchanged from David Heiko Kolf's
  [dkjson](https://dkolf.de/dkjson-lua/) (2.11), the pure-Lua JSON module the Lua core's second
  decode workload measures.

Each vendored folder's `SOURCE.md` names its upstream and how to update it.
