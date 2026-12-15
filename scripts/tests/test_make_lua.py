"""The Lua core's make targets, read with `make -n` so nothing runs."""

import os
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
ROCKS = "luarocks --lua-version 5.4 --tree lua_modules"
CJSON_ROCKSPEC = (
    "https://raw.githubusercontent.com/openresty/lua-cjson/2.1.0.14/lua-cjson-2.1.0.14-1.rockspec"
)
BRIDGE = "core-lua/bridge"
IN_BUILD = f"cd {BRIDGE}/build &&"
PROFILED = "-Wall -Wextra -Werror -fprofile-instr-generate"
INCLUDES = "-I.. -I../../vendor/lua"
BRIDGE_TESTS = [
    f"rm -rf {BRIDGE}/build && mkdir {BRIDGE}/build",
    f"{IN_BUILD} clang {PROFILED} -fcoverage-mapping -D_FORTIFY_SOURCE=0 {INCLUDES} -c ../*.c",
    f"{IN_BUILD} clang {PROFILED} {INCLUDES} *.o ../tests/*.c ../../vendor/build/libvendor.a"
    " -lm -lpthread -ldl -o tests",
    f"{IN_BUILD} LLVM_PROFILE_FILE=tests.profraw ./tests ../../shared-core-dev-1.rockspec"
    " ../../src ../tests/cores",
]


def lua_commands(*targets, stamp, is_macos="", bridge=False):
    dry_run = ["make", "--no-print-directory", "-n", *targets, f"IS_MACOS={is_macos}"]
    # The Makefile stands in for the vendored library: it exists, and with no sources it is never
    # out of date, so a dry run prints the same whether or not the library has been built.
    dry_run += [f"LUA_ROCKS_STAMP={stamp}", "VENDOR_LIB=Makefile", "VENDOR_SOURCES="]
    run = subprocess.run(dry_run, cwd=ROOT, capture_output=True, text=True, check=True)
    lines = [line for line in run.stdout.splitlines() if "core-lua" in line or "touch" in line]
    return [line for line in lines if (BRIDGE in line) == bridge]


@pytest.fixture
def installed(tmp_path):
    """A stamp newer than the rockspec: the rocks are up to date."""
    stamp = tmp_path / "installed"
    stamp.touch()
    return stamp


@pytest.fixture
def missing(tmp_path):
    return tmp_path / "missing"


@pytest.fixture
def stale(tmp_path):
    """A stamp older than the rockspec: a pin was added since the rocks were installed."""
    stamp = tmp_path / "stale"
    stamp.touch()
    os.utime(stamp, (0, 0))
    return stamp


def test_the_lua_core_tests_first_install_the_rocks_a_fresh_worktree_lacks(missing):
    assert lua_commands("test-core", "CORE=lua", stamp=missing) == [
        f"cd core-lua && {ROCKS} install --deps-mode one {CJSON_ROCKSPEC}",
        f"cd core-lua && {ROCKS} install --deps-mode one --only-deps shared-core-dev-1.rockspec",
        f"touch {missing}",
        "cd core-lua && lua_modules/bin/busted",
    ]


def test_the_lua_core_tests_reinstall_the_rocks_once_the_rockspec_is_newer(stale):
    assert lua_commands("test-core", "CORE=lua", stamp=stale) == [
        f"cd core-lua && {ROCKS} install --deps-mode one {CJSON_ROCKSPEC}",
        f"cd core-lua && {ROCKS} install --deps-mode one --only-deps shared-core-dev-1.rockspec",
        f"touch {stale}",
        "cd core-lua && lua_modules/bin/busted",
    ]


def test_lint_runs_luacheck_with_no_config_to_quiet_a_warning_and_busted_globals_only_in_specs(
    installed,
):
    assert lua_commands("lint", stamp=installed) == [
        "cd core-lua && lua_modules/bin/luacheck src --no-config --std lua54",
        "cd core-lua && lua_modules/bin/luacheck spec --no-config --std lua54+busted",
    ]


def test_coverage_measures_one_busted_run_then_fails_below_every_line_covered(installed):
    assert lua_commands("coverage", stamp=installed) == [
        "cd core-lua && rm -f luacov.stats.out && lua_modules/bin/busted --coverage",
        "cd core-lua && lua_modules/bin/luacov",
        "uv run python scripts/coverage_lua.py core-lua/luacov.report.out --fail-under-lines 100",
    ]


def test_make_test_runs_the_lua_core_tests(installed):
    assert lua_commands("test", stamp=installed) == ["cd core-lua && lua_modules/bin/busted"]


def test_on_macos_luarocks_is_pointed_at_the_keg_only_lua_5_4_not_the_default_lua(missing):
    rocks = 'luarocks --lua-version 5.4 --lua-dir "$(brew --prefix lua@5.4)" --tree lua_modules'

    assert lua_commands("lua-rocks", stamp=missing, is_macos="Darwin") == [
        f"cd core-lua && {rocks} install --deps-mode one {CJSON_ROCKSPEC}",
        f"cd core-lua && {rocks} install --deps-mode one --only-deps shared-core-dev-1.rockspec",
        f"touch {missing}",
    ]


def test_lint_first_installs_the_rocks_a_fresh_worktree_lacks(missing):
    assert lua_commands("lint", stamp=missing) == [
        f"cd core-lua && {ROCKS} install --deps-mode one {CJSON_ROCKSPEC}",
        f"cd core-lua && {ROCKS} install --deps-mode one --only-deps shared-core-dev-1.rockspec",
        f"touch {missing}",
        "cd core-lua && lua_modules/bin/luacheck src --no-config --std lua54",
        "cd core-lua && lua_modules/bin/luacheck spec --no-config --std lua54+busted",
    ]


def test_coverage_first_installs_the_rocks_a_fresh_worktree_lacks(missing):
    assert lua_commands("coverage", stamp=missing) == [
        f"cd core-lua && {ROCKS} install --deps-mode one {CJSON_ROCKSPEC}",
        f"cd core-lua && {ROCKS} install --deps-mode one --only-deps shared-core-dev-1.rockspec",
        f"touch {missing}",
        "cd core-lua && rm -f luacov.stats.out && lua_modules/bin/busted --coverage",
        "cd core-lua && lua_modules/bin/luacov",
        "uv run python scripts/coverage_lua.py core-lua/luacov.report.out --fail-under-lines 100",
    ]


def test_the_lua_core_tests_build_the_bridge_for_coverage_and_run_its_c_tests(installed):
    assert lua_commands("test-core", "CORE=lua", stamp=installed, bridge=True) == BRIDGE_TESTS


def test_coverage_runs_llvm_cov_on_the_bridge_and_fails_below_its_line_and_branch_gates(installed):
    profile = "-instr-profile=tests.profdata"

    assert lua_commands("coverage", stamp=installed, bridge=True) == [
        *BRIDGE_TESTS,
        f"{IN_BUILD} $(clang -print-prog-name=llvm-profdata) merge tests.profraw -o tests.profdata",
        f"{IN_BUILD} $(clang -print-prog-name=llvm-cov) report tests {profile}",
        f"{IN_BUILD} $(clang -print-prog-name=llvm-cov) export tests {profile} -summary-only"
        " > coverage.json",
        f"uv run python scripts/coverage_llvm.py {BRIDGE}/build/coverage.json"
        " --fail-under-lines 100 --fail-under-branches 95",
    ]
