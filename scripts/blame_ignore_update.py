"""The Ralph loop's `update_hook`: once `main` is merged into a PR's branch, list main's new
`Structural:` squash commits in `.git-blame-ignore-revs`.

Runs in the update's worktree. Main's own copy gets the entries through a PR of their own, opened
once and merged when green. After a clean merge the hook commits the entries; during a conflicted
merge it only stages them, and the loop's merge commit takes them.
"""

import os
import re
import subprocess
import sys
import tempfile
from collections.abc import Callable
from pathlib import Path

import blame_ignore_revs

IGNORE_REVS = ".git-blame-ignore-revs"
MAIN = "origin/main"
LISTING_BODY = """\
`main` has `Structural:` squash commits that `{file}` doesn't list yet, so every PR updated \
from `main` fails `test_every_structural_commit_before_this_one_is_in_git_blame_ignore_revs` in \
`ci`. The Ralph loop's `update_hook` (`scripts/blame_ignore_update.py`) opened this PR, so that \
a PR the owner has approved takes the listing with a clean update from `main` and keeps the \
approval.

## Evidence

No new behaviour: only `git blame` reads the file.

## Merge Danger

**Door:** two-way

**Blast Radius:** none

## Size

{size} / 400
coverage-exclusions: none

🤖 Generated with [Claude Code](https://claude.com/claude-code)
"""


def git(
    repo: Path, *args: str, check: bool = True, input: str | None = None, **env: str
) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", "-C", str(repo), *args],
        check=check,
        capture_output=True,
        text=True,
        input=input,
        env={**os.environ, **env} if env else None,
    )


def entries(missing: list[str]) -> str:
    return "".join(f"\n# {line[41:]}\n{line[:40]}\n" for line in missing)


def open_listing_pr(repo: Path, gh: Callable[..., str]) -> None:
    """A commit on main adding what main's own copy is missing, pushed and opened as a PR."""
    listed = git(repo, "show", f"{MAIN}:{IGNORE_REVS}").stdout
    missing = blame_ignore_revs.missing(git(repo, "log", "--format=%H %s", MAIN).stdout, listed)
    if not missing:
        return
    numbers = [re.search(r"#(\d+)\)$", line).group(1) for line in reversed(missing)]
    branch = f"blame-ignore-{numbers[-1]}"
    query = ("pr", "list", "--state", "open", "--head", branch, "--json", "number")
    if gh(*query, "--jq", "length").strip() != "0":
        return
    blob = git(repo, "hash-object", "-w", "--stdin", input=listed + entries(missing)).stdout.strip()
    with tempfile.TemporaryDirectory() as tmp:
        index = {"GIT_INDEX_FILE": str(Path(tmp) / "index")}
        git(repo, "read-tree", MAIN, **index)
        git(repo, "update-index", "--cacheinfo", f"100644,{blob},{IGNORE_REVS}", **index)
        tree = git(repo, "write-tree", **index).stdout.strip()
    title = f"chore: list {', '.join(f'#{n}' for n in numbers)} in {IGNORE_REVS}"
    listing = git(repo, "commit-tree", tree, "-p", MAIN, "-m", title).stdout.strip()
    # Forced: a listing PR closed unmerged leaves its branch behind.
    git(repo, "push", "-q", "--force", "origin", f"{listing}:refs/heads/{branch}")
    body = LISTING_BODY.format(file=IGNORE_REVS, size=3 * len(missing))
    gh("pr", "create", "--base", "main", "--head", branch, "--title", title, "--body", body)
    gh("pr", "merge", branch, "--auto", "--squash")


def approved(repo: Path, gh: Callable[..., str]) -> bool:
    """Whether the owner approved the PR being updated. A commit of the hook's own would dismiss
    that approval, where an update holding only main's commits keeps it."""
    tip = git(repo, "rev-parse", "ORIG_HEAD").stdout.strip()  # the branch before main came in
    query = ("pr", "list", "--state", "open", "--search", tip, "--json", "latestReviews")
    jq = '[.[0].latestReviews[]? | select(.state == "APPROVED")] | length > 0'
    return gh(*query, "--jq", jq).strip() == "true"


def main(repo: Path, gh: Callable[..., str]) -> int:
    merging = git(repo, "rev-parse", "-q", "--verify", "MERGE_HEAD", check=False).returncode == 0
    # Mid-merge, HEAD doesn't hold main's commits yet; MERGE_HEAD does.
    heads = ["HEAD", "MERGE_HEAD"] if merging else ["HEAD"]
    log = git(repo, "log", "--format=%H %s", *heads).stdout
    revs = repo / IGNORE_REVS
    missing = blame_ignore_revs.missing(log, revs.read_text())
    if not missing:
        return 0
    open_listing_pr(repo, gh)
    if approved(repo, gh):
        return 0
    revs.write_text(revs.read_text() + entries(missing))
    git(repo, "add", IGNORE_REVS)
    if not merging:
        git(repo, "commit", "-q", "-m", "Ignore main's new structural commits in git blame")
    return 0


if __name__ == "__main__":
    sys.exit(
        main(
            Path.cwd(),
            lambda *args: (
                subprocess.run(["gh", *args], check=True, capture_output=True, text=True).stdout
            ),
        )
    )
