"""The Android make targets: read with `make -n` so nothing runs, or run against fake tools."""

import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def commands(*targets):
    dry_run = ["make", "--no-print-directory", "-n", *targets]
    return subprocess.run(dry_run, cwd=ROOT, capture_output=True, text=True, check=True).stdout


def test_android_tests_compile_the_sources_only_a_device_runs():
    gradle = commands("test-android")

    for task in (
        ":benchmark:compileReleaseAndroidTestKotlin",
        ":uitest:compileDebugKotlin",
        ":macrobenchmark:compileBenchmarkKotlin",
    ):
        assert task in gradle


def test_coverage_merges_the_jni_profiles_and_fails_below_the_jni_line_and_branch_gates():
    in_build = "cd android/lua/build &&"
    cov = "$(clang -print-prog-name=llvm-cov)"
    library = "hostLuaBridge/libshared_core_lua.so -instr-profile=jni.profdata"

    assert commands("coverage-android", "IS_MACOS=").splitlines()[1:] == [
        f"{in_build} $(clang -print-prog-name=llvm-profdata) merge"
        " jniProfiles/testDebugUnitTest/*.profraw"
        " ../../benchmark/build/jniProfiles/testReleaseUnitTest/*.profraw -o jni.profdata",
        f"{in_build} {cov} report {library}",
        f"{in_build} {cov} export {library} -summary-only > jni-coverage.json",
        "uv run python scripts/coverage_llvm.py android/lua/build/jni-coverage.json"
        " --fail-under-lines 100 --fail-under-branches 95",
    ]


def test_a_device_run_that_wrote_no_report_fails(tmp_path):
    run = device_run_without_a_report(tmp_path, tmp_path / "reports")

    assert "BUILD SUCCESSFUL" in run.stdout
    assert run.returncode == 2
    assert "test-android-device: no test ran on emulator-5554" in run.stderr


def test_an_earlier_runs_report_does_not_count_for_a_run_that_wrote_none(tmp_path):
    reports = tmp_path / "reports"
    reports.mkdir()
    (reports / "TEST-scb-1.xml").write_text('<testsuite><testcase name="opens"/></testsuite>')

    run = device_run_without_a_report(tmp_path, reports)

    assert run.returncode == 2
    assert "test-android-device: no test ran on emulator-5554" in run.stderr


def device_run_without_a_report(tmp_path, reports):
    adb = tmp_path / "adb"
    adb.write_text('#!/bin/sh\ncase "$*" in *hide_error_dialogs) echo 1 ;; *) echo Pixel ;; esac\n')
    adb.chmod(0o755)

    return subprocess.run(
        [
            "make",
            "--no-print-directory",
            "test-android-device",
            "ANDROID_SERIAL=emulator-5554",
            f"ADB={adb}",
            "ANDROID_GRADLE=echo BUILD SUCCESSFUL",
            f"UITEST_REPORTS={reports}",
        ],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )


def test_android_ready_prepares_the_leased_device():
    assert commands("android-ready", "ANDROID_SERIAL=emulator-5554").splitlines()[-1] == (
        "uv run python scripts/device_check.py --serial emulator-5554 --adb adb --prepare"
    )


def test_android_ready_refuses_without_a_serial():
    run = subprocess.run(
        ["make", "--no-print-directory", "android-ready", "ANDROID_SERIAL="],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    assert run.returncode == 2
    assert "android-ready: set ANDROID_SERIAL to a simpool lease" in run.stderr
