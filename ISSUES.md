# Issues

Get one thin slice working end to end, fully tested, behind a reviewed-PR gate — then grow it.
Only the next milestone is broken into tasks; later work stays at feature level until we reach it,
and the checkpoint at the end of each milestone writes the next milestone's tasks with what we
learned.

## How we work

- **One issue = one PR = one worktree.** PRs stay under **400 changed lines** (generated code,
  lockfiles and fixture data excluded). An issue that won't fit is split before work starts.
- **Squash merge only, linear history.** The PR title and description become the commit on
  `main`, so `main` has one green commit per PR. Structural changes an issue needs go in their own
  `Structural:` PR first.
- **Every PR goes through** CI (lint, tests, coverage gate), the PR-size check and the Claude
  review. `main` takes no direct pushes, no force pushes, and nobody can bypass the rules.
- **Board** (GitHub Projects): Todo → In progress → In review → Done. The agent moves Todo → In
  progress when it starts. GitHub's built-in project workflows move the rest, and these must be
  on (project → Workflows): **Item closed** → Done, **Pull request merged** → Done, **Pull
  request linked to issue** → In review, **Auto-add to project** (`is:issue`). The Ralph loop
  refuses to start while any is off, and moves closed issues the board missed to Done.
- **Next issue**: the lowest-numbered open Todo issue in the current milestone whose blockers are
  closed. Each issue lists its contract cases and its tests to write first; "go" means the next
  unchecked test in the current issue (Beck's `plan.md` loop, one file per issue instead of one per
  repo), after its contract cases are written.
- **Issue format** (see `CLAUDE.md` → TDD for the two loops):

  ```markdown
  ## Goal
  ## Contract cases            ← files in contract/cases/, all written first, red together
  - [ ] `<case>.json` — <the behaviour it pins>
  ## Tests to write first      ← unit, app and UI tests, one at a time, each red before its code;
                               no test's red comes from hitting a stub
  - [ ] <behaviour>
  ## Done when
  - Contract cases seen failing together before any code, and each test seen failing before its
    own code (say so in the PR)
  ## Blocked by
  ```

  Either list may be `none` (say why). Order the tests to write first so each one needs code the
  earlier ones didn't: a test the previous step already satisfies belongs in no list.
- **Before filing an issue**, check these ten things. Each one cost a session time when an issue
  left it out:
  - **Where the code goes.** Name the module, and check that the module can depend on what the
    code uses. An Android library can't depend on `:app`, so #123 had to be split partway
    through (#216, #217). If the code it changes is at a detekt size limit (`android/README.md`
    lists them), say where the new branch or function goes: #249 and #250 found `ReturnCount`
    and `LongMethod` mid-change.
    Spell what the issue names (an error, a sort, a port call) as `contract/README.md` and
    `SPEC.md` do, copied from them and not from memory: #614 said `invalid-size` for
    `invalid-page-size`, #616 `priceAsc` for `price-asc`, and #618 gave chatty "one call per
    statement" where `SPEC.md` has one `upsertOne` per item. Each session had to guess which was
    meant. A session that finds an issue disagreeing with them follows the contract and `SPEC.md`,
    and says so in the PR.
  - **What it waits for.** List under `Blocked by` every issue whose change one of these tests
    needs, including a doc line the test reads. #213 left out #214 and its session sat idle.
  - **How it can fail.** A failure path gets one test for each way it can fail (the block returns
    an error, the commit fails, the driver throws) in each port or core that has the path. #212
    listed no commit-failure test for the Android port, and only review caught the missing
    `ROLLBACK`.
  - **Who calls it.** When the issue changes a signature or a return shape, list the callers
    (`grep -rn '<call>(' core-kmp android`) and size the issue from them. #220 grouped four
    reads, and its session had to split it into three issues before writing code. For each
    caller that puts something on screen, add a test to write first for what the user sees when
    the call fails. #234 and #235 had to guess this.
  - **Which test goes red first.** When the UI that shows a result already exists (an error row,
    a Retry button), list the screen test before the fix underneath it, so the screen test fails
    until that fix lands, and say in the issue that the UI exists. #242 listed the paging-source
    fix first, its screen tests then passed on their first run, and the session had to rerun them
    against `main` to show them red (#249).
  - **Which owned paths it touches.** When the change must edit a path in
    `.github/CODEOWNERS` (most often `core-kmp/build.gradle.kts` for a target or plugin, a gate
    file, `gates.mk` or `coverage-gate.gradle.kts`, for a new lint or coverage rule, and a
    `coverage-exclusions` entry),
    split that edit into its own sub-issue, blocking the rest, so its PR, waiting on the owner's
    approval, is planned rather than found mid-session. In M2, #167, #193, #205, #207 and #229
    each found it partway through and stopped with NEEDS_HUMAN. In M3, the sessions on #375 and
    #379 found a `make bench PLATFORM=ios …` test in their issues and split the `Makefile` edit
    out (#374, #378) before writing code.
  - **What each test observes.** For each test to write first, name what it reads that the
    missing code changes. If nothing on screen or in a result changes, the issue first needs
    something observable, as #381 added a "last updated" time. In M3, #393's signpost test and
    #371's pull-to-refresh test passed with or without the code, and tests on `Dispatchers.IO`
    (#300, #302) passed because a fast fake always wins the race. Write a behaviour that unfolds
    over several calls as one test that walks them: #401 listed three cases of one behaviour, and
    only the first could fail. When an issue is drafted before its blockers merge, its session
    re-reads the list against `main` first and reports any test already green, rather than
    rewriting it silently: #386's test already passed because a blocker had shipped the behaviour.
    A guard for behaviour that already holds ("still prints every leg", "no `ONLY` leaves it
    off", "a report at 100% prints nothing") can't fail before its code. Leave it out, or list the
    case the simplest code for the previous test gets wrong: #636's no-`ONLY` case went red
    against a flag that was always on the line, and #638 pinned a function at 100% beside one
    below it.
  - **How a split stays inside the gates.** When one interface's implementation is split across
    issues, the first part leaves the interface off the class and the last part adds it, since
    an override nothing calls would stay `TODO()` and fail the 100% line gate. Every part lists a
    test for each error arm the gate will need, such as a storage failure for each call. A later
    part's red run counts only the contract cases that call its new members; the rest already
    pass. #433 said its three remaining calls stay `TODO()` until #434, so its session left
    `: SharedCore` off and added the `StorageFailed` tests itself. #434 expected all 45 cases red,
    when only the 30 calling `page`, `detail` or `categories` could be. On iOS a count is possible
    only when the stubs throw; a `fatalError("TODO")` stub crashes the whole parameterized suite
    into one failure, so ask for the count only where the stubbed methods `throws` (`ios/README.md`
    → Testing traps, #589).
  - **What it assumes a library does, and how big its twin is.** When the issue rests on what a
    library does (a decoder keeps integers, a flag exists, a call returns `nil`), run a one-line
    probe against the pinned version and put the result in the issue. #609 said to compare numbers
    with `math.type` and #611 that lua-cjson keeps integers; the pinned lua-cjson decodes `3` and
    `3.0` to the same float (`math.type(cjson.decode("3"))` is `float`), so #609 changed decoder
    mid-session and #611 split out #651, which waits for the owner. When the issue mirrors code
    another core already has, size it from that code and its tests (`wc -l`): #609 mirrored a
    runner of 541 lines with its tests, and its session wrote 465 before splitting off #646.
  - **Which test pins the recipe.** When the issue changes a `Makefile` recipe, run
    `grep -ln '<target or command>' scripts/tests/test_make_*.py` and list the tests whose expected
    commands change: they are its tests to write first, edited before the recipe. #651 listed none,
    and five tests in `test_make_lua.py` pinned the commands it changed (#729); #587 and #687 found
    theirs at the first `make check-changed`. Run the listed `make -n` command on `main` too, since
    it may already print what the test wants (#698). `-n` also prints a check that refuses an option
    without running it, so a change to what a recipe refuses needs a test that runs it with fake
    tools, as `test_make_bench.py` does (#706).
- Hierarchy uses GitHub sub-issues: one parent issue per milestone, tasks as its sub-issues, and
  GitHub issue dependencies ("blocked by") for order.
- Board: https://github.com/users/onato/projects/2

---

## M0 — Gatekeeping

Lands before any code, so the first line of product code is already reviewed.

1. **PR size check** — workflow fails a PR over 400 changed lines; exclusions in
   `.github/pr-size-exclude`. Repo scripts are Python 3 + pytest, held to the same 100% gate.
2. **Claude PR review** — `anthropics/claude-code-action` reviews every PR against `CLAUDE.md` and
   `SPEC.md`, posts inline comments, and fails its check when it requests changes.
3. **Protect `main`** — ruleset: PRs required, required checks (size, review, CI once it exists),
   no force push or deletion, no bypass. Updated as each required check lands.

## M1 — Walking skeleton: Android + KMP

The thinnest version of the real thing: the app fetches pages from an API, the KMP core decodes
and stores them in SQLite, and the list pages through them from the database. Products have only
`id`, `title` and `price`. 100% coverage from the first PR.

1. **KMP module and CI** — Gradle KMP (jvm, android; ios target added in M3), Kover 100% gate,
   ktlint, detekt, `make test/lint/coverage` for it, CI workflow; one trivial test to prove the gate
   fails when coverage drops.
2. **Contract format** — JSON case format, runner on the JVM, first contract case: decode a page.
3. **Decode products** — minimal fields; malformed items are skipped and counted, not fatal.
4. **Store products** — SQLDelight schema, upsert by id inside one transaction.
5. **Read a page** — `page(cursor, size)`, keyset paging by id.
6. **Remote paging** — `nextFetch()` / `ingest()`: offset paging against the API, end of data.
6b. **Ralph loop** (#20) — unattended runs from #7 on: fresh `claude -p` per issue, auto-merge on
    green checks, stops and pings on anything needing a human.
7. **Android app shell** — Compose app module, Kover gate, ktlint, Robolectric, empty screen test;
   joins `make` and CI.
8. **`SharedCore` interface + KMP adapter** — app-level interface, fake for app tests.
9. **Fetcher** — OkHttp executes `FetchRequest`s; tested with MockWebServer.
10. **Paging source and remote loading** — Paging 3 `PagingSource` over `SharedCore.page()`, plus
    fetch → ingest → invalidate when local data runs out.
11. **Product list screen** — Compose list with loading, error-with-retry and empty states;
    Robolectric Compose tests.
12. **First benchmark** — microbenchmark module, one workload (ingest 1 000 products), and
    `make bench PLATFORM=android CORE=kmp` printing the results table.
13. **Checkpoint** — what was hard, what the gates caught, PR sizes; write M2's tasks.

At the end of M1 there is a running app, a passing contract suite, the coverage gate, a working
`make bench`, and every change since M0 has been reviewed. Done: see `docs/checkpoints/M1.md`.

---

## M2 — Android + KMP complete

Parent #101. Drafted at the M1 checkpoint as `draft` sub-issues; `plan-approved` on #101 releases
them to the loop. Each issue spells out its contract result shapes and rules, since M1's sessions
lost most of their guessing to shapes the issue left open.

1. **No core types past the adapter** (#102) — detekt `ForbiddenImport`, and the moves it needs.
2. **Full product** (#103) and **derived fields** (#104) — discounted price, rating bucket, stock
   status, all in the contract.
3. **Summaries** (#105) — page items become list-cell summaries; **cells** (#106) and the
   **detail screen** (#107) show them.
4. **Search** (#108), **filters** (#109), **sort** (#110) — keyset over `(sort_key, id)`; the
   **search box** (#111) and **filter and sort controls** (#112).
5. **Refresh with soft delete** (#113) and **pull to refresh** (#114).
6. **Delegated storage** — the core's port, batched (#115) and chatty (#116); the Android port on
   `sqlite-android` (#117); the **settings picker** (#118).
7. **Fixture mode** (#119) and **instrumented UI tests** (#120).
8. **Benchmarks** — boundary (#121), core workloads (#122), delegated-storage rows (#123),
   Macrobenchmark (#124).
9. **Checkpoint** (#125).

At the end of M2 the Android app has every feature on the KMP core, the storage port runs batched
and chatty on the bundled SQLite, and each bench suite has run on an emulator. Done: see
`docs/checkpoints/M2.md`.

---

## M3 — iOS + KMP

Parent #264. Drafted at the M2 checkpoint as `draft` sub-issues; `plan-approved` on #264 releases
them to the loop. Each draft names the protected paths it touches, so a gate change is its own
issue from the start.

1. **Retro fixes** — adb checked before a device run (#265), a drafting check for protected paths
   (#266), SQLDelight's dialect in `core-kmp/README.md` (#267), the full Android matrix in one run
   (#269); the proposal #268 waits for the owner.
2. **App shell** (#270), the **iOS coverage gate** (#271, gate) and a **macOS CI job** (#272, gate).
3. **KMP for iOS** — iOS targets, the native driver, the XCFramework and SKIE (#273, gate).
4. **Swift contract runner** (#274) and the **`SharedCore` protocol with its KMP adapter** (#275).
5. **URLSession fetcher** (#276) and the **list model** over `page()` and remote loading (#277).
6. **Screens** — list states and cells (#278), detail (#279), search (#280), filter and sort
   controls (#281), pull to refresh (#282).
7. **Swift storage port**, batched and chatty (#283), failure as a result (#284), and the
   **settings picker** (#285).
8. **Fixture mode** (#286), the same pages as Android's, and **XCUITests** (#287).
9. **Benchmarks** — the XCTest harness and collector (#288), boundary (#289), core workloads
   (#290), delegated-storage rows (#291), cold start and scrolling (#292).
10. **Checkpoint** (#293).

At the end of M3 the iOS app has every feature on the KMP core through SKIE, the Swift storage port
runs batched and chatty, and each bench suite has run on a simulator. Done: see
`docs/checkpoints/M3.md`.

---

## M4 — Android + Rust/UniFFI

Parent #411. Drafted at the M3 checkpoint as `draft` sub-issues; `plan-approved` on #411 releases
them to the loop. Each owned-path edit (CI, a gate file, a coverage exclusion) is an issue of its
own. The Rust core has no new contract cases: the 45 that exist are
its outer loop, and `core-rust/contract-pending` lists the ones still to pass.

1. **Retro fixes** — a full disk named before a device run (#412), evidence before a PR opens
   (#413), a drafting check that each test can fail (#414), the iOS refresh race (#415); the
   loop's own #406 and #407; the proposals #395, #408, #409, #416 and #417 wait for the owner.
2. **Rust crate and its gates** (#418, owned paths) and the **Rust contract runner** (#419).
3. **Rust core** — remote paging (#420), decoding (#421), the store (#422), detail with derived
   fields (#423), page by id (#424), search, filters and categories (#425), sort (#426), refresh
   with soft delete (#427).
4. **Storage port in Rust**, batched and chatty (#428), and its failures as results (#429).
5. **Boundary probes and the decode workload** (#430), then the **UniFFI export** and Kotlin
   bindings (#431).
6. **Android `:rust` module** — cargo-ndk, the generated bindings, JNA (#432, owned paths).
7. **`RustSharedCore`** — writes (#433), then reads and the contract suite through it (#434).
8. **Core picker** in Settings (#435), **Rust on the Android storage port** (#436), and the
   **instrumented UI tests** on either core (#437).
9. **Benchmarks** — workloads on the module's own interface (#438, structural), boundary (#439),
   core workloads embedded and delegated (#440), Macrobenchmark (#441), `make bench CORE=rust`
   (#442, owned path).
10. **Checkpoint** (#443).

At the end of M4 the Android app runs either core, chosen in Settings, the Rust core passes the
contract suite natively and through `RustSharedCore` embedded and on both port variants, and
`make bench PLATFORM=android CORE=all` runs the cores side by side. Done: see
`docs/checkpoints/M4.md`.

---

## M5 — iOS + Rust/UniFFI

Parent #542. Drafted at the M4 checkpoint as `draft` sub-issues; `plan-approved` on #542 releases
them to the loop. Each is the iOS twin of an M4 issue it names, written against `main` after #541.

1. **Retro fixes** — `RustStoragePort` under the coverage gate (#543), `core-rust/` reaching the
   `android` leg (#544), an empty bench run failing (#545), `core-rust/README.md` brought up to date
   (#546), `make fmt` running `cargo fmt` (#547); #528, a core that fails to open, waits for the
   owner's plan.
2. **Workload protocols** (#548, structural) and **`ci-ios` with the Rust toolchain** (#549, owned).
3. **The XCFramework and Swift bindings** in a `SharedCoreRust` framework target (#550), with the
   two SQLites checked first.
4. **Swift `RustSharedCore`** — writes (#551), then reads and the contract suite through it (#552).
5. **Core picker** in Settings (#553), **Rust on the Swift storage port** (#554), **XCUITests** on
   either core (#555).
6. **Benchmarks** — boundary and decode (#556), workloads 7–9 embedded and delegated (#557),
   `BenchUITests` (#558), `make bench PLATFORM=ios CORE=rust|all` (#559).
7. **Checkpoint** with the UniFFI verdict (#560).

At the end of M5 the iOS app runs either core, chosen in Settings, the contract suite passes through
the Swift `RustSharedCore` embedded and on both port variants, and `make bench PLATFORM=ios
CORE=all` runs the cores side by side. Done: see `docs/checkpoints/M5.md`, which also gives the
UniFFI verdict.

---

## M6 — iOS + Lua

Parent #604. Drafted at the M5 checkpoint as `draft` sub-issues; `plan-approved` on #604 releases
them to the loop. The core is built and tested natively first, as M4 built Rust's; #604 lists the
seven choices the drafts make.

1. **Retro fixes** — red-run evidence kept for a resumed session (#605), the Swift traps M5 found
   (#606), `coverage_ios.py` naming what it misses (#607, owned); the proposals #575 and #598 wait
   for the owner.
2. **Lua core and its gates** (#608, owned paths) and the **Lua contract runner** (#609).
3. **Lua core** — remote paging (#610), decoding (#611), the store (#612), detail (#613), page by id
   (#614), search, filters and categories (#615), sort (#616), refresh with soft delete (#617).
4. **Storage port in Lua**, batched and chatty (#618), and its failures as results (#619).
5. **Boundary probes and the decode workload** on lua-cjson (#620), then on vendored dkjson (#674,
   over the size limit).
6. **C bridge** — its llvm-cov gate (#621, owned) and a Lua state with the core loaded (#622).
7. **The XCFramework** in a `SharedCoreLua` target, its SQLite kept private (#623).
8. **Swift `LuaSharedCore`** — writes (#624), then reads and the contract suite through it (#625).
9. **Lua in the core picker** (#626), **Lua on the Swift storage port** (#627), **XCUITests** on
   `CORE=lua` (#628).
10. **Benchmarks** — boundary and decode (#629), workloads 7–9 (#630), `BenchUITests` (#631),
    `make bench PLATFORM=ios CORE=lua|all` (#632).
11. **Checkpoint** with the Lua verdict on iOS (#633).

At the end of M6 the iOS app runs any of the three cores, chosen in Settings, the contract suite passes
through the Swift `LuaSharedCore` embedded and on both port variants, and `make bench PLATFORM=ios
CORE=all` runs the three side by side. Done: see `docs/checkpoints/M6.md`, which also
gives the Lua verdict on iOS: viable, so the track continues to Android.

---

## M7 — Android + Lua

Parent #707. Drafted at the M6 checkpoint as `draft` sub-issues; `plan-approved` on #707 releases them
to the loop. The core doesn't change; the work is JNI over the C bridge, then the Android twins of M6's
app issues. #707 lists the eight choices the drafts make.

1. **Retro fixes** — branches in the C bridge's gate (#708, owned), the `pr` skill naming the lines of
   `main` a PR moves (#709, owned), iOS cores that can't open as results (#710), and the ruling on
   evidence (#680, owned); the proposal #726 waits for the owner.
2. **The `:lua` module** — the bridge over JNI for the host and both ABIs (#711), the JNI C's llvm-cov
   gate (#712, owned), and the core opened from the app's assets (#713).
3. **The core over JNI** — fetch, ingest, refresh and stats (#714), then page, detail and categories
   (#715).
4. **`LuaSharedCore`** and the contract suite through it (#716), and **Lua in the core picker** (#717).
5. **Lua on the Android storage port** — writes (#718), then reads and the suite on both variants (#719).
6. **Instrumented UI tests** on `CORE=lua` (#720).
7. **Benchmarks** — boundary (#721), decode (#722), workloads 7–9 (#723), `make bench PLATFORM=android
   CORE=lua|all` (#724).
8. **Checkpoint** with the Lua verdict on Android (#725).

At the end of M7 all six OS × core combinations are built: the Android app runs any of the three cores, chosen in
Settings, the contract suite passes through `LuaSharedCore` embedded and on both port variants, and `make bench
PLATFORM=android CORE=all` runs the three side by side. Done: see `docs/checkpoints/M7.md`, which also gives the Lua
verdict on Android and what each hypothesis still needs.

---

## M8 — Report

Parent #775. Drafted at the M7 checkpoint as `draft` sub-issues; `plan-approved` on #775 releases them to the loop.
Nothing is added to the apps or the cores but #778. #775 lists the six choices the drafts make.

1. **Retro fixes** — a device check for emulators that aren't ready (#776); the proposals #789, #790 and #791 wait for
   the owner.
2. **Lua's JNI bridge** — one copy of each helper (#777, structural), then class and method lookups cached (#778, the
   owner's choice).
3. **What the recorded run collects** — a CSV that names unsteady rows (#779), peak memory on Android (#780) and iOS
   (#781), clean and incremental build times (#783).
4. **The recorded run** (#327) — the whole matrix, once, by the owner's ruling. The owner starts it by hand with the loop
   stopped, so it has no parent issue. Until then a checkpoint's table is a smoke run.
5. **The report** — binary size and glue (#782), a chart per workload (#784), delegated storage (#785), and what isn't a
   timing (#786).
6. **A verdict per hypothesis** from the recorded run (#787), and the last **checkpoint** (#788).

At the end of M8 the report has a verdict per hypothesis, resting on one recorded run of all six combinations on an
emulator and a simulator. Done: see `docs/checkpoints/M8.md`, which also says which of `SPEC.md`'s questions have no
answer. This is the last milestone: what the checkpoint would fix next is a list there for the owner, not issues.

---

## Retros

Each Ralph iteration leaves a `## Retro notes` comment on its PR. The `retro` skill
(`.claude/skills/retro/SKILL.md`) reads them with the review threads and failed checks: the loop's
improver session after every 5 merged PRs, and the checkpoint at the end of each milestone, which
writes `docs/checkpoints/<milestone>.md`.

- **Default: fix at the checkpoint**, from patterns across the milestone.
- **Fix immediately** when a gate let something bad reach `main`, or the same problem shows up
  twice in a milestone — stop the loop and fix it first.
- **Don't fix** one-off friction or style preferences; leave them in the notes.
- A fix is its own small PR, filed as an issue in the current milestone that blocks the next task.
  Tightening fixes are built by the improver or the checkpoint; anything that loosens a gate or
  changes `SPEC.md` becomes a `retro-proposal` issue for the owner.
