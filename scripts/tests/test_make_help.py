"""`make help` is where `CLAUDE.md` sends a session for the list of targets."""

import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def test_make_help_lists_a_target_by_name_beside_its_description():
    run = subprocess.run(
        ["make", "--no-print-directory", "help"], cwd=ROOT, capture_output=True, text=True
    )

    assert [line.split()[0] for line in run.stdout.splitlines() if "legs the branch" in line] == [
        "check-changed"
    ]
