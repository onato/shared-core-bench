"""One self-contained HTML report from bench_collect's results.csv files: a chart per workload."""

import argparse
import csv
import sys
from html import escape
from pathlib import Path

BAR_WIDTH = 400
BAR_HEIGHT = 18
BAR_SPACING = BAR_HEIGHT + 4
LABEL_WIDTH = 60
SQLITE_NOTE_WIDTH = 280
VIRTUAL_DEVICE = {"android": "emulator", "ios": "simulator"}
STORAGE_WORKLOADS = ("ingest", "page", "search")
# SPEC.md → Deviation, the owner's ruling on #791: AndroidSqliteDriver uses the OS copy.
OS_SQLITE = "on Android's own SQLite, not the bundled one"


def report(rows: list[dict]) -> str:
    timed = [row for row in rows if row.get("median_ns")]
    cores = sorted({row["core"] for row in timed})
    charts = {}
    for row in timed:
        key = (row["platform"], row["workload"], row["storage"])
        charts.setdefault(key, {})[row["core"]] = row
    return (
        '<!DOCTYPE html>\n<html lang="en"><head><meta charset="utf-8"/>'
        "<title>Shared Core Bench</title><style>"
        "rect.median{fill:#4a78b5}line.p95{stroke:#c0392b;stroke-width:2}text{font:12px sans-serif}"
        "</style></head><body>"
        f"{''.join(_chart(key, charts[key], cores) for key in sorted(charts))}</body></html>\n"
    )


def _chart(key: tuple[str, str, str], by_core: dict[str, dict], cores: list[str]) -> str:
    rows = by_core.values()
    scale = BAR_WIDTH / max(float(row["p95_ns"]) for row in rows)
    bars = "".join(
        _bar(core, by_core.get(core), scale, index * BAR_SPACING)
        for index, core in enumerate(cores)
    )
    where = "".join(
        f'<p class="where">{escape(line)}</p>' for line in dict.fromkeys(map(_where, rows))
    )
    return (
        f'<section class="chart"><h2>{escape(" · ".join(key))}</h2>{where}'
        f'<svg width="{LABEL_WIDTH + BAR_WIDTH + SQLITE_NOTE_WIDTH}"'
        f' height="{len(cores) * BAR_SPACING}">{bars}</svg></section>'
    )


def _where(row: dict) -> str:
    virtual = [VIRTUAL_DEVICE[row["platform"]]] if row["emulator"] == "True" else []
    return ", ".join([row["device"], row["os"], row["build_type"], *virtual])


def _bar(core: str, row: dict | None, scale: float, y: int) -> str:
    label = (
        f'<g data-core="{escape(core)}" transform="translate({LABEL_WIDTH},{y})">'
        f'<text x="-4" y="{BAR_HEIGHT - 4}" text-anchor="end">{escape(core)}</text>'
    )
    if row is None:
        return f'{label}<text class="missing" y="{BAR_HEIGHT - 4}">missing</text></g>'
    median = float(row["median_ns"]) * scale
    p95 = float(row["p95_ns"]) * scale
    return (
        f'{label}<rect class="median" width="{median:g}" height="{BAR_HEIGHT}"/>'
        f'<line class="p95" x1="{p95:g}" x2="{p95:g}" y2="{BAR_HEIGHT}"/>{_sqlite(row)}</g>'
    )


def _sqlite(row: dict) -> str:
    on_os = (row["platform"], row["core"], row["storage"]) == ("android", "kmp", "embedded")
    if not (on_os and row["workload"].startswith(STORAGE_WORKLOADS)):
        return ""
    return f'<text class="sqlite" x="{BAR_WIDTH + 8}" y="{BAR_HEIGHT - 4}">{OS_SQLITE}</text>'


def main(argv: list[str]) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True, help="report/report.html")
    parser.add_argument("results", type=Path, nargs="+", help="folders holding results.csv files")
    args = parser.parse_args(argv)
    rows = []
    for folder in args.results:
        for source in sorted(folder.rglob("results.csv")):
            with source.open(newline="") as results:
                rows += csv.DictReader(results)
    args.out.write_text(report(rows))


if __name__ == "__main__":
    main(sys.argv[1:])
