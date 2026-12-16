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
