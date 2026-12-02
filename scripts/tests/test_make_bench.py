"""`make bench`'s recipe: read with `make -n` so nothing runs, or run against a fake adb."""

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
    commands = bench_commands("PLATFORM=android", "STORAGE=all")

    runs = re.findall(r"connectedReleaseAndroidTest .*?storage=(\w+)", commands)
    labels = re.findall(r"bench_collect\.py .*?--storage (\w+)", commands)
    assert (runs, labels) == (["embedded", "batched", "chatty"], ["embedded", "batched", "chatty"])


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
    commands = bench_commands("PLATFORM=ios", "STORAGE=embedded", "SIM_UDID=SIM-1234")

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
    ]


def test_every_ios_storage_runs_its_benchmarks_on_that_variant_and_labels_its_rows_with_it():
    commands = bench_commands("PLATFORM=ios", "STORAGE=all", "SIM_UDID=SIM-1234")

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
    assert runs == [
        ("embedded", "-destination id=SIM-1234"),
        ("batched", delegated),
        ("chatty", delegated),
    ]
    assert labels == ["embedded", "batched", "chatty"]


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


@pytest.mark.parametrize(
    ("variable", "unsupported"),
    [
        ("SUITE=app", "ios:app"),
    ],
)
def test_ios_refuses_the_variants_bench_tests_does_not_run(variable, unsupported):
    run = subprocess.run(
        ["make", "--no-print-directory", "bench", "PLATFORM=ios", "SIM_UDID=SIM-1234", variable],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    assert (run.returncode, run.stderr.splitlines()[0]) == (
        2,
        f"bench: not implemented: {unsupported}",
    )


def test_ios_boundary_suite_runs_only_the_boundary_benchmark():
    commands = bench_commands("PLATFORM=ios", "SUITE=boundary", "SIM_UDID=SIM-1234")

    assert re.findall(r"xcodebuild test .*?(-(?:only|skip)-testing:\S+)", commands) == [
        "-only-testing:BenchTests/BoundaryBenchmark"
    ]


def test_ios_core_suite_skips_the_boundary_benchmark():
    commands = bench_commands("PLATFORM=ios", "SUITE=core", "STORAGE=embedded", "SIM_UDID=SIM-1234")

    assert re.findall(r"xcodebuild test .*?(-(?:only|skip)-testing:\S+)", commands) == [
        "-skip-testing:BenchTests/BoundaryBenchmark"
    ]
