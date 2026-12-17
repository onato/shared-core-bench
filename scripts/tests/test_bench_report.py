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
