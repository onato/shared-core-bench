"""Fail when an `llvm-cov export -summary-only` covers fewer lines than the gate allows."""

import argparse
import json
import sys
from pathlib import Path


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("export", type=Path)
    parser.add_argument("--fail-under-lines", type=float, required=True)
    args = parser.parse_args(argv)
    lines = json.loads(args.export.read_text())["data"][0]["totals"]["lines"]
    covered, total = lines["covered"], lines["count"]
    if total == 0:
        print("coverage-llvm: no lines measured")
        return 1
    percent = 100 * covered / total
    print(f"coverage-llvm: {covered}/{total} lines ({percent:.1f}%)")
    return 1 if percent < args.fail_under_lines else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
