"""The Rust core's make targets, read with `make -n` so nothing runs."""

import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def commands(*targets):
    dry_run = ["make", "--no-print-directory", "-n", *targets]
    return subprocess.run(dry_run, cwd=ROOT, capture_output=True, text=True, check=True).stdout


def test_the_rust_core_tests_run_with_cargo_inside_the_crate_so_its_toolchain_pin_applies():
    assert "cd core-rust && cargo test" in commands("test-core", "CORE=rust").splitlines()


def test_lint_fails_on_any_clippy_warning_and_on_unformatted_rust():
    cargo = [line for line in commands("lint").splitlines() if "cargo" in line]

    assert cargo == [
        "cd core-rust && cargo clippy --all-targets -- -D warnings",
        "cd core-rust && cargo fmt --check",
    ]


def test_coverage_saves_the_rust_report_then_fails_below_every_line_covered_in_every_crate():
    cargo = [line for line in commands("coverage").splitlines() if "cargo llvm-cov" in line]

    assert cargo == [
        "cd core-rust && cargo llvm-cov --workspace --json --output-path target/llvm-cov.json",
        "cd core-rust && cargo llvm-cov report --workspace --fail-under-lines 100",
    ]


def test_fmt_formats_the_rust_core_inside_the_crate_so_its_toolchain_pin_applies():
    cargo = [line for line in commands("fmt").splitlines() if "cargo" in line]

    assert cargo == ["cd core-rust && cargo fmt"]
