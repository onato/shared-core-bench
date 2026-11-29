# iOS app

`SharedCoreBench` is a SwiftUI app. Its Xcode project is generated from `project.yml` by
XcodeGen and is not checked in; `make test-ios` regenerates it each run. To open it in Xcode:

```bash
make bootstrap                  # XcodeGen, SwiftLint, ViewInspector
cd ios && xcodegen generate && open SharedCoreBench.xcodeproj
```

Tests run on a simulator leased from the pool, never one picked by name or because it is booted
(`CLAUDE.md` → Devices):

```bash
SIM_UDID=$(simpool acquire)
make test-ios SIM_UDID=$SIM_UDID
simpool release $SIM_UDID
```

The app links core-kmp as `SharedCore.xcframework`, which `make test-ios` builds first through
`make ios-framework` (`CONFIG=Release` for benchmarks). SKIE shapes its Swift API: sealed results
switch with `onEnum(of:)`, and a Kotlin property named `description` reads as `description_`, since
`description` is `NSObject`'s. The app's own `SharedCore` protocol and result types shadow the KMP
module's names, so the two files that import it, `KmpSharedCore.swift` and `SqliteStoragePort.swift`,
write KMP types with a module selector: `SharedCore::Query`.

`SqliteStoragePort` is the app's own storage for the KMP core (`KmpSharedCore.create(swiftPortAt:calls:)`):
core-kmp's `Product.sq` copied statement for statement onto the SQLite3 C API, linking the OS's SQLite as
the KMP native driver does.

Launched with `-fixtureRecords N` (and optionally `-fixtureSeed S`), the app's fetcher serves `N` generated
products instead of calling dummyjson: `FixtureFetcher`, on a Swift port of Android's `ProductFixtures` pinned
to the golden pages in `contract/fixtures/` (`contract/README.md` → Fixture pages).

`make lint-ios` runs SwiftLint with warnings as errors. `make coverage-ios SIM_UDID=…` runs the same
tests with coverage and fails below 100% lines for the app target, naming each file under the gate;
`coverage-exclusions` lists the files it leaves out.
