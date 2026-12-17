"""`make bench-static`'s measures, the ones that need no device."""

import csv
import shlex
import subprocess
import zipfile
from pathlib import Path

import pytest
import static_measures
from static_measures import Glue, Host, bytecode_size, framework_sizes, glue_lines, library_sizes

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


def fake_strip(folder: Path, *flags: str) -> Path:
    """Strips in place, dropping everything from the first `#` on; refuses flags but `flags`."""
    strip = folder / "-".join(["strip", *flags])
    strip.write_text(
        "#!/usr/bin/env python3\nimport sys\nfrom pathlib import Path\n"
        f"if sys.argv[1:-1] != {list(flags)!r}:\n    sys.exit(f'strip: unexpected {{sys.argv}}')\n"
        "library = Path(sys.argv[-1])\nlibrary.write_bytes(library.read_bytes().split(b'#')[0])\n"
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


def fake_lipo(folder: Path) -> Path:
    """Reads a binary as `arch=slice` lines; like lipo, -thin refuses one with a single arch,
    which is measured whole."""
    lipo = folder / "lipo"
    lipo.write_text(
        "#!/usr/bin/env python3\nimport sys\nfrom pathlib import Path\n"
        "args = sys.argv[1:]\n"
        "if args[0] == '-archs':\n"
        "    lines = Path(args[1]).read_text().splitlines()\n"
        "    print(' '.join(line.split('=')[0] for line in lines))\n"
        "else:\n"
        "    arch, out = args[args.index('-thin') + 1], args[args.index('-output') + 1]\n"
        "    slices = dict(line.split('=', 1) for line in Path(args[0]).read_text().splitlines())\n"
        "    if len(slices) == 1:\n"
        "        sys.exit('lipo: input file must be a fat file')\n"
        "    Path(out).write_text(slices[arch])\n"
    )
    lipo.chmod(0o755)
    return lipo


def test_a_cores_stripped_size_in_the_release_ios_app_is_reported_per_architecture(tmp_path):
    app = tmp_path / "SharedCoreBench.app"
    binaries = {
        "SharedCore": "arm64=kmp-arm64#symbols\nx86_64=kmp#symbols\n",
        "SharedCoreRust": "arm64=rust-arm64-longer#symbols\n",
        "SharedCoreLua": "arm64=lua#symbols\n",
        "Other": "arm64=not a core's#symbols\n",
    }
    for name, binary in binaries.items():
        (app / "Frameworks" / f"{name}.framework").mkdir(parents=True)
        (app / "Frameworks" / f"{name}.framework" / name).write_text(binary)

    sized = [
        ("kmp", "SharedCore.framework", "arm64", 9),
        ("kmp", "SharedCore.framework", "x86_64", 3),
        ("rust", "SharedCoreRust.framework", "arm64", 23),
        ("lua", "SharedCoreLua.framework", "arm64", 9),
    ]
    host = Host(model="Mac16,8", os="macOS 26.1")
    built_on = {"host_model": "Mac16,8", "host_os": "macOS 26.1", "build_config": "release"}
    assert framework_sizes(app, fake_lipo(tmp_path), fake_strip(tmp_path, "-x"), host) == [
        {"platform": "ios", "core": core, "measure": "stripped_bytes", "part": part}
        | {"abi": arch, "value": value}
        | built_on
        for core, part, arch, value in sized
    ]


def fake_d8(folder: Path) -> Path:
    """Dexes like d8, writing each `|`-separated piece of the jar to its own classesN.dex."""
    d8 = folder / "d8"
    d8.write_text(
        "#!/usr/bin/env python3\nimport sys\nfrom pathlib import Path\n"
        "out = Path(sys.argv[sys.argv.index('--output') + 1])\n"
        "pieces = Path(sys.argv[-1]).read_bytes().split(b'|')\n"
        "for n, piece in enumerate(pieces, 1):\n"
        "    (out / f\"classes{n if n > 1 else ''}.dex\").write_bytes(piece)\n"
    )
    d8.chmod(0o755)
    return d8


def test_kmps_android_bytecode_is_reported_as_one_row_named_with_no_abi(tmp_path):
    aar = tmp_path / "core-kmp.aar"
    with zipfile.ZipFile(aar, "w") as archive:
        archive.writestr("AndroidManifest.xml", "manifest")
        archive.writestr("classes.jar", "first-dex|second")
        archive.writestr("R.txt", "resources")

    host = Host(model="Mac16,8", os="macOS 26.1")
    assert bytecode_size(aar, fake_d8(tmp_path), min_api=26, host=host) == [
        {"platform": "android", "core": "kmp", "measure": "dex_bytes", "part": "bytecode"}
        | {"value": 15, "host_model": "Mac16,8", "host_os": "macOS 26.1"}
        | {"build_config": "release"}
    ]


def bench_static_recipe(results: Path, is_macos: str = "") -> list[str]:
    dry_run = ["make", "--no-print-directory", "-n", "bench-static", f"BENCH_RESULTS={results}"]
    return subprocess.run(
        [*dry_run, f"IS_MACOS={is_macos}"], cwd=ROOT, capture_output=True, text=True, check=True
    ).stdout.splitlines()


def test_make_bench_static_builds_the_release_apk_and_kmps_aar_then_sizes_them(tmp_path):
    build, aar_build, command = bench_static_recipe(tmp_path)

    assert build == "android/gradlew --project-dir android --console=plain :app:assembleRelease"
    assert (
        aar_build == "core-kmp/gradlew --project-dir core-kmp --console=plain bundleAndroidMainAar"
    )
    arguments = shlex.split(command)
    apk = arguments[arguments.index("--apk") + 1]
    assert apk == "android/app/build/outputs/apk/release/app-release-unsigned.apk"
    assert arguments[arguments.index("--strip") + 1].endswith("/bin/llvm-strip")
    assert arguments[arguments.index("--aar") + 1] == "core-kmp/build/outputs/aar/core-kmp.aar"
    assert arguments[arguments.index("--d8") + 1].endswith("d8")
    assert arguments[arguments.index("--min-api") + 1] == "26"


def test_make_bench_static_writes_glue_and_library_sizes_into_the_results_csv(
    tmp_path, monkeypatch
):
    """Read with `make -n`, then run in this process so coverage sees the script.

    The APK and llvm-strip are stand-ins: building the Release APK takes the NDK and minutes.
    """
    *_, command = bench_static_recipe(tmp_path)
    script, *arguments = shlex.split(command.removeprefix("uv run python "))
    assert script == "scripts/static_measures.py"
    apk = tmp_path / "app-release-unsigned.apk"
    with zipfile.ZipFile(apk, "w") as archive:
        archive.writestr("lib/x86_64/libshared_core_lua.so", "lua#symbols")
    arguments[arguments.index("--apk") + 1] = str(apk)
    arguments[arguments.index("--strip") + 1] = str(fake_strip(tmp_path))
    aar = tmp_path / "core-kmp.aar"
    with zipfile.ZipFile(aar, "w") as archive:
        archive.writestr("classes.jar", "kmp")
    arguments[arguments.index("--aar") + 1] = str(aar)
    arguments[arguments.index("--d8") + 1] = str(fake_d8(tmp_path))
    monkeypatch.chdir(ROOT)
    static_measures.main(arguments)

    with (tmp_path / "static.csv").open() as results:
        rows = list(csv.DictReader(results))
    sizes = [r for r in rows if r["measure"] in ("stripped_bytes", "dex_bytes")]
    assert [(r["core"], r["measure"], r["part"], r["abi"], r["value"]) for r in sizes] == [
        ("lua", "stripped_bytes", "libshared_core_lua.so", "x86_64", "3"),
        ("kmp", "dex_bytes", "bytecode", "", "3"),
    ]
    assert {r["build_config"] for r in sizes} == {"release"}
    assert all(r["host_model"] != "" and r["host_os"] != "" for r in sizes)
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


def test_make_bench_static_builds_the_release_ios_frameworks_on_macos_then_runs_the_script(
    tmp_path, monkeypatch
):
    lines = bench_static_recipe(tmp_path, is_macos="Darwin")

    steps = [
        next(i for i, line in enumerate(lines) if step in line)
        for step in [
            "make ios-framework CONFIG=Release",
            "make rust-xcframework",
            "make lua-xcframework",
            "xcodegen generate",
            "xcodebuild build ",
            "scripts/static_measures.py",
        ]
    ]
    assert steps == sorted(steps)
    build = shlex.split(lines[steps[4]])
    assert build[build.index("-configuration") + 1] == "Release"
    assert build[build.index("-destination") + 1] == "generic/platform=iOS"
    script, *arguments = shlex.split(lines[-1].removeprefix("uv run python "))
    app = arguments[arguments.index("--ios-app") + 1]
    assert app.endswith("Release-iphoneos/SharedCoreBench.app")
    assert app.startswith(build[build.index("-derivedDataPath") + 1])

    app = tmp_path / "SharedCoreBench.app"
    for name in ["SharedCore", "SharedCoreRust", "SharedCoreLua"]:
        (app / "Frameworks" / f"{name}.framework").mkdir(parents=True)
        (app / "Frameworks" / f"{name}.framework" / name).write_text(f"arm64={name}#symbols\n")
    arguments[arguments.index("--ios-app") + 1] = str(app)
    arguments[arguments.index("--lipo") + 1] = str(fake_lipo(tmp_path))
    arguments[arguments.index("--ios-strip") + 1] = str(fake_strip(tmp_path, "-x"))
    with (
        zipfile.ZipFile(tmp_path / "apk", "w") as apk,
        zipfile.ZipFile(tmp_path / "aar", "w") as aar,
    ):
        apk.writestr("classes.dex", "dex")
        aar.writestr("classes.jar", "kmp")
    for flag, path in [("--apk", "apk"), ("--strip", "strip"), ("--aar", "aar"), ("--d8", "d8")]:
        arguments[arguments.index(flag) + 1] = str(tmp_path / path)
    fake_d8(tmp_path)
    monkeypatch.chdir(ROOT)
    static_measures.main(arguments)

    with (tmp_path / "static.csv").open() as results:
        rows = list(csv.DictReader(results))
    assert [
        (r["core"], r["part"], r["abi"], r["value"])
        for r in rows
        if r["platform"] == "ios" and r["measure"] == "stripped_bytes"
    ] == [
        ("kmp", "SharedCore.framework", "arm64", "16"),
        ("rust", "SharedCoreRust.framework", "arm64", "20"),
        ("lua", "SharedCoreLua.framework", "arm64", "19"),
    ]
