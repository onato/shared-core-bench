"""Contract cases an iOS run skipped, read from `xcresulttool get test-results tests`."""

import io
import json

import pytest
import xcresult_missing_cases


@pytest.fixture
def cases(tmp_path):
    for stem in ["page-first", "detail-missing"]:
        (tmp_path / f"{stem}.json").write_text("{}")
    return tmp_path


def run(capsys, monkeypatch, cases, contract_tests):
    bundle = {"testNodes": [{"name": "SharedCoreBenchTests", "children": contract_tests}]}
    monkeypatch.setattr("sys.stdin", io.StringIO(json.dumps(bundle)))
    status = xcresult_missing_cases.main([str(cases)])
    return status, capsys.readouterr().out


def contract_test(identifier, *arguments):
    return {
        "name": identifier.split("/")[1],
        "nodeIdentifier": identifier,
        "nodeType": "Test Case",
        "children": [{"name": name, "nodeType": "Arguments"} for name in arguments],
    }


def test_a_contract_test_that_ran_every_case_passes(capsys, monkeypatch, cases):
    tests = [contract_test("KmpContractTests/contractCase(_:)", "page-first", "detail-missing")]

    assert run(capsys, monkeypatch, cases, tests) == (0, "")


def test_a_contract_test_missing_cases_fails_naming_the_test_and_each_case(
    capsys, monkeypatch, cases
):
    tests = [
        contract_test("KmpContractTests/contractCase(_:)", "page-first", "detail-missing"),
        contract_test("KmpPortContractTests/contractCase(_:calls:)"),
    ]

    assert run(capsys, monkeypatch, cases, tests) == (
        1,
        "✘ KmpPortContractTests/contractCase(_:calls:) skipped 2 of 2 contract cases, "
        "most likely after a crash:\n"
        "  detail-missing\n"
        "  page-first\n",
    )


def test_an_argument_with_a_variant_counts_toward_its_case(capsys, monkeypatch, cases):
    tests = [
        contract_test(
            "KmpPortContractTests/contractCase(_:calls:)",
            "page-first, .batched",
            "page-first, .chatty",
            "detail-missing, .batched",
        )
    ]

    assert run(capsys, monkeypatch, cases, tests) == (0, "")
