"""Which of `make`'s legs a branch's changed paths can affect."""

import io
import re
import subprocess
from pathlib import Path

import pytest
from changed_legs import REACHED_BY, legs, main


def test_a_docs_only_change_reaches_only_the_scripts_leg():
    assert legs(["ISSUES.md"]) == ["scripts"]


def test_a_markdown_file_beside_code_every_build_reads_reaches_only_the_scripts_leg():
    assert legs(["contract/README.md"]) == ["scripts"]


def test_a_change_under_android_reaches_scripts_and_android():
    assert legs(["ISSUES.md", "android/app/build.gradle.kts"]) == ["scripts", "android"]


def test_a_change_under_ios_reaches_scripts_and_ios():
    assert legs(["ios/project.yml"]) == ["scripts", "ios"]


@pytest.mark.parametrize(
    "path",
    [
        "scripts/coverage_ios.py",
        "scripts/xcresult_failures.py",
        "scripts/coverage_summary.py",
        "scripts/coverage_lua.py",
        "pyproject.toml",
        "uv.lock",
        ".github/workflows/ci.yml",
    ],
)
def test_a_change_to_what_only_the_ios_leg_runs_reaches_scripts_and_ios(path):
    assert legs([path]) == ["scripts", "ios"]


def test_a_change_under_core_rust_reaches_the_apps_whose_builds_link_it():
    assert legs(["core-rust/src/lib.rs"]) == ["scripts", "android", "ios", "rust"]


@pytest.mark.parametrize("path", ["contract/cases/a.json", "Makefile", "gates.mk"])
def test_a_change_every_build_reads_reaches_every_leg(path):
    assert legs([path]) == ["scripts", "kmp", "android", "ios", "rust", "lua"]


def test_a_change_to_the_bench_targets_reaches_only_the_scripts_leg():
    assert legs(["bench.mk"]) == ["scripts"]


def test_a_change_under_core_kmp_reaches_every_leg_but_rust():
    assert legs(["core-kmp/src/commonMain/sq.kt"]) == ["scripts", "kmp", "android", "ios"]


def test_a_change_under_core_lua_reaches_the_apps_whose_builds_link_it():
    assert legs(["core-lua/src/shared_core/init.lua"]) == ["scripts", "android", "ios", "lua"]


def test_a_change_to_the_lua_cores_jni_bridge_does_not_reach_the_ios_leg():
    assert legs(["core-lua/bridge/jni/lua_bridge.c"]) == ["scripts", "android", "lua"]


def git(*args):
    subprocess.run(["git", *args], check=True, capture_output=True)


def commit(path):
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_text(path)
    git("add", path)
    git("-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", path)
    return subprocess.run(
        ["git", "rev-parse", "HEAD"], check=True, capture_output=True, text=True
    ).stdout.strip()


@pytest.fixture
def repo(tmp_path, monkeypatch):
    monkeypatch.chdir(tmp_path)
    git("init", "-q")
    return tmp_path


def test_prints_the_legs_of_committed_and_untracked_changes_since_the_base(repo):
    base = commit("ISSUES.md")
    commit("ios/project.yml")
    Path("core-rust").mkdir()
    Path("core-rust/lib.rs").write_text("")
    out = io.StringIO()

    main(["--base", base], out)

    assert out.getvalue() == "scripts android ios rust\n"


def test_every_leg_make_test_runs_is_mapped_so_check_changed_cannot_skip_it():
    makefile = (Path(__file__).resolve().parents[2] / "Makefile").read_text()
    test_target = next(line for line in makefile.splitlines() if line.startswith("test:"))
    make_legs = set(re.findall(r"\btest-([a-z]+)\b", test_target)) - {"scripts"}

    assert make_legs - REACHED_BY.keys() == set()


def test_without_a_merge_base_stops_and_names_git_fetch_instead_of_checking_only_scripts(repo):
    git("checkout", "-q", "--orphan", "unrelated")
    unrelated = commit("SPEC.md")
    git("checkout", "-q", "--orphan", "branch")
    git("rm", "-rqf", ".")
    commit("ISSUES.md")

    with pytest.raises(SystemExit, match=f"no merge-base with {unrelated}; run `git fetch origin`"):
        main(["--base", unrelated], io.StringIO())
