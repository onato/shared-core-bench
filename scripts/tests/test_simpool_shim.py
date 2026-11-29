"""`scripts/bin/simpool`, which `session_path` puts on each loop session's PATH."""

import os
import subprocess
from pathlib import Path

SHIM = Path(__file__).resolve().parents[1] / "bin" / "simpool"


def test_runs_the_sim_pool_skills_simpool_with_its_arguments_and_exit_code(tmp_path):
    real = tmp_path / ".claude" / "skills" / "sim-pool" / "scripts" / "simpool"
    real.parent.mkdir(parents=True)
    real.write_text('#!/bin/sh\necho "real simpool: $*"\nexit 3\n')
    real.chmod(0o755)

    run = subprocess.run(
        [str(SHIM), "acquire", "--android"],
        env={**os.environ, "HOME": str(tmp_path)},
        capture_output=True,
        text=True,
    )

    assert (run.returncode, run.stdout) == (3, "real simpool: acquire --android\n")
