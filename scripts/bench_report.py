"""One HTML report from the bench CSVs: a chart per workload, a table per static measure."""

import argparse
import csv
import re
import sys
from collections.abc import Callable
from html import escape
from pathlib import Path
from typing import NamedTuple

from bench_collect import BYTES_PER_MB, EMBEDDED, NS_PER_MS, PEAK_MEASURES_DIFFER, _overhead

BAR_WIDTH = 400
BAR_HEIGHT = 18
BAR_SPACING = BAR_HEIGHT + 4
LABEL_WIDTH = 60
SQLITE_NOTE_WIDTH = 280
VIRTUAL_DEVICE = {"android": "emulator", "ios": "simulator"}
STORAGE_WORKLOADS = ("ingest", "page", "search")
# SPEC.md → Deviation, the owner's ruling on #791: AndroidSqliteDriver uses the OS copy.
OS_SQLITE = "on Android's own SQLite, not the bundled one"
DELEGATED_COLUMNS = (
    "platform",
    "workload",
    "core",
    "storage",
    "median ms",
    "embedded ms",
    "overhead",
    "device",
    "SQLite",
)
PORT = "storage port"
# SPEC.md → Side experiment: delegated storage.
EXPECTED = (
    "Expected: batched close to embedded on every core; chatty worst for UniFFI on Android"
    " and for Lua, and free for KMP on Android."
)
SQLITE_DIFFERS = "embedded on Android's own SQLite, the port on the bundled one"
BYTES_PER_KB = 1000
SIZE_MEASURES = ("stripped_bytes", "dex_bytes")
BUILD_MEASURES = ("clean_build_s", "incremental_build_s")
SOURCES = ("results.csv", "static.csv", "build_times.csv")


class Measure(NamedTuple):
    """A table of one measure that isn't a timing: a row per `key`, a column per core."""

    section: str
    title: str
    source: str
    columns: tuple[str, ...]
    unit: str
    key: Callable[[dict], tuple[str, ...] | None]
    value: Callable[[dict], float]
    places: int
    note: str


def _host(row: dict, os_column: str = "host_os") -> str:
    return ", ".join([row["host_model"], row[os_column], row["build_config"]])


MEASURES = [
    Measure(
        "size", "Binary size", "static.csv", ("platform", "measure", "ABI", "host"), "KB",
        lambda row: (row["platform"], row["measure"], row["abi"] or "-", _host(row))
        if row.get("measure") in SIZE_MEASURES
        else None,
        lambda row: float(row["value"]) / BYTES_PER_KB, 0,
        "Rust's and Lua's libraries carry their own SQLite; KMP's uses the OS's.",
    ),
    Measure(
        "memory", "Peak memory", "results.csv", ("platform", "workload", "storage", "device"), "MB",
        lambda row: (row["platform"], row["workload"], row["storage"], _where(row))
        if row.get("peak_bytes")
        else None,
        lambda row: float(row["peak_bytes"]) / BYTES_PER_MB, 2, PEAK_MEASURES_DIFFER.strip(),
    ),
    Measure(
        "build", "Build time", "build_times.csv", ("platform", "measure", "host"), "s",
        lambda row: (row["platform"], row["measure"], _host(row, "os_version"))
        if row.get("measure") in BUILD_MEASURES
        else None,
        lambda row: float(row["value"]), 1, "",
    ),
    Measure(
        "glue", "Hand-written glue", "static.csv", ("platform", "part"), "lines",
        lambda row: (row["platform"], row["part"]) if row.get("measure") == "glue_lines" else None,
        lambda row: float(row["value"]), 0, "",
    ),
]  # fmt: skip


def report(rows: list[dict], verdict: str = "") -> str:
    timed = [row for row in rows if row.get("median_ns")]
    embedded = [row for row in timed if row["storage"] == EMBEDDED]
    cores = sorted({row["core"] for row in embedded})
    charts = {}
    for row in embedded:
        key = (row["platform"], row["workload"], row["storage"])
        charts.setdefault(key, {})[row["core"]] = row
    return (
        '<!DOCTYPE html>\n<html lang="en"><head><meta charset="utf-8"/>'
        "<title>Shared Core Bench</title><style>"
        "rect.median{fill:#4a78b5}line.p95{stroke:#c0392b;stroke-width:2}text{font:12px sans-serif}"
        "</style></head><body>"
        f"{_verdict(verdict)}"
        f"{''.join(_chart(key, charts[key], cores) for key in sorted(charts))}"
        f"{_delegated(timed, [row for row in rows if row.get('part') == PORT])}"
        f"{''.join(_measure(measure, rows) for measure in MEASURES)}</body></html>\n"
    )


def _verdict(markdown: str) -> str:
    """The Markdown `report/verdict.md` uses: headings, bullets, paragraphs, bold and code."""
    blocks = "".join(_block(block) for block in markdown.strip().split("\n\n") if block)
    return f'<section class="verdict">{blocks}</section>' if blocks else ""


def _block(block: str) -> str:
    marks, _, heading = block.partition(" ")
    if marks and not marks.strip("#"):
        return f"<h{len(marks)}>{_inline(heading)}</h{len(marks)}>"
    if marks == "-":
        bullets = block.removeprefix("- ").split("\n- ")
        return f"<ul>{''.join(f'<li>{_inline(bullet)}</li>' for bullet in bullets)}</ul>"
    return f"<p>{_inline(block)}</p>"


def _inline(text: str) -> str:
    bold = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", escape(text), flags=re.DOTALL)
    return re.sub(r"`(.+?)`", r"<code>\1</code>", bold)


def _measure(measure: Measure, rows: list[dict]) -> str:
    """Each core's parts are added up; a part read twice keeps the last value read."""
    values = {}
    notes = [measure.note] if measure.note else []
    for row in rows:
        if (key := measure.key(row)) is not None:
            parts = values.setdefault(key, {}).setdefault(row["core"], {})
            parts[row.get("part", "")] = measure.value(row)
            if row.get("note"):
                notes.append(f"{row['core']} {row['measure']} on {row['platform']}: {row['note']}")
    heading = f'<section class="{measure.section}"><h2>{measure.title}</h2>'
    if not values:
        absent = f"{measure.title} is absent: no {measure.source} row gives it."
        return f'{heading}<p class="absent">{absent}</p></section>'
    notes_html = "".join(f'<p class="note">{escape(note)}</p>' for note in dict.fromkeys(notes))
    return f"{heading}{notes_html}{_measure_table(measure, values)}</section>"


def _measure_table(measure: Measure, values: dict[tuple[str, ...], dict[str, dict]]) -> str:
    cores = sorted({core for by_core in values.values() for core in by_core})
    header = "".join(f"<th>{escape(column)}</th>" for column in measure.columns)
    header += "".join(f"<th>{escape(core)} {measure.unit}</th>" for core in cores)
    lines = "".join(
        "<tr>"
        + "".join(f"<td>{escape(cell)}</td>" for cell in key)
        + "".join(
            f"<td>{sum(by_core[core].values()):.{measure.places}f}</td>"
            if core in by_core
            else "<td>-</td>"
            for core in cores
        )
        + "</tr>"
        for key, by_core in sorted(values.items())
    )
    return f"<table><tr>{header}</tr>{lines}</table>"


def _delegated(rows: list[dict], ports: list[dict]) -> str:
    medians = {_delegated_key(row): float(row["median_ns"]) / NS_PER_MS for row in rows}
    lines = "".join(
        _delegated_line(key, median, medians.get((*key[:3], EMBEDDED, key[4])))
        for key, median in sorted(medians.items())
        if key[3] != EMBEDDED
    )
    header = "".join(f"<th>{column}</th>" for column in DELEGATED_COLUMNS)
    return (
        '<section class="delegated"><h2>Delegated storage against the embedded baseline</h2>'
        f'<p class="expected">{EXPECTED}</p>{_port_lines(ports)}'
        f"<table><tr>{header}</tr>{lines}</table></section>"
    )


def _delegated_key(row: dict) -> tuple[str, ...]:
    return (row["platform"], row["workload"], row["core"], row["storage"], _where(row))


def _port_lines(ports: list[dict]) -> str:
    latest = {(row["platform"], row["core"]): row["value"] for row in ports}
    by_platform = {}
    for (platform, core), value in sorted(latest.items()):
        by_platform.setdefault(platform, []).append(f"{core} {value} lines")
    return "".join(
        f'<p class="port">Port code on {escape(platform)}: {escape(", ".join(counts))}</p>'
        for platform, counts in by_platform.items()
    )


def _delegated_line(key: tuple[str, ...], median: float, embedded: float | None) -> str:
    *labels, where = key
    platform, _, core, storage = labels
    if embedded is None:
        cells = [*labels, f"{median:.2f}", "-", "no embedded row"]
    else:
        cells = [*labels, f"{median:.2f}", f"{embedded:.2f}", _overhead(storage, median, embedded)]
    note = SQLITE_DIFFERS if (platform, core) == ("android", "kmp") else ""
    return (
        f"<tr>{''.join(f'<td>{escape(cell)}</td>' for cell in cells)}"
        f'<td class="where">{escape(where)}</td><td class="sqlite">{note}</td></tr>'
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
    parser.add_argument("--verdict", type=Path, help="report/verdict.md, put at the top")
    parser.add_argument("results", type=Path, nargs="+", help="folders holding the bench CSVs")
    args = parser.parse_args(argv)
    rows = []
    for folder in args.results:
        for source in sorted(path for name in SOURCES for path in folder.rglob(name)):
            with source.open(newline="") as results:
                rows += csv.DictReader(results)
    verdict = args.verdict.read_text() if args.verdict else ""
    args.out.write_text(report(rows, verdict))


if __name__ == "__main__":
    main(sys.argv[1:])
