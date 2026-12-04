"""Print the legs of `make test`, `make lint` and `make coverage` that a branch's changes reach."""

import sys
from typing import TextIO

# The scripts leg always runs: its tests read docs such as SPEC.md (#222).
# android includes core-kmp's build, ios links its framework, and all three read contract/.
EVERY_BUILD = ("core-kmp/", "contract/", "Makefile")
REACHED_BY = {
    "kmp": EVERY_BUILD,
    "android": ("android/", *EVERY_BUILD),
    "ios": ("ios/", *EVERY_BUILD),
}


def legs(paths: list[str]) -> list[str]:
    return ["scripts"] + [
        leg for leg, prefixes in REACHED_BY.items() if any(p.startswith(prefixes) for p in paths)
    ]


def main(stdin: TextIO, stdout: TextIO) -> None:
    stdout.write(" ".join(legs(stdin.read().splitlines())) + "\n")


if __name__ == "__main__":
    main(sys.stdin, sys.stdout)
