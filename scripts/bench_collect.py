"""Turn androidx.benchmark JSON, or BenchTests output on iOS, into result rows and print a table."""

import argparse
import csv
import json
import math
import os
import re
import statistics
import sys
from pathlib import Path

# Fingerprints of the SDK's emulator images; a physical device never carries these.
EMULATOR_MARKERS = ("sdk_gphone", "generic", "emulator")
NS_PER_MS = 1_000_000
BYTES_PER_MB = 1_000_000
EMBEDDED = "embedded"
IOS_MARKER = "BENCH "
IOS_CONTEXT_MARKER = "BENCH-CONTEXT "
# XCTest's line for a `measure(metrics:)` block:
# `-[Bundle.Class testName]' measured [Label, unit] average: ..., values: [1.2, 1.3], ...`.
XCTEST_MEASURED = re.compile(
    r"-\[\w+\.\w+ test(?P<test>\w+)\]' measured \[(?P<metric>[^\]]+), (?P<unit>[^,\]]+)\]"
    r".*? values: \[(?P<values>[^\]]*)\]"
)
# Only times become rows; rates such as `ms per s` (hitch time ratio) or `fps` are not times.
NS_PER_UNIT = {"s": 1_000_000_000, "ms": NS_PER_MS}
PEAK_MEASURES_DIFFER = (
    "Peak memory is resident (VmHWM) on Android and physical footprint on iOS: compare cores"
    " on one platform, never one platform with the other.\n"
)
# #327 counts a run as steady only when every row's p95 is within this of its median.
UNSTEADY_RATIO = 1.5


def collect(report: dict, *, core: str, storage: str, build_type: str, git_sha: str) -> list[dict]:
    build = report["context"]["build"]
    where = {
        "platform": "android",
        "device": f"{build['brand']} {build['model']}",
        "os": f"Android API {build['version']['sdk']}",
        "emulator": any(marker in build["fingerprint"] for marker in EMULATOR_MARKERS),
        "core": core,
        "storage": storage,
        "build_type": build_type,
        "git_sha": git_sha,
    }
    return [
        where | row
        for benchmark in report["benchmarks"]
        for row in (
            [_peak_memory(benchmark)]
            if "peakBytes" in benchmark
            else [_timings(benchmark)]
            if "timeNs" in benchmark["metrics"]
            else _app_timings(benchmark)
        )
    ]


def _peak_memory(benchmark: dict) -> dict:
    """PeakMemoryBenchmark's one measurement: its unit is the column's suffix, as in `median_ns`."""
    return {
        "suite": "core",
        "workload": benchmark["name"],
        "n": int(re.search(r"\d+", benchmark["name"]).group()),
        "peak_bytes": benchmark["peakBytes"],
        "runs": 1,
    }


def _timings(benchmark: dict) -> dict:
    timings = benchmark["metrics"]["timeNs"]
    runs = sorted(timings["runs"])
    # androidx.benchmark prefixes each suppressed error, e.g. `EMULATOR_` or `DEBUGGABLE_`.
    name = re.sub(r"^([A-Z]+_)+", "", benchmark["name"])
    return {
        "suite": "boundary" if benchmark["className"].endswith(".BoundaryBenchmark") else "core",
        "workload": name,
        "n": int(re.search(r"\d+", name).group()),
        "median_ns": timings["median"],
        "p95_ns": runs[math.ceil(0.95 * len(runs)) - 1],
        "runs": len(runs),
    }


def _app_timings(benchmark: dict) -> list[dict]:
    """Macrobenchmark results: one row per metric in ms, as `<name> <metric>`."""
    name = re.sub(r"^([A-Z]+_)+", "", benchmark["name"])
    labels = {"suite": "app", "n": int(re.search(r"\d+", name).group())}
    # Its other metrics, such as `frameCount`, are counts, not times.
    timed = [
        labels
        | {
            "workload": f"{name} {metric}",
            "median_ns": timings["median"] * NS_PER_MS,
            "p95_ns": sorted(timings["runs"])[math.ceil(0.95 * len(timings["runs"])) - 1]
            * NS_PER_MS,
            "runs": len(timings["runs"]),
        }
        for metric, timings in benchmark["metrics"].items()
        if metric.endswith("Ms")
    ]
    # Per-frame samples, pooled across runs into percentiles.
    sampled = [
        labels
        | {
            "workload": f"{name} {metric}",
            "median_ns": samples["P50"] * NS_PER_MS,
            "p95_ns": samples["P95"] * NS_PER_MS,
            "runs": len(samples["runs"]),
        }
        for metric, samples in benchmark["sampledMetrics"].items()
    ]
    return timed + sampled


def collect_ios(log: str, *, core: str, storage: str, build_type: str, git_sha: str) -> list[dict]:
    """Rows from the `BENCH {json}` lines BenchTests prints among xcodebuild's output, and from
    XCTest's `measured` lines for BenchUITests, labelled by the `BENCH-CONTEXT` line before them."""
    labels = {"core": core, "storage": storage, "build_type": build_type, "git_sha": git_sha}
    rows = []
    context = {}
    for line in log.splitlines():
        if line.startswith(IOS_CONTEXT_MARKER):
            context = json.loads(line.removeprefix(IOS_CONTEXT_MARKER))
        elif line.startswith(IOS_MARKER):
            rows.append(_ios_row(json.loads(line.removeprefix(IOS_MARKER)), labels))
        elif (measured := XCTEST_MEASURED.search(line)) and measured["unit"] in NS_PER_UNIT:
            rows.append(_ios_row(_app_measurement(measured, context), labels))
    return rows


def _app_measurement(measured: re.Match, context: dict) -> dict:
    """A `measured` line in the shape of a `BENCH` line: `<workload> <metric>`, as on Android."""
    test = measured["test"]
    per_unit = NS_PER_UNIT[measured["unit"]]
    return context | {
        "suite": "app",
        "workload": f"{test[0].lower()}{test[1:]} {measured['metric']}",
        "runs_ns": [round(float(value) * per_unit) for value in measured["values"].split(",")],
    }


def _ios_row(measurement: dict, labels: dict) -> dict:
    row = {
        "platform": "ios",
        "device": measurement["device"],
        "os": measurement["os"],
        "emulator": measurement["simulator"],
        **labels,
        "suite": measurement["suite"],
        "workload": measurement["workload"],
        "n": int(re.search(r"\d+", measurement["workload"]).group()),
    }
    if "peak_bytes" in measurement:
        return row | {"peak_bytes": measurement["peak_bytes"], "runs": 1}
    runs = sorted(measurement["runs_ns"])
    return row | {
        "median_ns": statistics.median(runs),
        "p95_ns": runs[math.ceil(0.95 * len(runs)) - 1],
        "runs": len(runs),
    }


def table(rows: list[dict]) -> str:
    """Markdown table: one line per workload, platform and storage, one column per core.

    When any row is a delegated storage variant, each core also gets an overhead column: the
    delegated median over the embedded median of the same workload and platform.
    """
    timed = [row for row in rows if "median_ns" in row]
    cores = sorted({row["core"] for row in timed})
    medians = {}
    for row in timed:
        key = (row["workload"], row["platform"], row["storage"])
        medians.setdefault(key, {})[row["core"]] = row["median_ns"] / NS_PER_MS
    delegated = any(storage != EMBEDDED for _, _, storage in medians)
    header = ["workload", "platform", "storage", *(f"{core} (median ms)" for core in cores)]
    if delegated:
        header += [f"{core} overhead" for core in cores]
    lines = [header, ["---"] * len(header)]
    for key, by_core in sorted(medians.items()):
        line = [*key, *(f"{by_core[core]:.2f}" if core in by_core else "-" for core in cores)]
        if delegated:
            embedded = medians.get((*key[:2], EMBEDDED), {})
            line += [_overhead(key[2], by_core.get(core), embedded.get(core)) for core in cores]
        lines.append(line)
    tables = ["".join(f"| {' | '.join(line)} |\n" for line in lines)] if timed else []
    peaks = [row for row in rows if "peak_bytes" in row]
    return "\n".join(tables + ([_peak_table(peaks)] if peaks else []))


def _peak_table(rows: list[dict]) -> str:
    """Peak memory, apart from the timings since its unit differs: one column per core, in MB."""
    cores = sorted({row["core"] for row in rows})
    peaks = {}
    for row in rows:
        key = (row["workload"], row["platform"], row["storage"])
        peaks.setdefault(key, {})[row["core"]] = row["peak_bytes"] / BYTES_PER_MB
    header = ["workload", "platform", "storage", *(f"{core} (peak MB)" for core in cores)]
    lines = [header, ["---"] * len(header)]
    lines += [
        [*key, *(f"{by_core[core]:.2f}" if core in by_core else "-" for core in cores)]
        for key, by_core in sorted(peaks.items())
    ]
    platforms = {row["platform"] for row in rows}
    note = [PEAK_MEASURES_DIFFER] if len(platforms) > 1 else []
    return "".join([f"| {' | '.join(line)} |\n" for line in lines] + note)


def _overhead(storage: str, median_ms: float | None, embedded_ms: float | None) -> str:
    if storage == EMBEDDED:
        return ""
    if median_ms is None or embedded_ms is None:
        return "—"
    added = median_ms - embedded_ms
    return f"{added:+.2f} ms ({added / embedded_ms:+.0%})"


def unsteady(rows: list[dict]) -> str:
    """One line per row whose p95 is over `UNSTEADY_RATIO` times its median.

    A median at or below zero, as a frame overrun's can be, has no ratio to judge; nor has a peak
    memory row, measured once.
    """
    return "".join(
        f"unsteady: {row['workload']} {row['platform']} {row['core']} {row['storage']},"
        f" p95 {row['p95_ns'] / row['median_ns']:.2f} times its median\n"
        for row in rows
        if "median_ns" in row and 0 < UNSTEADY_RATIO * row["median_ns"] < row["p95_ns"]
    )


def main(argv: list[str], *, host_load: float) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ("--core", "--storage", "--build-type", "--git-sha"):
        parser.add_argument(option, required=True)
    parser.add_argument("--platform", choices=("android", "ios"), default="android")
    parser.add_argument("--out", type=Path, required=True, help="report/results/<timestamp>")
    parser.add_argument(
        "output",
        type=Path,
        help="android: directory of androidx.benchmark and peak memory JSON; ios: xcodebuild log",
    )
    args = parser.parse_args(argv)

    labels = {
        "core": args.core,
        "storage": args.storage,
        "build_type": args.build_type,
        "git_sha": args.git_sha,
    }
    if args.platform == "ios":
        rows = collect_ios(args.output.read_text(), **labels)
    else:
        rows = [
            row
            for pattern in ("*benchmarkData.json", "*memoryData.json")
            for source in sorted(args.output.rglob(pattern))
            for row in collect(json.loads(source.read_text()), **labels)
        ]
    rows = [row | {"host_load": host_load} for row in rows]
    if not rows:
        print(
            f"bench_collect: no measurements for core {args.core}, storage {args.storage}"
            f" in {args.output}",
            file=sys.stderr,
        )
        return 1
    results = args.out / "results.json"
    # Each storage variant is its own run; they share one results file so the table compares them.
    if results.exists():
        rows = json.loads(results.read_text()) + rows
    args.out.mkdir(parents=True, exist_ok=True)
    results.write_text(json.dumps(rows, indent=2) + "\n")
    with (args.out / "results.csv").open("w", newline="") as export:
        writer = csv.DictWriter(
            export, fieldnames=dict.fromkeys(key for row in rows for key in row)
        )
        writer.writeheader()
        writer.writerows(rows)
    print(table(rows) + unsteady(rows), end="")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:], host_load=os.getloadavg()[0]))
