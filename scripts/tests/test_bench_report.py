"""`make bench-report`'s HTML, read back as the elements a reader sees."""

import csv
import shlex
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

import bench_report
from bench_report import report

ROOT = Path(__file__).resolve().parents[2]

PIXEL = {
    "platform": "android",
    "device": "Google Pixel 9",
    "os": "Android API 36",
    "emulator": "False",
    "build_type": "release",
    "storage": "embedded",
}


def timing(core, median_ms, p95_ms, *, workload="decode100Products", where=PIXEL):
    return where | {
        "core": core,
        "workload": workload,
        "median_ns": str(median_ms * 1_000_000),
        "p95_ns": str(p95_ms * 1_000_000),
    }


def charts(html):
    return ET.fromstring(html).findall(".//section[@class='chart']")


def bars(chart):
    return {
        bar.get("data-core"): (
            float(bar.find("rect[@class='median']").get("width")),
            float(bar.find("line[@class='p95']").get("x1")),
        )
        for bar in chart.iter("g")
        if bar.find("rect") is not None
    }


def test_a_workloads_chart_has_one_bar_per_core_scaled_to_its_median():
    rows = [timing("kmp", 2, 3), timing("rust", 1, 2), timing("lua", 4, 8)]

    [chart] = charts(report(rows))

    by_core = bars(chart)
    lua_median, _ = by_core["lua"]
    assert {core: width / lua_median for core, (width, _) in by_core.items()} == {
        "kmp": 0.5,
        "rust": 0.25,
        "lua": 1.0,
    }
    assert {core: p95 / width for core, (width, p95) in by_core.items()} == {
        "kmp": 1.5,
        "rust": 2.0,
        "lua": 2.0,
    }


SIMULATOR = PIXEL | {
    "platform": "ios",
    "device": "iPhone 17 Pro",
    "os": "iOS 26.5",
    "emulator": "True",
}


def test_each_platform_gets_its_own_chart_and_scale():
    rows = [
        timing("kmp", 20, 20),
        timing("rust", 10, 10),
        timing("kmp", 2, 2, where=SIMULATOR),
        timing("rust", 1, 1, where=SIMULATOR),
    ]

    android, ios = charts(report(rows))

    assert (android.findtext("h2"), ios.findtext("h2")) == (
        "android · decode100Products · embedded",
        "ios · decode100Products · embedded",
    )
    assert bars(android) == bars(ios)


def test_the_device_os_and_build_type_are_printed_and_emulator_rows_labelled():
    emulator = PIXEL | {"device": "Google sdk_gphone64_arm64", "emulator": "True"}
    rows = [
        timing("kmp", 1, 1),
        timing("kmp", 1, 1, workload="ingest100Products", where=emulator),
        timing("kmp", 1, 1, where=SIMULATOR),
    ]

    assert [chart.findtext("p[@class='where']") for chart in charts(report(rows))] == [
        "Google Pixel 9, Android API 36, release",
        "Google sdk_gphone64_arm64, Android API 36, release, emulator",
        "iPhone 17 Pro, iOS 26.5, release, simulator",
    ]


def test_a_core_with_no_row_for_a_workload_is_shown_as_missing():
    dkjson = "decode100ProductsDkjson"
    rows = [
        timing("kmp", 1, 1),
        timing("lua", 2, 2),
        timing("rust", 1, 1),
        timing("lua", 3, 3, workload=dkjson),
    ]

    _, lua_only = charts(report(rows))

    assert lua_only.findtext("h2") == f"android · {dkjson} · embedded"
    assert list(bars(lua_only)) == ["lua"]
    assert {
        g.get("data-core"): g.findtext("text[@class='missing']") for g in lua_only.iter("g")
    } == {
        "kmp": "missing",
        "lua": None,
        "rust": "missing",
    }


def test_each_embedded_kmp_storage_row_on_android_says_it_ran_on_the_os_sqlite():
    batched = PIXEL | {"storage": "batched"}
    rows = [
        timing(core, 1, 1, workload=workload, where=where)
        for core in ("kmp", "rust")
        for workload, where in [
            ("decode100Products", PIXEL),
            ("ingest100Products", PIXEL),
            ("ingest100Products", batched),
            ("ingest100Products", SIMULATOR),
            ("page10000RowsBy20", PIXEL),
            ("search10000Rows", PIXEL),
        ]
    ]

    notes = {
        (chart.findtext("h2"), g.get("data-core")): g.findtext("text[@class='sqlite']")
        for chart in charts(report(rows))
        for g in chart.iter("g")
    }

    on_os = "on Android's own SQLite, not the bundled one"
    assert {key: note for key, note in notes.items() if note} == {
        ("android · ingest100Products · embedded", "kmp"): on_os,
        ("android · page10000RowsBy20 · embedded", "kmp"): on_os,
        ("android · search10000Rows · embedded", "kmp"): on_os,
    }


def write_results(folder, rows):
    folder.mkdir(parents=True)
    with (folder / "results.csv").open("w", newline="") as results:
        writer = csv.DictWriter(results, fieldnames=[*rows[0], "peak_bytes"])
        writer.writeheader()
        writer.writerows(rows)


def test_make_bench_report_writes_the_file_from_the_results_directories_it_is_given(tmp_path):
    """Read with `make -n`, then run in this process so coverage sees the script."""
    write_results(tmp_path / "android" / "20261218T0400", [timing("kmp", 1, 1)])
    write_results(tmp_path / "ios", [timing("rust", 1, 1, where=SIMULATOR)])
    out = tmp_path / "report.html"
    results = f"RESULTS={tmp_path / 'android'} {tmp_path / 'ios'}"
    recipe = subprocess.run(
        ["make", "--no-print-directory", "-n", "bench-report", results, f"REPORT={out}"],
        cwd=ROOT, capture_output=True, text=True, check=True,
    ).stdout  # fmt: skip
    [command] = recipe.splitlines()
    script, *arguments = shlex.split(command.removeprefix("uv run python "))
    assert script == "scripts/bench_report.py"

    bench_report.main(arguments)

    assert [chart.findtext("h2") for chart in charts(out.read_text())] == [
        "android · decode100Products · embedded",
        "ios · decode100Products · embedded",
    ]


def test_make_bench_report_puts_the_verdict_at_the_top_of_the_report(tmp_path):
    write_results(tmp_path / "recorded", [timing("kmp", 1, 1)])
    verdict = tmp_path / "verdict.md"
    verdict.write_text("# Verdict\n\nUniFFI is slow\nthrough JNA.\n")
    out = tmp_path / "report.html"
    recipe = subprocess.run(
        ["make", "--no-print-directory", "-n", "bench-report",
         f"RESULTS={tmp_path / 'recorded'}", f"REPORT={out}", f"VERDICT={verdict}"],
        cwd=ROOT, capture_output=True, text=True, check=True,
    ).stdout  # fmt: skip

    bench_report.main(shlex.split(recipe.removeprefix("uv run python scripts/bench_report.py ")))

    first, second, *_ = ET.fromstring(out.read_text()).findall("body/section")
    assert [(element.tag, element.text) for element in first] == [
        ("h1", "Verdict"),
        ("p", "UniFFI is slow\nthrough JNA."),
    ]
    assert (first.get("class"), second.get("class")) == ("verdict", "chart")


def test_the_verdicts_subheadings_bullets_and_inline_marks_are_rendered_and_its_text_escaped():
    verdict = "## Boundary\n\n- **UniFFI is slow:** `noOp`,\n  p95 < 1.5\n- KMP & Lua"

    section = ET.fromstring(report([], verdict)).find("body/section[@class='verdict']")

    assert ET.tostring(section, encoding="unicode") == (
        '<section class="verdict"><h2>Boundary</h2><ul>'
        "<li><strong>UniFFI is slow:</strong> <code>noOp</code>,\n  p95 &lt; 1.5</li>"
        "<li>KMP &amp; Lua</li>"
        "</ul></section>"
    )


def delegated_rows(html):
    return ET.fromstring(html).find(".//section[@class='delegated']").iter("tr")


def delegated(html):
    """The delegated-storage table's rows, as the text of their cells keyed by their first four."""
    return {
        tuple(cells[:4]): cells[4:]
        for cells in (
            [td.text for td in tr.iter("td") if not td.get("class")] for tr in delegated_rows(html)
        )
        if cells
    }


def test_each_delegated_row_shows_its_overhead_over_the_same_cores_embedded_row():
    ingest = "ingest100Products"
    rows = [
        timing("rust", 10, 10, workload=ingest),
        timing("rust", 12.5, 13, workload=ingest, where=PIXEL | {"storage": "batched"}),
        timing("rust", 25, 30, workload=ingest, where=PIXEL | {"storage": "chatty"}),
        timing("lua", 40, 40, workload=ingest),
        timing("lua", 30, 30, workload=ingest, where=PIXEL | {"storage": "batched"}),
    ]

    assert delegated(report(rows)) == {
        ("android", ingest, "lua", "batched"): ["30.00", "40.00", "-10.00 ms (-25%)"],
        ("android", ingest, "rust", "batched"): ["12.50", "10.00", "+2.50 ms (+25%)"],
        ("android", ingest, "rust", "chatty"): ["25.00", "10.00", "+15.00 ms (+150%)"],
    }


def test_a_delegated_row_with_no_embedded_row_says_so():
    rows = [
        timing("kmp", 5, 5, workload="search10000Rows"),
        timing("rust", 8, 8, workload="search10000Rows", where=PIXEL | {"storage": "chatty"}),
    ]

    assert delegated(report(rows)) == {
        ("android", "search10000Rows", "rust", "chatty"): ["8.00", "-", "no embedded row"],
    }


def test_the_main_comparisons_charts_hold_embedded_rows_only():
    rows = [
        timing(core, 1, 1, workload="ingest100Products", where=PIXEL | {"storage": storage})
        for core in ("kmp", "rust")
        for storage in ("embedded", "batched", "chatty")
    ]

    assert [chart.findtext("h2") for chart in charts(report(rows))] == [
        "android · ingest100Products · embedded",
    ]


def test_each_android_kmp_row_says_its_baseline_ran_on_the_os_sqlite_and_its_port_on_the_bundled():
    rows = [
        timing(core, 1, 1, workload="page10000RowsBy20", where=where | {"storage": storage})
        for core in ("kmp", "rust")
        for where in (PIXEL, SIMULATOR)
        for storage in ("embedded", "batched", "chatty")
    ]

    notes = {
        tuple(td.text for td in tr.findall("td")[:4]): tr.findtext("td[@class='sqlite']")
        for tr in delegated_rows(report(rows))
    }

    differ = "embedded on Android's own SQLite, the port on the bundled one"
    assert {key: note for key, note in notes.items() if note} == {
        ("android", "page10000RowsBy20", "kmp", "batched"): differ,
        ("android", "page10000RowsBy20", "kmp", "chatty"): differ,
    }


def test_the_delegated_section_states_the_outcome_it_expected():
    section = ET.fromstring(report([timing("kmp", 1, 1)])).find(".//section[@class='delegated']")

    assert (section.findtext("h2"), section.findtext("p[@class='expected']")) == (
        "Delegated storage against the embedded baseline",
        "Expected: batched close to embedded on every core; chatty worst for UniFFI on Android"
        " and for Lua, and free for KMP on Android.",
    )


def test_the_delegated_table_names_its_columns():
    section = ET.fromstring(report([timing("kmp", 1, 1)])).find(".//section[@class='delegated']")

    assert [th.text for th in section.iter("th")] == [
        "platform",
        "workload",
        "core",
        "storage",
        "median ms",
        "embedded ms",
        "overhead",
        "device",
        "SQLite",
    ]


def glue(platform, core, part, lines):
    return {
        "platform": platform,
        "core": core,
        "measure": "glue_lines",
        "part": part,
        "value": lines,
    }


def test_the_delegated_section_gives_the_lines_of_port_code_per_platform():
    rows = [
        timing("kmp", 1, 1),
        glue("android", "rust", "storage port", "132"),
        glue("android", "lua", "storage port", "343"),
        glue("android", "lua", "adapter", "90"),
        glue("ios", "rust", "storage port", "120"),
    ]

    section = ET.fromstring(report(rows)).find(".//section[@class='delegated']")

    assert [p.text for p in section.findall("p[@class='port']")] == [
        "Port code on android: lua 343 lines, rust 132 lines",
        "Port code on ios: rust 120 lines",
    ]


def test_make_bench_report_reads_the_port_lines_from_bench_statics_csv(tmp_path):
    results = tmp_path / "recorded"
    write_results(results / "android", [timing("kmp", 1, 1)])
    with (results / "static.csv").open("w", newline="") as static:
        port = glue("android", "rust", "storage port", "132") | {"git_sha": "0f2bba5"}
        writer = csv.DictWriter(static, fieldnames=list(port))
        writer.writeheader()
        writer.writerow(port)
    out = tmp_path / "report.html"

    bench_report.main(["--out", str(out), str(results)])

    section = ET.fromstring(out.read_text()).find(".//section[@class='delegated']")
    assert section.findtext("p[@class='port']") == "Port code on android: rust 132 lines"


def test_each_delegated_row_names_its_device_and_is_set_against_that_devices_embedded_row():
    emulator = PIXEL | {"device": "Google sdk_gphone64_arm64", "emulator": "True"}
    ingest = "ingest100Products"
    rows = [
        timing("rust", 10, 10, workload=ingest),
        timing("rust", 12, 12, workload=ingest, where=PIXEL | {"storage": "batched"}),
        timing("rust", 20, 20, workload=ingest, where=emulator),
        timing("rust", 30, 30, workload=ingest, where=emulator | {"storage": "batched"}),
    ]

    assert sorted(
        (tr.findtext("td[@class='where']"), tr.findall("td")[6].text)
        for tr in delegated_rows(report(rows))
        if tr.find("td") is not None
    ) == [
        ("Google Pixel 9, Android API 36, release", "+2.00 ms (+20%)"),
        ("Google sdk_gphone64_arm64, Android API 36, release, emulator", "+10.00 ms (+50%)"),
    ]


def test_the_port_line_gives_each_core_once_taking_the_last_count_read():
    rows = [
        timing("kmp", 1, 1),
        glue("android", "rust", "storage port", "130"),
        glue("android", "rust", "storage port", "132"),
    ]

    section = ET.fromstring(report(rows)).find(".//section[@class='delegated']")

    assert section.findtext("p[@class='port']") == "Port code on android: rust 132 lines"


def static(platform, core, measure, part, value, abi=""):
    return {
        "platform": platform,
        "core": core,
        "measure": measure,
        "part": part,
        "abi": abi,
        "value": value,
        "host_model": "Mac16,1",
        "host_os": "macOS 26.1",
        "build_config": "release",
    }


def table(html, section):
    """A measure section's table as the text of each row's cells, header first."""
    found = ET.fromstring(html).find(f".//section[@class='{section}']")
    return [[cell.text for cell in tr] for tr in found.iter("tr")]


def notes(html, section):
    found = ET.fromstring(html).find(f".//section[@class='{section}']")
    return [p.text for p in found.findall("p[@class='note']")]


def test_the_size_table_sums_each_cores_libraries_per_abi_in_a_column_per_core():
    rows = [
        static("android", "rust", "stripped_bytes", "libshared_core.so", "3000000", "arm64-v8a"),
        static("android", "rust", "stripped_bytes", "libjnidispatch.so", "150000", "arm64-v8a"),
        static("android", "lua", "stripped_bytes", "libshared_core_lua.so", "1250000", "arm64-v8a"),
        static("android", "kmp", "dex_bytes", "bytecode", "420000"),
        static("ios", "kmp", "stripped_bytes", "SharedCore.framework", "2500000", "arm64"),
    ]

    html = report(rows)

    assert notes(html, "size") == [
        "Rust's and Lua's libraries carry their own SQLite; KMP's uses the OS's."
    ]
    assert table(html, "size") == [
        ["platform", "measure", "ABI", "host", "kmp KB", "lua KB", "rust KB"],
        ["android", "dex_bytes", "-", "Mac16,1, macOS 26.1, release", "420", "-", "-"],
        [
            "android",
            "stripped_bytes",
            "arm64-v8a",
            "Mac16,1, macOS 26.1, release",
            "-",
            "1250",
            "3150",
        ],
        ["ios", "stripped_bytes", "arm64", "Mac16,1, macOS 26.1, release", "2500", "-", "-"],
    ]


def peak(core, megabytes, *, workload="ingest10000Products", where=PIXEL):
    return where | {"core": core, "workload": workload, "peak_bytes": str(megabytes * 1_000_000)}


def test_the_memory_table_gives_each_cores_peak_per_workload_and_device():
    rows = [
        timing("kmp", 1, 1) | {"peak_bytes": ""},
        peak("kmp", 41.5),
        peak("rust", 30.25),
        peak("lua", 12, where=SIMULATOR),
    ]

    html = report(rows)

    assert notes(html, "memory") == [
        "Peak memory is resident (VmHWM) on Android and physical footprint on iOS: compare cores"
        " on one platform, never one platform with the other."
    ]
    assert table(html, "memory") == [
        ["platform", "workload", "storage", "device", "kmp MB", "lua MB", "rust MB"],
        ["android", "ingest10000Products", "embedded", "Google Pixel 9, Android API 36, release",
         "41.50", "-", "30.25"],
        ["ios", "ingest10000Products", "embedded", "iPhone 17 Pro, iOS 26.5, release, simulator",
         "-", "12.00", "-"],
    ]  # fmt: skip


def build(platform, core, measure, seconds, note=""):
    return {
        "platform": platform,
        "core": core,
        "measure": measure,
        "value": seconds,
        "note": note,
        "host_model": "Mac16,1",
        "os_version": "macOS 26.1",
        "build_config": "release",
    }


def test_the_build_table_gives_each_cores_clean_and_incremental_seconds_with_their_notes():
    amalgamation = "almost all of it is SQLite's amalgamation"
    rows = [
        build("android", "kmp", "clean_build_s", "41.2"),
        build("android", "lua", "clean_build_s", "18.7", amalgamation),
        build("android", "lua", "incremental_build_s", "2.1"),
        build("android", "rust", "clean_build_s", "95.0"),
    ]

    html = report(rows)

    assert notes(html, "build") == [f"lua clean_build_s on android: {amalgamation}"]
    assert table(html, "build") == [
        ["platform", "measure", "host", "kmp s", "lua s", "rust s"],
        ["android", "clean_build_s", "Mac16,1, macOS 26.1, release", "41.2", "18.7", "95.0"],
        ["android", "incremental_build_s", "Mac16,1, macOS 26.1, release", "-", "2.1", "-"],
    ]


def test_the_glue_table_gives_each_cores_lines_per_part():
    rows = [
        glue("android", "rust", "adapter", "120"),
        glue("android", "lua", "adapter", "90"),
        glue("android", "rust", "storage port", "132"),
        glue("ios", "kmp", "adapter", "180"),
    ]

    assert table(report(rows), "glue") == [
        ["platform", "part", "kmp lines", "lua lines", "rust lines"],
        ["android", "adapter", "-", "90", "120"],
        ["android", "storage port", "-", "-", "132"],
        ["ios", "adapter", "180", "-", "-"],
    ]


def test_a_missing_csv_leaves_a_line_naming_each_measure_it_would_have_given(tmp_path):
    results = tmp_path / "recorded"
    write_results(results / "android", [timing("kmp", 1, 1), peak("kmp", 40)])
    seconds = build("android", "kmp", "clean_build_s", "41.2")
    with (results / "build_times.csv").open("w", newline="") as build_times:
        writer = csv.DictWriter(build_times, fieldnames=list(seconds))
        writer.writeheader()
        writer.writerow(seconds)
    out = tmp_path / "report.html"

    bench_report.main(["--out", str(out), str(results)])

    html = out.read_text()
    assert {
        section.get("class"): section.findtext("p[@class='absent']")
        for section in ET.fromstring(html).iter("section")
        if section.get("class") in ("size", "memory", "build", "glue")
    } == {
        "size": "Binary size is absent: no static.csv row gives it.",
        "memory": None,
        "build": None,
        "glue": "Hand-written glue is absent: no static.csv row gives it.",
    }
    assert table(html, "build")[1] == [
        "android", "clean_build_s", "Mac16,1, macOS 26.1, release", "41.2",
    ]  # fmt: skip


def test_a_library_read_from_two_runs_counts_once_taking_the_last_size_read():
    library = ("android", "lua", "stripped_bytes", "libshared_core_lua.so")
    rows = [static(*library, "1300000", "arm64-v8a"), static(*library, "1250000", "arm64-v8a")]

    assert table(report(rows), "size")[1][-1] == "1250"
