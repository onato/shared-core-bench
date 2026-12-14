from pathlib import Path

from coverage_summary import main

COBERTURA = (
    '<?xml version="1.0" ?>\n'
    '<coverage lines-valid="95" lines-covered="90" branches-valid="24" branches-covered="24"'
    ' line-rate="0.947" branch-rate="1"></coverage>\n'
)

JACOCO = (
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<report name="core-kmp"><package name="bench/core">'
    '<counter type="LINE" missed="9" covered="1"/></package>'
    '<counter type="BRANCH" missed="0" covered="0"/>'
    '<counter type="LINE" missed="0" covered="5"/></report>\n'
)


def write(tmp_path, name, text):
    path = tmp_path / name
    path.write_text(text)
    return path


def test_each_module_gets_a_notice_with_line_and_branch_coverage(tmp_path, capsys):
    scripts = write(tmp_path, "coverage.xml", COBERTURA)
    kmp = write(tmp_path, "report.xml", JACOCO)

    code = main([f"scripts={scripts}", f"kmp={kmp}"], summary_path=None)

    out = capsys.readouterr().out.splitlines()
    assert code == 0
    assert out == [
        "::notice title=Coverage scripts::lines 90/95 (94.7%), branches 24/24 (100.0%)",
        "::notice title=Coverage kmp::lines 5/5 (100.0%), branches none",
    ]


def test_the_step_summary_gets_a_table_row_per_module(tmp_path):
    scripts = write(tmp_path, "coverage.xml", COBERTURA)
    kmp = write(tmp_path, "report.xml", JACOCO)
    summary = write(tmp_path, "summary.md", "earlier step output\n")

    main([f"scripts={scripts}", f"kmp={kmp}"], summary_path=summary)

    assert summary.read_text() == (
        "earlier step output\n"
        "## Coverage\n\n"
        "| Module | Lines | Branches |\n"
        "|---|---|---|\n"
        "| scripts | 90/95 (94.7%) | 24/24 (100.0%) |\n"
        "| kmp | 5/5 (100.0%) | none |\n"
    )


def test_a_missing_or_unreadable_report_is_a_warning_not_a_failure(tmp_path, capsys):
    garbled = write(tmp_path, "garbled.xml", "<not xml")
    absent = tmp_path / "absent.xml"
    summary = tmp_path / "summary.md"

    code = main([f"scripts={absent}", f"kmp={garbled}"], summary_path=summary)

    out = capsys.readouterr().out.splitlines()
    assert code == 0
    assert out == [
        f"::warning title=Coverage scripts::no coverage report at {absent}",
        f"::warning title=Coverage kmp::no coverage report at {garbled}",
    ]
    assert "| scripts | no report | no report |" in summary.read_text()


def test_a_well_formed_report_without_counters_is_a_warning(tmp_path, capsys):
    reports = [
        write(tmp_path, "cobertura.xml", '<coverage lines-valid="x"></coverage>'),
        write(tmp_path, "jacoco.xml", '<report><counter type="LINE" covered="1"/></report>'),
        write(tmp_path, "other.xml", "<html></html>"),
    ]

    code = main([f"m{i}={path}" for i, path in enumerate(reports)], summary_path=None)

    assert code == 0
    assert capsys.readouterr().out.splitlines() == [
        f"::warning title=Coverage m{i}::no coverage report at {path}"
        for i, path in enumerate(reports)
    ]


def test_an_argument_without_a_name_is_a_usage_error(tmp_path, capsys):
    code = main([str(tmp_path / "coverage.xml")], summary_path=None)

    assert code == 2
    assert "usage: coverage_summary.py NAME=REPORT.xml ..." in capsys.readouterr().err


# Captured from `make coverage-ios` on the app shell; its paths are under /repo/ios.
XCCOV = (Path(__file__).parent / "data" / "xccov_report.json").read_text()


def write_ios(tmp_path, exclusions=""):
    """An `ios/` checkout under tmp_path, with an xccov report naming its files."""
    ios = tmp_path / "ios"
    ios.mkdir()
    write(ios, "coverage-exclusions", exclusions)
    return write(tmp_path, "coverage.json", XCCOV.replace("/repo/ios", str(ios)))


def test_an_xccov_report_gets_the_app_target_lines_and_no_branches(tmp_path, capsys):
    report = write_ios(tmp_path)
    summary = tmp_path / "summary.md"

    code = main([f"ios={report}"], summary_path=summary, repo=tmp_path)

    assert code == 0
    assert capsys.readouterr().out.splitlines() == [
        "::notice title=Coverage ios::lines 12/12 (100.0%), branches none",
    ]
    assert "| ios | 12/12 (100.0%) | none |\n" in summary.read_text()


def test_files_the_exclusions_list_are_left_out_of_the_ios_lines(tmp_path, capsys):
    report = write_ios(tmp_path, "SharedCoreBench/SharedCoreBenchApp.swift # entry point\n")

    main([f"ios={report}"], summary_path=None, repo=tmp_path)

    assert capsys.readouterr().out.splitlines() == [
        "::notice title=Coverage ios::lines 4/4 (100.0%), branches none",
    ]


def test_an_xccov_report_without_the_app_target_is_a_warning(tmp_path, capsys):
    report = write_ios(tmp_path)
    report.write_text(report.read_text().replace("SharedCoreBench.app", "Other.app"))

    code = main([f"ios={report}"], summary_path=None, repo=tmp_path)

    assert code == 0
    assert capsys.readouterr().out.splitlines() == [
        f"::warning title=Coverage ios::no SharedCoreBench.app target in {report}",
    ]


# The shape of cargo-llvm-cov's `--json` report (llvm-cov export), trimmed to its totals.
LLVM_COV = (
    '{"type": "llvm.coverage.json.export", "version": "2.0.1", "data": [{"files": [],'
    ' "totals": {"lines": {"count": 4, "covered": 3, "percent": 75.0},'
    ' "branches": {"count": 0, "covered": 0, "notcovered": 0, "percent": 0}}}]}'
)


def test_a_cargo_llvm_cov_report_gets_the_rust_lines_and_branches(tmp_path, capsys):
    report = write(tmp_path, "llvm-cov.json", LLVM_COV)
    summary = tmp_path / "summary.md"

    code = main([f"rust={report}"], summary_path=summary, repo=tmp_path)

    assert code == 0
    assert capsys.readouterr().out.splitlines() == [
        "::notice title=Coverage rust::lines 3/4 (75.0%), branches none",
    ]
    assert "| rust | 3/4 (75.0%) | none |\n" in summary.read_text()


# The end of a luacov.report.out, after its per-file listings.
LUACOV = (
    "File                     Hits Missed Coverage\n"
    "---------------------------------------------\n"
    "src/shared_core/init.lua 5    1      83.33%\n"
    "---------------------------------------------\n"
    "Total                    5    1      83.33%\n"
)


def test_a_luacov_report_gets_the_lua_lines_and_no_branches(tmp_path, capsys):
    report = write(tmp_path, "luacov.report.out", LUACOV)
    summary = tmp_path / "summary.md"

    code = main([f"lua={report}"], summary_path=summary, repo=tmp_path)

    assert code == 0
    assert capsys.readouterr().out.splitlines() == [
        "::notice title=Coverage lua::lines 5/6 (83.3%), branches none",
    ]
    assert "| lua | 5/6 (83.3%) | none |\n" in summary.read_text()


def test_a_luacov_report_cut_short_of_its_total_is_a_warning(tmp_path, capsys):
    report = write(tmp_path, "luacov.report.out", LUACOV.split("Total")[0])

    code = main([f"lua={report}"], summary_path=None, repo=tmp_path)

    assert code == 0
    assert capsys.readouterr().out.splitlines() == [
        f"::warning title=Coverage lua::no coverage report at {report}",
    ]
