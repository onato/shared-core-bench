# iOS app

`SharedCoreBench` is a SwiftUI app. Its Xcode project is generated from `project.yml` by
XcodeGen and is not checked in; `make test-ios` regenerates it each run. To open it in Xcode:

```bash
make bootstrap                  # XcodeGen, SwiftLint, ViewInspector
make ios-framework rust-xcframework lua-xcframework
cd ios && xcodegen generate && open SharedCoreBench.xcodeproj
```

Tests run on a simulator leased from the pool, never one picked by name or because it is booted
(`CLAUDE.md` → Devices). When `simpool` isn't on PATH, run it as
`~/.claude/skills/sim-pool/scripts/simpool`:

```bash
SIM_UDID=$(simpool acquire)
make test-ios SIM_UDID=$SIM_UDID
simpool release $SIM_UDID
```

A red step may run one suite or one test (`CLAUDE.md` → TDD and Tidy First):

```bash
make test-ios SIM_UDID=$SIM_UDID ONLY=SharedCoreBenchTests/SettingsTests
```

`ONLY=<Target>/<Suite>/<test>()` narrows it to one test. Such a run can skip building the app target and so miss
a compile error there (#370, #401; Testing traps, below), so every green step is the whole `make test-ios`.

The app links core-kmp as `SharedCore.xcframework`, which `make test-ios` builds first through
`make ios-framework` (`CONFIG=Release` for benchmarks). SKIE shapes its Swift API: sealed results
switch with `onEnum(of:)`, and a Kotlin property named `description` reads as `description_`, since
`description` is `NSObject`'s. The app's own `SharedCore` protocol and result types shadow the KMP
module's names, so the files that import it, such as `KmpSharedCore.swift` and `SqliteStoragePort.swift`,
write KMP types with a module selector: `SharedCore::Query`.

The Rust core arrives as the `SharedCoreRust` framework target: `make rust-xcframework`, which the same make
targets run, leaves `core-rust/target/SharedCoreRust.xcframework` (the static library and UniFFI's C header) and
the generated bindings in `ios/SharedCoreRust/shared_core.swift`, which is gitignored and skipped by SwiftLint.
The bindings sit in a target of their own because the coverage gate reads only the app's, so generated code needs
no exclusion. XcodeGen fails on a missing `SharedCoreRust` folder, so run `make rust-xcframework` before
`xcodegen generate` by hand. The target keeps the library's `sqlite3_*` symbols unexported: exported, they
replace the OS's SQLite under every `import SQLite3` in the app, which
`linkingTheRustCoreLeavesSwiftOnTheOperatingSystemsSQLite` guards. Its types share names with the app's
(`Query`, `PageResult`); `RustBindingsTests` uses them bare only because it doesn't import the app.

The Lua core arrives as the `SharedCoreLua` framework target: `make lua-xcframework`, which the same make targets
run, compiles the vendored Lua, lua-cjson, lsqlite3 with its SQLite, and the C bridge into
`core-lua/build/SharedCoreLua.xcframework`, for the device and the Apple-silicon simulator. The target links it
whole (`-all_load`: its one Swift file calls none of it), copies `core-lua/src` in as the folder `src`
with the vendored `dkjson.lua` beside it, and re-exports the C module `SharedCoreLuaBridge` (`lua.h`, `lauxlib.h`,
`scb.h`), so `import SharedCoreLua` is enough to call `scb_open(LuaCore.directory.path())`. Swift sees C functions
only: Lua's function-like macros (`lua_pcall`, `lua_tostring`) are written as what they expand to (`lua_pcallk`,
`lua_tolstring`). The module map sits in `Headers/SharedCoreLuaBridge/`, not at the top as `SharedCoreRust`'s does:
Xcode copies every XCFramework's headers into one `include` folder, where two top-level `module.modulemap` files
collide. Its `sqlite3_*` symbols stay unexported for the reason above, guarded by
`linkingTheLuaCoreLeavesSwiftOnTheOperatingSystemsSQLite`. `shared_core.workloads` requires dkjson when it loads, and
`scb_open` looks only in `src`, so `LuaDecodeWorkload` adds `LuaCore.dkjsonDirectory` to its own state's
`package.path`. The coverage gate reads only the app's target, so nothing in `SharedCoreLua` is measured.
`LuaCore.swift` is there only because a bundle is found from a class inside it, and the tests that open a Lua core run
it. Swift that wraps the Lua core goes in the app target (`SharedCoreBench/Core/`), where the gate reads it, never
beside `LuaCore.swift`.

`LuaSharedCore` is that Swift: one Lua state per core, with the core at stack index 1 and each call's result read at
index 2 before `lua_settop(state, 1)` drops it. It calls with `lua_callk`, unprotected, so an error raised past the
core aborts in Lua's panic handler, which prints the message to stderr; a test that hits one reports "crashed with
signal abrt". The core's results are tables: a failure has an `error` field, read before any other.

On the delegated variants, `LuaStoragePort` hands the Lua core's port calls to the same `SqliteStoragePort` KMP uses.
The core takes its port as a table of functions, and the only functions Swift can give Lua are C function pointers,
which capture nothing. So each is registered with `lua_pushcclosure` and one upvalue, a light userdata pointing at the
`LuaStoragePort`:

- The function finds its port with `lua_touserdata` at `lua_upvalueindex(1)`. Swift imports neither that macro nor
  `LUA_REGISTRYINDEX`, so the index is written out from `LUAI_MAXSTACK`.
- A light userdata retains nothing: `LuaSharedCore` holds the port for as long as its state.
- Lua raises with `longjmp`, which must not skip a Swift frame. The functions never raise: a failed `StorageResult`
  goes back as `nil` and its message, which the core turns into `storage-failed`. A transaction's block, the one call
  from Swift back into Lua, runs under `lua_pcallk`.

`SqliteStoragePort` is the app's own storage for the KMP core (`KmpSharedCore.create(swiftPortAt:calls:)`):
core-kmp's `Product.sq` copied onto the SQLite3 C API, all but the page query (`core-kmp/README.md` → Ports of
this SQL), linking the OS's SQLite as the KMP native driver does.

Launched with `-fixtureRecords N` (and optionally `-fixtureSeed S`), the app's fetcher serves `N` generated
products instead of calling dummyjson: `FixtureFetcher`, on a Swift port of Android's `ProductFixtures` pinned
to the golden pages in `contract/fixtures/` (`contract/README.md` → Fixture pages). Its clock, `FixtureClock`, reads a second later
each time, so the list's "Updated" time changes on every load however fast it is, and a UI test can see a refresh.

Launched with `-core rust` or `-core lua`, the app opens that core instead of KMP, as choosing it in Settings does.
Each core keeps its own database in the app's documents, `products.db` for KMP, `rust-products.db` for Rust and
`lua-products.db` for Lua, so a switch never opens another core's schema. A core that can't open its database,
embedded or delegated, shows "Couldn't open <core> <storage>" in Settings and in place of the list. On the delegated
variants, `RustStoragePort` hands the Rust core's UniFFI `StoragePort` calls to the same `SqliteStoragePort` KMP uses.
That port runs a transaction as one block, so the writes between the Rust core's `begin` and `commit` wait in
`RustStoragePort` and run inside the block at `commit`.

`make test-ios-ui SIM_UDID=…` runs the XCUITests in `SharedCoreBenchUITests` in fixture mode, outside
`make test` like Android's `test-android-device`. It uninstalls the app first, so no database from an earlier
launch shows before the fixture pages. `CORE=rust` or `CORE=lua` runs them on that core (`kmp` by default): the target
passes it as `TEST_RUNNER_CORE`, and the tests launch the app with `-core` on it. `make test-ios` builds that scheme for
testing without running it, so a UI test that stops compiling fails `make test`.

Benchmarks live in the `BenchTests` target and scheme, which test Release against the Release framework
(`project.yml` picks `XCFrameworks/$(CONFIGURATION:lower)`), so `make test` never runs them. Each prints one
`BENCH {json}` line per measurement, which `scripts/bench_collect.py --platform ios <log>` turns into rows.
`make bench PLATFORM=ios SIM_UDID=…` (or `IOS_DEVICE=<udid>`) builds the Release framework, runs the scheme into
`ios/build/bench.log` (xcodebuild shows the lines only without `-quiet`), collects it and prints the table;
`PLATFORM=all` adds the Android run to the same results file. Each `STORAGE` variant is its own run, named to
the tests as `TEST_RUNNER_BENCH_STORAGE` (`BENCH_STORAGE` inside them); batched and chatty run only
`IngestBenchmark` and `CatalogueBenchmark`, and the table gives their overhead over embedded.
The core workloads are `DecodeBenchmark`, `IngestBenchmark` and `CatalogueBenchmark` (benchmarks 6–9), Android's
set: decode calls the KMP `Workloads` object through `Core/KmpDecodeWorkload.swift`, the Rust core's `decode`
through `Core/RustDecodeWorkload.swift` or the Lua core's `workloads` through `Core/LuaDecodeWorkload.swift`, which
times lua-cjson and then dkjson, whose rows end in `Dkjson`. The others go through `SharedCore` on workloads in
`SharedCoreBench/Bench/`, whose counts on a tiny input `SharedCoreBenchTests` checks.
`BoundaryBenchmark` (benchmarks 1–5) calls the KMP `Boundary` object through `Core/KmpBoundaryWorkload.swift`, the
Rust probes through `Core/RustBoundaryWorkload.swift` or the Lua ones through `Core/LuaBoundaryWorkload.swift`; the
scheme runs it alongside the core workloads, and `-only-testing:BenchTests/BoundaryBenchmark` runs it alone. Boundary,
decode, ingest and catalogue run on the core named by `TEST_RUNNER_BENCH_CORE` (`kmp`, `rust` or `lua`, `BENCH_CORE`
inside the tests; `kmp` when unset), and an unknown name fails the run. Ingest and catalogue open the core on the
`BENCH_STORAGE` variant through `BenchRun.open`, so Rust runs embedded or on `RustStoragePort`, and Lua embedded or on
`LuaStoragePort`.

Peak memory during the 10 000-product ingest is `PeakMemoryBenchmark`, which each variant runs a second time,
alone (`-only-testing:BenchTests/PeakMemoryBenchmark`; not with `SUITE=boundary`). It reads `task_info`'s
`ledger_phys_footprint_peak`, the physical footprint's peak over the process's life, since nothing public resets it.
`XCTMemoryMetric` does reset it per `measure` iteration (#781), but `measure` runs a warm-up first, so the iteration
it reports is the process's second ingest, with the first one's garbage still in the heap. A page made before the
ingest peaks near 50 MB, so the test fails if the ingest doesn't raise the peak. Its `BENCH` line carries
`peak_bytes`, which is the same row shape as Android's. A physical footprint isn't Android's resident `VmHWM`, so
compare cores within one platform and never one platform against the other.

The app-level benchmarks (10–11, `SUITE=app`) are XCUITests in the `BenchUITests` target and scheme, also Release:
`StartupBenchmark` times cold starts with `XCTApplicationLaunchMetric` and the app's `firstPage` signpost interval
(subsystem `bench.ios.SharedCoreBench`, category `launch`), which runs from app start until the list shows its first
page; `ScrollBenchmark` swipes through 1 000 fixture products under `scrollDecelerationMetric`. Test names match
Android's Macrobenchmark. Both launch the app with `-core` on `TEST_RUNNER_BENCH_CORE` (`AppBenchLaunch`), which has no
default: a run without it, or with a name no core has, fails saying so rather than measure another core. `-emptyCache YES` opens the core on an empty database, as `pm clear` does on Android. XCTest
prints a `measured [<metric>, <unit>] … values: […]` line per metric; `bench_collect.py --platform ios` turns those in
`s` or `ms` into `<workload> <metric>` rows, labelled by the `BENCH-CONTEXT` line the target prints first. A simulator
reports scroll duration only; hitches need a device. `make bench PLATFORM=ios SUITE=app` runs the scheme once, as
`embedded`, and `PLATFORM=all SUITE=app` prints its rows beside Android's Macrobenchmark rows. `make test-ios` builds
both benchmark schemes for testing, so a change that breaks either fails `make test`.

On a simulator the `SUITE=app` run took about 29 minutes (#398), 27 of them in `ScrollBenchmark`: each of its
iterations swipes through all 1 000 products and takes about 4.5 minutes. That is past the Bash tool's default
10-minute limit, which kills the run partway, so start it in the background with `timeout: 2400000` (40 minutes).

`make lint-ios` runs SwiftLint with warnings as errors. `make coverage-ios SIM_UDID=…` runs the same
tests with coverage and fails below 100% lines for the app target, naming each file under the gate;
`coverage-exclusions` lists the files it leaves out.

## Testing traps

`TODO()` in Swift is `fatalError("TODO")`. A test that hits one crashes the test host, and the rest of the run goes
with it: tests that were already green show as crashed beside it. That crash is not an accepted red run. The test
should have had its own, the compile error from before the method existed (`CLAUDE.md` → TDD). Under the failures,
the make target prints the Swift lines of each crash from macOS's crash reports, so the `TODO` it hit is named
there (`scripts/xcresult_failures.py`).

The contract suite, run for the outer loop's red, reports a single "Exceeded max restart count" crash when it hits
a `fatalError` stub, instead of a count of failing cases (#589, #594). A stub in a method that `throws` can throw a
placeholder error instead (`struct Unimplemented: Error {}`), which keeps the run alive and gives a per-case count:
#596's `RustStoragePort` methods did, and each port variant failed 42 of 46 cases.

ViewInspector, which the view tests drive screens with:

- It can drive `navigationDestination(isPresented:)` but not `navigationDestination(for:)` or
  `(item:)`, so a screen that opens another binds a `Bool` (`ProductListView`).
- It can't see `@State` on a view that isn't hosted. Keep state a test has to change, such as which
  screen shows, in a model the view observes.
- `attributes().isStrikethrough()` throws on a `Text` without the modifier rather than returning
  `false`. When filtering mixed texts, wrap it: `(try? $0.attributes().isStrikethrough()) == true`.
- `callTask(id:)` matches on the id's exact type: pass an `Int` for `.task(id: products.count)`.

Swift Testing, SwiftLint and the coverage gate:

- A `??` default is an autoclosure, and xccov counts it as code of its own. Written before a test takes the `nil`
  path, it is a missed line under the 100% gate, so `query.text ?? ""` waits for that test like any other arm
  (`RustStoragePort`'s `kmpQuery`, #596).
- A trailing closure inside `#require(…)`, as in `try #require(CatalogueWorkload(…) { … })`, stops the compiler
  with "failed to produce diagnostic for expression". Bind the value first, then `#require` it (#601).
- SwiftLint's `large_tuple` rules out tuples of more than two members as `@Test(arguments:)`. Use a small struct,
  as `RustSharedCoreTests`' `IngestCall` is (#588).
- `BenchUITests` is a UI-testing bundle: it can't link the app's types, and only `make bench` runs it. Logic it
  needs, such as an argument builder, goes in a file under `SharedCoreBench/Bench/` that uses only Swift's standard
  library and that `project.yml` also lists in `BenchUITests`' sources. `SharedCoreBenchTests` then unit-tests it
  in `make test` (`AppBenchLaunch.swift`, #602).

SwiftUI already has a `Settings` scene, so the app's types avoid that name (`AppSettings`).

A fetch closure built from two method references, `fixtures?.fetch ?? URLSessionFetcher(…).fetch`, fails to
compile: the two differ in `@Sendable`. Return it from a function typed `(FetchRequest) async -> FetchResult`, as
`SharedCoreBenchApp.swift`'s `fetcher(_:)` does. The error shows only when the app target builds, which a run
limited to one test class may skip, so run the whole `make test-ios` after editing the entry point (#370, #401).

Async models:

- A `@MainActor` model is re-entrant across `await`. A second call can start while the first is
  suspended, so guard each async method that changes state against a call already in flight, and
  decide what happens when two kinds overlap, such as a refresh during `loadMore()`.
- To test a retry path, use a fake that fails once and then succeeds. With a fake that always
  fails, an unguarded retry loops forever instead of failing.
