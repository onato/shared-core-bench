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

KMP_AAR := core-kmp/build/outputs/aar/core-kmp.aar
D8 ?= $(or $(lastword $(sort $(wildcard $(ANDROID_HOME)/build-tools/*/d8))),d8)
ANDROID_MIN_SDK := $(shell sed -n 's/^android-minSdk = "\(.*\)"/\1/p' android/gradle/libs.versions.toml)

HOST_MODEL = $(shell $(if $(IS_MACOS),sysctl -n hw.model,cat /sys/devices/virtual/dmi/id/product_name 2>/dev/null || uname -m))
HOST_OS = $(if $(IS_MACOS),macOS $(shell sw_vers -productVersion),$(shell uname -sr))

# The Release app for devices, unsigned: only its frameworks are read.
IOS_STATIC := build/ios-static
IOS_RELEASE_APP := $(IOS_STATIC)/Build/Products/Release-iphoneos/SharedCoreBench.app
# Each falls back to its bare name where there is no xcrun, so a dry run off macOS still names it.
LIPO = $(or $(shell xcrun -f lipo 2>/dev/null),lipo)
IOS_STRIP = $(or $(shell xcrun -f strip 2>/dev/null),strip)
IOS_SIZES = --ios-app $(IOS_RELEASE_APP) --lipo $(LIPO) --ios-strip $(IOS_STRIP)

bench-static: ## Write the measures that need no device, lines of glue and both apps' library and bytecode sizes (iOS on macOS), to a CSV
	$(ANDROID_GRADLE) :app:assembleRelease
	$(GRADLE) bundleAndroidMainAar
ifneq ($(IS_MACOS),)
	$(BENCH_IOS_BUILD)
	xcodebuild build -quiet -project ios/SharedCoreBench.xcodeproj -scheme SharedCoreBench -configuration Release -destination generic/platform=iOS -derivedDataPath $(IOS_STATIC) CODE_SIGNING_ALLOWED=NO
endif
	uv run python scripts/static_measures.py --git-sha $(shell git rev-parse --short HEAD) --out $(BENCH_RESULTS) --apk $(RELEASE_APK) --strip $(LLVM_STRIP) --aar $(KMP_AAR) --d8 $(D8) --min-api $(ANDROID_MIN_SDK) --host-model "$(HOST_MODEL)" --host-os "$(HOST_OS)" $(if $(IS_MACOS),$(IOS_SIZES))

bench-build: ## Time each core's clean and incremental build per platform, median of three, into a CSV
	uv run python scripts/build_times.py --git-sha $(shell git rev-parse --short HEAD) --out $(BENCH_RESULTS) \
		--host-model "$(HOST_MODEL)" --os-version "$(HOST_OS)"

RESULTS := report/recorded
REPORT := report/report.html
VERDICT := report/verdict.md
bench-report: ## Build REPORT, one HTML file, from VERDICT and the CSV files under RESULTS (default report/recorded)
	uv run python scripts/bench_report.py --out $(REPORT) --verdict $(VERDICT) $(RESULTS)
