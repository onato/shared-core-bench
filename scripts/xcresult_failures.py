"""Print each failing test's message from `xcresulttool get test-results summary` on stdin.

`xcodebuild -quiet` names a failing test but not why it failed; the result bundle has both.
"""

import json
import sys


def main() -> int:
    text = sys.stdin.read()
    if not text:
        return 0
    for failure in json.loads(text)["testFailures"]:
        print(f"✘ {failure['testIdentifierString']}")
        for line in failure["failureText"].splitlines():
            print(f"  {line}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
