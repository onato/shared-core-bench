"""Failing tests' messages, read from `xcresulttool get test-results summary`."""

import io
import json

import xcresult_failures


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
            failure("URLSessionFetcherTests/second()", "Test crashed with signal trap."),
        ],
    }

    assert run(capsys, monkeypatch, json.dumps(summary)) == (
        0,
        "✘ ContractRunnerTests/first()\n"
        "  Caught error: SQLiteError(code: 1)\n"
        "✘ URLSessionFetcherTests/second()\n"
        "  Test crashed with signal trap.\n",
    )


def test_no_result_bundle_prints_nothing(capsys, monkeypatch):
    assert run(capsys, monkeypatch, "") == (0, "")
