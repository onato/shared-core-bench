"""The C bridge's coverage gate, read from `llvm-cov export -summary-only`."""

import json

from coverage_llvm import main


def gate(tmp_path, covered, count, covered_branches=4, branches=4):
    totals = {
        "lines": {"count": count, "covered": covered},
        "branches": {"count": branches, "covered": covered_branches},
    }
    export = tmp_path / "coverage.json"
    export.write_text(json.dumps({"data": [{"totals": totals}]}))
    return main([str(export), "--fail-under-lines", "100", "--fail-under-branches", "95"])


def test_an_export_with_every_line_and_branch_covered_passes_and_prints_both(tmp_path, capsys):
    code = gate(tmp_path, covered=3, count=3)

    assert (code, capsys.readouterr().out) == (
        0,
        "coverage-llvm: 3/3 lines (100.0%), 4/4 branches (100.0%)\n",
    )


def test_an_export_with_a_missed_line_fails(tmp_path):
    assert gate(tmp_path, covered=2, count=3) == 1


def test_an_export_that_measured_no_lines_fails_instead_of_passing_an_empty_bridge(
    tmp_path, capsys
):
    code = gate(tmp_path, covered=0, count=0)

    assert (code, capsys.readouterr().out) == (1, "coverage-llvm: no lines measured\n")


def test_an_export_with_every_line_but_half_the_branches_fails_and_prints_both(tmp_path, capsys):
    code = gate(tmp_path, covered=3, count=3, covered_branches=1, branches=2)

    assert (code, capsys.readouterr().out) == (
        1,
        "coverage-llvm: 3/3 lines (100.0%), 1/2 branches (50.0%)\n",
    )


def test_an_export_with_no_branches_passes(tmp_path, capsys):
    code = gate(tmp_path, covered=3, count=3, covered_branches=0, branches=0)

    assert (code, capsys.readouterr().out) == (
        0,
        "coverage-llvm: 3/3 lines (100.0%), 0/0 branches (100.0%)\n",
    )
