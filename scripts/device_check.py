"""Fail fast when the device a run is about to use can't complete it: adb doesn't answer, its
shared storage can't be listed, or, on an emulator, "isn't responding" dialogs can cover the app.

`--prepare` first waits for the boot and the storage, and on an emulator hides those dialogs: it
puts the setting once storage is up (one put before that didn't survive a reboot, #808), reboots so
the system reads it at boot, and puts it again if the reboot lost it (#810, #812)."""

import argparse
import contextlib
import subprocess
import sys
import time
from collections.abc import Callable
from dataclasses import dataclass

POLL = 5.0
# How long a reboot gets to drop the old boot, which still answers sys.boot_completed with 1.
REBOOT_GRACE = 30.0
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


def prepare(
    serial: str,
    adb: list[str],
    clock: Callable[[], float],
    sleep: Callable[[float], None],
    wait: float,
    limit: float,
) -> Result:
    deadline = clock() + wait
    unsettled = Result(
        False,
        f"{serial} didn't finish booting with its shared storage listed within {wait:g} s. "
        f"{ADVICE}",
    )
    if not settle(serial, adb, clock, sleep, deadline, limit):
        return unsettled
    if serial.startswith("emulator-"):
        try:
            if not hides_dialogs(serial, adb, limit):
                hide_dialogs(serial, adb, limit)
                reboot(serial, adb, limit, grace=min(REBOOT_GRACE, max(deadline - clock(), 0)))
                if not settle(serial, adb, clock, sleep, deadline, limit):
                    return unsettled
                if not hides_dialogs(serial, adb, limit):
                    hide_dialogs(serial, adb, limit)
        except subprocess.TimeoutExpired:
            return unsettled
    return check(serial, adb, clock, limit)


def reboot(serial: str, adb: list[str], limit: float, grace: float) -> None:
    subprocess.run([*adb, "-s", serial, "reboot"], capture_output=True, timeout=limit)
    # An emulator's transport may only go offline, never away; settle's polls wait that out.
    with contextlib.suppress(subprocess.TimeoutExpired):
        subprocess.run(
            [*adb, "-s", serial, "wait-for-disconnect"], capture_output=True, timeout=grace
        )


def settle(
    serial: str,
    adb: list[str],
    clock: Callable[[], float],
    sleep: Callable[[float], None],
    deadline: float,
    limit: float,
) -> bool:
    while True:
        try:
            booted = shell(serial, adb, limit, "getprop", "sys.boot_completed").stdout.strip()
            if booted == "1" and shell(serial, adb, limit, "ls", "/sdcard/Android").returncode == 0:
                return True
        except subprocess.TimeoutExpired:
            pass
        if clock() >= deadline:
            return False
        sleep(POLL)


def hides_dialogs(serial: str, adb: list[str], limit: float) -> bool:
    setting = shell(serial, adb, limit, "settings", "get", "global", "hide_error_dialogs")
    return setting.stdout.strip() == "1"


def hide_dialogs(serial: str, adb: list[str], limit: float) -> None:
    shell(serial, adb, limit, "settings", "put", "global", "hide_error_dialogs", "1")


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
        f"(hide_error_dialogs isn't 1). Run `make android-ready ANDROID_SERIAL={serial}`.",
    )


def unreachable(serial: str, reason: str) -> Result:
    return Result(False, f"adb could not reach {serial} ({reason}). {ADVICE}")


def main(argv: list[str], clock: Callable[[], float] = time.monotonic) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--adb", default="adb")
    parser.add_argument("--limit", type=float, default=5.0, help="seconds adb has to answer")
    parser.add_argument(
        "--prepare",
        action="store_true",
        help="first wait for the boot and shared storage, and on an emulator hide error dialogs",
    )
    parser.add_argument("--wait", type=float, default=600.0, help="seconds --prepare waits")
    args = parser.parse_args(argv)

    if args.prepare:
        result = prepare(
            args.serial, [args.adb], clock, time.sleep, wait=args.wait, limit=args.limit
        )
    else:
        result = check(args.serial, adb=[args.adb], clock=clock, limit=args.limit)
    print(result.message, file=sys.stdout if result.passed else sys.stderr)
    return 0 if result.passed else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
