"""Print the legs of `make test`, `make lint` and `make coverage` that a branch's changes reach."""

import sys
from typing import TextIO

# The scripts leg always runs: its tests read docs such as SPEC.md (#222).
# Every core and app reads contract/; android includes core-kmp's build and ios links its framework.
EVERY_BUILD = ("contract/", "Makefile")
KMP_BUILD = ("core-kmp/", *EVERY_BUILD)
REACHED_BY = {
    "kmp": KMP_BUILD,
    "android": ("android/", *KMP_BUILD),
    "ios": ("ios/", *KMP_BUILD),
    "rust": ("core-rust/", *EVERY_BUILD),
}


def legs(paths: list[str]) -> list[str]:
    return ["scripts"] + [
        leg for leg, prefixes in REACHED_BY.items() if any(p.startswith(prefixes) for p in paths)
    ]


def main(stdin: TextIO, stdout: TextIO) -> None:
    stdout.write(" ".join(legs(stdin.read().splitlines())) + "\n")


if __name__ == "__main__":
    main(sys.stdin, sys.stdout)
