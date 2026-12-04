"""Which of `make`'s legs a branch's changed paths can affect."""

import io
import re
from pathlib import Path

import pytest
from changed_legs import REACHED_BY, legs, main


def test_a_docs_only_change_reaches_only_the_scripts_leg():
    assert legs(["ISSUES.md"]) == ["scripts"]


def test_a_change_under_android_reaches_scripts_and_android():
    assert legs(["ISSUES.md", "android/app/build.gradle.kts"]) == ["scripts", "android"]


def test_a_change_under_ios_reaches_scripts_and_ios():
    assert legs(["ios/project.yml"]) == ["scripts", "ios"]


def test_a_change_under_core_rust_reaches_scripts_and_rust():
    assert legs(["core-rust/src/lib.rs"]) == ["scripts", "rust"]


@pytest.mark.parametrize("path", ["contract/cases/a.json", "Makefile"])
def test_a_change_every_build_reads_reaches_every_leg(path):
    assert legs([path]) == ["scripts", "kmp", "android", "ios", "rust"]


def test_a_change_under_core_kmp_reaches_every_leg_but_rust():
    assert legs(["core-kmp/src/commonMain/sq.kt"]) == ["scripts", "kmp", "android", "ios"]


def test_reads_paths_one_per_line_and_prints_the_legs_on_one_line():
    out = io.StringIO()

    main(io.StringIO("ISSUES.md\nios/project.yml\n"), out)

    assert out.getvalue() == "scripts ios\n"


def test_every_leg_make_test_runs_is_mapped_so_check_changed_cannot_skip_it():
    makefile = (Path(__file__).resolve().parents[2] / "Makefile").read_text()
    test_target = next(line for line in makefile.splitlines() if line.startswith("test:"))
    make_legs = set(re.findall(r"\btest-([a-z]+)\b", test_target)) - {"scripts"}

    assert make_legs - REACHED_BY.keys() == set()
