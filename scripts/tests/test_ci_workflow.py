from pathlib import Path

CI = Path(__file__).resolve().parents[2] / ".github" / "workflows" / "ci.yml"


def test_a_new_push_to_a_pr_cancels_its_older_run_but_a_push_to_main_never_does():
    # By commit for a push: a group keeps one pending run, so a shared one would drop main's.
    assert (
        "concurrency:\n"
        "  group: ci-${{ github.event.pull_request.number || github.sha }}\n"
        "  cancel-in-progress: ${{ github.event_name == 'pull_request' }}\n"
    ) in CI.read_text()
