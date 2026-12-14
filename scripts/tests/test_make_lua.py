"""The Lua core's make targets, read with `make -n` so nothing runs."""

import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def lua_commands(*targets, is_macos=""):
    dry_run = ["make", "--no-print-directory", "-n", *targets, f"IS_MACOS={is_macos}"]
    run = subprocess.run(dry_run, cwd=ROOT, capture_output=True, text=True, check=True)
    return [line for line in run.stdout.splitlines() if "core-lua" in line]


def test_the_lua_core_tests_run_with_the_busted_installed_for_lua_5_4():
    rocks = "luarocks --lua-version 5.4 --tree lua_modules"

    assert lua_commands("lua-rocks", "test-core", "CORE=lua") == [
        f"cd core-lua && {rocks} install --deps-mode one --only-deps shared-core-dev-1.rockspec",
        "cd core-lua && lua_modules/bin/busted",
    ]


def test_lint_runs_luacheck_with_no_config_to_quiet_a_warning_and_busted_globals_only_in_specs():
    assert lua_commands("lint") == [
        "cd core-lua && lua_modules/bin/luacheck src --no-config --std lua54",
        "cd core-lua && lua_modules/bin/luacheck spec --no-config --std lua54+busted",
    ]


def test_coverage_measures_one_busted_run_then_fails_below_every_line_covered():
    assert lua_commands("coverage") == [
        "cd core-lua && rm -f luacov.stats.out && lua_modules/bin/busted --coverage",
        "cd core-lua && lua_modules/bin/luacov",
        "uv run python scripts/coverage_lua.py core-lua/luacov.report.out --fail-under-lines 100",
    ]


def test_make_test_runs_the_lua_core_tests():
    assert lua_commands("test") == ["cd core-lua && lua_modules/bin/busted"]


def test_on_macos_luarocks_is_pointed_at_the_keg_only_lua_5_4_not_the_default_lua():
    rocks = 'luarocks --lua-version 5.4 --lua-dir "$(brew --prefix lua@5.4)" --tree lua_modules'

    assert lua_commands("lua-rocks", is_macos="Darwin") == [
        f"cd core-lua && {rocks} install --deps-mode one --only-deps shared-core-dev-1.rockspec",
    ]
