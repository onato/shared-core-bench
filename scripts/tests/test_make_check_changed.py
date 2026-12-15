"""`make check-changed`: the local gates for only the legs a branch's changes reach."""

import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]


@pytest.mark.parametrize(
    ("is_macos", "targets"),
    [
        ("", "lint-scripts test-scripts coverage-scripts"),
        (
            "Darwin",
            "sim-udid lint-scripts lint-ios test-scripts coverage-scripts test-ios coverage-ios",
        ),
    ],
)
def test_lints_every_leg_given_before_testing_any_and_ios_only_on_macos(is_macos, targets):
    run = subprocess.run(
        [
            "make",
            "--no-print-directory",
            "-n",
            "check-changed",
            "CHANGED_LEGS=scripts ios",
            f"IS_MACOS={is_macos}",
        ],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    assert run.stdout.splitlines()[0].split(" ", 1)[1] == targets


def test_without_a_merge_base_stops_and_names_git_fetch_instead_of_checking_only_scripts():
    run = subprocess.run(
        ["make", "--no-print-directory", "-n", "check-changed", "BASE_REF=no-such-ref"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    assert (run.returncode, run.stderr.strip().split("*** ")[-1]) == (
        2,
        "check-changed: no merge-base with no-such-ref; run `git fetch origin`.  Stop.",
    )
