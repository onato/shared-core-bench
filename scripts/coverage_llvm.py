"""Fail when an `llvm-cov export -summary-only` covers fewer lines or branches than allowed."""

import argparse
import json
import sys
from pathlib import Path


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("export", type=Path)
    parser.add_argument("--fail-under-lines", type=float, required=True)
    parser.add_argument("--fail-under-branches", type=float, required=True)
    args = parser.parse_args(argv)
    totals = json.loads(args.export.read_text())["data"][0]["totals"]
    if totals["lines"]["count"] == 0:
        print("coverage-llvm: no lines measured")
        return 1
    lines, branches = percent(totals["lines"]), percent(totals["branches"])
    print(
        f"coverage-llvm: {ratio(totals['lines'])} lines ({lines:.1f}%),"
        f" {ratio(totals['branches'])} branches ({branches:.1f}%)"
    )
    return 1 if lines < args.fail_under_lines or branches < args.fail_under_branches else 0


def percent(measured: dict) -> float:
    return 100 * measured["covered"] / measured["count"] if measured["count"] else 100.0


def ratio(measured: dict) -> str:
    return f"{measured['covered']}/{measured['count']}"


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
