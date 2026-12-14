"""The Lua core's coverage gate, read from luacov's report."""

from coverage_lua import main

# The end of a luacov.report.out, after its per-file listings.
SUMMARY = (
    "File                     Hits Missed Coverage\n"
    "---------------------------------------------\n"
    "src/shared_core/init.lua {hits}    {missed}      83.33%\n"
    "---------------------------------------------\n"
    "Total                    {hits}    {missed}      83.33%\n"
)


def gate(tmp_path, hits, missed):
    report = tmp_path / "luacov.report.out"
    report.write_text(SUMMARY.format(hits=hits, missed=missed))
    return main([str(report), "--fail-under-lines", "100"])


def test_a_report_with_every_line_hit_passes_and_prints_the_lines(tmp_path, capsys):
    code = gate(tmp_path, hits=6, missed=0)

    assert (code, capsys.readouterr().out) == (0, "coverage-lua: 6/6 lines (100.0%)\n")


def test_a_report_with_a_missed_line_fails(tmp_path):
    assert gate(tmp_path, hits=5, missed=1) == 1


def test_a_report_that_measured_no_lines_fails_instead_of_passing_an_empty_core(tmp_path, capsys):
    code = gate(tmp_path, hits=0, missed=0)

    assert (code, capsys.readouterr().out) == (1, "coverage-lua: no lines measured\n")
