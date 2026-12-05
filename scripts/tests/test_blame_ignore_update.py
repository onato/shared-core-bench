"""The Ralph loop's `update_hook`: main's new structural commits in `.git-blame-ignore-revs`."""

import subprocess

import blame_ignore_update

IGNORE_REVS = ".git-blame-ignore-revs"


def git(repo, *args):
    return subprocess.run(
        ["git", "-C", str(repo), *args], check=True, capture_output=True, text=True
    ).stdout.strip()


def commit(repo, subject, path="file.txt", text=None):
    (repo / path).write_text(text if text is not None else subject)
    git(repo, "add", path)
    git(repo, "commit", "-q", "-m", subject)
    return git(repo, "rev-parse", "HEAD")


class FakeGh:
    """`gh` as the hook sees it: whether the updated PR is approved, and what it was asked."""

    def __init__(self, approved=False):
        self.approved = approved
        self.calls = []
        self.open_heads = set()

    def __call__(self, *args):
        self.calls.append(list(args))
        if args[:2] == ("pr", "create"):
            self.open_heads.add(args[args.index("--head") + 1])
        if args[:2] != ("pr", "list"):
            return ""
        if "--head" in args:
            answer = "1" if args[args.index("--head") + 1] in self.open_heads else "0"
        else:
            answer = str(self.approved).lower()
        return answer + "\n"  # as gh prints it


def make_repo(tmp_path):
    """A checkout whose `origin` is a bare repo, as the loop's update worktree has."""
    origin = tmp_path / "origin.git"
    git(tmp_path, "init", "-q", "--bare", "-b", "main", str(origin))
    repo = tmp_path / "repo"
    git(tmp_path, "clone", "-q", str(origin), str(repo))
    git(repo, "config", "user.email", "bot@example.com")
    git(repo, "config", "user.name", "bot")
    git(repo, "switch", "-q", "-c", "main")
    commit(repo, "Initial commit", path=IGNORE_REVS, text="# Structural commits\n")
    git(repo, "push", "-q", "origin", "main")
    return repo


def merge_structural_into_pr(repo, subject="Structural: extract a helper (#12)"):
    """A PR branch, then a structural commit on origin's main, then main merged into the PR."""
    git(repo, "switch", "-q", "-c", "pr")
    commit(repo, "The PR's change", path="pr.txt")
    git(repo, "switch", "-q", "main")
    structural = commit(repo, subject, path="main.txt")
    git(repo, "push", "-q", "origin", "main")
    git(repo, "switch", "-q", "pr")
    git(repo, "merge", "-q", "--no-edit", "origin/main")
    return structural


def opened(gh):
    return [call for call in gh.calls if call[:2] != ["pr", "list"]]


def test_after_a_clean_merge_it_commits_mains_new_structural_commits(tmp_path):
    repo = make_repo(tmp_path)
    structural = merge_structural_into_pr(repo)

    status = blame_ignore_update.main(repo, FakeGh())

    assert status == 0
    assert (
        (repo / IGNORE_REVS)
        .read_text()
        .endswith(f"\n# Structural: extract a helper (#12)\n{structural}\n")
    )
    assert git(repo, "status", "--porcelain") == ""
    assert (
        git(repo, "log", "-1", "--format=%s") == "Ignore main's new structural commits in git blame"
    )


def test_it_opens_a_pr_listing_them_on_main_and_merges_it_when_green(tmp_path):
    repo = make_repo(tmp_path)
    structural = merge_structural_into_pr(repo)
    gh = FakeGh()

    blame_ignore_update.main(repo, gh)

    listing = git(repo, "show", "origin/blame-ignore-12:" + IGNORE_REVS)
    assert listing == (
        f"# Structural commits\n\n# Structural: extract a helper (#12)\n{structural}"
    )
    assert git(repo, "rev-parse", "origin/blame-ignore-12^") == git(
        repo, "rev-parse", "origin/main"
    )
    create, merge = opened(gh)
    assert create[:7] == [
        "pr",
        "create",
        "--base",
        "main",
        "--head",
        "blame-ignore-12",
        "--title",
    ]
    assert create[7] == "chore: list #12 in .git-blame-ignore-revs"
    assert merge == ["pr", "merge", "blame-ignore-12", "--auto", "--squash"]


def test_during_a_conflicted_merge_it_only_stages_them_reading_merge_head(tmp_path):
    repo = make_repo(tmp_path)
    git(repo, "switch", "-q", "-c", "pr")
    commit(repo, "The PR's change", path="shared.txt", text="pr")
    git(repo, "switch", "-q", "main")
    structural = commit(repo, "Structural: move a file (#13)", path="shared.txt", text="main")
    git(repo, "push", "-q", "origin", "main")
    git(repo, "switch", "-q", "pr")
    subprocess.run(["git", "-C", str(repo), "merge", "-q", "origin/main"], capture_output=True)
    head = git(repo, "rev-parse", "HEAD")

    status = blame_ignore_update.main(repo, FakeGh())

    assert status == 0
    assert git(repo, "rev-parse", "HEAD") == head
    assert IGNORE_REVS in git(repo, "diff", "--cached", "--name-only").split()
    assert structural in (repo / IGNORE_REVS).read_text()


def test_it_changes_nothing_when_no_structural_commit_is_missing(tmp_path):
    repo = make_repo(tmp_path)
    structural = commit(repo, "Structural: rename (#14)", path="main.txt")
    commit(repo, "List it", path=IGNORE_REVS, text=f"# Structural: rename (#14)\n{structural}\n")
    head = git(repo, "rev-parse", "HEAD")
    gh = FakeGh()

    status = blame_ignore_update.main(repo, gh)

    assert (status, git(repo, "rev-parse", "HEAD"), git(repo, "status", "--porcelain")) == (
        0,
        head,
        "",
    )
    assert gh.calls == []


def test_a_later_update_opens_no_second_listing_pr(tmp_path):
    repo = make_repo(tmp_path)
    merge_structural_into_pr(repo)
    gh = FakeGh()
    blame_ignore_update.main(repo, gh)
    git(repo, "switch", "-q", "-c", "other", "origin/main^")
    commit(repo, "Another PR's change", path="other.txt")
    git(repo, "merge", "-q", "--no-edit", "origin/main")

    blame_ignore_update.main(repo, gh)

    assert [call[:2] for call in opened(gh)] == [["pr", "create"], ["pr", "merge"]]


def test_it_opens_the_listing_pr_again_once_the_first_was_closed_unmerged(tmp_path):
    repo = make_repo(tmp_path)
    merge_structural_into_pr(repo)
    blame_ignore_update.main(repo, FakeGh())
    git(repo, "reset", "-q", "--hard", "HEAD~2")
    git(repo, "merge", "-q", "--no-edit", "origin/main")
    gh = FakeGh()

    blame_ignore_update.main(repo, gh)

    assert [call[:2] for call in opened(gh)] == [["pr", "create"], ["pr", "merge"]]


def test_once_main_lists_them_it_opens_no_listing_pr_and_lists_them_on_the_branch(tmp_path):
    repo = make_repo(tmp_path)
    structural = merge_structural_into_pr(repo)
    git(repo, "switch", "-q", "main")
    listing = f"# Structural commits\n\n# Structural: extract a helper (#12)\n{structural}\n"
    commit(repo, "chore: list #12 in .git-blame-ignore-revs (#13)", path=IGNORE_REVS, text=listing)
    git(repo, "push", "-q", "origin", "main")
    git(repo, "switch", "-q", "pr")
    gh = FakeGh()

    status = blame_ignore_update.main(repo, gh)

    assert (status, opened(gh)) == (0, [])
    assert structural in (repo / IGNORE_REVS).read_text()


def test_on_an_approved_pr_it_adds_nothing_so_the_update_keeps_the_approval(tmp_path):
    repo = make_repo(tmp_path)
    merge_structural_into_pr(repo)
    merged = git(repo, "rev-parse", "HEAD")
    gh = FakeGh(approved=True)

    blame_ignore_update.main(repo, gh)

    assert (git(repo, "rev-parse", "HEAD"), git(repo, "status", "--porcelain")) == (merged, "")
    assert ["pr", "create"] in [call[:2] for call in gh.calls]
