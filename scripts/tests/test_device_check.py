import json
import sys

from device_check import Result, check, main, prepare

SERIAL = "emulator-5554"


def adb_that_runs(code):
    """A fake adb: Python running `code`, with adb's own arguments left in sys.argv."""
    return [sys.executable, "-c", code]


def adb_script(tmp_path, body):
    """A fake adb as an executable, the way the command line takes it."""
    adb = tmp_path / "adb"
    adb.write_text(f"#!/bin/sh\n{body}\n")
    adb.chmod(0o755)
    return adb


def clock_reading(*seconds):
    readings = iter(seconds)
    return lambda: next(readings)


def test_passes_when_adb_prints_the_model_within_the_limit():
    adb = adb_that_runs(
        "import sys; print(1 if sys.argv[-1] == 'hide_error_dialogs' else 'Pixel 7')"
    )

    result = check(SERIAL, adb=adb, clock=clock_reading(10.0, 10.1, 10.2, 10.4), limit=5.0)

    assert result == Result(passed=True, message="emulator-5554 answered in 0.4 s: Pixel 7")


def test_fails_with_the_serial_and_the_seconds_taken_when_adb_answers_after_the_limit():
    adb = adb_that_runs("import time; time.sleep(5); print('Pixel 7')")

    result = check(SERIAL, adb=adb, clock=clock_reading(3.0, 3.3), limit=0.2)

    assert result == Result(
        passed=False,
        message="emulator-5554 did not answer adb within 0.2 s (gave up after 0.3 s). "
        "Lease another emulator: android/README.md → Running the benchmarks.",
    )


def test_fails_naming_the_serial_when_adb_exits_non_zero():
    adb = adb_that_runs(
        "import sys; sys.stderr.write(\"adb: device 'emulator-5554' not found\\n\"); sys.exit(1)"
    )

    result = check(SERIAL, adb=adb, clock=clock_reading(0.0, 0.1), limit=5.0)

    assert result == Result(
        passed=False,
        message="adb could not reach emulator-5554 (exit 1: adb: device 'emulator-5554' "
        "not found). Lease another emulator: android/README.md → Running the benchmarks.",
    )


def test_fails_naming_the_serial_when_adb_prints_no_model():
    adb = adb_that_runs("print()")

    result = check(SERIAL, adb=adb, clock=clock_reading(0.0, 0.1), limit=5.0)

    assert result == Result(
        passed=False,
        message="adb could not reach emulator-5554 (no model printed). "
        "Lease another emulator: android/README.md → Running the benchmarks.",
    )


def test_fails_naming_the_serial_and_adbs_message_when_shared_storage_cannot_be_listed():
    adb = adb_that_runs(
        "import sys\n"
        "if sys.argv[-2:] == ['ls', '/sdcard/Android']:\n"
        "    sys.exit('ls: /sdcard/Android: Transport endpoint is not connected')\n"
        "print('Pixel 7')"
    )

    result = check(SERIAL, adb=adb, clock=clock_reading(0.0, 0.1, 0.2), limit=5.0)

    assert result == Result(
        passed=False,
        message="emulator-5554 can't list its shared storage (exit 1: ls: /sdcard/Android: "
        "Transport endpoint is not connected). Wait a few minutes after boot and try again; "
        "if it still fails, run `adb -s emulator-5554 reboot`.",
    )


def test_fails_when_the_storage_listing_outlasts_what_the_model_left_of_the_limit():
    adb = adb_that_runs(
        "import sys, time\n"
        "if sys.argv[-2:] == ['ls', '/sdcard/Android']: time.sleep(2)\n"
        "print('Pixel 7')"
    )

    result = check(SERIAL, adb=adb, clock=clock_reading(0.0, 4.9, 5.0), limit=5.0)

    assert result == Result(
        passed=False,
        message="emulator-5554 can't list its shared storage (no answer within 5 s). "
        "Wait a few minutes after boot and try again; "
        "if it still fails, run `adb -s emulator-5554 reboot`.",
    )


def test_fails_with_the_command_to_run_when_an_emulator_shows_error_dialogs():
    adb = adb_that_runs(
        "import sys\n"
        "print('null' if sys.argv[-2:] == ['global', 'hide_error_dialogs'] else 'Pixel 7')"
    )

    result = check(SERIAL, adb=adb, clock=clock_reading(0.0, 0.1, 0.2, 0.3), limit=5.0)

    assert result == Result(
        passed=False,
        message='emulator-5554 shows "isn\'t responding" dialogs, which cover the app '
        "(hide_error_dialogs isn't 1). Run `make android-ready ANDROID_SERIAL=emulator-5554`.",
    )


def test_a_physical_device_passes_with_error_dialogs_on():
    adb = adb_that_runs(
        "import sys\n"
        "print('null' if sys.argv[-2:] == ['global', 'hide_error_dialogs'] else 'Pixel 9')"
    )

    result = check("4A111FDAP000", adb=adb, clock=clock_reading(0.0, 0.1, 0.2), limit=5.0)

    assert result == Result(passed=True, message="4A111FDAP000 answered in 0.2 s: Pixel 9")


def test_fails_naming_the_serial_when_the_dialogs_setting_outlasts_the_limit():
    adb = adb_that_runs(
        "import sys, time\nif sys.argv[-1] == 'hide_error_dialogs': time.sleep(2)\nprint('Pixel 7')"
    )

    result = check(SERIAL, adb=adb, clock=clock_reading(0.0, 0.1, 4.9, 5.0), limit=5.0)

    assert result == Result(
        passed=False,
        message="adb could not reach emulator-5554 (no hide_error_dialogs within 5 s). "
        "Lease another emulator: android/README.md → Running the benchmarks.",
    )


def test_fails_naming_the_serial_and_adbs_message_when_the_dialogs_setting_cannot_be_read():
    adb = adb_that_runs(
        "import sys\n"
        "if sys.argv[-1] == 'hide_error_dialogs':\n"
        '    sys.exit("cmd: Can\'t find service: settings")\n'
        "print('Pixel 7')"
    )

    result = check(SERIAL, adb=adb, clock=clock_reading(0.0, 0.1, 0.2, 0.3), limit=5.0)

    assert result == Result(
        passed=False,
        message="adb could not reach emulator-5554 (exit 1: cmd: Can't find service: settings). "
        "Lease another emulator: android/README.md → Running the benchmarks.",
    )


def test_the_command_line_prints_the_failure_and_exits_non_zero(tmp_path, capsys):
    adb = adb_script(tmp_path, "echo 'error: no devices' >&2; exit 1")

    code = main(["--serial", SERIAL, "--adb", str(adb)])

    assert (code, capsys.readouterr().err) == (
        1,
        "adb could not reach emulator-5554 (exit 1: error: no devices). "
        "Lease another emulator: android/README.md → Running the benchmarks.\n",
    )


def test_the_command_line_prints_the_model_and_exits_zero(tmp_path, capsys):
    adb = adb_script(
        tmp_path, 'case "$*" in *hide_error_dialogs) echo 1 ;; *) echo Pixel 7 ;; esac'
    )

    code = main(["--serial", SERIAL, "--adb", str(adb)])

    assert (code, capsys.readouterr().out.startswith("emulator-5554 answered in ")) == (0, True)


FAKE_DEVICE = """
import json, sys, time
path, rest = sys.argv[1], sys.argv[4:]
command = rest[1:] if rest[0] == "shell" else []
state = json.load(open(path))
if " ".join(rest) == state["hangs_on"]:
    time.sleep(2)
state["log"].append(" ".join(sys.argv[2:]))
settled = state["polls"] >= state["settles_after"]
if command == ["getprop", "sys.boot_completed"]:
    state["polls"] += 1
    print("1" if settled else "")
elif command == ["ls", "/sdcard/Android"] and not settled:
    sys.exit("ls: /sdcard/Android: Transport endpoint is not connected")
elif command[:3] == ["settings", "get", "global"]:
    print(state["dialogs"])
elif command[:3] == ["settings", "put", "global"]:
    state["dialogs"] = command[-1]
elif rest == ["reboot"]:
    state["polls"], state["dialogs"] = 0, state["after_reboot"]
    state["settles_after"] = state["settles_after_reboot"]
elif command == ["getprop", "ro.product.model"]:
    print("Pixel 9")
json.dump(state, open(path, "w"))
"""


def fake_device(
    tmp_path, settles_after=0, dialogs="1", after_reboot="1", settles_after_reboot=0, hangs_on=""
):
    """An adb whose device settles after `settles_after` boot polls and keeps its state in a file;
    a reboot sets the dialogs setting to `after_reboot`, and the polls to settle again to
    `settles_after_reboot`. A command matching `hangs_on` sleeps 2 s first."""
    state = tmp_path / "device.json"
    state.write_text(
        json.dumps(
            {
                "log": [],
                "polls": 0,
                "settles_after": settles_after,
                "dialogs": dialogs,
                "after_reboot": after_reboot,
                "settles_after_reboot": settles_after_reboot,
                "hangs_on": hangs_on,
            }
        )
    )
    return [sys.executable, "-c", FAKE_DEVICE, str(state)], state


def test_prepare_waits_until_the_boot_completes_and_storage_lists_then_passes_the_check(tmp_path):
    adb, _ = fake_device(tmp_path, settles_after=3)
    naps = []

    result = prepare(SERIAL, adb=adb, clock=lambda: 0.0, sleep=naps.append, wait=600.0, limit=5.0)

    assert (result, naps) == (
        Result(passed=True, message="emulator-5554 answered in 0.0 s: Pixel 9"),
        [5.0, 5.0, 5.0],
    )


def test_prepare_fails_naming_the_serial_and_the_wait_when_the_device_never_settles(tmp_path):
    adb, _ = fake_device(tmp_path, settles_after=1000)

    result = prepare(
        SERIAL,
        adb=adb,
        clock=clock_reading(0.0, 300.0, 601.0),
        sleep=lambda _: None,
        wait=600.0,
        limit=5.0,
    )

    assert result == Result(
        passed=False,
        message="emulator-5554 didn't finish booting with its shared storage listed within "
        "600 s. Lease another emulator: android/README.md → Running the benchmarks.",
    )


def test_prepare_puts_the_dialogs_setting_then_reboots_once_and_waits_again(tmp_path):
    adb, state = fake_device(tmp_path, dialogs="null", after_reboot="1")

    result = prepare(
        SERIAL, adb=adb, clock=lambda: 0.0, sleep=lambda _: None, wait=600.0, limit=5.0
    )

    commands = [line.removeprefix(f"-s {SERIAL} ") for line in json.loads(state.read_text())["log"]]
    assert (result.passed, commands[:8]) == (
        True,
        [
            "shell getprop sys.boot_completed",
            "shell ls /sdcard/Android",
            "shell settings get global hide_error_dialogs",
            "shell settings put global hide_error_dialogs 1",
            "reboot",
            "wait-for-disconnect",
            "shell getprop sys.boot_completed",
            "shell ls /sdcard/Android",
        ],
    )


def test_prepare_puts_the_setting_again_without_a_second_reboot_when_the_reboot_lost_it(tmp_path):
    adb, state = fake_device(tmp_path, dialogs="null", after_reboot="null")

    result = prepare(
        SERIAL, adb=adb, clock=lambda: 0.0, sleep=lambda _: None, wait=600.0, limit=5.0
    )

    commands = [line.removeprefix(f"-s {SERIAL} ") for line in json.loads(state.read_text())["log"]]
    assert (result.passed, commands[8:10], commands.count("reboot")) == (
        True,
        [
            "shell settings get global hide_error_dialogs",
            "shell settings put global hide_error_dialogs 1",
        ],
        1,
    )


def test_the_command_line_prepares_the_device_with_prepare(tmp_path, capsys):
    fake, state = fake_device(tmp_path, dialogs="null")
    adb = adb_script(tmp_path, f'exec "{fake[0]}" -c \'{fake[2]}\' "{state}" "$@"')

    code = main(["--serial", SERIAL, "--adb", str(adb), "--prepare", "--wait", "30"])

    assert (code, capsys.readouterr().out.startswith("emulator-5554 answered in ")) == (0, True)


def test_prepare_polls_again_when_adb_hangs_during_the_boot(tmp_path):
    adb, _ = fake_device(tmp_path, settles_after=1)
    hangs_once = adb_that_runs(
        "import pathlib, subprocess, sys, time\n"
        f"flag = pathlib.Path({str(tmp_path / 'hung')!r})\n"
        "if not flag.exists():\n"
        "    flag.touch(); time.sleep(2)\n"
        f"sys.exit(subprocess.run({adb!r} + sys.argv[1:]).returncode)"
    )

    result = prepare(
        SERIAL, adb=hangs_once, clock=lambda: 0.0, sleep=lambda _: None, wait=600.0, limit=0.5
    )

    assert result == Result(passed=True, message="emulator-5554 answered in 0.0 s: Pixel 9")


def test_prepare_fails_naming_the_wait_when_the_emulator_does_not_settle_after_the_reboot(
    tmp_path,
):
    adb, _ = fake_device(tmp_path, dialogs="null", settles_after_reboot=1000)

    result = prepare(
        SERIAL,
        adb=adb,
        clock=clock_reading(0.0, 0.0, 601.0),
        sleep=lambda _: None,
        wait=600.0,
        limit=5.0,
    )

    assert result == Result(
        passed=False,
        message="emulator-5554 didn't finish booting with its shared storage listed within "
        "600 s. Lease another emulator: android/README.md → Running the benchmarks.",
    )


def test_prepare_goes_on_when_the_emulator_stays_connected_through_the_reboot(tmp_path):
    adb, _ = fake_device(tmp_path, dialogs="null", hangs_on="wait-for-disconnect")

    result = prepare(SERIAL, adb=adb, clock=lambda: 0.0, sleep=lambda _: None, wait=1.0, limit=5.0)

    assert result == Result(passed=True, message="emulator-5554 answered in 0.0 s: Pixel 9")


def test_prepare_fails_naming_the_wait_when_the_dialogs_setting_does_not_answer(tmp_path):
    adb, _ = fake_device(tmp_path, hangs_on="shell settings get global hide_error_dialogs")

    result = prepare(
        SERIAL, adb=adb, clock=lambda: 0.0, sleep=lambda _: None, wait=600.0, limit=0.5
    )

    assert result == Result(
        passed=False,
        message="emulator-5554 didn't finish booting with its shared storage listed within "
        "600 s. Lease another emulator: android/README.md → Running the benchmarks.",
    )


def test_prepare_leaves_a_physical_devices_dialogs_setting_alone(tmp_path):
    adb, state = fake_device(tmp_path, dialogs="null")

    result = prepare(
        "4A111FDAP000", adb=adb, clock=lambda: 0.0, sleep=lambda _: None, wait=600.0, limit=5.0
    )

    commands = [line.split(" ", 2)[2] for line in json.loads(state.read_text())["log"]]
    assert (result, [c for c in commands if "hide_error_dialogs" in c or c == "reboot"]) == (
        Result(passed=True, message="4A111FDAP000 answered in 0.0 s: Pixel 9"),
        [],
    )
