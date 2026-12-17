"""`make bench-static`'s measures, the ones that need no device."""

import csv
import shlex
import subprocess
from pathlib import Path

import pytest
import static_measures
from static_measures import Glue, glue_lines

ROOT = Path(__file__).resolve().parents[2]


def test_a_listed_files_lines_are_counted_under_its_core_platform_and_part(tmp_path):
    (tmp_path / "adapter.kt").write_text("class A\n\nfun a() = 1\n")
    (tmp_path / "port.c").write_text("int p;\n")
    (tmp_path / "port.kt").write_text("fun p() {\n}\n")
    listing = [
        Glue("android", "lua", "adapter", "adapter.kt"),
        Glue("android", "lua", "storage port", "port.c"),
        Glue("android", "lua", "storage port", "port.kt"),
    ]

    where = {"platform": "android", "core": "lua", "measure": "glue_lines"}
    assert glue_lines(tmp_path, listing) == [
        where | {"part": "adapter", "value": 3},
        where | {"part": "storage port", "value": 3},
    ]


def test_a_listed_file_that_doesnt_exist_fails_and_is_named(tmp_path):
    listing = [Glue("ios", "rust", "core side", "core-rust/src/gone.rs")]

    missing = "^static_measures: core-rust/src/gone.rs is listed but doesn't exist$"
    with pytest.raises(SystemExit, match=missing):
        glue_lines(tmp_path, listing)


def test_a_listed_file_with_an_end_marker_counts_only_the_lines_before_it(tmp_path):
    (tmp_path / "adapter.kt").write_text("class A\n\nfun a() = 1\nclass Shared(\n)\n")
    listing = [Glue("android", "kmp", "adapter", "adapter.kt", until="class Shared(")]

    assert [row["value"] for row in glue_lines(tmp_path, listing)] == [3]


def test_the_doc_comment_right_above_an_end_marker_is_not_counted(tmp_path):
    kdoc = "/**\n * Opens the chosen core.\n */\n"
    (tmp_path / "adapter.kt").write_text(f"class A\n\n{kdoc}class Shared(\n)\n")
    listing = [Glue("android", "kmp", "adapter", "adapter.kt", until="class Shared(")]

    assert [row["value"] for row in glue_lines(tmp_path, listing)] == [2]


def test_only_the_comment_right_above_an_end_marker_is_dropped(tmp_path):
    above = "/**\n * A.\n */\nclass A\n/* plain */\n"
    (tmp_path / "adapter.kt").write_text(f"{above}class Shared(\n)\n")
    listing = [Glue("android", "kmp", "adapter", "adapter.kt", until="class Shared(")]

    assert [row["value"] for row in glue_lines(tmp_path, listing)] == [4]


def test_an_end_marker_the_file_doesnt_hold_fails_and_is_named(tmp_path):
    (tmp_path / "adapter.kt").write_text("class A\n")
    listing = [Glue("android", "kmp", "adapter", "adapter.kt", until="class Shared(")]

    missing = "^static_measures: adapter.kt has no line `class Shared\\(`$"
    with pytest.raises(SystemExit, match=missing):
        glue_lines(tmp_path, listing)


def test_make_bench_static_writes_every_cores_glue_parts_into_the_results_csv(
    tmp_path, monkeypatch
):
    """Read with `make -n`, then run in this process so coverage sees the script."""
    recipe = subprocess.run(
        ["make", "--no-print-directory", "-n", "bench-static", f"BENCH_RESULTS={tmp_path}"],
        cwd=ROOT, capture_output=True, text=True, check=True,
    ).stdout  # fmt: skip
    [command] = recipe.splitlines()
    script, *arguments = shlex.split(command.removeprefix("uv run python "))
    assert script == "scripts/static_measures.py"
    monkeypatch.chdir(ROOT)
    static_measures.main(arguments)

    with (tmp_path / "static.csv").open() as results:
        rows = list(csv.DictReader(results))
    assert [(r["platform"], r["core"], r["measure"], r["part"]) for r in rows] == [
        ("ios", "kmp", "glue_lines", "adapter"),
        ("ios", "kmp", "glue_lines", "workloads"),
        ("ios", "rust", "glue_lines", "adapter"),
        ("ios", "rust", "glue_lines", "storage port"),
        ("ios", "rust", "glue_lines", "core side"),
        ("ios", "rust", "glue_lines", "workloads"),
        ("ios", "lua", "glue_lines", "adapter"),
        ("ios", "lua", "glue_lines", "storage port"),
        ("ios", "lua", "glue_lines", "core side"),
        ("ios", "lua", "glue_lines", "workloads"),
        ("android", "kmp", "glue_lines", "adapter"),
        ("android", "kmp", "glue_lines", "workloads"),
        ("android", "rust", "glue_lines", "adapter"),
        ("android", "rust", "glue_lines", "storage port"),
        ("android", "rust", "glue_lines", "core side"),
        ("android", "rust", "glue_lines", "workloads"),
        ("android", "rust", "glue_lines", "build"),
        ("android", "lua", "glue_lines", "adapter"),
        ("android", "lua", "glue_lines", "storage port"),
        ("android", "lua", "glue_lines", "core side"),
        ("android", "lua", "glue_lines", "workloads"),
        ("android", "lua", "glue_lines", "build"),
    ]
    assert all(int(r["value"]) > 0 for r in rows)
    head = subprocess.run(
        ["git", "rev-parse", "--short", "HEAD"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()
    assert {r["git_sha"] for r in rows} == {head}
