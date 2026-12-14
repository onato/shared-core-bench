"""The C bridge's coverage gate, read from `llvm-cov export -summary-only`."""

import json

from coverage_llvm import main


def gate(tmp_path, covered, count):
    export = tmp_path / "coverage.json"
    export.write_text(
        json.dumps({"data": [{"totals": {"lines": {"count": count, "covered": covered}}}]})
    )
    return main([str(export), "--fail-under-lines", "100"])


def test_an_export_with_every_line_covered_passes_and_prints_the_lines(tmp_path, capsys):
    code = gate(tmp_path, covered=3, count=3)

    assert (code, capsys.readouterr().out) == (0, "coverage-llvm: 3/3 lines (100.0%)\n")


def test_an_export_with_a_missed_line_fails(tmp_path):
    assert gate(tmp_path, covered=2, count=3) == 1


def test_an_export_that_measured_no_lines_fails_instead_of_passing_an_empty_bridge(
    tmp_path, capsys
):
    code = gate(tmp_path, covered=0, count=0)

    assert (code, capsys.readouterr().out) == (1, "coverage-llvm: no lines measured\n")
