"""Time each core's clean and incremental build per platform, and write them into one CSV."""

import argparse
import csv
import os
import shutil
import statistics
import subprocess
import sys
import time
from collections.abc import Callable
from pathlib import Path
from typing import NamedTuple

RUNS = 3


class Build(NamedTuple):
    platform: str
    core: str
    command: list[str]
    output: list[str]
    source: str
    edit: str
    clean_note: str = ""
    incremental_note: str = ""


Runner = Callable[[list[str]], int]
Clock = Callable[[], float]


def _built(build: Build, run: Runner) -> None:
    exit_code = run(build.command)
    if exit_code:
        raise SystemExit(
            f"build_times: {build.platform} {build.core}'s build failed with exit {exit_code}: "
            + " ".join(build.command)
        )


def _timed(build: Build, run: Runner, clock: Clock) -> float:
    start = clock()
    _built(build, run)
    return clock() - start


def clean_build(root: Path, build: Build, run: Runner, clock: Clock) -> float:
    times = []
    for _ in range(RUNS):
        for path in build.output:
            shutil.rmtree(root / path, ignore_errors=True)
        times.append(_timed(build, run, clock))
    return statistics.median(times)


def incremental_build(root: Path, build: Build, run: Runner, clock: Clock) -> float:
    source = root / build.source
    original = source.read_text()
    times = []
    for mark in range(1, RUNS + 1):
        source.write_text(original + build.edit.format(mark=mark))
        try:
            times.append(_timed(build, run, clock))
        finally:
            source.write_text(original)
    # Untimed: leaves the output matching the source, so the next row's clean build, which may
    # depend on this core (android/rust and android/lua use core-kmp), times only its own work.
    _built(build, run)
    return statistics.median(times)


KMP_GRADLE = ["core-kmp/gradlew", "--project-dir", "core-kmp", "--console=plain"]
ANDROID_GRADLE = ["android/gradlew", "--project-dir", "android", "--console=plain"]
# Gradle's build cache would hand back the outputs of an earlier run instead of building them.
NO_CACHE = ["--no-build-cache"]
KMP_SOURCE = "core-kmp/src/commonMain/kotlin/bench/core/CoreConfig.kt"
KMP_EDIT = "\ninternal const val BUILD_MARK = {mark}\n"
RUST_EDIT = "\npub const BUILD_MARK: u32 = {mark};\n"
SQLITE_NOTE = "almost all of it is SQLite's amalgamation"

# Each clean build deletes the core's own output and keeps downloaded dependencies and toolchains.
BUILDS = [
    Build(
        "ios", "kmp",
        [*KMP_GRADLE, *NO_CACHE, "assembleSharedCoreReleaseXCFramework"],
        ["core-kmp/build"], KMP_SOURCE, KMP_EDIT,
    ),
    Build(
        "ios", "rust", ["make", "rust-xcframework"],
        ["core-rust/target"], "core-rust/src/lib.rs", RUST_EDIT,
    ),
    Build(
        "ios", "lua", ["make", "lua-xcframework"],
        ["core-lua/build"], "core-lua/bridge/scb.c", "\nconst int scb_build_mark = {mark};\n",
        clean_note=SQLITE_NOTE,
        incremental_note="lua-xcframework starts from an empty folder, so this is a clean build; "
        "the app copies the Lua sources, which this library doesn't hold",
    ),
    Build(
        "android", "kmp", [*KMP_GRADLE, *NO_CACHE, "assembleAndroidMain"],
        ["core-kmp/build"], KMP_SOURCE, KMP_EDIT,
    ),
    Build(
        "android", "rust", [*ANDROID_GRADLE, *NO_CACHE, ":rust:assembleRelease"],
        ["android/rust/build", "core-rust/target"], "core-rust/src/lib.rs", RUST_EDIT,
    ),
    Build(
        "android", "lua", [*ANDROID_GRADLE, *NO_CACHE, ":lua:assembleRelease"],
        ["android/lua/build"], "core-lua/src/shared_core/query.lua", "\n-- build mark {mark}\n",
        clean_note=SQLITE_NOTE,
        incremental_note="compiles no Lua: the changed source is copied into the library's assets",
    ),
]  # fmt: skip


def build_times(root: Path, builds: list[Build], run: Runner, clock: Clock) -> list[dict]:
    rows = []
    for build in builds:
        where = {"platform": build.platform, "core": build.core}
        clean = clean_build(root, build, run, clock)
        incremental = incremental_build(root, build, run, clock)
        rows += [
            where
            | {"measure": "clean_build_s", "value": round(clean, 1), "note": build.clean_note},
            where
            | {
                "measure": "incremental_build_s",
                "value": round(incremental, 1),
                "note": build.incremental_note,
            },
        ]
    return rows


def main(argv: list[str], run: Runner, clock: Clock) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--git-sha", required=True, help="the commit that was built")
    parser.add_argument("--host-model", required=True, help="the machine that ran the builds")
    parser.add_argument("--os-version", required=True, help="the OS it ran")
    parser.add_argument("--out", type=Path, required=True, help="the folder the CSV goes in")
    args = parser.parse_args(argv)
    # Every build is the release one; KMP's Android library has a single variant.
    run_on = {
        "host_model": args.host_model,
        "os_version": args.os_version,
        "build_config": "release",
        "git_sha": args.git_sha,
    }
    rows = [row | run_on for row in build_times(Path.cwd(), BUILDS, run, clock)]
    args.out.mkdir(parents=True, exist_ok=True)
    with (args.out / "build_times.csv").open("w", newline="") as out:
        writer = csv.DictWriter(out, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


if __name__ == "__main__":
    # cargo's cache is target/, which a clean build deletes. An empty RUSTC_WRAPPER overrides a
    # wrapper set in any cargo config, so no sccache can serve the compiled crates instead.
    env = {name: value for name, value in os.environ.items() if name != "CARGO_BUILD_RUSTC_WRAPPER"}
    env["RUSTC_WRAPPER"] = ""
    main(sys.argv[1:], lambda command: subprocess.run(command, env=env).returncode, time.monotonic)
