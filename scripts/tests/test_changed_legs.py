"""Which of `make`'s legs a branch's changed paths can affect."""

import io

import pytest
from changed_legs import legs, main


def test_a_docs_only_change_reaches_only_the_scripts_leg():
    assert legs(["ISSUES.md"]) == ["scripts"]


def test_a_change_under_android_reaches_scripts_and_android():
    assert legs(["ISSUES.md", "android/app/build.gradle.kts"]) == ["scripts", "android"]


def test_a_change_under_ios_reaches_scripts_and_ios():
    assert legs(["ios/project.yml"]) == ["scripts", "ios"]


@pytest.mark.parametrize(
    "path", ["core-kmp/src/commonMain/sq.kt", "contract/cases/a.json", "Makefile"]
)
def test_a_change_every_build_reads_reaches_every_leg(path):
    assert legs([path]) == ["scripts", "kmp", "android", "ios"]


def test_reads_paths_one_per_line_and_prints_the_legs_on_one_line():
    out = io.StringIO()

    main(io.StringIO("ISSUES.md\nios/project.yml\n"), out)

    assert out.getvalue() == "scripts ios\n"
