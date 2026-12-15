"""Failing tests' messages, read from `xcresulttool get test-results summary`."""

import io
import json
from datetime import UTC, datetime

import pytest
import xcresult_failures

STARTED = 1_800_000_000
SIM = "SIM-1"


@pytest.fixture(autouse=True)
def reports(tmp_path, monkeypatch):
    monkeypatch.setattr(xcresult_failures, "REPORTS", tmp_path)
    return tmp_path


def run(capsys, monkeypatch, text):
    monkeypatch.setattr("sys.stdin", io.StringIO(text))
    status = xcresult_failures.main()
    return status, capsys.readouterr().out


def failure(identifier, text):
    return {"testIdentifierString": identifier, "failureText": text, "testName": "ignored"}


def test_a_failed_test_prints_its_identifier_and_failure_text(capsys, monkeypatch):
    summary = {
        "result": "Failed",
        "testFailures": [
            failure(
                "URLSessionFetcherTests/aServerErrorComesBack()",
                "Expectation failed: result == .response(status: 500)\nresult → status 200",
            )
        ],
    }

    assert run(capsys, monkeypatch, json.dumps(summary)) == (
        0,
        "✘ URLSessionFetcherTests/aServerErrorComesBack()\n"
        "  Expectation failed: result == .response(status: 500)\n"
        "  result → status 200\n",
    )


def test_several_failed_tests_print_each_in_order(capsys, monkeypatch):
    summary = {
        "result": "Failed",
        "testFailures": [
            failure("ContractRunnerTests/first()", "Caught error: SQLiteError(code: 1)"),
            failure("URLSessionFetcherTests/second()", "Time limit was exceeded: 60.000 seconds"),
        ],
    }

    assert run(capsys, monkeypatch, json.dumps(summary)) == (
        0,
        "✘ ContractRunnerTests/first()\n"
        "  Caught error: SQLiteError(code: 1)\n"
        "✘ URLSessionFetcherTests/second()\n"
        "  Time limit was exceeded: 60.000 seconds\n",
    )


def test_no_result_bundle_prints_nothing(capsys, monkeypatch):
    assert run(capsys, monkeypatch, "") == (0, "")


def crashed_summary():
    return json.dumps(
        {
            "startTime": STARTED + 0.5,
            "devicesAndConfigurations": [{"device": {"deviceId": SIM}}],
            "testFailures": [failure("CorePickerTests/lua()", "Test crashed with signal trap.")],
        }
    )


CRASHED = "✘ CorePickerTests/lua()\n  Test crashed with signal trap.\n"


def frame(symbol, file=None, line=None):
    source = {"sourceFile": file, "sourceLine": line}
    return {"symbol": symbol} | {key: value for key, value in source.items() if value}


def write_report(reports, name, *frames, sim=SIM, after=2):
    captured = datetime.fromtimestamp(STARTED + after, UTC)
    body = {
        "captureTime": captured.strftime("%Y-%m-%d %H:%M:%S.%f %z"),
        "coalitionName": f"com.apple.CoreSimulator.SimDevice.{sim}",
        "faultingThread": 1,
        "threads": [{"frames": [frame("idle()", "Idle.swift", 1)]}, {"frames": list(frames)}],
    }
    header = json.dumps({"app_name": "SharedCoreBench"})
    (reports / f"SharedCoreBench-{name}.ips").write_text(f"{header}\n{json.dumps(body)}")


def test_a_crash_prints_the_source_lines_of_the_crashed_thread(capsys, monkeypatch, reports):
    write_report(
        reports,
        "1",
        frame("_assertionFailure(_:_:file:line:flags:)"),
        frame("static LuaSharedCore.open(_:)", "LuaSharedCore.swift", 28),
        frame("thunk for @callee_guaranteed ()", "/<compiler-generated>"),
        frame("CorePickerTests.lua()", "CorePickerTests.swift", 81),
        frame("closure #1 in lua()", "@__swiftmacro_4Test.swift", 5),
    )

    assert run(capsys, monkeypatch, crashed_summary()) == (
        0,
        CRASHED + "Crash, from SharedCoreBench-1.ips:\n"
        "  LuaSharedCore.swift:28 static LuaSharedCore.open(_:)\n"
        "  CorePickerTests.swift:81 CorePickerTests.lua()\n",
    )


@pytest.mark.parametrize("other", [{"sim": "SIM-2"}, {"after": -60}])
def test_a_report_from_another_simulator_or_an_earlier_run_is_left_out(
    capsys, monkeypatch, reports, other
):
    write_report(reports, "1", frame("other()", "Other.swift", 1), **other)
    write_report(reports, "2", frame("mine()", "Mine.swift", 2))

    assert run(capsys, monkeypatch, crashed_summary()) == (
        0,
        CRASHED + "Crash, from SharedCoreBench-2.ips:\n  Mine.swift:2 mine()\n",
    )


def test_a_report_macos_has_not_written_yet_is_waited_for(capsys, monkeypatch, reports):
    slept = []

    def write_after_two_sleeps(seconds):
        slept.append(seconds)
        if len(slept) == 2:
            write_report(reports, "1", frame("late()", "Late.swift", 3))

    monkeypatch.setattr(xcresult_failures, "sleep", write_after_two_sleeps)

    assert run(capsys, monkeypatch, crashed_summary()) == (
        0,
        CRASHED + "Crash, from SharedCoreBench-1.ips:\n  Late.swift:3 late()\n",
    )


def test_a_crash_whose_report_never_comes_says_so_instead_of_waiting_on(capsys, monkeypatch):
    waited = []

    def give_up_after_a_minute(seconds):
        waited.append(seconds)
        assert sum(waited) < 60, "still waiting"

    monkeypatch.setattr(xcresult_failures, "sleep", give_up_after_a_minute)

    assert run(capsys, monkeypatch, crashed_summary()) == (
        0,
        CRASHED + "No crash report for this run in ~/Library/Logs/DiagnosticReports after 20 s.\n",
    )
