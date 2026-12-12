"""Fail when an iOS contract test ran fewer cases than `contract/cases/` holds.

A crash partway through a parameterized Swift Testing test makes Xcode restart the test process,
report the run as passed and leave the skipped arguments out of the result bundle. Read
`xcresulttool get test-results tests` on stdin.
"""

import json
import sys
from pathlib import Path


def contract_tests(node: dict):
    if node.get("name", "").startswith("contractCase("):
        yield node
    for child in node.get("children", []):
        yield from contract_tests(child)


def main(argv: list[str]) -> int:
    expected = {path.stem for path in Path(argv[0]).glob("*.json")}
    status = 0
    for root in json.load(sys.stdin)["testNodes"]:
        for test in contract_tests(root):
            ran = {argument["name"].split(", ")[0] for argument in test.get("children", [])}
            missing = sorted(expected - ran)
            if missing:
                status = 1
                print(
                    f"✘ {test['nodeIdentifier']} skipped {len(missing)} of {len(expected)} "
                    "contract cases, most likely after a crash:"
                )
                for stem in missing:
                    print(f"  {stem}")
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
