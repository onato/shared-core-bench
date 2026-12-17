"""Fail fast when the device a run is about to use can't complete it: adb doesn't answer, its
shared storage can't be listed, or, on an emulator, "isn't responding" dialogs can cover the app."""

import argparse
import subprocess
import sys
import time
from collections.abc import Callable
from dataclasses import dataclass

ADVICE = "Lease another emulator: android/README.md → Running the benchmarks."


@dataclass(frozen=True)
class Result:
    passed: bool
    message: str


def check(serial: str, adb: list[str], clock: Callable[[], float], limit: float) -> Result:
    started = clock()
    try:
        answer = subprocess.run(
            [*adb, "-s", serial, "shell", "getprop", "ro.product.model"],
            capture_output=True,
            text=True,
            timeout=limit,
        )
    except subprocess.TimeoutExpired:
        seconds = clock() - started
        return Result(
            False,
            f"{serial} did not answer adb within {limit:g} s "
            f"(gave up after {seconds:.1f} s). {ADVICE}",
        )
    model = answer.stdout.strip()
    if answer.returncode != 0:
        return unreachable(serial, f"exit {answer.returncode}: {answer.stderr.strip()}")
    if not model:
        return unreachable(serial, "no model printed")
    left = limit - (clock() - started)
    try:
        storage = shell(serial, adb, left, "ls", "/sdcard/Android")
    except subprocess.TimeoutExpired:
        return no_storage(serial, f"no answer within {limit:g} s")
    if storage.returncode != 0:
        return no_storage(serial, f"exit {storage.returncode}: {storage.stderr.strip()}")
    if serial.startswith("emulator-"):
        left = limit - (clock() - started)
        try:
            setting = shell(serial, adb, left, "settings", "get", "global", "hide_error_dialogs")
        except subprocess.TimeoutExpired:
            return unreachable(serial, f"no hide_error_dialogs within {limit:g} s")
        if setting.returncode != 0:
            return unreachable(serial, f"exit {setting.returncode}: {setting.stderr.strip()}")
        if setting.stdout.strip() != "1":
            return shows_dialogs(serial)
    seconds = clock() - started
    return Result(True, f"{serial} answered in {seconds:.1f} s: {model}")


def shell(
    serial: str, adb: list[str], timeout: float, *command: str
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [*adb, "-s", serial, "shell", *command], capture_output=True, text=True, timeout=timeout
    )


def no_storage(serial: str, reason: str) -> Result:
    return Result(
        False,
        f"{serial} can't list its shared storage ({reason}). Wait a few minutes after boot and "
        f"try again; if it still fails, run `adb -s {serial} reboot`.",
    )


def shows_dialogs(serial: str) -> Result:
    return Result(
        False,
        f'{serial} shows "isn\'t responding" dialogs, which cover the app '
        f"(hide_error_dialogs isn't 1). Run "
        f"`adb -s {serial} shell settings put global hide_error_dialogs 1`, "
        f"then `adb -s {serial} reboot`.",
    )


def unreachable(serial: str, reason: str) -> Result:
    return Result(False, f"adb could not reach {serial} ({reason}). {ADVICE}")


def main(argv: list[str], clock: Callable[[], float] = time.monotonic) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--adb", default="adb")
    parser.add_argument("--limit", type=float, default=5.0, help="seconds adb has to answer")
    args = parser.parse_args(argv)

    result = check(args.serial, adb=[args.adb], clock=clock, limit=args.limit)
    print(result.message, file=sys.stdout if result.passed else sys.stderr)
    return 0 if result.passed else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
