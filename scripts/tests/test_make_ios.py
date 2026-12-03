"""`make test-ios`'s and `make coverage-ios`'s guards: they run only on a leased simulator."""

import re
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]


@pytest.mark.parametrize("target", ["test-ios", "coverage-ios"])
def test_without_a_simulator_stops_and_names_simpool_acquire(target):
    run = subprocess.run(
        ["make", "--no-print-directory", target, "SIM_UDID="],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    assert (run.returncode, run.stderr.splitlines()[0]) == (
        2,
        f"{target}: set SIM_UDID to a simulator from `simpool acquire`",
    )


def test_make_test_on_macos_checks_sim_udid_before_any_other_leg():
    run = subprocess.run(
        ["make", "--no-print-directory", "-n", "test", "SIM_UDID=", "IS_MACOS=Darwin"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    assert "SIM_UDID" in run.stdout.splitlines()[0]


def schemes():
    section = (ROOT / "ios/project.yml").read_text().split("\nschemes:\n")[1]
    return re.findall(r"^  (\w+):$", section, flags=re.MULTILINE)


@pytest.mark.parametrize("scheme", schemes())
def test_make_test_ios_compiles_every_scheme_in_project_yml_on_the_simulator(scheme):
    run = subprocess.run(
        ["make", "--no-print-directory", "-n", "test-ios", "SIM_UDID=sim-1"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    assert any(
        re.search(r"xcodebuild (test|build-for-testing) ", line)
        and f"-scheme {scheme} " in line
        and "id=sim-1" in line
        for line in run.stdout.replace("\\\n", " ").splitlines()
    )
