"""`make bench`'s recipe: read with `make -n` so nothing runs, or run against a fake adb."""

import os
import re
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]


def bench_commands(*variables):
    dry_run = [
        "make",
        "--no-print-directory",
        "-n",
        "bench",
        "ANDROID_SERIAL=emulator-5554",
        *variables,
    ]
    return subprocess.run(dry_run, cwd=ROOT, capture_output=True, text=True, check=True).stdout


def test_every_storage_runs_the_benchmarks_on_that_variant_and_labels_its_rows_with_it():
    commands = bench_commands("PLATFORM=android", "CORE=kmp", "STORAGE=all")

    runs = re.findall(r"connectedReleaseAndroidTest .*?storage=(\w+)", commands)
    labels = re.findall(r"bench_collect\.py .*?--storage (\w+)", commands)
    each_twice = ["embedded", "embedded", "batched", "batched", "chatty", "chatty"]
    assert (runs, labels) == (each_twice, each_twice)


PEAK_MEMORY = "bench.benchmark.PeakMemoryBenchmark"
IOS_PEAK_MEMORY = "BenchTests/PeakMemoryBenchmark"


def test_peak_memory_runs_alone_in_its_own_process_after_each_storage_variants_benchmarks():
    commands = bench_commands("PLATFORM=android", "CORE=kmp", "STORAGE=all")

    runs = re.findall(r"connectedReleaseAndroidTest .*?storage=(\w+) (\S+)", commands)
    alone = f"-Pandroid.testInstrumentationRunnerArguments.class={PEAK_MEMORY}"
    assert [(storage, classes == alone) for storage, classes in runs] == [
        ("embedded", False), ("embedded", True), ("batched", False), ("batched", True),
        ("chatty", False), ("chatty", True),
    ]  # fmt: skip
    assert f"notClass={PEAK_MEMORY}" in runs[0][1]


def test_the_run_before_peak_memory_writes_the_page_it_ingests_and_leaves_it_installed():
    commands = bench_commands("PLATFORM=android", "CORE=kmp", "STORAGE=batched")

    [timings, _] = re.findall(r"connectedReleaseAndroidTest (.*)", commands)
    assert "bench.benchmark.IngestPageFile" in timings
    assert "-Pandroid.injected.androidTest.leaveApksInstalledAfterRun=true" in timings


@pytest.mark.parametrize("target", ["bench", "test-android-device"])
def test_an_unreachable_serial_stops_the_run_before_gradle(target, tmp_path):
    adb = tmp_path / "adb"
    adb.write_text("#!/bin/sh\necho \"adb: device '$2' not found\" >&2\nexit 1\n")
    adb.chmod(0o755)

    run = subprocess.run(
        [
            "make",
            "--no-print-directory",
            target,
            "PLATFORM=android",
            "ANDROID_SERIAL=emulator-9999",
            f"ADB={adb}",
            "ANDROID_GRADLE=echo gradle-ran",
        ],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    assert (run.returncode, "gradle-ran" in run.stdout) == (2, False)
    assert "adb could not reach emulator-9999 (exit 1:" in run.stderr


def test_ios_builds_the_release_framework_then_runs_bench_tests_on_the_simulator_and_collects_it():
    commands = bench_commands("PLATFORM=ios", "CORE=kmp", "STORAGE=embedded", "SIM_UDID=SIM-1234")

    steps = re.findall(
        r"(ios-framework CONFIG=Release"
        r"|xcodebuild test .*-scheme BenchTests -destination id=SIM-1234"
        r"|bench_collect\.py --platform ios)",
        commands,
    )
    assert steps == [
        "ios-framework CONFIG=Release",
        "xcodebuild test -project ios/SharedCoreBench.xcodeproj"
        " -scheme BenchTests -destination id=SIM-1234",
        "bench_collect.py --platform ios",
        "xcodebuild test -project ios/SharedCoreBench.xcodeproj"
        " -scheme BenchTests -destination id=SIM-1234",
        "bench_collect.py --platform ios",
    ]


def test_every_ios_storage_runs_its_benchmarks_on_that_variant_and_labels_its_rows_with_it():
    commands = bench_commands("PLATFORM=ios", "CORE=kmp", "STORAGE=all", "SIM_UDID=SIM-1234")

    runs = [
        (storage, " ".join(options.split()))
        for storage, options in re.findall(
            r"TEST_RUNNER_BENCH_STORAGE=(\w+) xcodebuild test .*-scheme BenchTests (.*?)-result",
            commands,
        )
    ]
    labels = re.findall(r"bench_collect\.py --platform ios .*?--storage (\w+)", commands)
    delegated = (
        "-destination id=SIM-1234"
        " -only-testing:BenchTests/IngestBenchmark -only-testing:BenchTests/CatalogueBenchmark"
    )
    peak_memory = f"-destination id=SIM-1234 -only-testing:{IOS_PEAK_MEMORY}"
    assert runs == [
        ("embedded", f"-destination id=SIM-1234 -skip-testing:{IOS_PEAK_MEMORY}"),
        ("embedded", peak_memory),
        ("batched", delegated),
        ("batched", peak_memory),
        ("chatty", delegated),
        ("chatty", peak_memory),
    ]
    assert labels == ["embedded", "embedded", "batched", "batched", "chatty", "chatty"]


def test_ios_peak_memory_runs_alone_in_its_own_process_after_each_storage_variants_benchmarks():
    commands = bench_commands("PLATFORM=ios", "CORE=kmp", "STORAGE=all", "SIM_UDID=SIM-1234")

    runs = re.findall(r"TEST_RUNNER_BENCH_STORAGE=(\w+) xcodebuild test (.*?)-result", commands)
    alone = f"-only-testing:{IOS_PEAK_MEMORY} "
    assert [(storage, options.endswith(alone)) for storage, options in runs] == [
        ("embedded", False), ("embedded", True), ("batched", False), ("batched", True),
        ("chatty", False), ("chatty", True),
    ]  # fmt: skip
    assert f"-skip-testing:{IOS_PEAK_MEMORY}" in runs[0][1]
    labels = re.findall(r"bench_collect\.py --platform ios .*?--storage (\w+)", commands)
    assert labels == ["embedded", "embedded", "batched", "batched", "chatty", "chatty"]


def test_ios_without_a_simulator_or_device_stops_before_building():
    run = subprocess.run(
        [
            "make",
            "--no-print-directory",
            "bench",
            "PLATFORM=ios",
            "SIM_UDID=",
            "IOS_DEVICE=",
            "GRADLE=echo gradle-ran",
        ],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    assert (run.returncode, "gradle-ran" in run.stdout) == (2, False)
    assert run.stderr.splitlines()[0] == (
        "bench: set SIM_UDID to a simulator from `simpool acquire`, or IOS_DEVICE to a device"
    )


def test_ios_app_suite_runs_the_bench_ui_tests_scheme_once_and_collects_it():
    commands = bench_commands("PLATFORM=ios", "CORE=kmp", "SUITE=app", "SIM_UDID=SIM-1234")

    steps = re.findall(
        r"(xcodebuild test .*?-scheme \w+|bench_collect\.py --platform ios .*?--storage \w+)",
        commands,
    )
    assert steps == [
        "xcodebuild test -project ios/SharedCoreBench.xcodeproj -scheme BenchUITests",
        "bench_collect.py --platform ios --core kmp --storage embedded",
    ]


def test_ios_boundary_suite_runs_only_the_boundary_benchmark():
    commands = bench_commands("PLATFORM=ios", "CORE=kmp", "SUITE=boundary", "SIM_UDID=SIM-1234")

    assert re.findall(r"xcodebuild test .*?(-(?:only|skip)-testing:\S+)", commands) == [
        "-only-testing:BenchTests/BoundaryBenchmark"
    ]


def test_ios_core_suite_skips_the_boundary_benchmark():
    commands = bench_commands(
        "PLATFORM=ios", "CORE=kmp", "SUITE=core", "STORAGE=embedded", "SIM_UDID=SIM-1234"
    )

    assert re.findall(r"xcodebuild test .*?(-(?:only|skip)-testing:\S+)", commands) == [
        "-skip-testing:BenchTests/BoundaryBenchmark",
        f"-only-testing:{IOS_PEAK_MEMORY}",
    ]


@pytest.mark.parametrize("suite", ["SUITE=all", "SUITE=app"])
def test_android_on_the_rust_core_runs_and_labels_every_run_with_it(suite):
    commands = bench_commands("PLATFORM=android", "CORE=rust", suite)

    runs = re.findall(r"connectedReleaseAndroidTest|connectedBenchmarkAndroidTest", commands)
    cores = re.findall(r"AndroidTest .*?core=(\w+)", commands)
    labels = re.findall(r"bench_collect\.py .*?--core (\w+)", commands)
    assert (cores, labels) == (["rust"] * len(runs), ["rust"] * len(runs))


def test_android_on_every_core_runs_kmp_rust_then_lua_into_one_results_directory():
    commands = bench_commands("PLATFORM=android", "CORE=all", "STORAGE=embedded")

    runs = re.findall(r"connectedReleaseAndroidTest .*?core=(\w+)", commands)
    collected = re.findall(r"bench_collect\.py --core (\w+) .*?--out (\S+)", commands)
    assert runs == ["kmp", "kmp", "rust", "rust", "lua", "lua"]
    assert [core for core, _ in collected] == ["kmp", "kmp", "rust", "rust", "lua", "lua"]
    assert len({out for _, out in collected}) == 1


def bench_with_fake_tools(tmp_path, *variables):
    calls = tmp_path / "calls"
    for tool in ("gradle", "uv", "xcodegen", "xcodebuild"):
        fake = tmp_path / tool
        fake.write_text(f'#!/bin/sh\necho "{tool} core=$TEST_RUNNER_BENCH_CORE $*" >> "{calls}"\n')
        fake.chmod(0o755)

    run = subprocess.run(
        [
            "make",
            "--no-print-directory",
            "bench",
            "ANDROID_SERIAL=emulator-5554",
            "SIM_UDID=SIM-1234",
            "MAKE=true",
            "ANDROID_GRADLE=gradle",
            f"IOS_BENCH={tmp_path / 'bench'}",
            *variables,
        ],
        cwd=ROOT,
        env=os.environ | {"PATH": f"{tmp_path}:{os.environ['PATH']}"},
        capture_output=True,
        text=True,
    )

    assert (run.returncode, run.stderr) == (0, "")
    return calls.read_text()


@pytest.mark.parametrize(
    ("suite", "runs"),
    [("SUITE=all", 6), ("SUITE=core", 6), ("SUITE=boundary", 1), ("SUITE=app", 1)],
)
def test_android_on_the_lua_core_runs_and_labels_every_run_with_it(suite, runs, tmp_path):
    commands = bench_with_fake_tools(tmp_path, "PLATFORM=android", "CORE=lua", suite, "STORAGE=all")

    cores = re.findall(r"gradle .*?AndroidTest .*?\.core=(\w+)", commands)
    labels = re.findall(r"bench_collect\.py --core (\w+)", commands)
    assert (cores, labels) == (["lua"] * runs, ["lua"] * runs)


def test_both_platforms_run_on_the_lua_core(tmp_path):
    commands = bench_with_fake_tools(tmp_path, "PLATFORM=all", "CORE=lua", "STORAGE=embedded")

    android = re.findall(r"gradle .*?AndroidTest .*?\.core=(\w+)", commands)
    ios = re.findall(r"xcodebuild core=(\w*) test ", commands)
    assert (android, ios) == (["lua", "lua"], ["lua", "lua"])


@pytest.mark.parametrize("suite", ["SUITE=all", "SUITE=app"])
def test_ios_on_the_rust_core_runs_and_labels_every_run_with_it(suite):
    commands = bench_commands("PLATFORM=ios", "CORE=rust", suite, "SIM_UDID=SIM-1234")

    runs = re.findall(r"xcodebuild test ", commands)
    cores = re.findall(r"TEST_RUNNER_BENCH_CORE=(\w+) \S+ xcodebuild test ", commands)
    labels = re.findall(r"bench_collect\.py --platform ios --core (\w+)", commands)
    assert (cores, labels) == (["rust"] * len(runs), ["rust"] * len(runs))


# Run for real, since `make -n` only prints the check that refuses a core.
@pytest.mark.parametrize(("suite", "runs"), [("SUITE=all", 6), ("SUITE=app", 1)])
def test_ios_on_the_lua_core_runs_and_labels_every_run_with_it(suite, runs, tmp_path):
    calls = tmp_path / "calls"
    for tool in ("xcodegen", "xcodebuild", "uv"):
        fake = tmp_path / tool
        fake.write_text(f'#!/bin/sh\necho "{tool} core=$TEST_RUNNER_BENCH_CORE $*" >> "{calls}"\n')
        fake.chmod(0o755)

    run = subprocess.run(
        [
            "make",
            "--no-print-directory",
            "bench",
            "PLATFORM=ios",
            "CORE=lua",
            suite,
            "STORAGE=all",
            "SIM_UDID=SIM-1234",
            "MAKE=true",
            f"IOS_BENCH={tmp_path / 'bench'}",
        ],
        cwd=ROOT,
        env=os.environ | {"PATH": f"{tmp_path}:{os.environ['PATH']}"},
        capture_output=True,
        text=True,
    )

    assert (run.returncode, run.stderr) == (0, "")
    commands = calls.read_text()
    cores = re.findall(r"xcodebuild core=(\w*) test ", commands)
    labels = re.findall(r"bench_collect\.py --platform ios --core (\w+)", commands)
    assert (cores, labels) == (["lua"] * runs, ["lua"] * runs)


def test_ios_on_every_core_runs_kmp_rust_then_lua_into_one_results_directory():
    commands = bench_commands("PLATFORM=ios", "CORE=all", "STORAGE=embedded", "SIM_UDID=SIM-1234")

    runs = re.findall(r"TEST_RUNNER_BENCH_CORE=(\w+) \S+ xcodebuild test ", commands)
    collected = re.findall(
        r"bench_collect\.py --platform ios --core (\w+) .*?--out (\S+)", commands
    )
    each_twice = ["kmp", "kmp", "rust", "rust", "lua", "lua"]
    assert runs == each_twice
    assert [core for core, _ in collected] == each_twice
    assert len({out for _, out in collected}) == 1
