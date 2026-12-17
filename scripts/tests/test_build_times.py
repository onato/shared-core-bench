"""`make bench-build`'s clean and incremental build times, with fake builds and a fake clock."""

import csv
import shlex
import subprocess
from pathlib import Path

import build_times
import pytest
from build_times import Build, clean_build, incremental_build

ROOT = Path(__file__).resolve().parents[2]

KOTLIN = Build(
    platform="android",
    core="kmp",
    command=["gradlew", "assemble"],
    output=["core/build"],
    source="core/src/Product.kt",
    edit="\nprivate const val MARK = {mark}\n",
)


def fake_clock(*readings):
    return iter(readings).__next__


def test_a_clean_build_is_timed_after_its_output_is_deleted_and_the_median_of_three_is_reported(
    tmp_path,
):
    output = tmp_path / "core/build"
    output.mkdir(parents=True)
    (output / "classes.jar").write_text("stale")
    seen = []

    def build(command):
        seen.append((command, output.exists()))
        output.mkdir(parents=True, exist_ok=True)
        return 0

    median = clean_build(tmp_path, KOTLIN, build, fake_clock(0, 5, 10, 12, 20, 29))

    assert seen == [(["gradlew", "assemble"], False)] * 3
    assert median == 5


def test_an_incremental_build_is_timed_after_its_source_changes_then_rebuilt_from_the_restored_file(
    tmp_path,
):
    source = tmp_path / "core/src/Product.kt"
    source.parent.mkdir(parents=True)
    source.write_text("class Product\n")
    seen = []

    def build(command):
        seen.append(source.read_text())
        return 0

    median = incremental_build(tmp_path, KOTLIN, build, fake_clock(0, 4, 10, 17, 20, 21))

    assert seen == [
        "class Product\n\nprivate const val MARK = 1\n",
        "class Product\n\nprivate const val MARK = 2\n",
        "class Product\n\nprivate const val MARK = 3\n",
        "class Product\n",
    ]
    assert source.read_text() == "class Product\n"
    assert median == 4


def test_the_source_is_restored_when_the_build_fails_and_the_failure_is_reported(tmp_path):
    source = tmp_path / "core/src/Product.kt"
    source.parent.mkdir(parents=True)
    source.write_text("class Product\n")

    failed = "^build_times: android kmp's build failed with exit 2: gradlew assemble$"
    with pytest.raises(SystemExit, match=failed):
        incremental_build(tmp_path, KOTLIN, lambda command: 2, fake_clock(0, 1, 2, 3, 4, 5))

    assert source.read_text() == "class Product\n"


def test_make_bench_build_writes_every_cores_clean_and_incremental_times_into_the_results_csv(
    tmp_path, monkeypatch
):
    """Read with `make -n`, then run in this process against a copy of each source file."""
    results = tmp_path / "results"
    recipe = subprocess.run(
        ["make", "--no-print-directory", "-n", "bench-build", f"BENCH_RESULTS={results}"],
        cwd=ROOT, capture_output=True, text=True, check=True,
    ).stdout  # fmt: skip
    script, *arguments = shlex.split(recipe.replace("\\\n", "").removeprefix("uv run python "))
    assert script == "scripts/build_times.py"
    for build in build_times.BUILDS:
        (tmp_path / build.source).parent.mkdir(parents=True, exist_ok=True)
        (tmp_path / build.source).write_text((ROOT / build.source).read_text())
    monkeypatch.chdir(tmp_path)
    build_times.main(arguments, lambda command: 0, fake_clock(*range(0, 144, 2)))

    with (results / "build_times.csv").open() as written:
        rows = list(csv.DictReader(written))
    assert [(r["platform"], r["core"], r["measure"], r["value"]) for r in rows] == [
        (platform, core, measure, "2")
        for platform in ("ios", "android")
        for core in ("kmp", "rust", "lua")
        for measure in ("clean_build_s", "incremental_build_s")
    ]
    assert all(r["note"] for r in rows if r["core"] == "lua")
    assert {r["git_sha"] for r in rows} == {git_head()}
    passed = dict(zip(arguments[::2], arguments[1::2], strict=True))
    assert {(r["host_model"], r["os_version"], r["build_config"]) for r in rows} == {
        (passed["--host-model"], passed["--os-version"], "release")
    }
    assert passed["--host-model"] and passed["--os-version"]


def git_head():
    return subprocess.run(
        ["git", "rev-parse", "--short", "HEAD"],
        cwd=ROOT, capture_output=True, text=True, check=True,
    ).stdout.strip()  # fmt: skip
