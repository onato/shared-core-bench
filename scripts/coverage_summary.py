import json
import os
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from coverage_ios import APP_TARGET, gated_files, read_exclusions
from coverage_lua import total_lines

USAGE = "usage: coverage_summary.py NAME=REPORT.xml ..."
NO_REPORT = "no report"
NONE = "none"
LLVM_COV_EXPORT = "llvm.coverage.json.export"


class NoCoverage(Exception):
    """Why a module's row has no figures, for its warning."""


def ratio(covered: int, total: int) -> str:
    if total == 0:
        return NONE
    return f"{covered}/{total} ({100 * covered / total:.1f}%)"


def read_report(path: Path, root: Path) -> tuple[str, str]:
    """Line and branch coverage from a Cobertura (coverage.py) or JaCoCo (Kover) XML report or
    an llvm-cov (cargo-llvm-cov) JSON export, or line coverage from an xccov JSON report, its
    files named from root, or from a luacov report."""
    try:
        if path.suffix == ".out":
            return ratio(*total_lines(path.read_text())), NONE
        if path.suffix == ".json":
            report = json.loads(path.read_text())
            if report.get("type") == LLVM_COV_EXPORT:
                return parse_llvm_cov(report)
            if APP_TARGET not in (target["name"] for target in report["targets"]):
                raise NoCoverage(f"no {APP_TARGET} target in {path}")
            return parse_xccov(report, root)
        return parse(ET.parse(path).getroot())
    except (OSError, ET.ParseError, KeyError, TypeError, ValueError) as error:
        raise NoCoverage(f"no coverage report at {path}") from error


def parse_xccov(report: dict, root: Path) -> tuple[str, str]:
    files = gated_files(report, root, read_exclusions(root / "coverage-exclusions")).values()
    covered = sum(file["coveredLines"] for file in files)
    return ratio(covered, sum(file["executableLines"] for file in files)), NONE


def parse_llvm_cov(report: dict) -> tuple[str, str]:
    (totals,) = (export["totals"] for export in report["data"])
    lines, branches = totals["lines"], totals["branches"]
    return ratio(lines["covered"], lines["count"]), ratio(branches["covered"], branches["count"])


def parse(root: ET.Element) -> tuple[str, str]:
    if root.tag == "coverage":
        lines = ratio(int(root.get("lines-covered")), int(root.get("lines-valid")))
        branches = ratio(int(root.get("branches-covered")), int(root.get("branches-valid")))
        return lines, branches
    # JaCoCo repeats counters per package and class; the report-level ones are the totals.
    counters = {c.get("type"): c for c in root.findall("counter")}

    def counter(kind: str) -> str:
        covered, missed = int(counters[kind].get("covered")), int(counters[kind].get("missed"))
        return ratio(covered, covered + missed)

    return counter("LINE"), counter("BRANCH")


def main(argv: list[str], summary_path: Path | None, repo: Path = Path()) -> int:
    modules = [arg.partition("=") for arg in argv]
    if not modules or any(not name or not sep for name, sep, _ in modules):
        print(USAGE, file=sys.stderr)
        return 2
    rows = []
    for name, _, report in modules:
        # An xccov report names files by absolute path; they are read from NAME/, with
        # NAME/coverage-exclusions applied, as `make coverage-ios` gates them.
        try:
            result = read_report(Path(report), (repo / name).absolute())
            print(f"::notice title=Coverage {name}::lines {result[0]}, branches {result[1]}")
        except NoCoverage as warning:
            print(f"::warning title=Coverage {name}::{warning}")
            result = (NO_REPORT, NO_REPORT)
        rows.append(f"| {name} | {result[0]} | {result[1]} |\n")
    if summary_path is not None:
        with summary_path.open("a") as summary:
            summary.write("## Coverage\n\n| Module | Lines | Branches |\n|---|---|---|\n")
            summary.writelines(rows)
    return 0


if __name__ == "__main__":
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    sys.exit(main(sys.argv[1:], Path(summary) if summary else None))
