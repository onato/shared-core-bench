"""The Ralph loop's `update_hook`: once `main` is merged into a PR's branch, list main's new
`Structural:` squash commits in `.git-blame-ignore-revs`.

Runs in the update's worktree. After a clean merge it commits the entries; during a conflicted
merge it only stages them, and the loop's merge commit takes them.
"""

import subprocess
import sys
from pathlib import Path

import blame_ignore_revs

IGNORE_REVS = ".git-blame-ignore-revs"


def git(repo: Path, *args: str, check: bool = True) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", "-C", str(repo), *args], check=check, capture_output=True, text=True
    )


def main(repo: Path) -> int:
    merging = git(repo, "rev-parse", "-q", "--verify", "MERGE_HEAD", check=False).returncode == 0
    # Mid-merge, HEAD doesn't hold main's commits yet; MERGE_HEAD does.
    heads = ["HEAD", "MERGE_HEAD"] if merging else ["HEAD"]
    log = git(repo, "log", "--format=%H %s", *heads).stdout
    revs = repo / IGNORE_REVS
    missing = blame_ignore_revs.missing(log, revs.read_text())
    if not missing:
        return 0
    revs.write_text(
        revs.read_text() + "".join(f"\n# {line[41:]}\n{line[:40]}\n" for line in missing)
    )
    git(repo, "add", IGNORE_REVS)
    if not merging:
        git(repo, "commit", "-q", "-m", "Ignore main's new structural commits in git blame")
    return 0


if __name__ == "__main__":
    sys.exit(main(Path.cwd()))
