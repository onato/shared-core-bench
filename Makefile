.PHONY: help bootstrap test lint coverage test-core test-scripts lint-scripts coverage-scripts \
	check-changed test-kmp lint-kmp coverage-kmp test-rust lint-rust coverage-rust lua-rocks test-lua test-lua-bridge lint-lua coverage-lua coverage-lua-bridge ios-framework rust-xcframework lua-xcframework test-ios test-ios-ui lint-ios coverage-ios test-android test-android-device android-ready lint-android coverage-android fmt bench bench-static bench-report sim-udid

# uv would warn about, then ignore, a VIRTUAL_ENV inherited from another checkout's shell.
unexport VIRTUAL_ENV

include gates.mk

GRADLE := core-kmp/gradlew --project-dir core-kmp --console=plain
ANDROID_GRADLE := android/gradlew --project-dir android --console=plain
ADB := adb
# A wedged emulator otherwise fails only after Gradle has built for minutes.
DEVICE_CHECK = uv run python scripts/device_check.py --serial $(ANDROID_SERIAL) --adb $(ADB)

# Linux CI has no Xcode; the iOS targets get a macOS CI job of their own (#272).
IS_MACOS := $(filter Darwin,$(shell uname -s))

help: ## List targets
	@grep -hE '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-18s %s\n", $$1, $$2}'

bootstrap: ## Install tools and configure the clone
	uv sync
	cd core-rust && rustup toolchain install
	cd core-rust && cargo install cargo-llvm-cov cargo-ndk --locked
	cd core-rust && rustup target add aarch64-linux-android x86_64-linux-android
	$(if $(IS_MACOS),brew install xcodegen swiftlint)
	$(if $(IS_MACOS),$(MAKE) rust-xcframework)
	$(if $(IS_MACOS),$(MAKE) lua-xcframework)
	$(if $(IS_MACOS),cd ios && xcodegen generate --quiet && xcodebuild -resolvePackageDependencies -quiet)
	$(if $(IS_MACOS),brew install lua@5.4 luarocks)
	$(MAKE) lua-rocks
	git config blame.ignoreRevsFile .git-blame-ignore-revs

# test-ios's guard would otherwise fire only after the other legs have run for minutes.
test: $(if $(IS_MACOS),sim-udid) test-scripts test-kmp test-rust test-lua test-android $(if $(IS_MACOS),test-ios) ## All tests except benchmarks; SIM_UDID on macOS

sim-udid:
	@test -n "$(SIM_UDID)" || { echo "test: set SIM_UDID to a simulator from \`simpool acquire\` (test-ios runs on macOS)" >&2; exit 1; }

lint: lint-scripts lint-kmp lint-rust lint-lua lint-android $(if $(IS_MACOS),lint-ios) ## All linters; warnings are errors

coverage: coverage-scripts coverage-kmp coverage-rust coverage-lua coverage-android $(if $(IS_MACOS),coverage-ios) ## Tests with coverage gates

# Everything the branch changes since it left main, committed or not. ci-ios reads
# the same map to skip the iOS build; ci still runs every other leg.
BASE_REF ?= origin/main
# Without a merge-base the diff would be empty and only the scripts leg would run.
MERGE_BASE = $(or $(shell git merge-base $(BASE_REF) HEAD 2>/dev/null),$(error \
	check-changed: no merge-base with $(BASE_REF); run `git fetch origin`))
# Expands on first use only, so targets that never read it don't run git and uv.
CHANGED_LEGS = $(eval CHANGED_LEGS := $(shell \
	uv run python scripts/changed_legs.py --base $(MERGE_BASE)))$(CHANGED_LEGS)
CHECKED_LEGS = $(filter-out $(if $(IS_MACOS),,ios),$(CHANGED_LEGS))

# Every linter first: a lint finding then shows in seconds, not after a simulator run.
CHECK_TARGETS = $(if $(filter ios,$(CHECKED_LEGS)),sim-udid) \
	$(addprefix lint-,$(CHECKED_LEGS)) \
	$(foreach leg,$(CHECKED_LEGS),test-$(leg) coverage-$(leg))

check-changed: ## test, lint and coverage for only the legs the branch's changes reach
	$(MAKE) $(strip $(CHECK_TARGETS))

fmt: ## Apply ktlint's, ruff's and cargo fmt's fixes; detekt's findings still need a hand
	$(GRADLE) ktlintFormat
	$(ANDROID_GRADLE) ktlintFormat
	uv run ruff format scripts
	cd core-rust && cargo fmt

test-core: ## One core's tests: CORE=kmp|rust|lua
	@test -n "$(CORE)" || { echo "test-core: set CORE=kmp|rust|lua" >&2; exit 1; }
	$(MAKE) test-$(CORE)

test-scripts:
	uv run pytest -q

lint-scripts:
	uv run ruff check scripts
	uv run ruff format --check scripts

coverage-scripts:
	uv run pytest -q --cov --cov-report=term-missing --cov-report=xml

test-kmp:
	$(GRADLE) jvmTest testAndroidHostTest :contract-runner:test

lint-kmp:
	$(GRADLE) ktlintCheck detekt

coverage-kmp:
	$(GRADLE) koverXmlReport koverVerify koverLog

# Cargo runs from inside the crate: rustup reads rust-toolchain.toml from the working directory, not the manifest's.
test-rust:
	cd core-rust && cargo test

lint-rust:
	cd core-rust && cargo clippy --all-targets -- $(CLIPPY_FLAGS)
	cd core-rust && cargo fmt --check

coverage-rust:
	cd core-rust && cargo llvm-cov --workspace --json --output-path target/llvm-cov.json
	cd core-rust && cargo llvm-cov report --workspace $(RUST_COVERAGE_FLAGS)

# luarocks defaults to the newest Lua it finds, and Homebrew's lua@5.4 is keg-only, so it is pointed at the keg.
# --deps-mode one: a rock in the system tree would otherwise satisfy a pin and be left out of lua_modules.
LUAROCKS = luarocks --lua-version 5.4 $(if $(IS_MACOS),--lua-dir "$$(brew --prefix lua@5.4)" )--tree lua_modules

# lua_modules is gitignored, so a fresh worktree has none, and a tree that predates a new pin lacks its rock.
LUA_ROCKS_STAMP := core-lua/lua_modules/.installed

# luarocks.org stops at 2.1.0.10, which decodes `3` and `3.0` alike; this release is only a tag upstream. It goes in
# first, so the rockspec's pin on it is already met.
LUA_CJSON_ROCKSPEC := https://raw.githubusercontent.com/openresty/lua-cjson/2.1.0.14/lua-cjson-2.1.0.14-1.rockspec

lua-rocks: $(LUA_ROCKS_STAMP) ## Install the rockspec's pinned rocks into core-lua/lua_modules

$(LUA_ROCKS_STAMP): core-lua/shared-core-dev-1.rockspec
	cd core-lua && $(LUAROCKS) install --deps-mode one $(LUA_CJSON_ROCKSPEC)
	cd core-lua && $(LUAROCKS) install --deps-mode one --only-deps shared-core-dev-1.rockspec
	touch $@

# lua_modules/bin's wrappers name the Lua 5.4 that lua-rocks installed them for.
test-lua: $(LUA_ROCKS_STAMP) test-lua-bridge
	cd core-lua && lua_modules/bin/busted

BRIDGE := core-lua/bridge
IN_BRIDGE_BUILD := cd $(BRIDGE)/build &&
BRIDGE_CC := clang $(LUA_BRIDGE_WARNING_FLAGS) -fprofile-instr-generate

VENDOR := core-lua/vendor
VENDOR_LIB := $(VENDOR)/build/libvendor.a
BRIDGE_INCLUDES := -I.. -I../../vendor/lua

# Lua, lua-cjson and lsqlite3 over its SQLite, as upstream wrote them: built without the bridge's warning flags
# and without coverage. LUA_USE_POSIX keeps Lua off tmpnam, which the linker warns about on Linux.
VENDOR_SOURCES := $(wildcard $(VENDOR)/*/*.c $(VENDOR)/*/*.h)

$(VENDOR_LIB): $(VENDOR_SOURCES)
	rm -rf $(VENDOR)/build && mkdir $(VENDOR)/build
	cd $(VENDOR)/build && clang -DLUA_USE_POSIX -I../lua -c ../*/*.c
	cd $(VENDOR)/build && ar rcs libvendor.a *.o

# Only the bridge's own sources carry coverage mapping, so llvm-cov measures them and not their tests.
# Fortify is off: on macOS its libc macros, such as snprintf's, each add a branch that no test can take.
# A stale object would link a source that has since been deleted, so the build starts empty.
# The tests' arguments: the rockspec, the core's directory, and the directory of cores that fail to load.
test-lua-bridge: $(VENDOR_LIB)
	rm -rf $(BRIDGE)/build && mkdir $(BRIDGE)/build
	$(IN_BRIDGE_BUILD) $(BRIDGE_CC) -fcoverage-mapping -D_FORTIFY_SOURCE=0 $(BRIDGE_INCLUDES) -c ../*.c
	$(IN_BRIDGE_BUILD) $(BRIDGE_CC) $(BRIDGE_INCLUDES) *.o ../tests/*.c ../../vendor/build/libvendor.a -lm -lpthread -ldl -o tests
	$(IN_BRIDGE_BUILD) LLVM_PROFILE_FILE=tests.profraw ./tests ../../shared-core-dev-1.rockspec ../../src ../tests/cores

lint-lua: $(LUA_ROCKS_STAMP)
	cd core-lua && lua_modules/bin/luacheck src $(LUACHECK_FLAGS)
	cd core-lua && lua_modules/bin/luacheck spec $(LUACHECK_SPEC_FLAGS)

# luacov adds to the stats an earlier run left, so a line only that run reached would still count.
coverage-lua: $(LUA_ROCKS_STAMP) coverage-lua-bridge
	cd core-lua && rm -f luacov.stats.out && lua_modules/bin/busted --coverage
	cd core-lua && lua_modules/bin/luacov
	uv run python scripts/coverage_lua.py core-lua/luacov.report.out $(LUA_COVERAGE_FLAGS)

# The profile's format is the compiler's own, so its tools come from the clang that built the tests.
LLVM_TOOL = $$(clang -print-prog-name=llvm-$(1))
BRIDGE_PROFILE := -instr-profile=tests.profdata

coverage-lua-bridge: test-lua-bridge
	$(IN_BRIDGE_BUILD) $(call LLVM_TOOL,profdata) merge tests.profraw -o tests.profdata
	$(IN_BRIDGE_BUILD) $(call LLVM_TOOL,cov) report tests $(BRIDGE_PROFILE)
	$(IN_BRIDGE_BUILD) $(call LLVM_TOOL,cov) export tests $(BRIDGE_PROFILE) -summary-only > coverage.json
	uv run python scripts/coverage_llvm.py $(BRIDGE)/build/coverage.json $(LUA_BRIDGE_COVERAGE_FLAGS)

# Only a device runs the benchmark's androidTest sources, uitest and macrobenchmark, so compiling them here is the only
# check that they still build.
test-android: ## Android app unit and Robolectric tests
	$(ANDROID_GRADLE) :app:testDebugUnitTest :benchmark:testReleaseUnitTest :fixtures:testDebugUnitTest :lua:testDebugUnitTest :rust:testDebugUnitTest :storage:testDebugUnitTest \
		:benchmark:compileReleaseAndroidTestKotlin :uitest:compileDebugKotlin :macrobenchmark:compileBenchmarkKotlin

# When the test APK can't be installed, Gradle still ends BUILD SUCCESSFUL, with no test run.
UITEST_REPORTS = android/uitest/build/outputs/androidTest-results
test-android-device: ## Instrumented UI tests in fixture mode on ANDROID_SERIAL, on CORE=kmp|rust|lua (default kmp; not part of make test)
	@test -n "$(ANDROID_SERIAL)" || { echo "test-android-device: set ANDROID_SERIAL to a simpool lease" >&2; exit 1; }
	@$(DEVICE_CHECK)
	rm -rf $(UITEST_REPORTS)
	ANDROID_SERIAL=$(ANDROID_SERIAL) $(ANDROID_GRADLE) :uitest:connectedDebugAndroidTest \
		$(if $(CORE),-Pandroid.testInstrumentationRunnerArguments.core=$(CORE))
	@grep -rqs '<testcase' $(UITEST_REPORTS) || { echo "test-android-device: no test ran on $(ANDROID_SERIAL)" >&2; exit 1; }

android-ready: ## Wait for ANDROID_SERIAL's boot and storage, hide error dialogs on an emulator, then check it
	@test -n "$(ANDROID_SERIAL)" || { echo "android-ready: set ANDROID_SERIAL to a simpool lease" >&2; exit 1; }
	$(DEVICE_CHECK) --prepare

ios-framework: ## Build core-kmp's SharedCore.xcframework (CONFIG=Debug|Release, default Debug)
	$(GRADLE) assembleSharedCore$(or $(CONFIG),Debug)XCFramework

RUST_IOS_TARGETS := aarch64-apple-ios aarch64-apple-ios-sim
RUST_IOS_LIBRARY = target/$(1)/release/libshared_core.a
RUST_SWIFT := target/uniffi-swift

# cc builds the bundled SQLite for the SDK's newest iOS unless told the app's deployment target (ios/project.yml),
# and ld then warns on every link. -create-xcframework takes a folder of headers per library, and Xcode finds the
# C module in it only under the name module.modulemap.
rust-xcframework: ## Build core-rust's SharedCoreRust.xcframework and its Swift bindings into ios/SharedCoreRust
	cd core-rust && IPHONEOS_DEPLOYMENT_TARGET=18.0 cargo build --release --lib $(addprefix --target ,$(RUST_IOS_TARGETS))
	cd core-rust && rm -rf $(RUST_SWIFT) target/SharedCoreRust.xcframework
	cd core-rust && cargo run --quiet --bin uniffi-bindgen -- generate --no-format --language swift \
		--library $(call RUST_IOS_LIBRARY,$(firstword $(RUST_IOS_TARGETS))) --out-dir $(RUST_SWIFT)/headers
	cd core-rust/$(RUST_SWIFT)/headers && mv shared_coreFFI.modulemap module.modulemap
	mkdir -p ios/SharedCoreRust
	mv core-rust/$(RUST_SWIFT)/headers/shared_core.swift ios/SharedCoreRust/
	cd core-rust && xcodebuild -create-xcframework -output target/SharedCoreRust.xcframework \
		$(foreach target,$(RUST_IOS_TARGETS),-library $(call RUST_IOS_LIBRARY,$(target)) -headers $(RUST_SWIFT)/headers)

LUA_IOS := core-lua/build
LUA_IOS_SDKS := iphoneos iphonesimulator
LUA_IOS_MODULE := headers/SharedCoreLuaBridge
lua_ios_triple = arm64-apple-ios18.0$(if $(filter iphonesimulator,$(1)),-simulator)

# LUA_USE_IOS keeps Lua off system(), which iOS doesn't have. HAVE_GETHOSTUUID=0 is what the amalgamation works out
# for iOS by itself, with a #warning on every build; given it, SQLite skips the probe.
define LUA_IOS_SLICE
	cd $(LUA_IOS)/$(1) && xcrun --sdk $(1) clang -target $(call lua_ios_triple,$(1)) -O2 -DLUA_USE_IOS \
		-DHAVE_GETHOSTUUID=0 -I../../vendor/lua -c ../../vendor/*/*.c ../../bridge/scb.c
	cd $(LUA_IOS)/$(1) && ar rcs libshared_core_lua.a *.o

endef

# The module map sits in a folder named for its module: Xcode copies every XCFramework's headers into one include
# folder, where a second top-level module.modulemap would collide with SharedCoreRust's.
lua-xcframework: ## Build core-lua's SharedCoreLua.xcframework: Lua, lua-cjson, lsqlite3, SQLite and the bridge
	rm -rf $(LUA_IOS) && mkdir -p $(LUA_IOS)/$(LUA_IOS_MODULE) $(addprefix $(LUA_IOS)/,$(LUA_IOS_SDKS))
	cp $(addprefix $(VENDOR)/lua/,lua.h luaconf.h lauxlib.h) $(BRIDGE)/scb.h $(BRIDGE)/module.modulemap $(LUA_IOS)/$(LUA_IOS_MODULE)
	$(foreach sdk,$(LUA_IOS_SDKS),$(call LUA_IOS_SLICE,$(sdk)))
	cd $(LUA_IOS) && xcodebuild -create-xcframework -output SharedCoreLua.xcframework \
		$(foreach sdk,$(LUA_IOS_SDKS),-library $(sdk)/libshared_core_lua.a -headers headers)

IOS_TESTS := ios/build/tests

# xcodebuild -quiet names a failing test but not why; the result bundle has the message.
ios_failures = xcrun xcresulttool get test-results summary --path $(1) 2>/dev/null \
	| uv run python scripts/xcresult_failures.py

# A crash in a parameterized test makes Xcode restart, skip the rest of its cases and still pass.
ios_missing_cases = xcrun xcresulttool get test-results tests --path $(1) \
	| uv run python scripts/xcresult_missing_cases.py contract/cases

# The SharedCoreBench scheme leaves the UI test and benchmark schemes out, so test-ios's builds of them are the
# only check that they compile; Debug links the framework ios-framework just built instead of a Release one.
test-ios: ## iOS app unit tests on SIM_UDID; ONLY=<Target>/<Suite>[/<test>] runs just that one
	@test -n "$(SIM_UDID)" || { echo "test-ios: set SIM_UDID to a simulator from \`simpool acquire\`" >&2; exit 1; }
	$(MAKE) ios-framework
	$(MAKE) rust-xcframework
	$(MAKE) lua-xcframework
	cd ios && xcodegen generate --quiet
	rm -rf $(IOS_TESTS).xcresult
	xcodebuild test -quiet -project ios/SharedCoreBench.xcodeproj -scheme SharedCoreBench \
		-destination id=$(SIM_UDID) -resultBundlePath $(IOS_TESTS).xcresult \
		$(if $(ONLY),'-only-testing:$(ONLY)') \
		|| { $(call ios_failures,$(IOS_TESTS).xcresult); exit 1; }
	$(call ios_missing_cases,$(IOS_TESTS).xcresult)
	xcodebuild build-for-testing -quiet -project ios/SharedCoreBench.xcodeproj -scheme BenchTests \
		-configuration Debug -destination id=$(SIM_UDID)
	xcodebuild build-for-testing -quiet -project ios/SharedCoreBench.xcodeproj -scheme SharedCoreBenchUITests \
		-configuration Debug -destination id=$(SIM_UDID)
	xcodebuild build-for-testing -quiet -project ios/SharedCoreBench.xcodeproj -scheme BenchUITests \
		-configuration Debug -destination id=$(SIM_UDID)

IOS_UI_TESTS := ios/build/ui-tests

# The app keeps its database across launches, so rows from an earlier run would show before the fixture pages.
test-ios-ui: ## XCUITests in fixture mode on SIM_UDID, on CORE=kmp|rust|lua (default kmp; not part of make test)
	@test -n "$(SIM_UDID)" || { echo "test-ios-ui: set SIM_UDID to a simulator from \`simpool acquire\`" >&2; exit 1; }
	$(MAKE) ios-framework
	$(MAKE) rust-xcframework
	$(MAKE) lua-xcframework
	cd ios && xcodegen generate --quiet
	xcrun simctl uninstall $(SIM_UDID) bench.ios.SharedCoreBench
	rm -rf $(IOS_UI_TESTS).xcresult
	$(if $(CORE),TEST_RUNNER_CORE=$(CORE) )xcodebuild test -quiet -project ios/SharedCoreBench.xcodeproj -scheme SharedCoreBenchUITests \
		-destination id=$(SIM_UDID) -resultBundlePath $(IOS_UI_TESTS).xcresult \
		|| { $(call ios_failures,$(IOS_UI_TESTS).xcresult); exit 1; }

IOS_COVERAGE := ios/build/coverage

coverage-ios: ## iOS app unit tests on SIM_UDID, failing below 100% lines
	@test -n "$(SIM_UDID)" || { echo "coverage-ios: set SIM_UDID to a simulator from \`simpool acquire\`" >&2; exit 1; }
	$(MAKE) ios-framework
	$(MAKE) rust-xcframework
	$(MAKE) lua-xcframework
	cd ios && xcodegen generate --quiet
	rm -rf $(IOS_COVERAGE).xcresult
	xcodebuild test -quiet -project ios/SharedCoreBench.xcodeproj -scheme SharedCoreBench \
		-destination id=$(SIM_UDID) -enableCodeCoverage YES -resultBundlePath $(IOS_COVERAGE).xcresult \
		|| { $(call ios_failures,$(IOS_COVERAGE).xcresult); exit 1; }
	$(call ios_missing_cases,$(IOS_COVERAGE).xcresult)
	xcrun xccov view --report --json $(IOS_COVERAGE).xcresult > $(IOS_COVERAGE).json
	uv run python scripts/coverage_ios.py $(IOS_COVERAGE).json --root $(CURDIR)/ios \
		$(IOS_COVERAGE_FLAGS)

lint-ios:
	cd ios && swiftlint lint $(SWIFTLINT_FLAGS) --quiet

lint-android:
	$(ANDROID_GRADLE) ktlintCheck detekt

# The :lua and :benchmark unit tests that Kover runs also write the JNI C's profiles, one per test worker.
LUA_JNI_BUILD := android/lua/build
IN_LUA_JNI_BUILD := cd $(LUA_JNI_BUILD) &&
LUA_JNI_PROFILES := jniProfiles/testDebugUnitTest/*.profraw ../../benchmark/build/jniProfiles/testReleaseUnitTest/*.profraw
LUA_JNI_LIBRARY = hostLuaBridge/libshared_core_lua.$(if $(IS_MACOS),dylib,so) -instr-profile=jni.profdata

coverage-android:
	$(ANDROID_GRADLE) :app:koverXmlReportApp :app:koverVerifyApp :app:koverLogApp
	$(IN_LUA_JNI_BUILD) $(call LLVM_TOOL,profdata) merge $(LUA_JNI_PROFILES) -o jni.profdata
	$(IN_LUA_JNI_BUILD) $(call LLVM_TOOL,cov) report $(LUA_JNI_LIBRARY)
	$(IN_LUA_JNI_BUILD) $(call LLVM_TOOL,cov) export $(LUA_JNI_LIBRARY) -summary-only > jni-coverage.json
	uv run python scripts/coverage_llvm.py $(LUA_JNI_BUILD)/jni-coverage.json $(LUA_JNI_COVERAGE_FLAGS)

PLATFORM ?= all
BENCH_UNSUPPORTED = $(strip $(filter-out all android ios,$(PLATFORM)) $(filter-out all kmp rust lua,$(CORE)) \
	$(filter-out all embedded batched chatty,$(STORAGE)) $(filter-out all core boundary app,$(SUITE)))

BOUNDARY_BENCHMARK = bench.benchmark.BoundaryBenchmark
# Peak memory runs in a process of its own, so no earlier benchmark's heap counts in its peak. An app
# can't reset its own peak (`/proc/self/clear_refs` is EACCES on API 36), so it reads the page
# IngestPageFile wrote in the run before; that run leaves the APK, and with it the file, installed.
PEAK_MEMORY_BENCHMARK = bench.benchmark.PeakMemoryBenchmark
BENCH_PEAK_MEMORY = -Pandroid.testInstrumentationRunnerArguments.class=$(PEAK_MEMORY_BENCHMARK)
BENCH_KEEP_PAGE = -Pandroid.injected.androidTest.leaveApksInstalledAfterRun=true
BENCH_NOT_PEAK_MEMORY = -Pandroid.testInstrumentationRunnerArguments.notClass=$(PEAK_MEMORY_BENCHMARK)
BENCH_SUITE_core = $(BENCH_NOT_PEAK_MEMORY),$(BOUNDARY_BENCHMARK)
BENCH_SUITE_boundary = -Pandroid.testInstrumentationRunnerArguments.class=$(BOUNDARY_BENCHMARK)
# The delegated variants run only benchmarks 7–9; the others never touch storage.
BENCH_CLASSES_embedded = $(or $(BENCH_SUITE_$(SUITE)),$(BENCH_NOT_PEAK_MEMORY))
BENCH_CLASSES_batched = \
	-Pandroid.testInstrumentationRunnerArguments.class=bench.benchmark.IngestBenchmark,bench.benchmark.CatalogueBenchmark,bench.benchmark.IngestPageFile
BENCH_CLASSES_chatty = $(BENCH_CLASSES_batched)
BENCH_STORAGES = $(filter $(if $(filter-out all,$(STORAGE)),$(STORAGE),embedded batched chatty), \
	embedded $(if $(filter boundary,$(SUITE)),,batched chatty))

BENCH_OUTPUT = android/benchmark/build/outputs/connected_android_test_additional_output
BENCH_RESULTS := report/results/$(shell date +%Y%m%dT%H%M%S)

# One storage variant's run of the classes $(3), collected into the shared results so the table compares them.
define BENCH_RUN
	rm -rf $(BENCH_OUTPUT)
	ANDROID_SERIAL=$(ANDROID_SERIAL) $(ANDROID_GRADLE) :benchmark:connectedReleaseAndroidTest \
		-Pandroid.testInstrumentationRunnerArguments.androidx.benchmark.suppressErrors=EMULATOR \
		-Pandroid.testInstrumentationRunnerArguments.core=$(2) \
		-Pandroid.testInstrumentationRunnerArguments.storage=$(1) $(3)
	uv run python scripts/bench_collect.py --core $(2) --storage $(1) --build-type release \
		--git-sha $(shell git rev-parse --short HEAD) --out $(BENCH_RESULTS) $(BENCH_OUTPUT)

endef

# SUITE=app is the Macrobenchmark module, run alone against the app's `benchmark` build.
APP_BENCH_OUTPUT = android/macrobenchmark/build/outputs/connected_android_test_additional_output
define BENCH_APP
	rm -rf $(APP_BENCH_OUTPUT)
	ANDROID_SERIAL=$(ANDROID_SERIAL) $(ANDROID_GRADLE) :macrobenchmark:connectedBenchmarkAndroidTest \
		-Pandroid.testInstrumentationRunnerArguments.androidx.benchmark.suppressErrors=EMULATOR \
		-Pandroid.testInstrumentationRunnerArguments.core=$(1)
	uv run python scripts/bench_collect.py --core $(1) --storage embedded --build-type release \
		--git-sha $(shell git rev-parse --short HEAD) --out $(BENCH_RESULTS) $(APP_BENCH_OUTPUT)

endef

IOS_BENCH := ios/build/bench
IOS_DESTINATION = $(or $(IOS_DEVICE),$(SIM_UDID))
# Peak memory runs in a process of its own, as on Android: task_info's peak footprint spans the process's life.
IOS_PEAK_MEMORY = BenchTests/PeakMemoryBenchmark
IOS_BENCH_SUITE_core = -skip-testing:BenchTests/BoundaryBenchmark -skip-testing:$(IOS_PEAK_MEMORY)
IOS_BENCH_SUITE_boundary = -only-testing:BenchTests/BoundaryBenchmark

IOS_BENCH_ONLY_embedded = $(or $(IOS_BENCH_SUITE_$(SUITE)),-skip-testing:$(IOS_PEAK_MEMORY))
IOS_BENCH_ONLY_batched = -only-testing:BenchTests/IngestBenchmark -only-testing:BenchTests/CatalogueBenchmark
IOS_BENCH_ONLY_chatty = $(IOS_BENCH_ONLY_batched)

# BenchTests tests Release against the Release framework; its BENCH lines show only without -quiet.
define BENCH_IOS_BUILD
	$(MAKE) ios-framework CONFIG=Release
	$(MAKE) rust-xcframework
	$(MAKE) lua-xcframework
	cd ios && xcodegen generate --quiet
	mkdir -p $(dir $(IOS_BENCH))

endef

# $(2) is the scheme, $(3) the core, $(4) the tests to run or skip. xcodebuild hands the test process each TEST_RUNNER_ variable without its prefix.
define BENCH_IOS
	rm -rf $(IOS_BENCH).xcresult
	TEST_RUNNER_BENCH_CORE=$(3) TEST_RUNNER_BENCH_STORAGE=$(1) xcodebuild test -project ios/SharedCoreBench.xcodeproj -scheme $(2) \
		-destination id=$(IOS_DESTINATION) $(4) \
		-resultBundlePath $(IOS_BENCH).xcresult > $(IOS_BENCH).log \
		|| { $(call ios_failures,$(IOS_BENCH).xcresult); exit 1; }
	uv run python scripts/bench_collect.py --platform ios --core $(3) --storage $(1) --build-type release \
		--git-sha $(shell git rev-parse --short HEAD) --out $(BENCH_RESULTS) $(IOS_BENCH).log

endef

BENCH_ANDROID_CORES = $(or $(filter-out all,$(CORE)),kmp rust lua)
BENCH_IOS_CORES = $(or $(filter-out all,$(CORE)),kmp rust lua)
BENCH_ON_ANDROID = $(filter all android,$(PLATFORM))
BENCH_ON_IOS = $(filter all ios,$(PLATFORM))

bench: ## Run benchmarks on ANDROID_SERIAL and/or SIM_UDID|IOS_DEVICE and print the table (PLATFORM=android|ios|all)
	@test -z "$(BENCH_UNSUPPORTED)" || { echo "bench: not implemented: $(BENCH_UNSUPPORTED)" >&2; exit 1; }
ifneq ($(BENCH_ON_IOS),)
	@test -n "$(IOS_DESTINATION)" || { echo "bench: set SIM_UDID to a simulator from \`simpool acquire\`, or IOS_DEVICE to a device" >&2; exit 1; }
endif
ifneq ($(BENCH_ON_ANDROID),)
	@test -n "$(ANDROID_SERIAL)" || { echo "bench: set ANDROID_SERIAL to a simpool lease" >&2; exit 1; }
	@$(DEVICE_CHECK)
	$(foreach core,$(BENCH_ANDROID_CORES),$(if $(filter app,$(SUITE)),$(call BENCH_APP,$(core)),$(foreach storage,$(BENCH_STORAGES),$(call BENCH_RUN,$(storage),$(core),$(BENCH_CLASSES_$(storage)) $(BENCH_KEEP_PAGE))$(if $(filter boundary,$(SUITE)),,$(call BENCH_RUN,$(storage),$(core),$(BENCH_PEAK_MEMORY))))))
endif
ifneq ($(BENCH_ON_IOS),)
	$(BENCH_IOS_BUILD)
	$(foreach core,$(BENCH_IOS_CORES),$(if $(filter app,$(SUITE)),$(call BENCH_IOS,embedded,BenchUITests,$(core)),$(foreach storage,$(BENCH_STORAGES),$(call BENCH_IOS,$(storage),BenchTests,$(core),$(IOS_BENCH_ONLY_$(storage)))$(if $(filter boundary,$(SUITE)),,$(call BENCH_IOS,$(storage),BenchTests,$(core),-only-testing:$(IOS_PEAK_MEMORY))))))
endif

RELEASE_APK := android/app/build/outputs/apk/release/app-release-unsigned.apk
# The Release APK packages its native libraries unstripped. The NDK's macOS folder is named darwin-x86_64
# though its tools are universal binaries.
ANDROID_NDK ?= $(or $(ANDROID_NDK_HOME),$(lastword $(sort $(wildcard $(ANDROID_HOME)/ndk/*))))
LLVM_STRIP = $(ANDROID_NDK)/toolchains/llvm/prebuilt/$(if $(IS_MACOS),darwin,linux)-x86_64/bin/llvm-strip

HOST_MODEL = $(shell $(if $(IS_MACOS),sysctl -n hw.model,cat /sys/devices/virtual/dmi/id/product_name 2>/dev/null || uname -m))
HOST_OS = $(if $(IS_MACOS),macOS $(shell sw_vers -productVersion),$(shell uname -sr))

bench-static: ## Write the measures that need no device, lines of glue and Android's stripped libraries, to a CSV
	$(ANDROID_GRADLE) :app:assembleRelease
	uv run python scripts/static_measures.py --git-sha $(shell git rev-parse --short HEAD) --out $(BENCH_RESULTS) --apk $(RELEASE_APK) --strip $(LLVM_STRIP) --host-model "$(HOST_MODEL)" --host-os "$(HOST_OS)"

RESULTS := report/recorded
REPORT := report/report.html
bench-report: ## Build REPORT, one HTML file, from the results.csv files under RESULTS (default report/recorded)
	uv run python scripts/bench_report.py --out $(REPORT) $(RESULTS)
