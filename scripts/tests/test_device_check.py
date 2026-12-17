import sys

from device_check import Result, check, main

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
        "(hide_error_dialogs isn't 1). Run "
        "`adb -s emulator-5554 shell settings put global hide_error_dialogs 1`, "
        "then `adb -s emulator-5554 reboot`.",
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
