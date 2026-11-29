"""The loop's `cleanup_list` and `cleanup_prune` commands: issue emulators through `simpool`."""

import subprocess

import emulators

STATUS = """size:   3 per runtime
QA Pool 1  C4E61BAD-979C-43C2-A62A-E969D61FA3F1  iOS 26.5  Booted    free
issue      scb-269  emulator-5554  free  for '#269 bench matrix', 0d old, 2.5 GB
issue      scb-327  -              free  for '#327 bench rerun', 1d old, 3.1 GB
"""


def fake_simpool(tmp_path, stdout="", stderr="", returncode=0):
    simpool = tmp_path / "sim-pool" / "scripts" / "simpool"
    simpool.parent.mkdir(parents=True)
    simpool.touch()
    calls = []

    def run(args, **kwargs):
        calls.append(args)
        return subprocess.CompletedProcess(args, returncode, stdout, stderr)

    return {"SIM_POOL_SKILL": str(tmp_path / "sim-pool"), "HOME": str(tmp_path)}, run, calls


def test_list_prints_each_issue_with_an_emulator(tmp_path, capsys):
    environ, run, calls = fake_simpool(tmp_path, stdout=STATUS)

    status = emulators.main(["list"], environ, run)

    assert (status, capsys.readouterr().out) == (0, "269\n327\n")
    assert calls == [[str(tmp_path / "sim-pool" / "scripts" / "simpool"), "status"]]


def test_list_prints_nothing_without_simpool(tmp_path, capsys):
    status = emulators.main(["list"], {"HOME": str(tmp_path)}, run=None)

    assert (status, capsys.readouterr().out) == (0, "")


def test_prune_deletes_the_issues_emulator(tmp_path, capsys):
    environ, run, calls = fake_simpool(tmp_path, stderr="simpool: deleted scb-269 (2.5 GB)\n")

    status = emulators.main(["prune", "269"], environ, run)

    assert status == 0
    assert calls == [[str(tmp_path / "sim-pool" / "scripts" / "simpool"), "prune", "scb-269"]]


def test_prune_fails_with_simpools_reason_when_it_keeps_the_emulator(tmp_path, capsys):
    environ, run, _ = fake_simpool(tmp_path, stderr="simpool: keeping scb-269: leased\n")

    status = emulators.main(["prune", "269"], environ, run)

    assert (status, capsys.readouterr().err) == (1, "simpool: keeping scb-269: leased\n")
