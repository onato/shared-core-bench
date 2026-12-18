# Shared Core Bench

Compares KMP, Rust/UniFFI and Lua as a shared business-logic core for an iOS and an Android app.

- `SPEC.md` — what gets built and measured
- `ISSUES.md` — delivery milestones and how work flows
- `CODING_STANDARDS.md` — what the PR review enforces; read it before writing tests or code
- `contract/README.md` and `android/README.md` — what contract cases and app tests need; read before changing either
- `core-kmp/README.md` — the SQLite syntax SQLDelight's dialect rejects; read before writing or porting SQL
- `core-rust/README.md` — where to run cargo, a coverage trap, and the outer-loop red in Rust; read before changing the Rust core
- `core-lua/README.md` — why the tools run from `lua_modules`, the pinned SQLite, and what luacov and luacheck need; read before changing the Lua core
- `scripts/README.md` — the traps in tests that read a recipe with `make -n`; read before changing one or the recipe it reads
- GitHub issues on `onato/shared-core-bench` — the work queue (board: users/onato/projects/2)

Each issue carries two checklists: "Contract cases" (the outer loop, below) and "Tests to write
first" (the test list). When I say "go", start with the contract cases if they aren't written yet;
otherwise find the next unchecked test, implement the test, then implement only enough code to make
that test pass. Tick an item only when it passes along with every other non-benchmark test.

# Issue and PR workflow

- Next issue: lowest-numbered open issue in the current milestone with status Todo and no open
  blockers. Move it to In progress on the project board when starting.
- One issue = one branch = one worktree = one PR whose body says `Closes #<n>`. Write the PR body
  with the `pr` skill. A Ralph loop session stays on the branch the loop made
  (`onato/<issue#>-ralph`) and cuts none of its own: the loop finds the PR by that name when it
  resumes. Outside the loop, cut `swilliams/<issue#>-<slug>` from `origin/main`.
- A hook denies any `gh` call that publishes text without the `🤖 … Claude Code` marker line,
  ticking an issue's checklist included, so keep that line in every body you write or edit. A
  denied Bash call runs none of its commands: give each `gh` publish its own call, and write a
  `--body-file` in an earlier one. Give its path literally and in full (`/tmp/pr763.md`): the hook
  reads the file before the shell runs, so it sees neither `$TMPDIR` expanded nor a `cd`.
- Keep PRs under 400 changed lines, tests included; only the generated or vendored paths in
  `.github/pr-size-exclude` are left out. Reviews lose effectiveness past 200–400 lines (the
  Cisco/SmartBear study), and test code already gets less review than production code.
- If an issue won't fit, split it before writing code. Make each part a sub-issue of the same
  parent that merges on its own and has its own tests to write first, and link them with
  `Blocked by`. Doing less in a PR is almost always possible.
- An oversized PR is the exception, for work that can't be divided, usually because it is mostly
  boilerplate. Give a breakdown in the PR's Size section (tests, production code, build/config), and
  wait for the owner. `policy / size` passes it only once the owner approves the PR.
- A PR touching a path in `.github/CODEOWNERS` (the checks, what they read and what steers the
  loop) merges only once the owner approves it. Keep such changes in a PR of their own and say why
  in the body.
- A PR waiting for the owner's approval gets a comment headed `## Needs your approval`: what
  changes, what was considered (the alternatives, and why this one), and the risk (door, blast
  radius, what breaks if it's wrong), plus anything needed before an approval helps, such as a
  conflict with `main`. Request the review with `gh pr edit <n> --add-reviewer onato`.
- `main` is protected: never push to it; every change merges through a PR that passes the checks
  in `.github/required-checks`, CI and the Claude review among them. Address review comments with new commits, not force pushes.

# TDD and Tidy First

Two loops, as in *Growing Object-Oriented Software, Guided by Tests*:

- **Outer loop: contract cases.** The issue's "Contract cases" are acceptance tests: case files in
  `contract/cases/` that every core must pass, Rust and Lua included. Write them all first, before
  any production code, and run them: they fail together because the feature doesn't exist yet.
  That one red run is their evidence. A case that turns green partway through the inner loop is
  expected. Never break code on purpose to make a case fail.
- **Inner loop: tests to write first.** Strict TDD, one test at a time, until the contract cases
  pass. An issue may have no inner tests when its contract cases drive the whole change. The rules
  below are for this loop.

- Red → Green → Refactor. Write the simplest failing test, run it, and see it fail for the
  expected reason before writing production code. A test that passes on first run proves
  nothing: drop it if it adds no behaviour, or rewrite it until it demands code that doesn't exist
  yet. `REVIEW.md` → Evidence says how to mark a dropped listed test, and what a red run is for a
  test added after its code. Never break code on purpose to see it fail.
- The red comes from the test alone, never from code written for it. A test for a method, type or
  case that doesn't exist yet is red when it fails to compile, in every language: record that
  compile error as the evidence. Don't declare a stub first to make the test compile.
- Build a type's methods one test at a time before declaring that it conforms to a protocol,
  interface or trait, so each method's test fails to compile until the method exists. Declare the
  conformance (`: SharedCore`, `impl … for`) last, when every method it needs exists. That step's
  red is the compile error of a test that uses the type through the protocol.
- A stub (`TODO()`, `todo!()`, `fatalError("TODO")`) goes only where the compiler forces a body
  that no test can reach yet and the conformance can't wait, such as an arm of an exhaustive `when`
  or `match`. Its own test then fails on an assertion about behaviour, not by hitting the stub: a
  crash or panic in the stub is not a red run.
- Implement only enough to pass. Refactor only when green, in named steps (Extract Function,
  Inline Variable, …), running the tests after each. The refactor step reshapes only code this
  branch added. Extracting from, renaming or moving code already on `main` is a structural change:
  stop and open it as a `Structural:` PR first (next bullet), or leave the new code inline.
  Widening a function's visibility for a new caller (dropping `static` or `private`), with its body,
  name and place unchanged, is part of the behavioural change that needs it; list it in the PR body.
- One test at a time. Run all tests (except benchmarks) each time. On iOS a red run may be limited
  to the new test's suite (`make test-ios ONLY=<Target>/<Suite>`); every green step runs all tests,
  and an item is ticked or committed only after that full run.
- Structural changes (rename, extract, move) and behavioural changes never share a PR. PRs are
  squash-merged, so a PR is the unit of history: when an issue needs a structural change first,
  open it as its own small PR (title starts `Structural:`), merge it, then branch the behavioural
  PR from the updated `main`. The structural PR closes an issue of its own: first open a sub-issue
  of the same parent, titled `Structural: …` and blocking the behavioural issue. Within a branch, commits are free-form; the PR title and description
  become the commit on `main`.
- Commit only when `make test`, `make lint` and `make coverage` pass with zero warnings, or
  `make check-changed`, which runs those three for only the legs the branch's changes reach.
  CI's `ci` job runs every leg but iOS; `ci-ios` builds only when the same map reaches `ios`, so a
  dependency of the iOS build missing from `scripts/changed_legs.py` merges unchecked: add it there.

# Devices

- iOS simulators and Android emulators are leased with `simpool` (the `/sim-pool` skill); never
  pick one by name or because it is booted. Make targets take `SIM_UDID` / `ANDROID_SERIAL` and
  refuse to run without one.
- `simpool` is `~/.claude/skills/sim-pool/scripts/simpool`. The Bash tool's shell profile drops
  the PATH entry the loop adds, so on `command not found`, run it by that path rather than searching.
- An issue's Android emulator: `simpool acquire --android --create scb-<issue#>`, with no `--from`.
  It makes a fresh Pixel 9 emulator on the newest system image the first time and leases the same one
  after that. Run `make android-ready ANDROID_SERIAL=<serial>` before using it. Exit 76 means it
  was still booting at simpool's limit: it stays leased and its serial is still printed, so run
  `make android-ready` on that serial rather than acquire again. Release it when
  you finish. Never boot or `--boot` another issue's emulator: the loop deletes each one once its
  issue closes.
- Release a device by naming it: `simpool release $SIM_UDID` or `simpool release $ANDROID_SERIAL`.
  A bare `simpool release` fails with a usage error and leaves the device leased.
- Physical devices are passed explicitly: `IOS_DEVICE=<udid>`, `ANDROID_SERIAL=<serial>`.

# Project commands

All from the repo root. `make help` lists every target. Targets arrive with the issues that build
them; until then they fail with "not implemented".

| Command | What it does |
|---|---|
| `make bootstrap` | Install toolchains and tools (rustup targets, cargo-ndk, cargo-llvm-cov, luarocks deps) |
| `make test` | All unit + contract tests for every core and both apps (no benchmarks); on macOS it needs `SIM_UDID` from `simpool acquire` |
| `make test-core CORE=kmp\|rust\|lua` | One core's tests |
| `make test-ios` / `make test-android` | App unit, contract-through-bridge and UI tests |
| `make lint` | clippy, ktlint/detekt, SwiftLint, luacheck; warnings are errors |
| `make fmt` | Apply ktlint's, ruff's and cargo fmt's fixes; run before `make lint` (detekt findings stay manual) |
| `make coverage` | Run tests with coverage and fail below the gates |
| `make check-changed` | `make test`, `make lint` and `make coverage` for only the legs the branch's changes reach (`scripts/changed_legs.py`); `SIM_UDID` when it reaches `ios/` |
| `make bench` | Run the benchmark matrix and print the results table |
| `make bench-static` | Write the measures that need no device to `static.csv` in a results folder: lines of glue per core, platform and part |
| `make bench-build` | Write each core's clean and incremental build times per platform, median of three, to `build_times.csv` in a results folder; run on a quiet host |
| `make bench-report` | Build the HTML report from saved results |

The vendored Kotlin and Compose skills send Gradle runs to a `gradle-run` skill that this repo
doesn't vendor. Ignore that, and their "never raw `./gradlew`": run Gradle through the targets
above.

`make bench` options: `PLATFORM=ios|android|all`, `CORE=kmp|rust|lua|all`,
`STORAGE=embedded|batched|chatty|all`, `SUITE=boundary|core|app|all` (default `all` for each).
