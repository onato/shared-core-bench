"""Fail when the Lua core's luacov report covers fewer lines than the gate allows."""

import argparse
import re
import sys
from pathlib import Path


def total_lines(report: str) -> tuple[int, int]:
    """Lines hit and lines measured, from the Total row that ends a luacov report."""
    total = re.search(r"^Total\s+(\d+)\s+(\d+)", report, re.MULTILINE)
    if total is None:
        raise ValueError("no Total row in the luacov report")
    hits, missed = map(int, total.groups())
    return hits, hits + missed


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("--fail-under-lines", type=float, required=True)
    args = parser.parse_args(argv)
    covered, total = total_lines(args.report.read_text())
    if total == 0:
        print("coverage-lua: no lines measured")
        return 1
    percent = 100 * covered / total
    print(f"coverage-lua: {covered}/{total} lines ({percent:.1f}%)")
    return 1 if percent < args.fail_under_lines else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
