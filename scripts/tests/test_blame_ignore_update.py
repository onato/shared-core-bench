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


def make_repo(tmp_path):
    repo = tmp_path / "repo"
    repo.mkdir()
    git(repo, "init", "-q", "-b", "main")
    git(repo, "config", "user.email", "bot@example.com")
    git(repo, "config", "user.name", "bot")
    (repo / IGNORE_REVS).write_text("# Structural commits\n")
    commit(repo, "Initial commit", path=IGNORE_REVS, text="# Structural commits\n")
    return repo


def test_after_a_clean_merge_it_commits_mains_new_structural_commits(tmp_path):
    repo = make_repo(tmp_path)
    git(repo, "switch", "-q", "-c", "pr")
    commit(repo, "The PR's change", path="pr.txt")
    git(repo, "switch", "-q", "main")
    structural = commit(repo, "Structural: extract a helper (#12)", path="main.txt")
    git(repo, "switch", "-q", "pr")
    git(repo, "merge", "-q", "--no-edit", "main")

    status = blame_ignore_update.main(repo)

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


def test_during_a_conflicted_merge_it_only_stages_them_reading_merge_head(tmp_path):
    repo = make_repo(tmp_path)
    git(repo, "switch", "-q", "-c", "pr")
    commit(repo, "The PR's change", path="shared.txt", text="pr")
    git(repo, "switch", "-q", "main")
    structural = commit(repo, "Structural: move a file (#13)", path="shared.txt", text="main")
    git(repo, "switch", "-q", "pr")
    subprocess.run(["git", "-C", str(repo), "merge", "-q", "main"], capture_output=True)
    head = git(repo, "rev-parse", "HEAD")

    status = blame_ignore_update.main(repo)

    assert status == 0
    assert git(repo, "rev-parse", "HEAD") == head
    assert IGNORE_REVS in git(repo, "diff", "--cached", "--name-only").split()
    assert structural in (repo / IGNORE_REVS).read_text()


def test_it_changes_nothing_when_no_structural_commit_is_missing(tmp_path):
    repo = make_repo(tmp_path)
    structural = commit(repo, "Structural: rename (#14)", path="main.txt")
    commit(repo, "List it", path=IGNORE_REVS, text=f"# Structural: rename (#14)\n{structural}\n")
    head = git(repo, "rev-parse", "HEAD")

    status = blame_ignore_update.main(repo)

    assert (status, git(repo, "rev-parse", "HEAD"), git(repo, "status", "--porcelain")) == (
        0,
        head,
        "",
    )
