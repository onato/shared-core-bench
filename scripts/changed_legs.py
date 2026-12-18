"""Print the legs of `make test`, `make lint` and `make coverage` that a branch's changes reach."""

import argparse
import subprocess
import sys
from typing import TextIO

# The scripts leg always runs: its tests read docs such as SPEC.md (#222).
# No other leg's tests read a repo .md, so a Markdown file reaches scripts alone wherever it sits.
# Every core and app reads contract/; android includes core-kmp's build and ios links its framework.
# android/rust builds core-rust and generates its Kotlin bindings (#544); ios links it too.
# android/lua builds core-lua's C bridge.
# ios links core-lua's static libraries and copies its sources into the SharedCoreLua framework.
# ci-ios skips its build unless this prints ios, so a change to that job reaches ios too.
# bench.mk reaches scripts alone: no leg's build or tests run the bench targets, and the scripts
# tests read them through `make -n`.
EVERY_BUILD = ("contract/", "Makefile", "gates.mk")
KMP_BUILD = ("core-kmp/", *EVERY_BUILD)
REACHED_BY = {
    "kmp": KMP_BUILD,
    "android": ("android/", "core-rust/", "core-lua/", *KMP_BUILD),
    "ios": (
        "ios/",
        "scripts/coverage_ios.py",
        "scripts/xcresult_failures.py",
        "scripts/coverage_summary.py",
        "scripts/coverage_lua.py",
        "pyproject.toml",
        "uv.lock",
        ".github/workflows/ci.yml",
        "core-rust/",
        "core-lua/",
        *KMP_BUILD,
    ),
    "rust": ("core-rust/", *EVERY_BUILD),
    "lua": ("core-lua/", *EVERY_BUILD),
}
# lua-xcframework compiles bridge/scb.c by name, and nothing under bridge/jni/.
NOT_READ_BY = {"ios": ("core-lua/bridge/jni/",)}


def legs(paths: list[str]) -> list[str]:
    built = [p for p in paths if not p.endswith(".md")]
    return ["scripts"] + [
        leg
        for leg, prefixes in REACHED_BY.items()
        if any(p.startswith(prefixes) and not p.startswith(NOT_READ_BY.get(leg, ())) for p in built)
    ]


def git_lines(*args: str) -> list[str]:
    return subprocess.run(
        ["git", *args], check=True, capture_output=True, text=True
    ).stdout.splitlines()


def changed_paths(base: str) -> list[str]:
    try:
        merge_base = git_lines("merge-base", base, "HEAD")[0]
    except subprocess.CalledProcessError:
        sys.exit(f"no merge-base with {base}; run `git fetch origin`")
    return git_lines("diff", "--name-only", merge_base) + git_lines(
        "ls-files", "--others", "--exclude-standard"
    )


def main(argv: list[str], stdout: TextIO) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", default="origin/main")
    args = parser.parse_args(argv)
    stdout.write(" ".join(legs(changed_paths(args.base))) + "\n")


if __name__ == "__main__":
    main(sys.argv[1:], sys.stdout)
