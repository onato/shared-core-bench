# Android app

## Testing Compose under Robolectric

The app's screen tests (`app/src/test/kotlin/bench/android/`) run Compose on Robolectric. Each
of these traps cost a session several runs:

- **A Compose test class whose tests change what a flow loads (the search text, a filter)
  chains `DrainMainLooper` outside its compose rule:**
  `RuleChain.outerRule(DrainMainLooper()).around(compose)`, as `ProductListTest` does.
  `ProductDetailTest` doesn't need it yet; add it with the first such test there. Compose's
  main dispatcher is shared by the whole JVM. If Robolectric drops a post it queued while a test
  tore down, every later test stalls on "Loading" and times out, including tests in other
  classes. Only a rule outside the compose rule runs late enough to fix that. `waitForIdle`,
  advancing the clock, or idling the looper inside the test don't help (#155).
- **Material3 `ListItem` merges its children's semantics.** Finding a text in a cell returns the
  merged node, which holds several texts, so `.single()` or a style check on the node fails. Pass
  `useUnmergedTree = true` to reach the `Text` itself, as `ProductListTest`'s `decorationsOf` does
  (#149).
- **The app's Kover gate counts branches (95%), and Compose generates them.** Splitting a
  screen into its own `@Composable` adds skip and lambda-capture branches that tests never reach.
  #151 measured them taking the app from 100% to 86%. A whole screen takes
  `@NonSkippableComposable`, as `App` and `ProductDetailScreen` do. Smaller pieces stay inline in
  their screen.
- **A lambda or bound reference written in a composable adds a branch only a changed capture
  reaches.** `{ state.value = it }` or `holder::clear` passed to a control is remembered against
  what it captures, and tests never recompose with a new capture. Pass a function-typed property
  of a remembered holder, a top-level `::function`, or `MutableState`'s `component2()` instead, as
  `Filters.kt` does (#112).
- **An exhaustive `when` over a sealed result in a composable leaves an uncovered line.** Kotlin
  adds a `NoWhenBranchMatchedException` throw that no test reaches, and Kover doesn't filter it
  under the Compose compiler. Make the last branch `else`, as `LoadedProductDetail` does (#243).
- **App tests run the app's background work on `Dispatchers.Main`, then call `waitForIdle()`
  and assert.** Pass it as the `background` parameter of `App`, `productPages` or `BenchApp`.
  Under Robolectric that is the main looper, which `waitForIdle()` drains, so the load is done
  when it returns. `NoPollingInAppTestsTest` fails on any `waitUntil` in `app/src/test`
  (#257, #299).
- **Getting such a test red on `Dispatchers.IO` takes a slow fake.** The fakes answer so fast
  that the load usually beats the assertion even on IO: `StartupReportTest` passed 4 of 4 runs
  and `ProductListTest` failed 1 of 23, which review rejected as a flaky red. For the red run,
  add a temporary `Thread.sleep` to `FakeSharedCore.page` (200 ms was enough under
  `createComposeRule()`), don't commit it, and say so in the PR. `createAndroidComposeRule`'s
  `waitForIdle()` waits out most IO work too: with 2 s per page `ProductDetailTest` still passed
  and `SettingsTest` failed one test of three. When a test can't go red, say why in the PR, with
  the measurement (#300, #302).
- **Assert on text only the new screen shows.** The detail screen repeats the product's title,
  so a test that taps a product and waits for its title passes before navigation exists (#151).

## Build and test traps outside Compose

- **No `BundledSQLiteDriver` under Robolectric.** Its native library loads once per JVM. Once
  another Robolectric class has loaded it, the next one fails with `UnsatisfiedLinkError: …
  already loaded in another classloader`. A custom runner can pass when its class runs alone and
  still fail in the full suite. Make the code take a database path and a `DriverFactory`, as
  `AndroidCores` does, and test it with a plain JUnit class (`AndroidCoresTest`, on `JvmDrivers`)
  (#215).
- **A `private companion object` holding a non-`const` `val` leaves Kover one uncovered
  instruction.** `PortCores` kept `listOf(…)` in one and its module fell to 99.8%; a file-level
  `private val` fixed it (#248). A `const val` there is fine, as `EmbeddedCores` shows. Like the
  exhaustive `when` above, it is code the compiler generates and no test can reach.
- **The app can't call the core's `inline` functions.** `core-kmp` builds for JVM 21 and `app`
  builds for JVM 11, so `:app:compileDebugKotlin` fails with `Cannot inline bytecode built with
  JVM target 21`. Use a non-inline function in the app (#221).
- **Some code sits at a detekt size limit.** `config/detekt/detekt.yml` keeps detekt's default
  thresholds, in both `android/` and `core-kmp/`. Check the code an issue touches against these
  before writing it:

  | Rule | Fails at | At or near it |
  |---|---|---|
  | `TooManyFunctions` | 11 functions in a class or object | `Core`, `SqliteStoragePort` (#221), `ContractRunner` (#571) |
  | `ReturnCount` | 3 returns in a function | `ProductPagingSource.load`, suppressed with its reason (#249) |
  | `LongMethod` | 61 lines | `App`, 58 after #250 moved the detail branch out |
  | `CyclomaticComplexMethod` | complexity 15 | `App` (#250) |

  Plan where new code goes (a file-level function, a small helper type or composable) before
  adding it. Don't reshape code already on `main` to fit; that is a `Structural:` PR first.
  #249 folded `main`'s code into a `when` to fit `ReturnCount`, and review failed it.

## Device runs

Issues point here for what a device run needs; they don't carry their own copy.

- **Functional runs (`make test-android-device`, any core) take no load-average check.** They check
  behaviour, not speed: an emulator from `simpool` and adb answering (`scripts/device_check.py`) are
  enough. The emulator alone takes the host's 1-minute load from about 4 to 19, and a Gradle build
  keeps it at 12–19 (#437, #529), so their waits are sized to pass on a busy host:
  `ProductListDeviceTest` gives the first product 90 s, since a launch under load took 35–48 s.
- **Bench runs (`make bench`) need a quiet host: a 1-minute load average under 8.** A cold build
  is what sinks the host: it took the load from 6 to 12–13 and failed a workload (#541), and from
  7 to 45 (#561). So build first, `android/gradlew --project-dir android :benchmark:assembleReleaseAndroidTest`
  (plus `:macrobenchmark:assembleBenchmark` for `SUITE=app`), which also cross-compiles the Rust
  core. Then read the load once the emulator has booted and settled
  (`adb -s <serial> shell getprop sys.boot_completed` prints `1`, then wait a minute) and the
  build has finished. Over 8, stop with NEEDS_HUMAN rather than retry. Record the load averages (`sysctl -n vm.loadavg`) with the results in the PR. Per the
  ruling on #327, the bench matrix runs once, after every OS × core build.
- **One rerun is allowed when a benchmark fails because `IsolationActivity` didn't launch within
  45 s.** Name the failed attempt in the PR. A second such failure stops the session with
  NEEDS_HUMAN.
- **Smoke runs of a benchmark take no load-average check.** They show that its rows appear, not how
  fast the core is. Record the load average in the PR with the rows, and call the run a smoke run.
  Timings from it never go into a verdict.

## UI tests on a chosen core

`ProductListDeviceTest` launches the app with a `core` intent extra (`kmp`, `rust` or `lua`) beside
`fixtureRecords` and `fixtureSeed`. The app opens that core with the storage variant Settings holds,
and leaves Settings as it was; an unknown or missing extra keeps the stored core. The extra comes
from the instrumentation argument `core`, `kmp` by default, which `make test-android-device CORE=rust`
passes as `-Pandroid.testInstrumentationRunnerArguments.core=rust`.
The Macrobenchmarks (`StartupBenchmark`, `ScrollBenchmark`) read the same `core` argument through
`fixtureIntent`, with no default: without it the app opens the core Settings hold, so pass it.

Android 15+ draws apps edge to edge, and Robolectric doesn't: a control under the status bar passes
every Robolectric test while UiAutomator can't find it. The app has no action bar
(`Theme.Material.Light.NoActionBar`) and pads its root with `safeDrawingPadding()`; keep both.

### Looking at the app after a device run

- **The connected run uninstalls the app.** `connectedDebugAndroidTest` and
  `connectedBenchmarkAndroidTest` remove the APK when they finish. Reinstall it before looking at
  the screen: `./gradlew :app:installDebug` or `:app:installBenchmark` from `android/` (#529, #530).
- **`/proc/<pid>/maps` can't tell the cores apart.** The app loads its native libraries straight
  from `base.apk`, with no extracted `.so`, so a KMP launch and a Rust launch map the same files.
  Read the Settings screen instead:

  ```bash
  adb shell am start -W -n bench.android/.MainActivity --ei fixtureRecords 20 --es core rust
  # tap Settings, then:
  adb shell uiautomator dump /sdcard/ui.xml && adb shell cat /sdcard/ui.xml | grep -o 'text="Core: [^"]*"'
  ```

  It reads `Core: Rust (UniFFI)` with `--es core rust` and `Core: KMP` without it (#530).
- **The device check refuses a device that can't finish the run**, within the same 5 s as adb's
  answer (`scripts/device_check.py`). A new `simpool --create` emulator has come up two ways that
  read as a core's failure:
  - Shared storage not mounted (`ls /sdcard/Android` fails with `Transport endpoint is not
    connected` or `Permission denied`). `androidx.benchmark` then fails with `Unable to select a
    directory for writing files`, or the install fails and Gradle still ends `BUILD SUCCESSFUL`
    with no test run (#769, #773). The listing has failed about 30 s after boot and worked a few
    minutes later, so wait first, then `adb -s <serial> reboot`.
  - "Isn't responding" dialogs covering the app, so UiAutomator reports `no product rendered within
    30000 ms` (#774). On an `emulator-` serial the check fails unless `hide_error_dialogs` is `1`.
    The check only reads the setting, and a physical device skips it.
- **Run `make android-ready ANDROID_SERIAL=<serial>` right after `simpool acquire`.** It waits up
  to 10 minutes for the boot and the storage (a `--create` lease can come back before either),
  then on an emulator puts `hide_error_dialogs`, reboots once, puts it again if the reboot lost it,
  and runs the check. Doing this by hand cost #808, #810 and #812 25–40 minutes each.
- **`scripts/device_check.py` takes `--serial <serial>`**, not a positional serial. A wrong call
  prints a usage error, and a Gradle run chained after it with `;` starts without the check (#530).

## Running the benchmarks

`make bench PLATFORM=android SUITE=core ANDROID_SERIAL=<serial>` builds the release benchmark APK, runs the
microbenchmarks on the leased device and prints one table row per workload and N. On an emulator
it took about 13 minutes (#202), most of it in the two 10 000-row paging benchmarks.

- **adb must answer first.** `make bench` and `make test-android-device` run
  `adb -s <serial> shell getprop ro.product.model` before Gradle and stop at once when it fails or
  takes over 5 seconds (`scripts/device_check.py`). When adb itself is wedged, Gradle fails with
  `TimeoutException getting properties for device` on every emulator, so the run never starts
  (#122). Restart the adb server or lease another emulator rather than retrying the bench.
- **`Could not launch intent … androidx.benchmark.IsolationActivity … within 45000 milliseconds` isn't
  the core's failure.** androidx.benchmark launches that activity before the test's own code runs.
  It has failed one test of a run on a busy host, soon after the emulator booted, and in the first
  benchmark after an install (#541, #773, #774). Each time the run's other tests passed, and so did
  the next run. The failed test can still print its row, so a full table doesn't mean the run passed.
- `CORE` picks the core (`kmp`, `rust` or `lua`); `all`, the default, runs the three in that order into one
  results table.
- `STORAGE` picks the storage variants (`all`, the default, runs every one). Each variant is its
  own instrumentation run, passing `storage=<variant>` to the benchmarks; `batched` and `chatty`
  run only `IngestBenchmark` and `CatalogueBenchmark`, on the app's `SqliteStoragePort`. All runs
  land in one results file, and the table adds each delegated row's overhead over embedded.
- **Peak memory gets a second instrumentation run per variant** (not with `SUITE=boundary`):
  `PeakMemoryBenchmark` alone, so no other benchmark's heap counts in its process's `VmHWM`. An app
  can't reset its own peak (`/proc/self/clear_refs` is `EACCES` on API 36, #780), so the page it
  ingests is never generated in that process. Instead `IngestPageFile` writes it in the run before,
  which passes `leaveApksInstalledAfterRun` so the file survives the reinstall. A memory run
  failing with `FileNotFoundException` on `ingest10000Products.json` means that run didn't write
  the page. Its rows carry `peak_bytes`, not `median_ns`, and print as a second table in MB.
- Results land in `report/results/<timestamp>/results.json`, which is gitignored; paste the
  printed table into the PR.

## The Rust core: the `:rust` module

`android/rust` compiles the UniFFI Kotlin bindings for `core-rust` (package `bench.rust`) and
packages its native library. Three tasks do it, each running cargo from `core-rust/` so the pinned
toolchain applies:

- `cargoBuildHost` runs `cargo build`, leaving the host library and `uniffi-bindgen` in
  `core-rust/target/debug`.
- `uniffiBindings` runs `uniffi-bindgen generate --library` on that host library into
  `rust/build/generated/uniffi`, the module's generated Kotlin source. detekt reads only `src` and
  ktlint skips generated sources, so neither checks the bindings. The app's Kover leaves them out
  through `app/coverage-exclusions`.
- `cargoNdk` runs `cargo ndk -t arm64-v8a -t x86_64` into the module's generated `jniLibs`. Only
  the tasks that package native libraries (`assembleDebug`, the benchmark and UI test APKs) depend
  on it, so `make test`, `make lint` and `make coverage` need no NDK or Android Rust targets. It
  needs both, from `make bootstrap`; cargo-ndk takes `ANDROID_NDK_HOME`, or else the newest NDK
  under `$ANDROID_HOME/ndk`.

Devices load the library through JNA's `@aar`, which carries `libjnidispatch.so` for each ABI.
Unit tests use the plain JNA jar instead, with `jna.library.path` set to `core-rust/target/debug`,
so a JVM test opens the host build of the same core (`RustCoreTest`). The app's unit tests set
the same two up in `app/build.gradle.kts`: neither reaches `:app` through its dependency on `:rust`.

AGP packages `libshared_core.so` unstripped ("Unable to strip"): the app declares no
`ndkVersion`, which would make every build need the NDK. cargo builds it `--release`.

## The Lua core: the `:lua` module

`android/lua` (package `bench.lua`) loads the C bridge of `core-lua` through JNI. The C side is
`core-lua/bridge/jni/`, apart from `bridge/*.c`, which the iOS build and the bridge's host tests
compile. Two tasks build it with `core-lua/vendor` and `bridge/scb.c` into `shared_core_lua`:

- `hostLuaBridge` runs `clang` for JVM tests, which find the library through `java.library.path`
  (`LuaCoreTest`). `jni.h` comes from the JDK running Gradle. Android Studio's JDK ships none, so
  under it the task takes the one `/usr/libexec/java_home` names.
- `ndkLuaBridge` runs the NDK's clang for `arm64-v8a` and `x86_64` into the module's generated
  `jniLibs`. Only the tasks that package native libraries depend on it, so `make test`, `make lint`
  and `make coverage` need no NDK. It takes `ANDROID_NDK_HOME`, or else the newest NDK under
  `$ANDROID_HOME/ndk`.

Both are up to date until one of those sources changes: SQLite takes most of the build.
`LUA_BRIDGE_WARNING_FLAGS` in `gates.mk` covers the JNI C alone. Everything is compiled with
`-fvisibility=hidden`, so only the `JNIEXPORT` functions are exported and neither Lua's nor
SQLite's symbols meet another library's. AGP packages the library unstripped, as it does `:rust`'s.

`LuaCore.open` takes the directory of the core's Lua files and a database path. JVM tests pass `core-lua/src`
itself (the `lua.core` system property). The app packages that folder as assets, which Lua can't read, so
`LuaSources` copies them to `codeCacheDir` on the first start after an install or upgrade. Android empties that
folder on `adb install -r` too, so a reinstalled build runs its own Lua files (#720). `LuaSourcesTest` runs
on Robolectric with `LuaBridge` left out of its sandbox: the JVM loads the library for one class loader only, and
`LuaCoreTest` loads it in the same JVM.

`JNI_OnLoad` in `bridge/jni/lua_bridge.c` looks up every class, method and static field in `lua_bridge.h`'s tables
once. Its `FindClass` uses the loader of `LuaBridge`, which calls `loadLibrary`, so the `bench.lua` and `bench.core`
types resolve there, and a misspelt name fails every test that loads the library.

`LuaCore.openOnPort` runs the core on a Kotlin `bench.core.StoragePort`, through `bridge/jni/storage_port.c`. That
file finds `LuaBlock`, `StoragePort`, `Stored`, `StorageError` and the `bench.core` types a port takes and returns
(`ProductDetail`, `ProductSummary`, `CoreStats`, `Query`, `Sort`) by name and signature, so a change to one of them
compiles and then fails in `LuaStoragePortTest` or `LuaSharedCoreContractTest`. A port that throws is `StorageFailed`.

`DecodeBenchmark` with `core=lua` times lua-cjson and then dkjson, in rows ending in `Dkjson`. `shared_core.workloads`
requires dkjson, which the app's core never loads, so only `:benchmark`'s test APK packages `core-lua/vendor/dkjson`
as assets. The benchmark copies `dkjson.lua` out, and `LuaWorkloads.open` adds its directory to that state's
`package.path`. On the other cores the `Dkjson` tests are skipped.

The app's unit tests open the same host library through `LuaSharedCore`: `app/build.gradle.kts` sets its
`java.library.path` and `lua.core` too, since neither reaches `:app` through its dependency on `:lua`.
A crash in the bridge kills the whole test worker, so Gradle reports `non-zero exit value 134` and no failed
test; the Lua panic or `SIGSEGV` is in the output above it.

`make coverage-android` fails below `LUA_JNI_COVERAGE_FLAGS` (`gates.mk`) for the JNI C. Only that C
is instrumented, in the host library alone, so llvm-cov reports neither `scb.c`, which has its own
gate, nor the vendored C. Each `:lua` and `:benchmark` test worker writes a profile on exit to its module's
`build/jniProfiles/<test task>/<pid>.profraw`, and the target merges them all: only `:benchmark`'s
`LuaBoundaryWorkloadTest` and `LuaDecodeWorkloadTest` run `boundary.c` and `workloads.c` in `bridge/jni/`. The
folder is an output of the test task, so a cached run restores its profiles.
