"""`make test-ios`'s and `make coverage-ios`'s guards: they run only on a leased simulator."""

import re
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]


@pytest.mark.parametrize("target", ["test-ios", "coverage-ios"])
def test_without_a_simulator_stops_and_names_simpool_acquire(target):
    run = subprocess.run(
        ["make", "--no-print-directory", target, "SIM_UDID="],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    assert (run.returncode, run.stderr.splitlines()[0]) == (
        2,
        f"{target}: set SIM_UDID to a simulator from `simpool acquire`",
    )


def test_make_test_on_macos_checks_sim_udid_before_any_other_leg():
    run = subprocess.run(
        ["make", "--no-print-directory", "-n", "test", "SIM_UDID=", "IS_MACOS=Darwin"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    assert "SIM_UDID" in run.stdout.splitlines()[0]


def schemes():
    section = (ROOT / "ios/project.yml").read_text().split("\nschemes:\n")[1]
    return re.findall(r"^  (\w+):$", section, flags=re.MULTILINE)


@pytest.mark.parametrize("scheme", schemes())
def test_make_test_ios_compiles_every_scheme_in_project_yml_on_the_simulator(scheme):
    run = subprocess.run(
        ["make", "--no-print-directory", "-n", "test-ios", "SIM_UDID=sim-1"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    assert any(
        re.search(r"xcodebuild (test|build-for-testing) ", line)
        and f"-scheme {scheme} " in line
        and "id=sim-1" in line
        for line in run.stdout.replace("\\\n", " ").splitlines()
    )


@pytest.mark.parametrize(
    ("target", "bundle"),
    [("test-ios", "ios/build/tests.xcresult"), ("coverage-ios", "ios/build/coverage.xcresult")],
)
def test_make_ios_checks_its_result_bundle_ran_every_contract_case(target, bundle):
    run = subprocess.run(
        ["make", "--no-print-directory", "-n", target, "SIM_UDID=sim-1"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    lines = run.stdout.replace("\\\n", " ").splitlines()
    tests = next(i for i, line in enumerate(lines) if "xcodebuild test " in line)

    assert any(
        f"xcresulttool get test-results tests --path {bundle}" in line
        and "xcresult_missing_cases.py contract/cases" in line
        for line in lines[tests + 1 :]
    )


@pytest.mark.parametrize(
    "target", [["test-ios"], ["test-ios-ui"], ["coverage-ios"], ["bench", "PLATFORM=ios"]]
)
def test_the_rust_xcframework_is_built_before_xcodegen_reads_its_generated_bindings(target):
    run = subprocess.run(
        ["make", "--no-print-directory", "-n", *target, "SIM_UDID=sim-1"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    steps = re.findall(r"make rust-xcframework|xcodegen generate", run.stdout)
    assert steps == ["make rust-xcframework", "xcodegen generate"]


def test_make_test_ios_ui_hands_the_ui_tests_the_core_it_is_given():
    run = subprocess.run(
        ["make", "--no-print-directory", "-n", "test-ios-ui", "SIM_UDID=sim-1", "CORE=rust"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    assert [
        line.split(" xcodebuild ")[0]
        for line in run.stdout.replace("\\\n", " ").splitlines()
        if "-scheme SharedCoreBenchUITests" in line and "xcodebuild test " in line
    ] == ["TEST_RUNNER_CORE=rust"]


@pytest.mark.parametrize(
    ("only", "flags"),
    [
        (["ONLY=SharedCoreBenchTests/Foo"], ["'-only-testing:SharedCoreBenchTests/Foo'"]),
        (
            ["ONLY=SharedCoreBenchTests/Foo/bar()"],
            ["'-only-testing:SharedCoreBenchTests/Foo/bar()'"],
        ),
        ([], []),
    ],
)
def test_make_test_ios_runs_only_the_suite_or_test_it_is_given(only, flags):
    run = subprocess.run(
        ["make", "--no-print-directory", "-n", "test-ios", "SIM_UDID=sim-1", *only],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )

    assert [
        re.findall(r"'-only-testing:[^']*'", line)
        for line in run.stdout.replace("\\\n", " ").splitlines()
        if "xcodebuild test " in line
    ] == [flags]
