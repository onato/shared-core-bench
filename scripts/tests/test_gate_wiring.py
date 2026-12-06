"""The gates reach the build: an unowned file that wires them in can't quietly drop one."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MAKEFILE = (ROOT / "Makefile").read_text()
GATES = (ROOT / "gates.mk").read_text()
APP_BUILD = (ROOT / "android/app/build.gradle.kts").read_text()


def missing_wiring(makefile, gates, app_build):
    problems = []
    if "include gates.mk" not in makefile.splitlines():
        problems.append("the Makefile does not include gates.mk")
    for variable in re.findall(r"^(\w+) :=", gates, re.MULTILINE):
        if f"$({variable})" not in makefile:
            problems.append(f"the Makefile never uses {variable}")
    if 'id("coverage-gate")' not in app_build:
        problems.append("the app does not apply coverage-gate")
    return problems


def test_the_repo_wires_in_every_gate():
    assert missing_wiring(MAKEFILE, GATES, APP_BUILD) == []


def test_a_makefile_that_does_not_include_the_gates_is_caught():
    makefile = MAKEFILE.replace("include gates.mk\n", "")

    assert "the Makefile does not include gates.mk" in missing_wiring(makefile, GATES, APP_BUILD)


def test_an_app_build_that_does_not_apply_the_coverage_gate_is_caught():
    app_build = APP_BUILD.replace('    id("coverage-gate")\n', "")

    assert "the app does not apply coverage-gate" in missing_wiring(MAKEFILE, GATES, app_build)


def test_a_makefile_recipe_that_drops_a_gate_variable_is_caught():
    makefile = MAKEFILE.replace("$(CLIPPY_FLAGS)", "")

    assert "the Makefile never uses CLIPPY_FLAGS" in missing_wiring(makefile, GATES, APP_BUILD)
