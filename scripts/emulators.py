"""Issue emulators for the Ralph loop's `cleanup_list` and `cleanup_prune`, through `simpool`.

`list` prints each issue that has an `scb-<n>` emulator; `prune <n>` deletes that issue's one.
"""

import os
import re
import subprocess
import sys
from collections.abc import Callable
from pathlib import Path

ISSUE_EMULATOR = re.compile(r"^issue\s+scb-(\d+)\s", re.MULTILINE)


def simpool(environ: dict[str, str]) -> Path:
    default = f"{environ['HOME']}/.claude/skills/sim-pool"
    return Path(environ.get("SIM_POOL_SKILL", default)) / "scripts" / "simpool"


def main(
    argv: list[str],
    environ: dict[str, str],
    run: Callable[..., subprocess.CompletedProcess],
) -> int:
    tool = simpool(environ)
    if argv == ["list"]:
        if tool.exists():
            status = run([str(tool), "status"], capture_output=True, text=True)
            for issue in ISSUE_EMULATOR.findall(status.stdout):
                print(issue)
        return 0
    name = f"scb-{argv[1]}"
    done = run([str(tool), "prune", name], capture_output=True, text=True)
    # simpool exits 0 when it keeps a leased emulator, so only its message says it was deleted.
    if f"simpool: deleted {name} " in done.stderr:
        return 0
    print(done.stderr.strip() or f"simpool prune {name} exited {done.returncode}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:], dict(os.environ), subprocess.run))
