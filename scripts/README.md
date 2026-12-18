# scripts

The Python behind the `make` targets, and its tests in `scripts/tests`. `make test-scripts` runs
them; `make lint-scripts` runs ruff.

## Tests that read a recipe with `make -n`

Several tests (`test_make_*.py`, `test_static_measures.py`, `test_build_times.py`,
`test_bench_report.py`) run `make -n <target>` and unpack the printed recipe lines. Two traps:

- **They run on Linux.** CI's `ci` job runs `make test` on `ubuntu-latest`, so these tests must
  pass where there is no `xcrun`, `lipo` or Xcode. Setting `IS_MACOS=Darwin` picks the macOS
  branch of a recipe, but every `$(shell …)` still runs on the host, and a macOS-only tool comes
  out empty. Give such a variable a fallback so the dry run still names the tool, as `bench.mk`
  does: `LIPO = $(or $(shell xcrun -f lipo 2>/dev/null),lipo)`. `make check-changed` on a Mac
  can't show this failure.
- **A `\`-continued recipe line prints as two lines.** `make -n` echoes the recipe as written,
  so a test that unpacks `stdout.splitlines()` sees one entry per physical line. Write one
  command per line in a recipe these tests read.
