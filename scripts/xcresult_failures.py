"""Print each failing test's message from `xcresulttool get test-results summary` on stdin.

`xcodebuild -quiet` names a failing test but not why it failed; the result bundle has both. For a
crash the bundle has only a mangled frame, so the Swift lines come from macOS's crash reports.
"""

import json
import sys
import time
from collections.abc import Callable
from datetime import datetime
from pathlib import Path

CRASH_REPORTS = Path.home() / "Library/Logs/DiagnosticReports"
# macOS writes a report up to 10 s after the crash.
REPORT_WAIT_S = 20


def source_lines(report: dict) -> list[str]:
    return [
        f"{frame['sourceFile']}:{frame['sourceLine']} {frame['symbol']}"
        for frame in report["threads"][report["faultingThread"]]["frames"]
        if frame.get("sourceLine") and not frame["sourceFile"].startswith("@")
    ]


def crash_reports(folder: Path, simulators: list[str], started: float) -> dict[str, dict]:
    """The app's crash reports from `simulators` since `started`, by file name."""
    found = {}
    for path in sorted(folder.glob("SharedCoreBench*.ips")):
        # One line of JSON names the app; the report is the JSON after it.
        report = json.loads(path.read_text().split("\n", 1)[1])
        captured = datetime.strptime(report["captureTime"], "%Y-%m-%d %H:%M:%S.%f %z")
        simulator = report["coalitionName"].rpartition(".")[2]
        if simulator in simulators and captured.timestamp() >= started:
            found[path.name] = report
    return found


def print_crashes(summary: dict, folder: Path, sleep: Callable[[float], None]) -> None:
    simulators = [run["device"]["deviceId"] for run in summary["devicesAndConfigurations"]]
    for _ in range(REPORT_WAIT_S):
        if reports := crash_reports(folder, simulators, summary["startTime"]):
            break
        sleep(1)
    else:
        print(
            "No crash report for this run in ~/Library/Logs/DiagnosticReports "
            f"after {REPORT_WAIT_S} s."
        )
    for name, report in reports.items():
        print(f"Crash, from {name}:")
        for line in source_lines(report):
            print(f"  {line}")


def main(folder: Path = CRASH_REPORTS, sleep: Callable[[float], None] = time.sleep) -> int:
    text = sys.stdin.read()
    if not text:
        return 0
    summary = json.loads(text)
    for failure in summary["testFailures"]:
        print(f"✘ {failure['testIdentifierString']}")
        for line in failure["failureText"].splitlines():
            print(f"  {line}")
    if any("crash" in failure["failureText"].lower() for failure in summary["testFailures"]):
        print_crashes(summary, folder, sleep)
    return 0


if __name__ == "__main__":
    sys.exit(main())
