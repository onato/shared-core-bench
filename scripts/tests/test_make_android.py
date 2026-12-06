"""The Android make targets, read with `make -n` so nothing runs."""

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
