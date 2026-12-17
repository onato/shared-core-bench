"""Write the measures that need no device into one CSV: glue lines and binary size, per core."""

import argparse
import csv
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path, PurePosixPath
from typing import NamedTuple


class Glue(NamedTuple):
    platform: str
    core: str
    part: str
    path: str
    until: str | None = None


IOS_CORE = "ios/SharedCoreBench/Core"
ANDROID_CORE = "android/app/src/main/kotlin/bench/android/core"
ANDROID_BENCH = "android/benchmark/src/main/kotlin/bench/benchmark"
ANDROID_LUA = "android/lua/src/main/kotlin/bench/lua"
ANDROID_RUST = "android/rust/src/main/kotlin/bench/rust"
LUA_BRIDGE = "core-lua/bridge"

# The files behind the glue tables in docs/checkpoints/M6.md (iOS) and M7.md (Android). `until`
# stops a file's count at that line and its doc comment: AndroidCores opens whichever core is
# chosen, so it is no core's glue. iOS builds its frameworks in Makefile and project.yml recipes,
# so it has no build rows.
GLUE = [
    Glue("ios", "kmp", "adapter", f"{IOS_CORE}/KmpSharedCore.swift"),
    Glue("ios", "kmp", "workloads", f"{IOS_CORE}/KmpBoundaryWorkload.swift"),
    Glue("ios", "kmp", "workloads", f"{IOS_CORE}/KmpDecodeWorkload.swift"),
    Glue("ios", "rust", "adapter", f"{IOS_CORE}/RustSharedCore.swift"),
    Glue("ios", "rust", "storage port", f"{IOS_CORE}/RustStoragePort.swift"),
    Glue("ios", "rust", "core side", "core-rust/src/ffi.rs"),
    Glue("ios", "rust", "workloads", f"{IOS_CORE}/RustBoundaryWorkload.swift"),
    Glue("ios", "rust", "workloads", f"{IOS_CORE}/RustDecodeWorkload.swift"),
    Glue("ios", "lua", "adapter", f"{IOS_CORE}/LuaSharedCore.swift"),
    Glue("ios", "lua", "storage port", f"{IOS_CORE}/LuaStoragePort.swift"),
    Glue("ios", "lua", "core side", f"{LUA_BRIDGE}/scb.c"),
    Glue("ios", "lua", "core side", f"{LUA_BRIDGE}/scb.h"),
    Glue("ios", "lua", "core side", f"{LUA_BRIDGE}/module.modulemap"),
    Glue("ios", "lua", "core side", "ios/SharedCoreLua/LuaCore.swift"),
    Glue("ios", "lua", "workloads", f"{IOS_CORE}/LuaBoundaryWorkload.swift"),
    Glue("ios", "lua", "workloads", f"{IOS_CORE}/LuaDecodeWorkload.swift"),
    Glue(
        "android", "kmp", "adapter", f"{ANDROID_CORE}/KmpSharedCore.kt", until="class AndroidCores("
    ),
    Glue("android", "kmp", "workloads", f"{ANDROID_BENCH}/KmpBoundaryWorkload.kt"),
    Glue("android", "rust", "adapter", f"{ANDROID_CORE}/RustSharedCore.kt"),
    Glue("android", "rust", "storage port", f"{ANDROID_RUST}/RustStoragePort.kt"),
    Glue("android", "rust", "core side", "core-rust/src/ffi.rs"),
    Glue("android", "rust", "workloads", f"{ANDROID_BENCH}/RustBoundaryWorkload.kt"),
    Glue("android", "rust", "build", "android/rust/build.gradle.kts"),
    Glue("android", "lua", "adapter", f"{ANDROID_CORE}/LuaSharedCore.kt"),
    Glue("android", "lua", "storage port", f"{LUA_BRIDGE}/jni/storage_port.c"),
    Glue("android", "lua", "storage port", f"{ANDROID_LUA}/LuaBlock.kt"),
    Glue("android", "lua", "core side", f"{LUA_BRIDGE}/jni/lua_bridge.c"),
    Glue("android", "lua", "core side", f"{LUA_BRIDGE}/jni/lua_bridge.h"),
    Glue("android", "lua", "core side", f"{LUA_BRIDGE}/scb.c"),
    Glue("android", "lua", "core side", f"{LUA_BRIDGE}/scb.h"),
    Glue("android", "lua", "core side", f"{ANDROID_LUA}/LuaBridge.kt"),
    Glue("android", "lua", "core side", f"{ANDROID_LUA}/LuaCore.kt"),
    Glue("android", "lua", "core side", f"{ANDROID_LUA}/LuaSources.kt"),
    Glue("android", "lua", "core side", f"{ANDROID_LUA}/Query.kt"),
    Glue("android", "lua", "core side", f"{ANDROID_LUA}/Results.kt"),
    Glue("android", "lua", "workloads", f"{LUA_BRIDGE}/jni/boundary.c"),
    Glue("android", "lua", "workloads", f"{LUA_BRIDGE}/jni/workloads.c"),
    Glue("android", "lua", "workloads", f"{ANDROID_LUA}/LuaBoundary.kt"),
    Glue("android", "lua", "workloads", f"{ANDROID_LUA}/LuaWorkloads.kt"),
    Glue("android", "lua", "workloads", f"{ANDROID_BENCH}/LuaBoundaryWorkload.kt"),
    Glue("android", "lua", "build", "android/lua/build.gradle.kts"),
]


def _before_doc_comment(lines: list[str]) -> list[str]:
    """Drops the comment that ends the lines, which belongs to the code after them."""
    if lines and lines[-1].strip().endswith("*/"):
        return lines[
            : next(i for i in reversed(range(len(lines))) if lines[i].lstrip().startswith("/*"))
        ]
    return lines


def glue_lines(root: Path, listing: list[Glue]) -> list[dict]:
    totals: dict[tuple[str, str, str], int] = {}
    for glue in listing:
        key = (glue.platform, glue.core, glue.part)
        file = root / glue.path
        if not file.exists():
            raise SystemExit(f"static_measures: {glue.path} is listed but doesn't exist")
        lines = file.read_text().splitlines()
        if glue.until:
            if glue.until not in lines:
                raise SystemExit(f"static_measures: {glue.path} has no line `{glue.until}`")
            lines = _before_doc_comment(lines[: lines.index(glue.until)])
        totals[key] = totals.get(key, 0) + len(lines)
    return [
        {"platform": platform, "core": core, "measure": "glue_lines", "part": part, "value": value}
        for (platform, core, part), value in totals.items()
    ]


class Host(NamedTuple):
    model: str
    os: str


# The native libraries each core adds to the Android app. Rust's bindings call it through JNA, which
# brings its own library; libsqliteJni.so is the app's SQLite, which every core shares.
ANDROID_LIBRARIES = {
    "libshared_core.so": "rust",
    "libjnidispatch.so": "rust",
    "libshared_core_lua.so": "lua",
}


def library_sizes(apk: Path, strip: Path, host: Host) -> list[dict]:
    """Each core's native libraries in the APK, per ABI, measured once stripped."""
    built = {"host_model": host.model, "host_os": host.os, "build_config": "release"}
    rows = []
    with zipfile.ZipFile(apk) as archive, tempfile.TemporaryDirectory() as scratch:
        for entry in archive.namelist():
            packaged = PurePosixPath(entry)
            if packaged.parts[0] != "lib" or packaged.name not in ANDROID_LIBRARIES:
                continue
            library = Path(archive.extract(entry, scratch))
            subprocess.run([strip, library], check=True)
            core = ANDROID_LIBRARIES[packaged.name]
            measured = {"part": packaged.name, "abi": packaged.parent.name}
            rows.append(
                {"platform": "android", "core": core, "measure": "stripped_bytes"}
                | measured
                | {"value": library.stat().st_size}
                | built
            )
    return rows


# The frameworks each core adds to the iOS app. Rust's and Lua's static libraries are linked into
# frameworks of their own, so each one's size is what that core adds, SQLite included; KMP's links
# against the OS's SQLite.
IOS_FRAMEWORKS = {"SharedCore": "kmp", "SharedCoreRust": "rust", "SharedCoreLua": "lua"}


def framework_sizes(app: Path, lipo: Path, strip: Path, host: Host) -> list[dict]:
    """Each core's framework in the Release app, per architecture, measured once stripped."""
    built = {"host_model": host.model, "host_os": host.os, "build_config": "release"}
    rows = []
    with tempfile.TemporaryDirectory() as scratch:
        for name, core in IOS_FRAMEWORKS.items():
            binary = app / "Frameworks" / f"{name}.framework" / name
            archs = subprocess.run(
                [lipo, "-archs", binary], check=True, capture_output=True, text=True
            ).stdout.split()
            for arch in archs:
                thin = Path(scratch, f"{name}-{arch}")
                if len(archs) == 1:
                    shutil.copyfile(binary, thin)
                else:
                    subprocess.run([lipo, binary, "-thin", arch, "-output", thin], check=True)
                subprocess.run([strip, "-x", thin], check=True)
                measured = {"part": f"{name}.framework", "abi": arch}
                rows.append(
                    {"platform": "ios", "core": core, "measure": "stripped_bytes"}
                    | measured
                    | {"value": thin.stat().st_size}
                    | built
                )
    return rows


def bytecode_size(aar: Path, d8: Path, min_api: int, host: Host) -> list[dict]:
    """core-kmp's own Android classes, dexed as a Release build would.

    The Release APK isn't minified and every core depends on core-kmp for the shared types, so its
    classes can't be told apart inside the APK's dex files: they are dexed on their own instead.
    """
    with zipfile.ZipFile(aar) as archive, tempfile.TemporaryDirectory() as scratch:
        classes = archive.extract("classes.jar", scratch)
        dexed = Path(scratch, "dex")
        dexed.mkdir()
        release = ["--release", "--min-api", str(min_api)]
        subprocess.run([d8, *release, "--output", dexed, classes], check=True)
        value = sum(dex.stat().st_size for dex in dexed.glob("*.dex"))
    return [
        {"platform": "android", "core": "kmp", "measure": "dex_bytes", "part": "bytecode"}
        | {"value": value, "host_model": host.model, "host_os": host.os, "build_config": "release"}
    ]


def main(argv: list[str]) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--git-sha", required=True, help="the commit the files were counted at")
    parser.add_argument("--out", type=Path, required=True, help="the folder static.csv goes in")
    parser.add_argument("--apk", type=Path, required=True, help="the Release APK to size")
    parser.add_argument("--strip", type=Path, required=True, help="the NDK's llvm-strip")
    parser.add_argument("--aar", type=Path, required=True, help="core-kmp's Android library")
    parser.add_argument("--d8", type=Path, required=True, help="the build tools' d8")
    parser.add_argument("--min-api", type=int, required=True, help="the app's minSdk")
    parser.add_argument("--host-model", required=True, help="the machine that built the APK")
    parser.add_argument("--host-os", required=True, help="its OS and version")
    parser.add_argument("--ios-app", type=Path, help="the Release iOS app to size, on macOS")
    parser.add_argument("--lipo", type=Path, help="Xcode's lipo")
    parser.add_argument("--ios-strip", type=Path, help="Xcode's strip")
    args = parser.parse_args(argv)
    host = Host(args.host_model, args.host_os)
    measured = glue_lines(Path.cwd(), GLUE) + library_sizes(args.apk, args.strip, host)
    measured += bytecode_size(args.aar, args.d8, args.min_api, host)
    if args.ios_app:
        measured += framework_sizes(args.ios_app, args.lipo, args.ios_strip, host)
    rows = [row | {"git_sha": args.git_sha} for row in measured]
    args.out.mkdir(parents=True, exist_ok=True)
    with (args.out / "static.csv").open("w", newline="") as out:
        # Glue rows have no ABI and don't depend on the host.
        fields = ["platform", "core", "measure", "part", "abi", "value", "git_sha"]
        fields += ["host_model", "host_os", "build_config"]
        writer = csv.DictWriter(out, fieldnames=fields, restval="")
        writer.writeheader()
        writer.writerows(rows)


if __name__ == "__main__":
    main(sys.argv[1:])
