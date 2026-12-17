import csv
import json

import bench_collect

PIXEL = {
    "brand": "google",
    "model": "Pixel 8 Pro",
    "fingerprint": "google/husky/husky:16/BP2A.250605.031/13581935:user/release-keys",
    "version": {"sdk": 36},
}
TIMINGS = {"median": 300, "runs": [500, 100, 300, 200, 400]}
INGEST = {
    "name": "ingest1000Products",
    "className": "bench.benchmark.IngestBenchmark",
    "metrics": {"timeNs": TIMINGS},
}


def androidx_report(build=PIXEL, benchmark=INGEST):
    """The parts of androidx.benchmark's `*-benchmarkData.json` the collector reads."""
    return {"context": {"build": build}, "benchmarks": [benchmark]}


def collect(report=None):
    labels = {"core": "kmp", "storage": "embedded", "build_type": "release", "git_sha": "abc1234"}
    return bench_collect.collect(report or androidx_report(), **labels)


def test_each_benchmark_becomes_one_row_with_its_timings():
    [row] = collect()

    assert [row[k] for k in ("suite", "workload", "n", "median_ns", "p95_ns", "runs")] == [
        "core", "ingest1000Products", 1000, 300, 500, 5,
    ]  # fmt: skip


def test_boundary_benchmarks_are_the_boundary_suite_with_their_size_as_n():
    boundary = {"name": "bytesIn1024Bytes", "className": "bench.benchmark.BoundaryBenchmark"}
    [row] = collect(androidx_report(benchmark=INGEST | boundary))

    assert [row[k] for k in ("suite", "workload", "n")] == ["boundary", "bytesIn1024Bytes", 1024]


def test_rows_record_device_os_core_storage_build_type_and_git_sha():
    [row] = collect()

    keys = ("platform", "device", "os", "core", "storage", "build_type", "git_sha")
    assert [row[k] for k in keys] == [
        "android", "google Pixel 8 Pro", "Android API 36", "kmp", "embedded", "release", "abc1234",
    ]  # fmt: skip


def test_emulator_results_are_labelled_as_emulator():
    fingerprint = (
        "google/sdk_gphone64_arm64/emu64a:16/BE2A.250530.026.F3/13894323:userdebug/dev-keys"
    )
    emulator = PIXEL | {"model": "sdk_gphone64_arm64", "fingerprint": fingerprint}

    [device] = collect()
    [emulated] = collect(androidx_report(build=emulator))

    assert (device["emulator"], emulated["emulator"]) == (False, True)


def test_workload_drops_the_prefix_androidx_adds_for_suppressed_errors():
    [row] = collect(androidx_report(benchmark=INGEST | {"name": "EMULATOR_ingest1000Products"}))

    assert row["workload"] == "ingest1000Products"


def test_a_cold_start_is_an_app_suite_row_of_its_time_to_initial_display_in_ns():
    startup = {
        "name": "coldStartFromCache1000Products",
        "className": "bench.macrobenchmark.StartupBenchmark",
        "metrics": {
            "timeToInitialDisplayMs": {"median": 300.5, "runs": [500.0, 100.0, 300.5, 200.0, 400.0]}
        },
        "sampledMetrics": {},
    }
    [row] = collect(androidx_report(benchmark=startup))

    assert [row[k] for k in ("suite", "workload", "n", "median_ns", "p95_ns", "runs")] == [
        "app", "coldStartFromCache1000Products timeToInitialDisplayMs", 1000, 300_500_000,
        500_000_000, 5,
    ]  # fmt: skip


def test_a_scroll_is_one_row_per_frame_timing_with_p50_as_median_and_p95_as_p95():
    def sampled(p50, p95):
        return {"P50": p50, "P90": 9.0, "P95": p95, "P99": 30.0, "runs": [[4.0, 5.0], [6.0]]}

    scroll = {
        "name": "scroll1000Products",
        "className": "bench.macrobenchmark.ScrollBenchmark",
        "metrics": {"frameCount": {"median": 240.0, "runs": [238.0, 242.0]}},
        "sampledMetrics": {
            "frameDurationCpuMs": sampled(4.5, 12.0),
            "frameOverrunMs": sampled(-6.0, 2.5),
        },
    }
    rows = collect(androidx_report(benchmark=scroll))

    keys = ("suite", "workload", "n", "median_ns", "p95_ns", "runs")
    assert [[row[k] for k in keys] for row in rows] == [
        ["app", "scroll1000Products frameDurationCpuMs", 1000, 4_500_000, 12_000_000, 2],
        ["app", "scroll1000Products frameOverrunMs", 1000, -6_000_000, 2_500_000, 2],
    ]


def test_table_groups_by_workload_with_cores_as_columns():
    where = {"platform": "android", "storage": "embedded"}
    rows = [
        where | {"workload": "ingest1000Products", "core": "rust", "median_ns": 8_000_000},
        where | {"workload": "decode100Products", "core": "kmp", "median_ns": 1_000_000},
        where | {"workload": "ingest1000Products", "core": "kmp", "median_ns": 12_500_000},
    ]

    assert bench_collect.table(rows) == (
        "| workload | platform | storage | kmp (median ms) | rust (median ms) |\n"
        "| --- | --- | --- | --- | --- |\n"
        "| decode100Products | android | embedded | 1.00 | - |\n"
        "| ingest1000Products | android | embedded | 12.50 | 8.00 |\n"
    )


def test_main_saves_the_rows_it_finds_under_the_output_directory_and_prints_them(tmp_path, capsys):
    device = tmp_path / "connected" / "releaseAndroidTest" / "connected" / "DOC_API36(AVD) - 16"
    device.mkdir(parents=True)
    (device / "bench.benchmark.test-benchmarkData.json").write_text(json.dumps(androidx_report()))
    (device / "logcat.txt").write_text("not a report")
    out = tmp_path / "results" / "20261123T0100"
    labels = [
        "--core",
        "kmp",
        "--storage",
        "embedded",
        "--build-type",
        "release",
        "--git-sha",
        "a1",
    ]

    status = bench_collect.main(
        [*labels, "--out", str(out), str(tmp_path / "connected")], host_load=0.5
    )

    saved = json.loads((out / "results.json").read_text())
    assert (status, [row["workload"] for row in saved]) == (0, ["ingest1000Products"])
    assert capsys.readouterr().out.splitlines()[-2:] == [
        "| ingest1000Products | android | embedded | 0.00 |",
        "unsteady: ingest1000Products android kmp embedded, p95 1.67 times its median",
    ]


def test_main_on_an_android_output_with_no_reports_fails_naming_core_storage_and_directory(
    tmp_path, capsys
):
    output = tmp_path / "connected"
    output.mkdir()
    out = tmp_path / "results" / "20261211T0100"
    labels = ["--core", "rust", "--storage", "chatty", "--build-type", "release", "--git-sha", "a1"]

    status = bench_collect.main([*labels, "--out", str(out), str(output)], host_load=0.5)

    assert (status, capsys.readouterr().err) == (
        1,
        f"bench_collect: no measurements for core rust, storage chatty in {output}\n",
    )


def test_table_shows_a_delegated_rows_overhead_over_its_embedded_row():
    where = {"workload": "ingest1000Products", "platform": "android", "core": "kmp"}
    rows = [
        where | {"storage": "embedded", "median_ns": 12_500_000},
        where | {"storage": "batched", "median_ns": 15_000_000},
    ]

    assert bench_collect.table(rows) == (
        "| workload | platform | storage | kmp (median ms) | kmp overhead |\n"
        "| --- | --- | --- | --- | --- |\n"
        "| ingest1000Products | android | batched | 15.00 | +2.50 ms (+20%) |\n"
        "| ingest1000Products | android | embedded | 12.50 |  |\n"
    )


def test_a_delegated_row_without_an_embedded_row_shows_a_dash_for_its_overhead():
    row = {"workload": "search10000Rows", "platform": "android", "core": "kmp"}

    assert bench_collect.table([row | {"storage": "chatty", "median_ns": 3_000_000}]) == (
        "| workload | platform | storage | kmp (median ms) | kmp overhead |\n"
        "| --- | --- | --- | --- | --- |\n"
        "| search10000Rows | android | chatty | 3.00 | — |\n"
    )


def test_main_adds_a_variants_rows_to_the_results_already_saved_and_prints_them_all(
    tmp_path, capsys
):
    output = tmp_path / "connected"
    output.mkdir()
    (output / "bench.benchmark.test-benchmarkData.json").write_text(json.dumps(androidx_report()))
    out = tmp_path / "results" / "20261125T0100"
    labels = ["--core", "kmp", "--build-type", "release", "--git-sha", "a1", "--out", str(out)]

    for storage in ("embedded", "chatty"):
        bench_collect.main([*labels, "--storage", storage, str(output)], host_load=0.5)

    saved = json.loads((out / "results.json").read_text())
    assert [row["storage"] for row in saved] == ["embedded", "chatty"]
    assert capsys.readouterr().out.splitlines()[-4:] == [
        "| ingest1000Products | android | chatty | 0.00 | +0.00 ms (+0%) |",
        "| ingest1000Products | android | embedded | 0.00 |  |",
        "unsteady: ingest1000Products android kmp embedded, p95 1.67 times its median",
        "unsteady: ingest1000Products android kmp chatty, p95 1.67 times its median",
    ]


BENCH_TESTS_LINE = (
    'BENCH {"suite": "core", "workload": "ingest1000Products", "device": "iPhone17,1", '
    '"os": "iOS 26.5", "simulator": true, "runs_ns": [500, 100, 300, 200, 400]}'
)


def test_a_bench_tests_line_becomes_an_ios_row_labelled_as_simulator():
    started = "Test Case '-[BenchTests.IngestBenchmark ingest1000Products]' started."
    log = f"{started}\n{BENCH_TESTS_LINE}\n"
    labels = {"core": "kmp", "storage": "embedded", "build_type": "release", "git_sha": "abc1234"}

    [row] = bench_collect.collect_ios(log, **labels)

    assert row == {
        "platform": "ios", "device": "iPhone17,1", "os": "iOS 26.5", "emulator": True,
        "core": "kmp", "storage": "embedded", "build_type": "release", "git_sha": "abc1234",
        "suite": "core", "workload": "ingest1000Products", "n": 1000,
        "median_ns": 300, "p95_ns": 500, "runs": 5,
    }  # fmt: skip


def test_main_on_ios_saves_the_rows_of_every_bench_tests_line_in_the_log_and_prints_them(
    tmp_path, capsys
):
    boundary = BENCH_TESTS_LINE.replace('"core"', '"boundary"').replace(
        "ingest1000Products", "bytesIn1024Bytes"
    )
    log = tmp_path / "xcodebuild.log"
    log.write_text(f"Testing started\n{BENCH_TESTS_LINE}\n{boundary}\n** TEST SUCCEEDED **\n")
    out = tmp_path / "results" / "20261130T0100"
    labels = [
        "--core",
        "kmp",
        "--storage",
        "embedded",
        "--build-type",
        "release",
        "--git-sha",
        "a1",
    ]

    status = bench_collect.main(
        [*labels, "--platform", "ios", "--out", str(out), str(log)], host_load=0.5
    )

    saved = json.loads((out / "results.json").read_text())
    assert (status, [row["workload"] for row in saved]) == (
        0,
        ["ingest1000Products", "bytesIn1024Bytes"],
    )
    assert capsys.readouterr().out.splitlines()[-4:] == [
        "| bytesIn1024Bytes | ios | embedded | 0.00 |",
        "| ingest1000Products | ios | embedded | 0.00 |",
        "unsteady: ingest1000Products ios kmp embedded, p95 1.67 times its median",
        "unsteady: bytesIn1024Bytes ios kmp embedded, p95 1.67 times its median",
    ]


def test_main_on_an_ios_log_with_no_measurement_lines_fails_naming_core_storage_and_log(
    tmp_path, capsys
):
    log = tmp_path / "xcodebuild.log"
    log.write_text("Testing started\nExecuted 0 tests\n** TEST SUCCEEDED **\n")
    out = tmp_path / "results" / "20261211T0100"
    labels = ["--core", "kmp", "--storage", "batched", "--build-type", "release", "--git-sha", "a1"]

    status = bench_collect.main(
        [*labels, "--platform", "ios", "--out", str(out), str(log)], host_load=0.5
    )

    assert (status, capsys.readouterr().err) == (
        1,
        f"bench_collect: no measurements for core kmp, storage batched in {log}\n",
    )


BENCH_CONTEXT_LINE = 'BENCH-CONTEXT {"device": "iPhone18,1", "os": "iOS 27.2", "simulator": true}'
# XCTest's own line for a `measure(metrics:)` block, as xcodebuild prints it.
MEASURED_LINE = (
    "/ios/BenchUITests/StartupBenchmark.swift:20: Test Case '-[BenchUITests.StartupBenchmark "
    "testColdStartEmptyCache1000Products]' measured [Duration (firstPage), s] average: 1.063, "
    "relative standard deviation: 1.663%, values: [1.080441, 1.045103, 1.1], "
    "performanceMetricID:com.apple.dt.XCTMetric_OSSignpost-firstPage.duration, "
    'baselineName: "", baselineAverage: , polarity: prefers smaller'
)


def test_an_xctest_measured_line_becomes_an_app_row_named_like_androids_with_its_metric():
    log = f"{BENCH_CONTEXT_LINE}\n{MEASURED_LINE}\n"
    labels = {"core": "kmp", "storage": "embedded", "build_type": "release", "git_sha": "abc1234"}

    [row] = bench_collect.collect_ios(log, **labels)

    assert row == {
        "platform": "ios", "device": "iPhone18,1", "os": "iOS 27.2", "emulator": True,
        "core": "kmp", "storage": "embedded", "build_type": "release", "git_sha": "abc1234",
        "suite": "app", "workload": "coldStartEmptyCache1000Products Duration (firstPage)",
        "n": 1000,
        "median_ns": 1_080_441_000, "p95_ns": 1_100_000_000, "runs": 3,
    }  # fmt: skip


def test_measured_lines_keep_times_in_ms_and_leave_out_rates_such_as_hitch_time_ratio():
    scroll = "testScroll1000Products]' measured"
    hitches = MEASURED_LINE.replace("testColdStartEmptyCache1000Products]' measured", scroll)
    total = hitches.replace("[Duration (firstPage), s]", "[Hitches Total Duration (Scroll), ms]")
    ratio = hitches.replace("[Duration (firstPage), s]", "[Hitch Time Ratio (Scroll), ms per s]")
    frames = hitches.replace("[Duration (firstPage), s]", "[Frame Rate (Scroll), fps]")
    log = "\n".join([BENCH_CONTEXT_LINE, total, ratio, frames])
    labels = {"core": "kmp", "storage": "embedded", "build_type": "release", "git_sha": "abc1234"}

    rows = bench_collect.collect_ios(log, **labels)

    assert [(row["workload"], row["median_ns"]) for row in rows] == [
        ("scroll1000Products Hitches Total Duration (Scroll)", 1_080_441)
    ]


def collect_main(tmp_path, *storages, host_load=0.5):
    output = tmp_path / "connected"
    output.mkdir(exist_ok=True)
    (output / "bench.benchmark.test-benchmarkData.json").write_text(json.dumps(androidx_report()))
    out = tmp_path / "results" / "20261217T0100"
    labels = ["--core", "kmp", "--build-type", "release", "--git-sha", "a1", "--out", str(out)]
    for storage in storages:
        bench_collect.main([*labels, "--storage", storage, str(output)], host_load=host_load)
    return out


def test_a_collected_run_writes_results_csv_one_line_per_row_with_a_header(tmp_path):
    out = collect_main(tmp_path, "embedded")

    assert (out / "results.csv").read_text().splitlines() == [
        "platform,device,os,emulator,core,storage,build_type,git_sha,suite,workload,n,"
        "median_ns,p95_ns,runs,host_load",
        "android,google Pixel 8 Pro,Android API 36,False,kmp,embedded,release,a1,core,"
        "ingest1000Products,1000,300,500,5,0.5",
    ]


def test_each_row_carries_the_host_load_it_was_collected_under(tmp_path):
    collect_main(tmp_path, "embedded", host_load=1.5)
    out = collect_main(tmp_path, "chatty", host_load=3.25)

    with (out / "results.csv").open() as export:
        rows = list(csv.DictReader(export))
    assert [(row["storage"], row["host_load"]) for row in rows] == [
        ("embedded", "1.5"),
        ("chatty", "3.25"),
    ]


def test_a_row_whose_p95_is_over_1_5_times_its_median_is_named_with_its_ratio():
    where = {"platform": "android", "core": "rust", "storage": "chatty", "median_ns": 2_000_000}
    rows = [
        where | {"workload": "ingest1000Products", "p95_ns": 3_600_000},
        where | {"workload": "search10000Rows", "p95_ns": 2_900_000},
    ]

    assert bench_collect.unsteady(rows) == (
        "unsteady: ingest1000Products android rust chatty, p95 1.80 times its median\n"
    )


def test_a_row_whose_median_is_not_above_zero_such_as_a_frame_overrun_is_not_judged():
    overrun = {"workload": "scroll1000Products frameOverrunMs", "platform": "android"}
    rows = [
        overrun
        | {"core": "kmp", "storage": "embedded", "median_ns": -6_000_000, "p95_ns": 2_500_000},
        overrun | {"core": "lua", "storage": "embedded", "median_ns": 0, "p95_ns": 1_000_000},
    ]

    assert bench_collect.unsteady(rows) == ""


def test_a_peak_memory_measurement_becomes_a_core_row_in_bytes():
    peak = {"name": "ingest10000Products", "peakBytes": 187_695_104}
    [row] = collect(androidx_report(benchmark=peak))

    assert {k: row[k] for k in ("suite", "workload", "n", "peak_bytes", "runs")} == {
        "suite": "core", "workload": "ingest10000Products", "n": 10000,
        "peak_bytes": 187_695_104, "runs": 1,
    }  # fmt: skip


def test_table_prints_peak_memory_in_mb_in_its_own_table_after_the_timings():
    where = {"workload": "ingest10000Products", "platform": "android"}
    rows = [
        where | {"core": "kmp", "storage": "embedded", "median_ns": 90_000_000},
        where | {"core": "kmp", "storage": "embedded", "peak_bytes": 187_695_104},
        where | {"core": "rust", "storage": "batched", "peak_bytes": 52_500_000},
    ]

    assert bench_collect.table(rows) == (
        "| workload | platform | storage | kmp (median ms) |\n"
        "| --- | --- | --- | --- |\n"
        "| ingest10000Products | android | embedded | 90.00 |\n"
        "\n"
        "| workload | platform | storage | kmp (peak MB) | rust (peak MB) |\n"
        "| --- | --- | --- | --- | --- |\n"
        "| ingest10000Products | android | batched | - | 52.50 |\n"
        "| ingest10000Products | android | embedded | 187.70 | - |\n"
    )


def test_a_peak_memory_row_has_no_spread_to_judge():
    peak = {"workload": "ingest10000Products", "platform": "android", "core": "lua"}

    assert bench_collect.unsteady([peak | {"storage": "chatty", "peak_bytes": 52_500_000}]) == ""


def test_main_collects_the_peak_memory_report_beside_the_benchmark_reports(tmp_path, capsys):
    output = tmp_path / "connected"
    output.mkdir()
    peak = {"name": "ingest10000Products", "peakBytes": 187_695_104}
    report = output / "bench.benchmark.PeakMemoryBenchmark-memoryData.json"
    report.write_text(json.dumps(androidx_report(benchmark=peak)))
    labels = ["--core", "kmp", "--storage", "embedded", "--build-type", "release", "--git-sha", "a"]

    status = bench_collect.main([*labels, "--out", str(tmp_path / "out"), str(output)], host_load=0)

    assert (status, capsys.readouterr().out.splitlines()[-1]) == (
        0,
        "| ingest10000Products | android | embedded | 187.70 |",
    )


def test_table_of_peak_memory_alone_has_no_timings_table():
    peak = {"workload": "ingest10000Products", "platform": "android", "storage": "embedded"}

    assert bench_collect.table([peak | {"core": "rust", "peak_bytes": 52_500_000}]) == (
        "| workload | platform | storage | rust (peak MB) |\n"
        "| --- | --- | --- | --- |\n"
        "| ingest10000Products | android | embedded | 52.50 |\n"
    )


def test_a_peak_memory_run_after_a_timing_run_adds_its_column_to_results_csv(tmp_path):
    out = collect_main(tmp_path, "embedded")
    memory = tmp_path / "memory"
    memory.mkdir()
    peak = {"name": "ingest10000Products", "peakBytes": 187_695_104}
    report = memory / "bench.benchmark.PeakMemoryBenchmark-memoryData.json"
    report.write_text(json.dumps(androidx_report(benchmark=peak)))
    labels = ["--core", "kmp", "--storage", "embedded", "--build-type", "release", "--git-sha", "a"]

    status = bench_collect.main([*labels, "--out", str(out), str(memory)], host_load=0.5)

    with (out / "results.csv").open() as export:
        rows = list(csv.DictReader(export))
    assert (status, [(row["median_ns"], row["peak_bytes"]) for row in rows]) == (
        0,
        [("300", ""), ("", "187695104")],
    )


def test_an_ios_peak_memory_line_becomes_a_row_shaped_like_androids():
    line = (
        'BENCH {"suite": "core", "workload": "ingest10000Products", "device": "iPhone17,1", '
        '"os": "iOS 26.5", "simulator": true, "peak_bytes": 113297664}'
    )
    labels = {"core": "kmp", "storage": "embedded", "build_type": "release", "git_sha": "abc1234"}

    [row] = bench_collect.collect_ios(line, **labels)

    assert row == {
        "platform": "ios", "device": "iPhone17,1", "os": "iOS 26.5", "emulator": True,
        "core": "kmp", "storage": "embedded", "build_type": "release", "git_sha": "abc1234",
        "suite": "core", "workload": "ingest10000Products", "n": 10000,
        "peak_bytes": 113_297_664, "runs": 1,
    }  # fmt: skip


def test_a_peak_table_of_both_platforms_says_their_measures_differ():
    where = {"workload": "ingest10000Products", "storage": "embedded", "core": "kmp"}
    rows = [
        where | {"platform": "android", "peak_bytes": 187_695_104},
        where | {"platform": "ios", "peak_bytes": 113_297_664},
    ]

    assert bench_collect.table(rows).splitlines()[-2:] == [
        "| ingest10000Products | ios | embedded | 113.30 |",
        "Peak memory is resident (VmHWM) on Android and physical footprint on iOS: compare cores"
        " on one platform, never one platform with the other.",
    ]
