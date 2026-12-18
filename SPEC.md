# Shared Core Bench — KMP vs UniFFI (Rust) vs Lua

## Goal

Decide which technology to use for business logic shared between an iOS and an Android app, using
evidence instead of reputation. One demo app per platform, one shared core implemented three times
behind the same contract, and benchmark suites that run identical workloads against each core.

Questions to answer:

1. **Boundary cost.** What does crossing native ↔ core cost per call, and per KB of data? This is
   where UniFFI's reputation comes from, so it gets measured on its own, not just end to end.
2. **Work cost.** How fast is JSON decoding, business logic and SQLite work inside each core?
3. **End-to-end cost.** Does any of it matter at the scale of a real screen (load a page, scroll)?
4. **Everything else.** Binary size, cold-start/init time, memory, build time, debuggability, and how
   much hand-written glue each option needs.

Which of these have an answer, and what the others lack, is in `docs/checkpoints/M8.md`. Debuggability was never
measured.

## Hypotheses to test

| Claim | Why it might be true | Why it might not matter |
|---|---|---|
| UniFFI is slow | Every non-primitive argument is serialized into a `RustBuffer` and copied on each crossing. On Android, Kotlin bindings call through **JNA**, whose per-call overhead is far above JNI. Callback interfaces add a crossing per callback. | Overhead is per call, not per item. A coarse API (`ingest(bytes)`, `page(n)` → 20 rows) crosses a handful of times per screen. Swift bindings call C directly and are cheap. |
| Lua is slowest | Interpreted; LuaJIT's JIT is unavailable on iOS (no executable memory), so it's plain interpreter. Pure-Lua JSON is slow. Every bridge is hand-written C/JNI. | If JSON and SQLite are done by C libraries (lua-cjson, lsqlite3) Lua only orchestrates; the hot loops are native. |
| KMP is "free" | On Android it's plain JVM bytecode — no boundary at all. | On iOS, Kotlin/Native bridges through Objective-C: `String` and collections are converted/copied, `suspend`/`Flow` need wrappers (SKIE), and K/N's GC behaves differently from ARC. |

The benchmark must be able to prove each of these wrong. The recorded run's verdict on each is in
[`report/verdict.md`](report/verdict.md).

## Demo app

A small offline-first **product catalogue**: a paged list, a detail screen, pull-to-refresh, and a
search/filter box. Native UI (SwiftUI, Jetpack Compose); everything below the UI lives in the core.

### Display

Both apps show the same text, so their UI work is comparable. Money is US dollars with two decimals
(`$9.27`), formatted the same way whatever the device's locale.

| Where | Shows |
|---|---|
| List | Above the cells, `Updated <time>`, to the second: when the list last loaded a page, so a refresh is visible. |
| List cell | The title. Below it, `discountedPrice`, then `price` struck through when the two differ. At the trailing edge, `rating` with one decimal (`4.9`). |
| Detail | The title, description, `Brand: <brand>` (left out when there is none), `Category: <category>`, `<discountedPrice>, was <price>`, `Rating: <bucket>` (`Excellent`, `Good`, `Fair` or `Poor`), the stock label (`In stock`, `Low stock` or `Out of stock`) and `Tags: <tags>` joined by `, `. |

### Data source

Default: **`https://dummyjson.com/products?limit=&skip=`** — real offset paging, ~190 records with
nested objects (reviews, dimensions, tags), which gives the JSON decoder real work.

For benchmarks the network is taken out of the measurement: a **fixture mode** serves generated,
deterministic pages (seeded, configurable record count, up to e.g. 10 000 records) from inside the app,
so runs are repeatable and comparable across cores.
On Android the app's fetcher serves them itself from `ProductFixtures` (`android/fixtures`), when
launched with the intent extras `fixtureRecords` and `fixtureSeed`; each page is seeded with
`seed + skip`, so a later page doesn't repeat the first. On iOS the launch arguments
`-fixtureRecords` and `-fixtureSeed` do the same through a Swift port of the generator, held to
the golden pages in `contract/fixtures/`.

### Networking stays native

All three cores use the same pattern, so networking is identical and the boundary is crossed in a
realistic place:

```
Core decides WHAT to fetch     →  FetchRequest { url, headers }
Native fetches it              →  URLSession / OkHttp
Core gets the raw bytes        ←  ingest(requestId, statusCode, body: bytes)
```

The core never links an HTTP stack. (A KMP-only variant using Ktor in common code can be added later
as an extra data point; it is not part of the fair comparison.)

### Shared core contract

The same logical API in all three, kept deliberately coarse:

```
init(dbPath, config)
nextFetch(): FetchRequest?             // paging/remote-mediator logic lives here
ingest(requestId, status, body: bytes): IngestResult   // decode → validate → transform → upsert
page(query: Query, cursor: Cursor?, size: Int): Page   // reads only from the DB
detail(id): Product?
refresh(): void                        // invalidates and resets remote paging state
categories(): [String]                 // distinct categories of the stored products
stats(): CoreStats                     // row counts, last sync, timings
```

Each call's JSON result shape and error codes are in `contract/README.md`.

`Page` = `{ items: [ProductSummary], nextCursor? }`. Summaries are small (id, title, price,
discountedPrice, rating, thumbnail) — the shape a list cell needs — so pages stay cheap to cross.

### Business logic in the core (so there is something to share)

- Decode + validate the payload; reject/record malformed items rather than failing the page.
- Derived fields: discounted price (decimal-safe rounding), rating bucket, stock status.
- Upsert with dedupe by id; keep a `syncedAt` for staleness; soft-delete items missing after refresh.
- Query: free-text search on title/brand, filter by category and price range, sort by price/rating.
- **Paging**: keyset paging over the local DB (`WHERE (sort_key, id) > (?, ?) LIMIT ?`, not
  `OFFSET`), plus remote-mediator logic — when the local cursor reaches the end of cached data and
  the remote source has more, `nextFetch()` returns the next remote page.

### Per-technology stack

| | KMP | UniFFI (Rust) | Lua |
|---|---|---|---|
| Language | Kotlin 2.x, common code | Rust stable | Lua 5.4 |
| JSON | kotlinx.serialization (`JsonElement` tree, no generated serializers) | serde / serde_json | lua-cjson (C); pure-Lua dkjson as a second data point |
| SQLite | SQLDelight | rusqlite, `bundled` feature | lsqlite3 binding over SQLite |
| iOS bridge | K/N framework via ObjC (+ SKIE) | UniFFI Swift bindings (C ABI) | Hand-written C + Swift wrapper |
| Android bridge | none — JVM library | UniFFI Kotlin bindings (JNA) | Hand-written JNI + Kotlin wrapper |
| Paging on Android UI | AndroidX Paging 3 `PagingSource` wrapping `page()` | same | same |

The Rust core uses UniFFI 0.33.0 through proc-macros, with no UDL file: `#[uniffi::export]` on a
thin `core-rust/src/ffi.rs`, so the core's own API stays plain Rust. On Android its Kotlin bindings
run on JNA 5.19.1 (the `@aar` on devices; the plain jar with `jna.library.path` on the host build for
JVM tests), in the library module `android/rust`. What UniFFI forced on the core's shape is in
`core-rust/README.md`: exported objects are `Send + Sync`, so the core sits in a `Mutex`; a fallible
open is an exported function returning a result enum, since a constructor can only throw; errors
are enums; and the storage port's transaction is `begin` / `commit` / `rollback` across the
boundary rather than a block, since lending a closure needed `unsafe`. On iOS the same `ffi.rs`
serves Swift unchanged: the crate also builds a `staticlib`, `make rust-xcframework` puts the device
and Apple-silicon simulator slices in an XCFramework, and the generated Swift bindings live in a
`SharedCoreRust` framework target of their own, so the app's coverage gate needs no exclusion for them.

The Lua core runs on Lua 5.4.9, lua-cjson and lsqlite3, vendored under `core-lua/vendor` for the apps.
A small C bridge (`core-lua/bridge`) only opens a state with those C modules and the core loaded. On iOS
`make lua-xcframework` packages it all in a `SharedCoreLua` framework target, with the Lua sources as resources,
and Swift makes every call through the Lua C API itself (`LuaSharedCore`). An error raised past the core is a
bug and aborts the app. dkjson serves only the decode workload.

To keep the SQLite comparison fair, all three use the same SQLite version bundled into the core
rather than the OS copy (noted as a deviation if a library forces otherwise).

Deviation: on iOS, KMP's SQLDelight `native-driver` links the OS copy (`/usr/lib/libsqlite3.dylib`),
so its SQLite version is the device's. `sqlite3_libversion()` on the iOS 26.5 simulator: 3.51.0.
On Android, KMP's `AndroidSqliteDriver` uses the OS copy too, while the app's storage port runs on the bundled one.
This stays, by the owner's ruling on #791: it is what a default SQLDelight setup gives a team. The report says so
beside every KMP storage row on Android.
The Rust core keeps the SQLite rusqlite bundles, 3.54.1, on iOS too. Its static library defines every
`sqlite3_*` symbol, and exported from the `SharedCoreRust` framework they won at link time over the
OS copy: the app's Swift storage port read 3.54.1 instead of 3.51.0, while KMP's framework, linked
on its own, stayed on the OS copy. The framework therefore keeps those symbols unexported
(`ios/project.yml`), so Swift and KMP stay on the OS's SQLite and the iOS + KMP numbers don't move.
The Lua core runs the SQLite 3.53.0 amalgamation that lsqlite3 0.9.7 bundles (`core-lua/vendor/lsqlite3`), on iOS
too. Exported from the `SharedCoreLua` framework it did the same, the app reading 3.53.0, so that framework keeps
its `sqlite3_*` symbols unexported as well.

On Android the same C bridge sits under hand-written JNI (`core-lua/bridge/jni`), in the library module
`android/lua`. There C does the marshalling, one native method per core call, because each Lua C API call from Kotlin
would be a JNI crossing. The Lua sources ship as assets, copied out on the first start. `LuaSharedCore` holds a lock,
since the app calls its core from several threads and a Lua state allows one.

## Benchmarks

Run headless with `make bench` (Running benchmarks, below) and read in the M8 report; neither app has
a Benchmark screen. Release builds, physical devices where possible, warm-up iterations discarded,
median and p95 over N runs, results exported as CSV.

**Boundary micro-benchmarks** (isolate the claim about UniFFI):

1. No-op call × 100 000.
2. String round-trip: 16 B, 1 KB, 100 KB.
3. Bytes in: 1 KB, 100 KB, 1 MB (the `ingest` shape).
4. Return a list of N records (N = 20, 200, 2 000) — the `page` shape.
5. Callback from core to native × 10 000 (UniFFI callback interface, K/N lambda, Lua→C→host).

The probes are benchmark-only entry points on the core (`bench.core.Boundary` in KMP), not calls
on the app's `SharedCore`, so each core can mirror them as plain functions.

**Core workloads**:

6. Decode N products from JSON (N = 100, 1 000, 10 000).
7. Ingest N products: decode + transform + upsert in one transaction.
8. Page through 10 000 rows, 20 at a time, with and without a search filter.
9. Search query latency on a 10 000-row DB.

**App-level**:

10. Cold start to first page rendered (from cache), and with an empty cache in fixture mode.
    "Rendered" is the app reporting fully drawn once the list shows a product, so the time is
    `timeToFullDisplayMs` on Android. On iOS it is the app's `firstPage` signpost interval, beside
    `XCTApplicationLaunchMetric`.
11. Scroll the full list (frame drops via Android Macrobenchmark / iOS Instruments hitches). On
    iOS this is `scrollDecelerationMetric`; a simulator reports its duration only, and hitches
    need a device.

**Static**: added binary size per ABI/arch, peak memory during workload 7, clean and incremental
build time, lines of hand-written glue.
Glue in the recorded run, with the boundary and decode workloads and without build files: on Android KMP 165 lines,
Rust 687 (`ffi.rs` included) and Lua 1 612; on iOS 231, 705 and 757. `report/recorded/2026-12-19/static.csv` has the
parts.

Results go into a single report with a chart per workload and a short verdict per hypothesis:
`report/recorded/2026-12-19/report.html` and `report/verdict.md`.

The numbers the report uses come from one run of the whole matrix on a quiet host, once every
platform and core combination is built (the owner's ruling on #327). A table in a checkpoint
before then is a smoke run: it shows the suite works, not how the cores compare.

### Side experiment: delegated storage

The main design keeps SQLite inside the core. This experiment measures the alternative — the app
owns the database and the core reaches it through a storage port — to put a number on how much each
core's boundary costs when storage crosses it. It is reported separately and does not change the
main comparison.

**Storage port** (implemented natively; the core calls out through a callback interface — a UniFFI
callback interface, a Kotlin interface on K/N, host functions registered into Lua):

```
upsert(items: [ProductRow], generation: Int): Result<()>   // batched: one call per ingested page
upsertOne(item: ProductRow, generation: Int): Result<()>   // chatty: one call per item
query(query: Query, cursor: Cursor?, size: Int): Result<[ProductRow]>
get(id): Result<ProductRow?>
markMissingDeleted(generation: Int): Result<()>  // rows the refresh walk `generation` didn't see
categories(): Result<[String]>
stats(): Result<CoreStats>
transaction(block): Result<()>              // begin/commit around an ingest
```

`generation` numbers the walk of the remote pages that a refresh starts: each write records the
walk that saw the row, so the rows that walk never saw are the ones to soft-delete.
`categories()` and `stats()` are on the port because the core can't answer them without the
database.

**Failure is a result.** Each call returns its value or a `StorageError { message }`; a port never
throws, panics or raises across the boundary. Its implementation catches its own driver's
exceptions (`SQLiteException`, a Swift `throw`, a Lua error) and returns them as a `StorageError`.
`transaction(block)` rolls back everything the block wrote, and returns the error, when the block
returns one or the commit fails. The core turns any `StorageError` into `storage-failed`, during
`ingest` and in every call that reads storage (`page`, `detail`, `categories`, `stats`), as
`contract/README.md` gives.

This follows `CODING_STANDARDS.md` ("Errors that cross a core boundary are results"), and it is
the one choice that works the same through all three bridges: a Kotlin exception that reaches
Swift without `@Throws` crashes the app, UniFFI already hands a foreign callback's error to Rust as
a `Result`, and Lua's own convention is `nil, err`. Exceptions would make each port shorter, since
the native SQLite layers throw, but only per-bridge annotations would keep them from crashing,
and the failure would not appear in the port's signature. No benchmark runs a failure path, so
the choice changes no number in the report. Inside a core, each language propagates the result in
its own way (`?` in Rust, a helper in Kotlin).

The core keeps all decision logic (validation, derived fields, dedupe, which rows to write, paging
cursors); only SQL execution moves to the app. The native implementations use the **same schema and
SQL** as the embedded cores, on raw SQLite (the SQLite3 C API from Swift;
`androidx.sqlite:sqlite-bundled` on Android, so the SQLite version is also the bundled one), so the difference measured is the boundary
and not a different database layer. That doesn't hold for KMP on Android: its embedded baseline runs on the OS's SQLite
through another driver (Deviation, above), so its overhead can't be put down to the boundary alone. Nor does it hold for
the page query: the ports run `Product.sq`'s `pageAfter`, which sorts every row by a computed key, while Rust's and
Lua's embedded storage orders by the column itself. Their delegated reads therefore measure that query, not the
boundary, and so does KMP's embedded paging set against theirs.

**Variants**, each run against all three cores on both platforms:

| Variant | Storage | Crossings per ingest of N items |
|---|---|---|
| Embedded (baseline) | SQLite in core | 1 |
| Delegated, batched | App, `upsert(items)` | ~2 (+ transaction begin/commit) |
| Delegated, chatty | App, `upsertOne` | N + 2 |

**Workloads**: repeat benchmarks 7 (ingest N = 100, 1 000, 10 000), 8 (page through 10 000 rows) and 9
(search) for each variant. The page read crosses back with a list of rows, so it also exercises the
"return N records" cost from benchmark 4 in a real setting.

**Reported as** the overhead over the embedded baseline per core and platform (ms and %), plus the
added glue (lines of port code per platform). On Android the Rust port, `android/rust`'s `RustStoragePort`, is 132
lines: it buffers the writes between `begin` and `commit` and replays them inside
`SqliteStoragePort`'s transaction, so both cores run the same SQL. The Lua core calls `SqliteStoragePort` from C
(`storage_port.c`, 343 lines). Expected outcome to confirm or refute: batched
delegation is close to embedded for all cores, while chatty delegation exposes the per-call cost —
worst for UniFFI on Android (JNA) and Lua, and zero-cost for KMP on Android.

## Repository layout

```
shared-core-bench/
  SPEC.md
  CLAUDE.md            # TDD rules, coverage gates, project commands
  ISSUES.md            # delivery milestones, PR gates, workflow
  Makefile             # test, lint, coverage
  bench.mk             # bench, bench-static, bench-report; the Makefile includes it
  scripts/             # coverage-gate, bench-collect, report builder
  contract/            # the API above, contract cases with expected outputs; fixtures/ holds the golden
                       #   pages both apps' fixture generators are held to
  core-kmp/            # Kotlin Multiplatform library; its own Gradle build with its own wrapper
                       #   contract-runner/: the JVM case runner the app's tests reuse
  core-rust/           # Rust crate + uniffi.toml; src/ffi.rs is the UniFFI surface,
                       #   contract-runner/ the native case runner
  core-lua/            # Lua sources + C/JNI/Swift bridge
  ios/                 # SwiftUI app, backend picker; the Xcode project is
                       #   generated from project.yml by XcodeGen. Targets: the app, its unit
                       #   tests (ViewInspector), SharedCoreBenchUITests, BenchTests, BenchUITests
  android/             # Compose app, backend picker; its own Gradle build
                       #   modules: app, storage (the storage port), fixtures, benchmark,
                       #   macrobenchmark, uitest, rust (the Rust core's bindings, cargo-ndk, JNA),
                       #   lua (the Lua core over JNI)
  report/              # verdict.md; recorded/ holds the recorded run's CSV files and report
  docs/checkpoints/    # one retro per milestone
```

Each core and app builds from its own directory, so the root holds only docs, the Makefile and
`scripts/`. The Android build pulls in the KMP core as a composite build
(`includeBuild("../core-kmp")`) rather than sharing one root Gradle build.

The apps pick a core at runtime from a settings toggle, so every core is benchmarked inside the same
host app on the same device.

## Running benchmarks

One command runs the full matrix — 2 platforms × 3 cores × 3 storage variants — or any slice of it:

```
make bench                                         # everything
make bench PLATFORM=android CORE=rust STORAGE=chatty
make bench SUITE=boundary                          # just the FFI micro-benchmarks
make bench-report                                  # HTML report from saved results
make bench-static                                  # measures that need no device: glue, library and bytecode size
make bench-build                                   # clean and incremental build time per core
```

- **iOS**: a `BenchTests` XCTest target run with `xcodebuild test` in the Release configuration on
  `IOS_DEVICE` or a leased `SIM_UDID`. The harness emits one JSON line per measurement.
  `SUITE=app` runs the `BenchUITests` XCUITest target on its own, about 29 minutes on a simulator.
- **Android**: an `androidx.benchmark` microbenchmark module for the boundary and core suites and a
  Macrobenchmark module for startup and scrolling, run with `connectedReleaseAndroidTest` on
  `ANDROID_SERIAL`. Emulator runs need `androidx.benchmark.suppressErrors=EMULATOR` and are labelled
  as emulator results. `SUITE=app` runs the Macrobenchmark module on its own; `SUITE=all` means
  the microbenchmark suites.
- `scripts/bench_collect.py` gathers both platforms' output into `report/results/<timestamp>/` in one
  schema (platform, device, OS, core, storage, suite, workload, N, median, p95, runs, git SHA), and
  prints a table grouped by workload with each core side by side, plus overhead over the embedded
  baseline for the delegated-storage rows.
- `make bench-static` runs `scripts/static_measures.py`, which writes `static.csv` beside them, one row per
  platform, core, measure and part. Its lines of glue come from the files the script lists by part (adapter,
  storage port, core side, workloads, build), so the numbers can be rerun. iOS has no build rows: its
  frameworks are built by recipes in the `Makefile` and `project.yml`, which it doesn't measure.
  It first builds the Android Release APK, then measures each core's native library in it per ABI, stripped
  with the NDK's `llvm-strip` since the APK packages them unstripped: `libshared_core.so` and JNA's
  `libjnidispatch.so` for Rust, `libshared_core_lua.so` for Lua. JNA ships ABIs the cores don't build for, and
  `libsqliteJni.so`, the app's own SQLite, is no core's. KMP adds bytecode rather than a library, so its one
  row has part `bytecode`, measure `dex_bytes` and no ABI: core-kmp's own classes, out of its Android AAR,
  dexed with the build tools' `d8 --release` at the app's minSdk. They can't be read out of the APK, which
  isn't minified, and every core ships them, since `:rust` and `:lua` use core-kmp for the shared types. Its
  dependencies (kotlinx-serialization, SQLDelight's driver) aren't counted.
  On macOS it also builds the Release iOS frameworks and the Release app for devices, unsigned, and measures
  each core's framework in it per architecture, thinned with `lipo` and stripped with `strip -x`:
  `SharedCore.framework` for KMP, `SharedCoreRust.framework` and `SharedCoreLua.framework` for Rust and Lua,
  whose static libraries are linked into them. Rust's and Lua's carry their own SQLite; KMP's uses the OS's.
- `make bench-build` runs `scripts/build_times.py`, which writes `build_times.csv` beside them: each core's
  library for the app built clean (its own output deleted, downloaded dependencies kept) and incremental (one
  source file changed, then restored), the median of three runs each. It runs on the benchmarks' quiet host.

## Testing

Developed test-first throughout; `CLAUDE.md` holds the rules and each issue's "Tests to write first" checklist the test list.

**Coverage gates** (`make coverage` fails below them): 100% lines for every core and both apps, 95%
branches where the tool measures them. Exclusions only for generated code, entry points and
previews, each listed with a reason.

| Module | Tool |
|---|---|
| core-kmp | Kover (`koverVerify`), JVM target — Kotlin/Native has no coverage tool, so `iosMain` stays thin |
| core-rust | cargo-llvm-cov `--fail-under-lines 100` |
| core-lua | busted + luacov; llvm-cov for the C bridge, checked by `scripts/coverage_llvm.py`: lines and branches |
| ios | `xcodebuild -enableCodeCoverage YES` + `xccov`, checked by `scripts/coverage_ios.py`; lines only, xccov reports no branches |
| android | Kover for unit/Robolectric tests, JaCoCo for instrumented tests, merged |

- **Contract tests**: one suite of contract cases (`contract/cases/`) with expected outputs; each core runs
  them natively (Kotlin tests, `cargo test`, busted for Lua). The same cases run again through
  the Swift and Kotlin wrappers to prove the bridges, not just the cores.
- **Storage port**: the contract suite runs a second time with each core wired to the native
  storage ports, and must produce identical results to the embedded run.
- **App**: a few UI tests per platform (first page loads, scroll triggers next page, refresh).
- Built test-first, contract suite before any core implementation.

## Milestones

`ISSUES.md` turns this into delivery milestones: PR gates first, then a walking skeleton of
Android + KMP, then the rest of each combination below.

Built one app/core combination at a time, easiest first. The first combination builds the full test
suite, the benchmark harness and the app; each later one plugs a new core or platform into what
exists, so the remaining unknowns are the bridge and the core, not the app.

0. **Foundations**: `git init`, Makefile with `test`, `lint` and `coverage` gates,
   `contract/` cases and the fixture generator.
1. **Android + KMP**: no boundary, the shortest path to a working app.
   - Full Android app: paged list (Paging 3), detail, refresh, search, backend picker.
   - KMP core passes the contract suite (JVM tests).
   - App tests at the coverage gate; benchmark harness and `make bench PLATFORM=android CORE=kmp`.
   - Delegated-storage port, Android side.
2. **iOS + KMP**: same core, adds the iOS app and the Kotlin/Native → ObjC bridge (SKIE).
   - Full iOS app, tests, benchmark harness, Swift storage port.
3. **Android + Rust/UniFFI**: first new core; adds cargo-ndk, JNA, UniFFI Kotlin bindings.
4. **iOS + Rust/UniFFI**: XCFramework packaging, UniFFI Swift bindings.
   With 3 and 4 done, the UniFFI performance question has its answer (`docs/checkpoints/M5.md` →
   The UniFFI verdict).
5. **iOS + Lua**: Swift calls the Lua C API directly; hand-written bridge. Lua proved viable, so the track
   continues (`docs/checkpoints/M6.md` → The Lua verdict on iOS).
6. **Android + Lua**: hardest — hand-written JNI on top of the C bridge
   (`docs/checkpoints/M7.md` → The Lua verdict on Android).
7. **Report** across all six combinations and the delegated-storage experiment (`report/verdict.md`;
   `docs/checkpoints/M8.md` has what it leaves open).

Rules for the sequence:

- **The app talks to an app-level core interface, never to a core's types.** On Android a Kotlin
  `SharedCore` interface, on iOS a Swift protocol; each core gets an adapter behind it. Otherwise the
  KMP-first build bakes KMP types into the app, and every later core is forced to mimic them.
- **The contract stays core-neutral.** Contract cases are JSON in/JSON out, not Kotlin types, so
  later cores can't fail a test because of how Kotlin happened to model something.
- **Every combination ends with a checkpoint**: run its benchmarks, write down what was learned,
  update `SPEC.md` and write the next milestone's issues, and decide whether to continue —
  e.g. stop the Lua track if it is clearly unviable after combination 5.

## Prerequisites on this Mac

Present: Xcode, Android SDK + NDK, `rustup` with the iOS and Android targets,
`cargo-ndk` and `cargo-llvm-cov`. The default `cargo` is a 2023 nightly, so the Rust crate pins its own toolchain. The newest Android platform installed is
SDK 36, so Android dependencies must accept `compileSdk` 36.
A standalone Kotlin toolchain is not needed (Gradle brings it).
Lua 5.4 is Homebrew's keg-only `lua@5.4` formula, which `make bootstrap` installs: Homebrew's `lua`
is 5.5.1, so nothing may rely on the default `lua` (`core-lua/README.md`).

## Open questions

Left open when the project closed:

- What would phones show? The owner chose an emulator and a simulator for the recorded run (#327), so its numbers are
  only good for comparing the cores within a platform.
- Should the live source mirror a real API from your apps? dummyjson served throughout, and no benchmark uses it.
- Would Swift export (experimental) do better than the ObjC bridge for KMP? It was never tried.
