"""`make bench-static`'s measures, the ones that need no device."""

import csv
import shlex
import subprocess
import zipfile
from pathlib import Path

import pytest
import static_measures
from static_measures import Glue, Host, glue_lines, library_sizes

ROOT = Path(__file__).resolve().parents[2]


def test_a_listed_files_lines_are_counted_under_its_core_platform_and_part(tmp_path):
    (tmp_path / "adapter.kt").write_text("class A\n\nfun a() = 1\n")
    (tmp_path / "port.c").write_text("int p;\n")
    (tmp_path / "port.kt").write_text("fun p() {\n}\n")
    listing = [
        Glue("android", "lua", "adapter", "adapter.kt"),
        Glue("android", "lua", "storage port", "port.c"),
        Glue("android", "lua", "storage port", "port.kt"),
    ]

    where = {"platform": "android", "core": "lua", "measure": "glue_lines"}
    assert glue_lines(tmp_path, listing) == [
        where | {"part": "adapter", "value": 3},
        where | {"part": "storage port", "value": 3},
    ]


def test_a_listed_file_that_doesnt_exist_fails_and_is_named(tmp_path):
    listing = [Glue("ios", "rust", "core side", "core-rust/src/gone.rs")]

    missing = "^static_measures: core-rust/src/gone.rs is listed but doesn't exist$"
    with pytest.raises(SystemExit, match=missing):
        glue_lines(tmp_path, listing)


def test_a_listed_file_with_an_end_marker_counts_only_the_lines_before_it(tmp_path):
    (tmp_path / "adapter.kt").write_text("class A\n\nfun a() = 1\nclass Shared(\n)\n")
    listing = [Glue("android", "kmp", "adapter", "adapter.kt", until="class Shared(")]

    assert [row["value"] for row in glue_lines(tmp_path, listing)] == [3]


def test_the_doc_comment_right_above_an_end_marker_is_not_counted(tmp_path):
    kdoc = "/**\n * Opens the chosen core.\n */\n"
    (tmp_path / "adapter.kt").write_text(f"class A\n\n{kdoc}class Shared(\n)\n")
    listing = [Glue("android", "kmp", "adapter", "adapter.kt", until="class Shared(")]

    assert [row["value"] for row in glue_lines(tmp_path, listing)] == [2]


def test_only_the_comment_right_above_an_end_marker_is_dropped(tmp_path):
    above = "/**\n * A.\n */\nclass A\n/* plain */\n"
    (tmp_path / "adapter.kt").write_text(f"{above}class Shared(\n)\n")
    listing = [Glue("android", "kmp", "adapter", "adapter.kt", until="class Shared(")]

    assert [row["value"] for row in glue_lines(tmp_path, listing)] == [4]


def test_an_end_marker_the_file_doesnt_hold_fails_and_is_named(tmp_path):
    (tmp_path / "adapter.kt").write_text("class A\n")
    listing = [Glue("android", "kmp", "adapter", "adapter.kt", until="class Shared(")]

    missing = "^static_measures: adapter.kt has no line `class Shared\\(`$"
    with pytest.raises(SystemExit, match=missing):
        glue_lines(tmp_path, listing)


def fake_strip(folder: Path) -> Path:
    """Strips like llvm-strip in place, dropping everything from the first `#` on."""
    strip = folder / "strip"
    strip.write_text(
        "#!/usr/bin/env python3\nimport sys\nfrom pathlib import Path\n"
        "library = Path(sys.argv[1])\nlibrary.write_bytes(library.read_bytes().split(b'#')[0])\n"
    )
    strip.chmod(0o755)
    return strip


def test_a_librarys_stripped_size_is_reported_per_abi(tmp_path):
    apk = tmp_path / "app-release-unsigned.apk"
    with zipfile.ZipFile(apk, "w") as archive:
        archive.writestr("classes.dex", "dex")
        archive.writestr("lib/arm64-v8a/libshared_core.so", "rust-arm64#symbols")
        archive.writestr("lib/arm64-v8a/libjnidispatch.so", "jna#symbols")
        archive.writestr("lib/arm64-v8a/libsqliteJni.so", "the app's own SQLite")
        archive.writestr("lib/arm64-v8a/libshared_core_lua.so", "lua-arm64#symbols")
        archive.writestr("lib/x86_64/libshared_core.so", "rust-x86_64-longer#symbols")

    sized = [
        ("rust", "libshared_core.so", "arm64-v8a", 10),
        ("rust", "libjnidispatch.so", "arm64-v8a", 3),
        ("lua", "libshared_core_lua.so", "arm64-v8a", 9),
        ("rust", "libshared_core.so", "x86_64", 18),
    ]
    host = Host(model="Mac16,8", os="macOS 26.1")
    built_on = {"host_model": "Mac16,8", "host_os": "macOS 26.1", "build_config": "release"}
    assert library_sizes(apk, fake_strip(tmp_path), host) == [
        {"platform": "android", "core": core, "measure": "stripped_bytes", "part": part}
        | {"abi": abi, "value": value}
        | built_on
        for core, part, abi, value in sized
    ]


def bench_static_recipe(results: Path) -> list[str]:
    return subprocess.run(
        ["make", "--no-print-directory", "-n", "bench-static", f"BENCH_RESULTS={results}"],
        cwd=ROOT, capture_output=True, text=True, check=True,
    ).stdout.splitlines()  # fmt: skip


def test_make_bench_static_builds_the_release_apk_then_sizes_its_libraries(tmp_path):
    build, command = bench_static_recipe(tmp_path)

    assert build == "android/gradlew --project-dir android --console=plain :app:assembleRelease"
    arguments = shlex.split(command)
    apk = arguments[arguments.index("--apk") + 1]
    assert apk == "android/app/build/outputs/apk/release/app-release-unsigned.apk"
    assert arguments[arguments.index("--strip") + 1].endswith("/bin/llvm-strip")


def test_make_bench_static_writes_glue_and_library_sizes_into_the_results_csv(
    tmp_path, monkeypatch
):
    """Read with `make -n`, then run in this process so coverage sees the script.

    The APK and llvm-strip are stand-ins: building the Release APK takes the NDK and minutes.
    """
    _, command = bench_static_recipe(tmp_path)
    script, *arguments = shlex.split(command.removeprefix("uv run python "))
    assert script == "scripts/static_measures.py"
    apk = tmp_path / "app-release-unsigned.apk"
    with zipfile.ZipFile(apk, "w") as archive:
        archive.writestr("lib/x86_64/libshared_core_lua.so", "lua#symbols")
    arguments[arguments.index("--apk") + 1] = str(apk)
    arguments[arguments.index("--strip") + 1] = str(fake_strip(tmp_path))
    monkeypatch.chdir(ROOT)
    static_measures.main(arguments)

    with (tmp_path / "static.csv").open() as results:
        rows = list(csv.DictReader(results))
    sizes = [r for r in rows if r["measure"] == "stripped_bytes"]
    assert [(r["core"], r["part"], r["abi"], r["value"]) for r in sizes] == [
        ("lua", "libshared_core_lua.so", "x86_64", "3")
    ]
    [size] = sizes
    assert size["build_config"] == "release"
    assert size["host_model"] != ""
    assert size["host_os"] != ""
    glue = [r for r in rows if r["measure"] == "glue_lines"]
    assert {(r["abi"], r["host_model"], r["host_os"], r["build_config"]) for r in glue} == {
        ("", "", "", "")
    }
    assert [(r["platform"], r["core"], r["measure"], r["part"]) for r in glue] == [
        ("ios", "kmp", "glue_lines", "adapter"),
        ("ios", "kmp", "glue_lines", "workloads"),
        ("ios", "rust", "glue_lines", "adapter"),
        ("ios", "rust", "glue_lines", "storage port"),
        ("ios", "rust", "glue_lines", "core side"),
        ("ios", "rust", "glue_lines", "workloads"),
        ("ios", "lua", "glue_lines", "adapter"),
        ("ios", "lua", "glue_lines", "storage port"),
        ("ios", "lua", "glue_lines", "core side"),
        ("ios", "lua", "glue_lines", "workloads"),
        ("android", "kmp", "glue_lines", "adapter"),
        ("android", "kmp", "glue_lines", "workloads"),
        ("android", "rust", "glue_lines", "adapter"),
        ("android", "rust", "glue_lines", "storage port"),
        ("android", "rust", "glue_lines", "core side"),
        ("android", "rust", "glue_lines", "workloads"),
        ("android", "rust", "glue_lines", "build"),
        ("android", "lua", "glue_lines", "adapter"),
        ("android", "lua", "glue_lines", "storage port"),
        ("android", "lua", "glue_lines", "core side"),
        ("android", "lua", "glue_lines", "workloads"),
        ("android", "lua", "glue_lines", "build"),
    ]
    assert all(int(r["value"]) > 0 for r in glue)
    head = subprocess.run(
        ["git", "rev-parse", "--short", "HEAD"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()
    assert {r["git_sha"] for r in rows} == {head}
